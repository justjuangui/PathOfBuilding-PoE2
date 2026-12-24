-- Path of Building
--
-- Module: EHP Hits
-- What an enemy hit does before and after mitigation.
--
local ipairs = ipairs
local pairs = pairs
local m_min = math.min
local m_max = math.max
local m_ceil = math.ceil
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/EHP/Data")
local settings = LoadModule("Next/EHP/Settings")
local createTable = LoadModule("Next/EHP/Breakdown").createTable
local isElemental = rules.isElemental
local getCategory, getEnemySetting = settings.getCategory, settings.getEnemySetting

local steps = { }

local typeAndValue = { { "type", "Type" }, { "value", "Value" } }

function steps.notHitChance(env, actor)
	local output = actor.output
	local category = getCategory(env)
	if category == "DamageOverTime" then
		return
	end
	local function getChance(evadeChance, dodgeChance, projectileAvoidance)
		return 100 - (1 - evadeChance / 100) * (1 - dodgeChance / 100) * (1 - output.AvoidAllDamageFromHitsChance / 100) * (1 - projectileAvoidance / 100) * 100
	end
	local projectileAvoidance = output.specificTypeAvoidance and 0 or output.AvoidProjectilesChance
	output.MeleeNotHitChance = getChance(output.MeleeEvadeChance, output.EffectiveAttackDodgeChance, 0)
	output.ProjectileNotHitChance = getChance(output.ProjectileEvadeChance, output.EffectiveAttackDodgeChance, projectileAvoidance)
	output.SpellNotHitChance = getChance(output.SpellEvadeChance, output.EffectiveSpellDodgeChance, 0)
	output.SpellProjectileNotHitChance = getChance(output.SpellProjectileEvadeChance, output.EffectiveSpellDodgeChance, projectileAvoidance)
	output.UntypedNotHitChance = getChance(0, 0, 0)
	output.AverageNotHitChance = (output.MeleeNotHitChance + output.ProjectileNotHitChance + output.SpellNotHitChance + output.SpellProjectileNotHitChance) / 4
	-- Uses the chance to not be hit for spells, although this is about evading. Kept as in CalcDefence.
	output.AverageEvadeChance = (output.MeleeEvadeChance + output.ProjectileEvadeChance + output.SpellNotHitChance + output.SpellProjectileNotHitChance) / 4

	output.ConfiguredNotHitChance = settings.applyWorstOf(env, output[category .. "NotHitChance"])
	output.ConfiguredEvadeChance = settings.applyWorstOf(env, output[category .. "EvadeChance"] or 0)
end

-- Modifiers to the damage of enemies. fromType: the type it was before conversion
local function getEnemyDamageMult(enemyDB, damageType, fromType)
	return calcLib.mod(enemyDB, nil, "Damage", damageType .. "Damage", fromType and fromType .. "Damage", isElemental[damageType] and "ElementalDamage", isElemental[fromType] and "ElementalDamage")
end

-- What enemy physical damage is converted to or gained as, by type, and how much of it is converted.
-- Conversion from the skill comes first, and all of it together is at most 100%.
local function getPhysicalConversion(enemyDB, cfg)
	local skill, other, skillTotal, otherTotal = { }, { }, 0, 0
	for _, to in ipairs(rules.damageTypes) do
		skill[to] = enemyDB:Sum("BASE", cfg, "PhysicalDamageSkillConvertTo" .. to)
		other[to] = enemyDB:Sum("BASE", cfg, "PhysicalDamageConvertTo" .. to)
		skillTotal = skillTotal + skill[to]
		otherTotal = otherTotal + other[to]
	end
	local skillScale = skillTotal > 100 and 100 / skillTotal or 1
	skillTotal = skillTotal * skillScale
	local otherScale = skillTotal + otherTotal > 100 and (100 - skillTotal) / otherTotal or 1
	if skillScale ~= 1 then
		otherScale = 0
	end
	local shares = { }
	for _, to in ipairs(rules.damageTypes) do
		shares[to] = (enemyDB:Sum("BASE", cfg, "PhysicalDamageGainAs" .. to, "DamageGainAs" .. to) + skill[to] * skillScale + other[to] * otherScale) / 100
	end
	return shares, skillTotal + otherTotal * otherScale
