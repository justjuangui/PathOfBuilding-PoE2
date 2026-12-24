-- Path of Building
--
-- Module: Hit Damage
-- Damage of a hit by type: the base damage, what is converted and gained, modifiers, and what is left after the defences of the enemy.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Hit/Data")
local getEnemyResistance = LoadModule("Next/Offence/Resistance")
local createStep = LoadModule("Next/Hit/Step")
local damageTypes, isElemental = rules.damageTypes, rules.isElemental

local steps = { }

-- How much of each type is gained as another
steps.gains = createStep(function(env, actor, skill)
	local modList, cfg = skill.skillModList, skill.skillCfg
	local isOnlyCold = modList:Flag(cfg, "DamageGainIsOnlyCold")
	for _, from in ipairs(damageTypes) do
		local gains = { }
		skill.gainTable[from] = gains
		for _, to in ipairs(damageTypes) do
			local names = rules.gains[from][to]
			local gain = m_max(modList:Sum("BASE", cfg, unpack(names[1])), 0) + m_max(modList:Sum("BASE", cfg, unpack(names[2])), 0)
			local as = isOnlyCold and "Cold" or to
			gains[as] = (gains[as] or 0) + gain / 100
		end
	end
end)

steps.baseDamage = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, pass = skill.skillModList, actor.enemy.modDB, hit.pass
	local cfg, source, output = pass.cfg, pass.source, pass.output
	local multiplier = skill.activeEffect.grantedEffectLevel.baseMultiplier or skill.skillData.baseMultiplier or 1
	for _, damageType in ipairs(damageTypes) do
		local minName, maxName = damageType .. "Min", damageType .. "Max"
		local addedMin = modList:Sum("BASE", cfg, minName) + enemyDB:Sum("BASE", cfg, "Self" .. minName)
		local addedMax = modList:Sum("BASE", cfg, maxName) + enemyDB:Sum("BASE", cfg, "Self" .. maxName)
		local addedMult = calcLib.mod(modList, cfg, "Added" .. damageType .. "Damage", "AddedDamage")
		local min = ((source[minName] or 0) + (source[damageType .. "BonusMin"] or 0) + addedMin * addedMult) * multiplier
		local max = ((source[maxName] or 0) + (source[damageType .. "BonusMax"] or 0) + addedMax * addedMult) * multiplier
		output[minName .. "Base"] = min
		output[maxName .. "Base"] = max
		if pass.breakdown then
			local lines = { damageTypes = { } }
			pass.breakdown[damageType] = lines
			if min ~= 0 or max ~= 0 then
				t_insert(lines, "Base damage:")
				if (source[minName] or 0) ~= 0 or (source[maxName] or 0) ~= 0 then
					t_insert(lines, s_format("%d to %d ^8(damage from %s)", source[minName], source[maxName], source.type and "weapon" or "skill"))
				end
				if addedMin ~= 0 or addedMax ~= 0 then
					t_insert(lines, s_format("%d to %d ^8(added damage)", addedMin, addedMax))
					if addedMult ~= 1 then
						t_insert(lines, s_format("x %.2f ^8(added damage multiplier)", addedMult))
					end
				end
				if multiplier ~= 1 then
					t_insert(lines, s_format("x %.2f ^8(base damage multiplier)", multiplier))
				end
			end
		end
	end
end)

-- Damage of the other types that is converted to this one
local function getConverted(skill, output, to)
	local min, max = 0, 0
	for _, from in ipairs(damageTypes) do
		local part = skill.conversionTable[from][to]
		if part > 0 then
			min = min + output[from .. "MinBase"] * part
			max = max + output[from .. "MaxBase"] * part
		end
	end
	return min, max
end

-- Damage that is gained counts after conversion, but not other damage that is gained
local function getGained(skill, output, to)
	local min, max = 0, 0
	for _, from in ipairs(damageTypes) do
		local part, left = skill.gainTable[from][to], skill.conversionTable[from].mult
		if part and part > 0 then
			local convertedMin, convertedMax = getConverted(skill, output, from)
			min = min + (output[from .. "MinBase"] * left + convertedMin) * part
			max = max + (output[from .. "MaxBase"] * left + convertedMax) * part
		end
	end
	return min, max
end

steps.sources = createStep(function(env, actor, skill, flags, hit)
	local output, breakdown = hit.pass.output, hit.pass.breakdown
	for _, damageType in ipairs(damageTypes) do
		local min, max, left = output[damageType .. "MinBase"], output[damageType .. "MaxBase"], skill.conversionTable[damageType].mult
		local convertedMin, convertedMax = getConverted(skill, output, damageType)
		local gainedMin, gainedMax = getGained(skill, output, damageType)
		local summedMin, summedMax = min * left + convertedMin + gainedMin, max * left + convertedMax + gainedMax
		output[damageType .. "SummedMinBase"] = summedMin
		output[damageType .. "SummedMaxBase"] = summedMax
		-- Both kinds of hit add to it
		output[damageType .. "StoredCombinedAvg"] = 0
		if breakdown then
			local lines = breakdown[damageType]
			if min == 0 and max == 0 then
				t_insert(lines, "Base damage:")
			elseif left ~= 1 then
				t_insert(lines, s_format("x %g ^8(%g%% converted to other damage types)", left, (1 - left) * 100))
			end
			if convertedMin ~= 0 or convertedMax ~= 0 then
				t_insert(lines, s_format("+ %d to %d ^8(damage converted from other damage types)", round(convertedMin), round(convertedMax)))
			end
			if gainedMin ~= 0 or gainedMax ~= 0 then
				t_insert(lines, s_format("+ %d to %d ^8(damage gained from other damage types)", round(gainedMin), round(gainedMax)))
			end
			t_insert(lines, s_format("= %.1f to %.1f", summedMin, summedMax))
		end
	end
end)

-- Damage with the modifiers for its type
---@param lines table? Breakdown
local function getScaledDamage(skill, output, cfg, damageType, lines)
	local min, max = output[damageType .. "SummedMinBase"], output[damageType .. "SummedMaxBase"]
	if skill.skillData.unscalableDamage then
		return skill.skillData[damageType .. "Min"] or 0, skill.skillData[damageType .. "Max"] or 0
	elseif min == 0 and max == 0 then
		return 0, 0
	end
	local modList, names = skill.skillModList, rules.damageMods[damageType]
	local inc, more = 1 + modList:Sum("INC", cfg, unpack(names)) / 100, modList:More(cfg, unpack(names))
	if lines then
		t_insert(lines.damageTypes, {
			source = damageType,
			base = min .. " to " .. max,
			inc = inc ~= 1 and "x " .. inc,
			more = more ~= 1 and "x " .. more,
			convSrc = false,
			total = round(min * inc * more) .. " to " .. round(max * inc * more),
		})
	end
	return round(min * inc * more * modList:More(cfg, "Min" .. damageType .. "Damage")), round(max * inc * more * modList:More(cfg, "Max" .. damageType .. "Damage"))
end

-- The same for all types: double damage, boosts and warcries
local function getSharedMultiplier(actor, skill, output)
	local multiplier = output.ScaledDamageEffect
	for _, boost in ipairs(rules.boosts) do
		multiplier = multiplier * output[boost.output]
	end
	return multiplier * actor.output[skill.skillModList:Flag(nil, "Condition:WarcryMaxHit") and "MaxOffensiveWarcryEffect" or "OffensiveWarcryEffect"]
end

local function addMultiplierLines(actor, skill, output, lines, min, max)
	t_insert(lines, "Hit damage:")
	t_insert(lines, s_format("%d to %d ^8(total damage)", min, max))
	local double, triple = output.DoubleDamageEffect, output.TripleDamageEffect
	if double ~= 0 and triple ~= 0 then
		t_insert(lines, s_format("x %.2f ^8(1 + %.2f + %.2f multiplier from %.1f%% chance to deal double damage and %d%% chance to deal triple damage)", 1 + double + triple, double, triple, output.DoubleDamageChance, output.TripleDamageChance))
	elseif double ~= 0 then
		t_insert(lines, s_format("x %.2f ^8(multiplier from %d%% chance to deal double damage)", 1 + double, output.DoubleDamageChance))
	elseif triple ~= 0 then
		t_insert(lines, s_format("x %.2f ^8(multiplier from %d%% chance to deal triple damage)", 1 + triple, output.TripleDamageChance))
	end
	for _, boost in ipairs(rules.boosts) do
		if output[boost.output] ~= 1 then
			t_insert(lines, s_format("x %.2f ^8(" .. boost.label .. ")", output[boost.output]))
		end
	end
	local isStrongest = skill.skillModList:Flag(nil, "Condition:WarcryMaxHit")
	local effect = actor.output[isStrongest and "MaxOffensiveWarcryEffect" or "OffensiveWarcryEffect"]
	if effect ~= 1 then
		t_insert(lines, s_format("x %.2f ^8(aggregated " .. (isStrongest and "max " or "") .. "warcry exerted effect modifier)", effect))
	end