end

local function setEnemyCrit(env, actor)
	local modDB, enemyDB, output = actor.modDB, actor.enemy.modDB, actor.output
	local chance
	if enemyDB:Flag(nil, "NeverCrit") then
		chance = 0
	elseif enemyDB:Flag(nil, "AlwaysCrit") then
		chance = 100
	else
		local base = modDB:Override(nil, "enemyCritChance") or env.configInput.enemyCritChance or env.configPlaceholder.enemyCritChance or 0
		local inc = 1 + modDB:Sum("INC", nil, "EnemyCritChance") / 100 + enemyDB:Sum("INC", nil, "CritChance") / 100
		chance = m_max(m_min(base * inc * (1 - output.ConfiguredEvadeChance / 100), 100), 0)
	end
	if modDB:Flag(nil, "EnemyUnluckyCrit") then
		chance = chance / 100 * chance
	end
	local damage = env.configInput.enemyCritDamage or env.configPlaceholder.enemyCritDamage or 0
	damage = m_max((damage + enemyDB:Sum("BASE", nil, "CritMultiplier")) * calcLib.mod(enemyDB, { flags = ModFlag.Hit }, "CritMultiplier"), 0)
	output.EnemyCritChance = chance
	output.EnemyCritEffect = 1 + chance / 100 * (damage / 100) * (1 - output.CritExtraDamageReduction / 100)
end

local function formatSigned(value, zeroSign)
	return (value > 0 and "+" or value < 0 and "-" or zeroSign), value >= 0 and value or -value
end

function steps.enemyDamage(env, actor)
	local modDB, enemyDB, output, breakdown = actor.modDB, actor.enemy.modDB, actor.output, actor.breakdown
	output.totalEnemyDamage = 0
	output.totalEnemyDamageIn = 0
	if getCategory(env) == "DamageOverTime" then
		for _, damageType in ipairs(rules.damageTypes) do
			output[damageType .. "EnemyPen"] = 0
			output[damageType .. "EnemyDamageMult"] = getEnemyDamageMult(enemyDB, damageType)
			output[damageType .. "EnemyOverwhelm"] = 0
			output[damageType .. "EnemyDamage"] = 0
		end
		return
	end
	if breakdown then
		breakdown.totalEnemyDamage = createTable("Total damage from the enemy", {
			{ "type", "Type" }, { "value", "Value" }, { "mult", "Mult" }, { "crit", "Crit" }, { "convMult", "Conversion" }, { "final", "Final" }, { "from", "From" },
		})
	end
	setEnemyCrit(env, actor)
	local critEffect = output.EnemyCritEffect
	local cfg = { keywordFlags = NOT64(KeywordFlag.MatchAll) } -- Match all keywordFlags for modifiers to minimum and maximum damage
	local shares, converted = getPhysicalConversion(enemyDB, cfg)
	local physicalDamage
	for _, damageType in ipairs(rules.damageTypes) do
		local mult = getEnemyDamageMult(enemyDB, damageType)
		local damage, source = getEnemySetting(env, "enemy" .. damageType .. "Damage")
		damage = damage + (enemyDB:Sum("BASE", cfg, damageType .. "Min") + enemyDB:Sum("BASE", cfg, damageType .. "Max")) / 2
		if damageType == "Physical" then
			physicalDamage = damage
		end
		output[damageType .. "EnemyPen"] = getEnemySetting(env, "enemy" .. damageType .. "Pen")
		-- CalcDefence looks for the default under a name that doesn't exist, so without a setting this is only what modifiers give.
		-- It also adds physical overwhelm to every type. Both are kept.
		output[damageType .. "EnemyOverwhelm"] = (tonumber(env.configInput["enemy" .. damageType .. "Overwhelm"]) or 0)
			+ enemyDB:Sum("BASE", nil, "PhysicalOverwhelm") + modDB:Sum("BASE", nil, "EnemyPhysicalOverwhelm")
		output[damageType .. "EnemyDamageMult"] = mult
		output.totalEnemyDamageIn = output.totalEnemyDamageIn + damage

		local final = damage * (1 - (damageType == "Physical" and converted or 0) / 100) * mult * critEffect
		local conversionChange = -damage * mult * critEffect + final
		if shares[damageType] > 0 then
			local gained = physicalDamage * shares[damageType] * getEnemyDamageMult(enemyDB, damageType, "Physical") * critEffect
			final = final + gained
			conversionChange = conversionChange + gained
		end
		output[damageType .. "EnemyDamage"] = final
		output.totalEnemyDamage = output.totalEnemyDamage + final
		if breakdown then
			local lines = {
				s_format("from %s: %d", source, damage),
				s_format("* %.2f (modifiers to enemy damage)", mult),
				s_format("* %.3f (enemy crit effect)", critEffect),
			}
			if conversionChange ~= 0 then
				t_insert(lines, s_format("%s %d (enemy damage conversion)", formatSigned(conversionChange, "-")))
			end
			t_insert(lines, s_format("= %d", final))
			breakdown[damageType .. "EnemyDamage"] = lines
			t_insert(breakdown.totalEnemyDamage.rowList, {
				type = damageType,
				value = s_format("%d", damage),
				mult = s_format("%.2f", mult),
				crit = s_format("%.2f", critEffect),
				convMult = s_format("%s%d", formatSigned(conversionChange, "")),
				final = s_format("%d", final),
				from = source,
			})
		end
	end