end

-- Chance that the higher one of two rolls counts
local function getLuckyChance(modList, cfg, damageType, isCrit)
	if modList:Flag(cfg, "LuckyHits")
		or isCrit and modList:Flag(cfg, "CritLucky")
		or not isCrit and damageType == "Lightning" and modList:Flag(cfg, "LightningNoCritLucky")
		or isElemental[damageType] and modList:Flag(cfg, "ElementalLuckHits") then
		return 1
	end
	return m_min(modList:Sum("BASE", cfg, damageType .. "LuckyHitsChance", "LuckyHitsChance"), 100) / 100
end

-- Physical damage that the enemy doesn't take because of its armour, in percent
---@param average number Damage before it
local function getPhysicalReduction(env, actor, skill, cfg, average, calcs)
	local modList, enemyDB = skill.skillModList, actor.enemy.modDB
	local lowest = 0
	if actor.modDB:GetCondition("CanArmourBreakBelowZero", cfg, nil) then
		lowest = -enemyDB:Sum("BASE", { source = "Config" }, "Armour")
		-- Stays with the enemy for the rest of the calculation
		if enemyDB:GetCondition("ArmourBrokenBelowZeroMax") and not enemyDB:Override(nil, "Armour") then
			enemyDB:NewMod("Armour", "OVERRIDE", lowest, "ArmourBreak", { type = "Condition", var = "ArmourBrokenBelowZeroMax" }, { type = "GlobalEffect", effectType = "Debuff", effectName = "ArmourBreak" })
		end
	end
	local armour = enemyDB:Override(nil, "Armour") or m_max(calcLib.val(enemyDB, "Armour"), lowest)
	local ignored = modList:Flag(cfg, "IgnoreEnemyArmour") and armour or calcLib.val(enemyDB, "IgnoreArmour")
	if armour > 0 then
		armour = m_max(armour - ignored, 0)
	end
	local ignoreChance = m_min(modList:Sum("BASE", cfg, "ChanceToIgnoreEnemyPhysicalDamageReduction"), 100)
	if ignoreChance > 0 and ignoreChance < 100 then
		local mode = env.configInput.ChanceToIgnoreEnemyPhysicalDamageReductionMode
		ignoreChance = mode == "MAX" and 100 or mode == "MIN" and 0 or ignoreChance
	end
	if ignoreChance >= 100 or modList:Flag(cfg, "IgnoreEnemyPhysicalDamageReduction") then
		return 0
	end
	local fromArmour = calcs.armourReductionF(armour, average * modList:More(cfg, "CalcArmourAsThoughDealing")) * (1 - m_min(modList:Sum("BASE", cfg, "ChanceToIgnoreEnemyArmour") / 100, 1))
	local reduction = enemyDB:Sum("BASE", nil, "PhysicalDamageReduction") + modList:Sum("BASE", cfg, "EnemyPhysicalDamageReduction") + fromArmour
	reduction = m_min(m_max(-data.misc.NegArmourDmgBonusCap, reduction), data.misc.EnemyPhysicalDamageReductionCap)
	if reduction > 0 then
		reduction = reduction * (1 - (modList:Sum("BASE", nil, "PartialIgnoreEnemyPhysicalDamageReduction") / 100 + ignoreChance / 100))
	end
	return reduction
end

local function usesResistance(modList, enemyDB, cfg, damageType)
	return not modList:Flag(cfg, "Ignore" .. damageType .. "Resistance", isElemental[damageType] and "IgnoreElementalResistances" or nil) and not enemyDB:Flag(nil, "SelfIgnore" .. damageType .. "Resistance")
end

-- Resistance against a type, and which type it is the resistance of
local function getResistance(env, actor, skill, cfg, damageType)
	local modList, enemyDB = skill.skillModList, actor.enemy.modDB
	local resistance, from = getEnemyResistance(env, actor, damageType, cfg), damageType
	local isHighest = modList:Flag(cfg, "ChaosDamageUsesHighestResistance")
	if damageType == "Chaos" and (isHighest or modList:Flag(cfg, "ChaosDamageUsesLowestResistance")) or isElemental[damageType] and modList:Flag(cfg, "ElementalDamageUsesLowestResistance") then
		for _, other in ipairs(damageTypes) do
			if isElemental[other] and other ~= damageType and usesResistance(modList, enemyDB, cfg, other) then
				local otherResistance = getEnemyResistance(env, actor, other, cfg)
				-- Elemental damage uses the highest one as well when chaos damage does, as in CalcOffence
				if isHighest and resistance < otherResistance or not isHighest and resistance > otherResistance then
					resistance, from = otherResistance, other
				end
			end
		end
	end
	return resistance, from