end

-- How much of a damage type is taken as each type, in percent
local function getShift(modDB, damageType, prefixes)
	local shift, moved = { }, 0
	for _, to in ipairs(rules.damageTypes) do
		if to ~= damageType then
			shift[to] = 0
			for _, prefix in ipairs(prefixes) do
				shift[to] = shift[to] + modDB:Sum("BASE", nil, damageType .. prefix .. to, isElemental[damageType] and "Elemental" .. prefix .. to)
			end
			moved = moved + shift[to]
		end
	end
	shift[damageType] = m_max(100 - moved, 0)
	return shift
end

function steps.takenAs(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	actor.damageShiftTable = wipeTable(actor.damageShiftTable)
	actor.damageOverTimeShiftTable = wipeTable(actor.damageOverTimeShiftTable)
	for _, damageType in ipairs(rules.damageTypes) do
		actor.damageOverTimeShiftTable[damageType] = getShift(modDB, damageType, { "DamageTakenAs" })
		actor.damageShiftTable[damageType] = getShift(modDB, damageType, { "DamageTakenAs", "DamageFromHitsTakenAs" })
	end
	if breakdown then
		breakdown.totalTakenDamage = createTable("Total damage taken from the enemy after taken as", typeAndValue)
	end
	output.totalTakenDamage = 0
	for _, damageType in ipairs(rules.damageTypes) do
		local name = damageType .. "TakenDamage"
		local rows
		if breakdown then
			breakdown[name] = createTable("Taken", typeAndValue)
			rows = breakdown[name].rowList
		end
		local function addFrom(from)
			local damage = output[from .. "EnemyDamage"] * actor.damageShiftTable[from][damageType] / 100
			output[name] = (output[name] or 0) + damage
			if rows and (from == damageType or damage > 0) then
				t_insert(rows, { type = from, value = s_format("%d", damage) })
			end
		end
		output[name] = 0
		addFrom(damageType)
		for _, from in ipairs(rules.damageTypes) do
			if from ~= damageType then
				addFrom(from)
			end
		end
		output.totalTakenDamage = output.totalTakenDamage + output[name]
		if breakdown then
			t_insert(breakdown.totalTakenDamage.rowList, { type = damageType, value = s_format("%d", output[name]) })
		end
	end
end

-- Increased and more damage taken, on top of what is given
local function addTaken(modDB, inc, more, damageType, suffix, anyType)
	inc = inc + modDB:Sum("INC", nil, anyType, damageType .. suffix)
	more = more * modDB:More(nil, anyType, damageType .. suffix)
	if isElemental[damageType] then
		inc = inc + modDB:Sum("INC", nil, "Elemental" .. suffix)
		more = more * modDB:More(nil, "Elemental" .. suffix)
	end
	return inc, more
end

local function getTakenMult(inc, more)
	return m_max((1 + inc / 100) * more, 0)
end

function steps.takenMultipliers(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	-- Damage that is reflected needs a rework before it can be shown
	output.AnyTakenReflect = false
	for _, damageType in ipairs(rules.damageTypes) do
		local inc, more = addTaken(modDB, 0, 1, damageType, "DamageTaken", "DamageTaken")

		local hitInc, hitMore = addTaken(modDB, inc, more, damageType, "DamageTakenWhenHit", "DamageTakenWhenHit")
		output[damageType .. "TakenHitMult"] = getTakenMult(hitInc, hitMore)
		for _, source in ipairs(rules.hitSources) do
			local mult = getTakenMult(hitInc + modDB:Sum("INC", nil, source .. "DamageTaken"), hitMore * modDB:More(nil, source .. "DamageTaken"))
			output[source .. "TakenHitMult"] = mult
			output[damageType .. source .. "TakenHitMult"] = mult
		end
		output[damageType .. "TakenReflect"] = getTakenMult(addTaken(modDB, hitInc, hitMore, damageType, "ReflectedDamageTaken", "ReflectedDamageTaken"))

		local dotInc, dotMore = addTaken(modDB, inc, more, damageType, "DamageTakenOverTime", "DamageTakenOverTime")
		local resist = modDB:Flag(nil, "SelfIgnore" .. damageType .. "Resistance") and 0 or output[damageType .. "ResistOverTime"] or output[damageType .. "Resist"]
		local reduction = modDB:Flag(nil, "SelfIgnoreBase" .. damageType .. "DamageReduction") and 0 or output["Base" .. damageType .. "DamageReduction"]
		local dotMult = m_max((1 - resist / 100) * (1 - reduction / 100) * (1 + dotInc / 100) * dotMore, 0)
		output[damageType .. "TakenDotMult"] = dotMult
		if breakdown then
			breakdown[damageType .. "TakenDotMult"] = { }
			breakdown.multiChain(breakdown[damageType .. "TakenDotMult"], {
				label = "DoT Multiplier:",
				{ "%.2f ^8(resistance)", (1 - resist / 100) },
				{ "%.2f ^8(%s damage reduction)", (1 - reduction / 100), damageType:lower() },
				{ "%.2f ^8(increased/reduced damage taken)", (1 + dotInc / 100) },
				{ "%.2f ^8(more/less damage taken)", dotMore },
				total = s_format("= %.2f", dotMult),
			})
		end
	end
end

-- Armour that applies to a damage type, including evasion and energy shield that count as armour
local function getAppliedArmour(actor, damageType)
	local modDB, output = actor.modDB, actor.output
	local function getPercent(defence, name)
		return not modDB:Flag(nil, defence .. "DoesNotApplyTo" .. name .. "DamageTaken") and modDB:Sum("BASE", nil, defence .. "AppliesTo" .. name .. "DamageTaken") or 0
	end
	local armour = { percent = getPercent("Armour", damageType), others = { } }
	if isElemental[damageType] then
		armour.percent = armour.percent + getPercent("Armour", "Elemental")
	end
	armour.fromArmour = (output.Armour * armour.percent / 100) * (1 + output.ArmourDefense)
	armour.total = armour.fromArmour
	for _, defence in ipairs({ "Evasion", "EnergyShield" }) do
		local percent = getPercent(defence, damageType)
		if percent > 0 then
			-- Whether this belongs before armour's own percentage and Armour defence needs confirmation from GGG
			local amount = m_max(output[defence] * percent / 100, 0)
			armour.others[defence] = { percent = percent, amount = amount }
			armour.total = armour.total + amount
		end
	end
	return armour
end

local function describeArmour(lines, armour, damageType, reduction, asMultiplier)
	local function formatReduction(label)
		return asMultiplier and s_format("Reduction from %s: %.2f", label, 1 - reduction / 100) or s_format("Reduction from %s: %d%%", label, reduction)
	end
	local isOnlyArmour = armour.fromArmour == armour.total
	local contribution = s_format("Armour contributing to reduction: %d", armour.fromArmour)
	if armour.percent ~= (damageType == "Physical" and 100 or 0) and armour.percent > 0 then
		t_insert(lines, s_format("%d%% percent of Armour applies", armour.percent))
		if not asMultiplier then
			t_insert(lines, contribution)
		end
	end
	if isOnlyArmour then
		t_insert(lines, formatReduction("Armour"))
		return
	end
	if asMultiplier and armour.fromArmour > 0 then
		t_insert(lines, contribution)
	end
	for defence, other in pairs(armour.others) do
		local label = defence:gsub("(%l)(%u)", "%1 %2")
		t_insert(lines, s_format("%d%% percent of %s applies", other.percent, label))
		t_insert(lines, s_format("%s contributing to reduction: %d", label, other.amount))
	end
	t_insert(lines, s_format("Combined Defence used for reduction: %d", armour.total))
	t_insert(lines, formatReduction("combined Defence"))
end

local function describeReduction(hit)
	local lines = { }
	if hit.armourReduction ~= 0 then
		describeArmour(lines, hit.armour, hit.damageType, hit.armourReduction, false)
		if hit.resistMult ~= 1 then
			t_insert(lines, s_format("Enemy Hit Damage After Resistance: %d ^8(total incoming damage)", hit.damage * hit.resistMult))
		else
			t_insert(lines, s_format("Enemy Hit Damage: %d ^8(total incoming damage)", hit.damage))
		end
	end
	if hit.reduction ~= 0 then
		t_insert(lines, s_format("Base %s Damage Reduction: %d%%", hit.damageType, hit.reduction))
	end
	if hit.overwhelm ~= 0 then
		t_insert(lines, s_format("Enemy Overwhelm %s Damage: %d%%", hit.damageType, hit.overwhelm))
	end
	if (hit.armourReduction ~= 0 and 1 or 0) + (hit.reduction ~= 0 and 1 or 0) + (hit.overwhelm ~= 0 and 1 or 0) >= 2 then
		t_insert(lines, s_format("Total %s Damage Reduction: %d%%", hit.damageType, 100 - hit.reductionMult * 100))
	end
	return lines
end

local function describeTakenHit(hit)
	local lines = { }
	if hit.reduction ~= 0 then
		t_insert(lines, s_format("Base %s Damage Taken: %.2f", hit.damageType, 1 - hit.reduction / 100))
	end
	if hit.armourReduction ~= 0 then
		describeArmour(lines, hit.armour, hit.damageType, hit.armourReduction, true)
	end
	if hit.overwhelm ~= 0 then
		t_insert(lines, s_format("+ Enemy Overwhelm %s Damage: %.2f", hit.damageType, hit.overwhelm / 100))
	end
	if hit.reduction ~= 0 or hit.armourReduction ~= 0 or hit.overwhelm ~= 0 then
		t_insert(lines, s_format("= %.2f", hit.reductionMult))
	end
	if hit.resist ~= 0 then
		t_insert(lines, s_format("Resistance: %.2f", 1 - hit.resist / 100))
	end
	if hit.pen ~= 0 then
		t_insert(lines, s_format("+ Enemy Pen: %.2f", hit.pen / 100))
	end
	if hit.resist <= 0 and hit.pen ~= 0 then
		t_insert(lines, s_format("= %.2f ^8(Negative resistance unaffected by penetration)", hit.resistMult))
	elseif hit.resist - hit.pen < 0 then
		t_insert(lines, s_format("= %.2f ^8(Penetration cannot bring resistances below 0)", hit.resistMult))
	elseif hit.resist ~= 0 then
		t_insert(lines, s_format("= %.2f", hit.resistMult))
	end
	if hit.resistMult ~= 1 and hit.reductionMult ~= 1 then
		t_insert(lines, s_format("%.2f x %.2f = %.3f", hit.resistMult, hit.reductionMult, hit.resistMult * hit.reductionMult))
	end
	if hit.flat ~= 0 then
		t_insert(lines, s_format("+ Flat: %d", hit.flat))
	end
	if hit.takenMult ~= 1 then
		t_insert(lines, s_format("x Taken: %.3f", hit.takenMult))
	end
	if hit.suppressMult ~= 1 then
		t_insert(lines, s_format("x Spell Suppression: %.3f", hit.suppressMult))
	end
	if hit.deflectMult ~= 1 then
		t_insert(lines, s_format("x Deflection: %.3f", hit.deflectMult))
	end
	if hit.impaleDamage ~= 0 then
		t_insert(lines, s_format("+ Impale: %.1f", hit.impaleDamage))
	end
	if hit.flat ~= 0 or hit.afterReductionMult ~= 1 or hit.impaleDamage ~= 0 then
		t_insert(lines, s_format("= %.3f", hit.total))
	end
	return lines
end

function steps.takenHits(env, actor, context)
	local calcs = context.calcs
	local modDB, enemyDB, output, breakdown = actor.modDB, actor.enemy.modDB, actor.output, actor.breakdown
	local _, category = getCategory(env)
	output.totalTakenHit = 0
	if breakdown then
		breakdown.totalTakenHit = createTable("Total damage taken after mitigation", { { "type", "Type" }, { "incoming", "Incoming" }, { "mult", "Mult" }, { "value", "Value" } })
	end
	-- The chance to avoid impale is a percentage, but CalcDefence uses it as a fraction. Kept.
	local impaleChance = (enemyDB:Sum("BASE", { flags = category.attack > 0 and ModFlag.Attack or 0, keywordFlags = 0 }, "ImpaleChance") or 0)
		* (category.attack == 0.5 and 0.5 or 1) * (1 - (output.ImpaleAvoidChance or 0))

	for _, damageType in ipairs(rules.damageTypes) do
		local ignoresResistance = modDB:Flag(nil, "SelfIgnore" .. damageType .. "Resistance")
		local maximum = output[damageType .. "DamageReductionMax"]
		local hit = {
			damageType = damageType,
			damage = output[damageType .. "TakenDamage"],
			resist = ignoresResistance and 0 or output[damageType .. "ResistWhenHit"] or output[damageType .. "Resist"],
			reduction = modDB:Flag(nil, "SelfIgnoreBase" .. damageType .. "DamageReduction") and 0
				or output["Base" .. damageType .. "DamageReductionWhenHit"] or output["Base" .. damageType .. "DamageReduction"],
			pen = (ignoresResistance or modDB:Flag(nil, "EnemyCannotPen" .. damageType .. "Resistance")) and 0 or output[damageType .. "EnemyPen"],
			overwhelm = modDB:Flag(nil, "SelfIgnore" .. damageType .. "DamageReduction") and 0 or output[damageType .. "EnemyOverwhelm"],
			armour = getAppliedArmour(actor, damageType),
			armourReduction = 0,
			flat = modDB:Sum("BASE", nil, "DamageTaken", damageType .. "DamageTaken", "DamageTakenWhenHit", damageType .. "DamageTakenWhenHit"),
		}
		for _, source in ipairs(category.flat) do
			local mods = { }
			for index, mod in ipairs(source.mods) do
				mods[index] = s_format(mod, damageType)
			end
			hit.flat = hit.flat + modDB:Sum("BASE", nil, unpack(mods)) * source.share
		end

		-- Resistance, then damage reduction
		local function getReductionMult(damage)
			local fromArmour = hit.armour.total > 0 and m_min(maximum, calcs.armourReduction(hit.armour.total, damage)) or 0
			local total = m_min(maximum, fromArmour + hit.reduction)
			return 1 - m_max(m_min(maximum, total - hit.overwhelm), 0) / 100, fromArmour
		end
		hit.resistMult = 1 - (hit.resist > 0 and m_max(hit.resist - hit.pen, 0) or hit.resist) / 100
		hit.reductionMult, hit.armourReduction = getReductionMult(hit.damage)

		-- Impales are only stored for physical damage, and hit five times
		hit.impaleDamage = impaleChance > 0 and damageType == "Physical" and hit.damage * data.misc.ImpaleStoredDamageBase or 0
		if hit.impaleDamage > 0 then
			hit.impaleDamage = hit.impaleDamage * hit.resistMult * getReductionMult(hit.impaleDamage) * impaleChance / 100 * 5 * output[damageType .. "TakenReflect"]
		end

		-- Everything that applies to what is left
		hit.takenMult = output[damageType .. "TakenHitMult"]
		if category.attack + category.spell > 0 then
			hit.takenMult = output[damageType .. "AttackTakenHitMult"] * category.attack + output[damageType .. "SpellTakenHitMult"] * category.spell
		end
		hit.suppressMult = category.spell > 0 and output.EffectiveSpellSuppressionChance == 100 and (1 - output.SpellSuppressionEffect / 100 * category.spell) or 1
		hit.deflectMult = output.DeflectChance == 100 and (1 - output.DeflectEffect / 100) or 1
		hit.afterReductionMult = hit.takenMult * hit.suppressMult * hit.deflectMult

		local baseMult = hit.resistMult * hit.reductionMult
		local taken = m_max(hit.damage * baseMult + hit.flat, 0) * hit.afterReductionMult + hit.impaleDamage
		hit.total = hit.damage > 0 and taken / hit.damage or 0
		output[damageType .. "takenFlat"] = hit.flat
		output[damageType .. "DamageReduction"] = 100 - hit.reductionMult * 100
		output[damageType .. "EffectiveAppliedArmour"] = hit.armour.total
		output[damageType .. "ResistTakenHitMulti"] = hit.resistMult
		output[damageType .. "AfterReductionTakenHitMulti"] = hit.afterReductionMult
		output[damageType .. "BaseTakenHitMult"] = baseMult * hit.afterReductionMult
		output[damageType .. "TakenHit"] = taken
		output[damageType .. "TakenHitMult"] = hit.total
		output.totalTakenHit = output.totalTakenHit + taken
		if breakdown then
			breakdown[damageType .. "DamageReduction"] = describeReduction(hit)
			breakdown[damageType .. "TakenHitMult"] = describeTakenHit(hit)
		end
	end
end

local function getStunThreshold(actor)
	local modDB, output = actor.modDB, actor.output
	local base, label
	for _, rule in ipairs(rules.stunThresholds) do
		if modDB:Flag(nil, rule.flag) then
			local percent = modDB:Sum("BASE", nil, rule.percent)
			base, label = output[rule.output] * percent / 100, percent .. "% of " .. rule.label
			break
		end
	end
	if not base and modDB:Flag(nil, "ChaosInoculation") then
		base, label = modDB:Sum("BASE", nil, "Life"), "Life before Chaos Inoculation"
	elseif not base then
		base, label = output.Life, "Life"
	end
	if modDB:Flag(nil, "AddESToStunThreshold") then
		local percent = modDB:Sum("BASE", nil, "ESToStunThresholdPercent")
		base, label = base + output.EnergyShield * percent / 100, label .. " and " .. percent .. "% of Energy Shield"
	end
	return base, label
end

local function setStunThreshold(actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local base, label = getStunThreshold(actor)
	local inc = 1 + modDB:Sum("INC", nil, "StunThreshold") / 100
	local more = modDB:More(nil, "StunThreshold")
	output.StunThreshold = (base + modDB:Sum("BASE", nil, "StunThreshold")) * inc * more
	if breakdown then
		local lines = { s_format("%d ^8(base from %s)", base, label) }
		breakdown.StunThreshold = lines
		for _, source in ipairs({ "Tree", "Item", "Skill" }) do
			local value = modDB:Sum("BASE", { source = source }, "StunThreshold")
			if value > 0 then
				t_insert(lines, s_format("+ %d ^8(base from %s)", value, source))
			end
		end
		if inc ~= 1 then
			t_insert(lines, s_format("* %.2f ^8(increased threshold)", inc))
		end
		if more ~= 1 then
			t_insert(lines, s_format("* %.2f ^8(more threshold)", more))
		end
		if inc ~= 1 or more ~= 1 then
			t_insert(lines, s_format("= %d", output.StunThreshold))
		end
	end
end

local function setStunDuration(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	if output.StunAvoidChance >= 100 then
		output.StunDuration = 0
		output.BlockDuration = 0
		if breakdown then
			breakdown.StunDuration = { "Cannot be Stunned" }
			breakdown.BlockDuration = { "Cannot be Stunned" }
		end
		return
	end
	local base = actor == env.minion and (modDB:Override(nil, "StunDuration") or data.misc.MinionBaseStunDuration) or data.misc.StunBaseDuration
	local duration = 1 + modDB:Sum("INC", nil, "StunDuration") / 100
	local tickRate = data.misc.ServerTickRate
	local function setDuration(name, recovery, label)
		output[name] = m_ceil(base * duration / recovery * tickRate) / tickRate
		if breakdown then
			local lines = { s_format("%.2fs ^8(base)", base) }
			breakdown[name] = lines
			if duration ~= 1 then
				t_insert(lines, s_format("* %.2f ^8(increased duration)", duration))
			end
			if recovery ~= 1 then
				t_insert(lines, s_format("/ %.2f ^8(%s)", recovery, label))
			end
			t_insert(lines, "rounded up to nearest server tick")
			t_insert(lines, s_format("= %.2fs", output[name]))
		end
	end
	setDuration("StunDuration", 1 + modDB:Sum("INC", nil, "StunRecovery") / 100, "increased/reduced recovery")
	setDuration("BlockDuration", 1 + modDB:Sum("INC", nil, "StunRecovery", "BlockRecovery") / 100, "increased/reduced block recovery")
end

function steps.stun(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	setStunThreshold(actor)

	local notAvoidChance = modDB:Flag(nil, "StunImmune") and 0 or 100 - m_min(modDB:Sum("BASE", nil, "AvoidStun"), 100)
	-- Any energy shield gives a chance to avoid stun, unless it protects mana
	if output.EnergyShield > output.totalTakenHit and not env.modDB:Flag(nil, "EnergyShieldProtectsMana") then
		notAvoidChance = notAvoidChance * 0.5
	end
	output.StunAvoidChance = 100 - notAvoidChance
	if breakdown then
		breakdown.StunAvoidChance = {
			colorCodes.CUSTOM .. "NOTE: Having any energy shield when the hit occurs grants 50% chance to avoid stun.",
			colorCodes.CUSTOM .. "POB only applies this modifier when ES > Total incoming damage.",
		}
	end
	setStunDuration(env, actor)
	output.InterruptStunAvoidChance = m_min(modDB:Sum("BASE", nil, "AvoidInterruptStun"), 100)

	-- The conditions look swapped: every type but Average gets the average of melee and other hits. Kept as in CalcDefence.
	local damage = (output.totalTakenHit + output.PhysicalTakenHit * 0.25) * data.misc.PhysicalStunMult
	if getCategory(env) ~= "Average" then
		damage = damage * (1 + data.misc.MeleeStunMult * 3) / 4
	end
	local chance = m_min(data.misc.StunBaseMult * damage / output.StunThreshold, 100)
	local isEnough = chance >= data.misc.MinStunChanceNeeded
	output.SelfStunChance = (isEnough and chance or 0) * notAvoidChance / 100
	if breakdown then
		local lines = {
			s_format("%d%% ^8(stun multiplier)", data.misc.StunBaseMult),
			s_format("* %.1f ^8(effective enemy stun damage)", damage),
			s_format("/ %d ^8(stun threshold)", output.StunThreshold),
		}
		breakdown.SelfStunChance = lines
		if isEnough then
			if notAvoidChance ~= 100 then
				t_insert(lines, s_format("* %.2f ^8(1 - chance to avoid stun)", notAvoidChance / 100))
			end
			t_insert(lines, s_format("= %.2f%%", output.SelfStunChance))
		else
			t_insert(lines, s_format("= %.2f%%", chance))
			t_insert(lines, s_format("Stun Chance has to be at least %d%% to stun.", data.misc.MinStunChanceNeeded))
		end
	end
end

return steps