end

---@return number penetration, number lowest Resistance that it can't go below
local function getPenetration(modList, cfg, from)
	if isElemental[from] then
		return modList:Sum("BASE", cfg, from .. "Penetration", "ElementalPenetration"), modList:Sum("BASE", cfg, from .. "PenetrationMinimum", "ElementalPenetrationMinimum")
	end
	return modList:Sum("BASE", cfg, "ChaosPenetration"), 0
end

local function getTakenIncrease(modList, enemyDB, cfg, flags, damageType)
	local inc = enemyDB:Sum("INC", cfg, "DamageTaken", damageType .. "DamageTaken")
	if isElemental[damageType] then
		inc = inc + enemyDB:Sum("INC", cfg, "ElementalDamageTaken")
	end
	for _, rule in ipairs(rules.takenFrom) do
		if flags[rule.flags[1]] and (not rule.flags[2] or flags[rule.flags[2]]) then
			inc = inc + enemyDB:Sum("INC", nil, rule.mod)
		end
	end
	if flags.trap or flags.mine then
		inc = inc + enemyDB:Sum("INC", nil, "TrapMineDamageTaken")
	end
	return inc
end

-- Resistance after penetration
local function getHitResistance(resistance, penetration, lowest, cannotPenetrate, ignoresPositive)
	if cannotPenetrate then
		return resistance
	elseif ignoresPositive and resistance >= 0 then
		return 0
	end
	return resistance > lowest and m_max(resistance - penetration, lowest) or resistance
end

local function getResistanceLabel(env, from)
	local flag = "Enemy" .. from .. "ResistEqualToYours"
	return env.modDB:Flag(nil, flag) and "Your " .. from .. " Resistance" or env.partyMembers.modDB:Flag(nil, flag) and "Party Member " .. from .. " Resistance" or from
end

-- What the enemy takes of the damage
---@return number multiplier
local function getTakenMultiplier(env, actor, skill, flags, hit, damageType, average, isCrit)
	local modList, enemyDB, cfg, breakdown = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, hit.pass.breakdown
	local resistance, from, penetration, lowest = 0, damageType, 0, 0
	if damageType == "Physical" then
		resistance = getPhysicalReduction(env, actor, skill, cfg, average, hit.calcs)
	else
		resistance, from = getResistance(env, actor, skill, cfg, damageType)
		penetration, lowest = getPenetration(modList, cfg, from)
	end
	local inc, more = getTakenIncrease(modList, enemyDB, cfg, flags, damageType), enemyDB:More(cfg, "DamageTaken", damageType .. "DamageTaken")
	local multiplier = (1 + inc / 100) * more

	local cannotPenetrate = isElemental[damageType] and modList:Flag(cfg, "CannotElePenIgnore") or false
	local ignoresPositive = isElemental[damageType] and actor.modDB:Flag(cfg, "IgnoreNonNegativeEleRes")
	local invertChance = isElemental[damageType] and m_max(m_min(modList:Sum("CHANCE", cfg, "HitsInvertEleResChance"), 1), 0) or 0
	local normal = getHitResistance(resistance, penetration, lowest, cannotPenetrate, ignoresPositive)
	local inverted = getHitResistance(-resistance, penetration, lowest, cannotPenetrate, ignoresPositive)
	local effective = resistance
	local isUsed = cannotPenetrate or usesResistance(modList, enemyDB, cfg, damageType)
	if isUsed then
		effective = invertChance > 0 and normal * (1 - invertChance) + inverted * invertChance or normal
		multiplier = multiplier * (1 - effective / 100)
	end
	hit.pass.output[damageType .. "EffMult"] = multiplier

	local label = getResistanceLabel(env, from)
	if not isCrit and breakdown and (multiplier ~= 1 or label ~= damageType or invertChance > 0 or not cannotPenetrate and resistance - penetration < lowest) then
		t_insert(breakdown[damageType], s_format("x %.3f ^8(effective DPS modifier)", multiplier))
		breakdown[damageType .. "EffMult"] = breakdown.effMult(damageType, invertChance > 0 and resistance or normal, cannotPenetrate and 0 or penetration, inc, multiplier, more, label, isUsed, invertChance, lowest, effective, normal, inverted)
	end
	return multiplier
end

-- Damage of one type, for critical hits or the other ones
---@return number min, number max, number average
local function getHitDamage(env, actor, skill, flags, hit, damageType, isCrit)
	local pass, skillData = hit.pass, skill.skillData
	local output, breakdown = pass.output, pass.breakdown
	if not flags.hit or not hit.offence.canDeal[damageType] then
		if breakdown then
			breakdown[damageType] = { "You can't deal " .. damageType .. " damage", modList = hit.offence.damageDisableMods[damageType] }
		end
		return 0, 0, 0
	end
	-- Only shown for hits that aren't critical
	local lines = not isCrit and breakdown and breakdown[damageType]
	local min, max = getScaledDamage(skill, output, pass.cfg, damageType, lines)
	if lines and skillData.unscalableDamage then
		lines = { damageTypes = { }, s_format("%g to %g ^8(unscalable hit damage)", min, max) }
		breakdown[damageType] = lines
	elseif lines then
		addMultiplierLines(actor, skill, output, lines, min, max)
	end
	output.allMult = getSharedMultiplier(actor, skill, output)
	if not skillData.unscalableDamage then
		local multiplier = isCrit and output.allMult * output.CritMultiplier or output.allMult
		min, max = min * multiplier, max * multiplier
	end
	local luckyChance = getLuckyChance(skill.skillModList, skill.skillCfg, damageType, isCrit)
	local average = (min / 2 + max / 2) * (1 - luckyChance) + (min / 3 + 2 * max / 3) * luckyChance

	-- Ailments use the damage before the enemy's defences
	local chance = isCrit and output.CritChance / 100 or 1 - output.CritChance / 100
	local stored = damageType .. (isCrit and "StoredCrit" or "StoredHit")
	output[damageType .. "StoredCombinedAvg"] = output[damageType .. "StoredCombinedAvg"] + average * chance
	output[stored .. "Avg"] = average
	output[stored .. "Min"] = min
	output[stored .. "Max"] = max

	if (min ~= 0 or max ~= 0) and env.mode_effective then
		local taken = getTakenMultiplier(env, actor, skill, flags, hit, damageType, average, isCrit)
		min, max, average = min * taken, max * taken, average * taken
	end
	if lines then
		t_insert(lines, s_format("= %d to %d", min, max))
	end
	return min, max, average
end

steps.damage = createStep(function(env, actor, skill, flags, hit)
	local output = hit.pass.output
	for _, kind in ipairs({ { key = "crit", isCrit = true, suffix = "Crit", average = "CritAverage" }, { key = "normal", isCrit = false, suffix = "", average = "HitAverage" } }) do
		hit.pass.cfg.skillCond["CriticalStrike"] = kind.isCrit
		local total = { min = 0, max = 0, average = 0 }
		for _, damageType in ipairs(damageTypes) do
			local min, max, average = getHitDamage(env, actor, skill, flags, hit, damageType, kind.isCrit)
			output[damageType .. kind.suffix .. "Min"] = min
			output[damageType .. kind.suffix .. "Max"] = max
			output[damageType .. kind.average] = average
			total.min, total.max, total.average = total.min + min, total.max + max, total.average + average
		end
		hit[kind.key] = total
	end
	output.TotalMin = hit.normal.min
	output.TotalMax = hit.normal.max
end)

-- Conditions about the types that the damage has
steps.damageTypes = createStep(function(env, actor, skill, flags, hit)
	local modList, output, breakdown = skill.skillModList, hit.pass.output, hit.pass.breakdown
	if modList:Flag(skill.skillCfg, "ElementalEquilibrium") and not env.configInput.EEIgnoreHitDamage and output.FireHitAverage + output.ColdHitAverage + output.LightningHitAverage > 0 then
		for _, damageType in ipairs({ "Fire", "Cold", "Lightning" }) do
			actor.enemy.modDB.conditions["HitBy" .. damageType .. "Damage"] = output[damageType .. "HitAverage"] > 0
		end
	end
	local highest = "Physical"
	for _, damageType in ipairs(damageTypes) do
		local average = output[damageType .. "HitAverage"]
		if average > 0 then
			modList:NewMod("Condition:" .. damageType .. "HasDamage", "FLAG", true, "Config")
			if average > output[highest .. "HitAverage"] then
				highest = damageType
			end
			if breakdown then
				t_insert(breakdown[damageType], s_format("Portion of total damage: %d%%", average / hit.normal.average * 100))
			end
		end
	end
	if not modList:Flag(nil, "IsHighestDamageTypeOVERRIDE") then
		modList:NewMod("Condition:" .. highest .. "IsHighestDamageType", "FLAG", true, "Config")
	end
end)

return steps
