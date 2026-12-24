-- Path of Building
--
-- Module: Ailment Damaging
-- Bleeding, poison and ignite: how many there are at once, how strong they are, and their damage over time.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_pow = math.pow
local m_huge = math.huge
local bor = OR64
local band = AND64
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Ailments/Data")
local source = LoadModule("Next/Ailments/Source")
local getResistance = LoadModule("Next/Offence/Resistance")
local createStep = LoadModule("Next/Ailments/Step")

local steps = { }

-- What modifiers to an ailment of this skill can depend on
local function createCfg(skill, cfg, ailment, damageType)
	local skillCfg = skill.skillCfg
	return {
		skillName = skillCfg.skillName,
		skillPart = skillCfg.skillPart,
		skillTypes = skillCfg.skillTypes,
		summonSkillName = skillCfg.summonSkillName,
		slotName = skillCfg.slotName,
		-- One handed weapons count too, for modifiers like Coated Arms
		flags = bor(ModFlag.Dot, ModFlag.Ailment, band(cfg.flags, ModFlag.WeaponMask), band(cfg.flags, ModFlag.Melee) ~= 0 and ModFlag.MeleeHit or 0, band(cfg.flags, ModFlag.Weapon1H)),
		keywordFlags = bor(band(cfg.keywordFlags, NOT64(KeywordFlag.Hit)), KeywordFlag[ailment], KeywordFlag.Ailment, KeywordFlag[damageType .. "Dot"]),
		-- Always as if from a critical hit
		skillCond = setmetatable({ CriticalStrike = true }, { __index = function(_, key) return skillCfg.skillCond[key] or cfg.skillCond[key] end }),
		skillDist = skillCfg.skillDist,
	}
end

-- How many can be on the enemy at once
local function getMaximum(skill, flags, hit, ailment, kind)
	local modList, cfg = skill.skillModList, hit.pass.cfg
	if kind == "cloud" then
		return 1
	elseif kind == "necrotic" then
		flags.poisonCanStack = true
		return m_huge
	elseif modList:Flag(skill.skillCfg, ailment .. "CanStack") then
		flags[ailment:lower() .. "CanStack"] = true
		return modList:Override(cfg, ailment .. "Stacks") or (1 + modList:Sum("BASE", cfg, ailment .. "Stacks")) * modList:More(cfg, ailment .. "Stacks")
	end
	return 1
end

---@return { total: number, base: number, mod: number, rate: number } duration rate: how much faster it deals its damage
local function getDuration(env, actor, skill, hit, dotCfg, ailment, damageType)
	local modList, enemyDB, cfg, skillData = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, skill.skillData
	local group = rules.durationGroups[damageType] .. "AilmentDuration"
	local isSkillDuration = skillData[ailment:lower() .. "DurationIsSkillDuration"]
	local duration = {
		rate = (calcLib.mod(modList, cfg, ailment .. "Faster") + enemyDB:Sum("INC", nil, "Self" .. ailment .. "Faster") / 100) / calcLib.mod(modList, cfg, ailment .. "Slower"),
		base = isSkillDuration and skillData.duration or env.modDB:Override(nil, ailment .. "DurationBase") or data.misc[ailment .. "DurationBase"],
	}
	duration.mod = m_max(calcLib.mod(modList, dotCfg, "Enemy" .. ailment .. "Duration", "EnemyAilmentDuration", "Enemy" .. group, "DamagingAilmentDuration", isSkillDuration and "Duration" or nil)
		* calcLib.mod(enemyDB, nil, "Self" .. ailment .. "Duration", "SelfAilmentDuration", "Self" .. group), 0)
	duration.total = duration.base * duration.mod / duration.rate * hit.offence.debuffDurationMult
	return duration
end

-- How many would be on the enemy at once on average, without a maximum
---@return number stacks, number configured From the configuration, or 0
local function getStacks(env, actor, skill, flags, hit, ailment, kind, duration, chance)
	if kind == "cloud" then
		-- As long as the enemy stays in it
		return 1, 0
	end
	local modList, output, total = skill.skillModList, hit.pass.output, actor.output
	local stacks = output.HitChance / 100 * chance * output.DpsMultiplier
	local configured = kind == "necrotic" and 0 or actor.enemy.modDB:Sum("BASE", nil, "Multiplier:" .. ailment .. "Stacks")
	if skill.skillData.triggeredOnDeath then
		return stacks, configured
	end
	local speed = total.HitSpeed or total.Speed
	if output.Cooldown then
		stacks = stacks * duration / m_max(output.Cooldown, output.HitTime or output.Time)
	elseif speed > 0 then
		-- Skills that take no time are only used once
		stacks = stacks * duration * speed
	end
	if flags.totem then
		stacks = stacks * (env.modDB:Override(nil, "TotemsSummoned") or modList:Sum("BASE", skill.skillCfg, "ActiveTotemLimit", "ActiveBallistaLimit") * calcLib.mod(modList, skill.skillCfg, "ActiveTotemLimit"))
	end
	return configured > 0 and configured or stacks, configured
end

local function addStackLines(actor, skill, hit, ailment, chance, configured, maximum)
	local output, total = hit.pass.output, actor.output
	local lines = { colorCodes.CUSTOM .. "The percentage of your max stacks that are applied on average if you are attacking constantly", "" }
	if configured > 0 then
		t_insert(lines, s_format("%.2f ^8(ailment stacks config override)", configured))
	else
		local duration = total[ailment .. "Duration"]
		t_insert(lines, s_format("%.2f ^8(chance to hit)", output.HitChance / 100))
		t_insert(lines, s_format("* %.2f ^8(chance to apply)", chance))
		if skill.skillData.triggeredOnDeath then
			t_insert(lines, "* 1 ^8Cast on Death override")
		elseif output.Cooldown then
			t_insert(lines, s_format("* (%.2f / max(%.2f, %.2f) ^8(Duration / max(Cooldown, Cast Time))", duration, output.Cooldown, output.HitTime or output.Time))
		elseif (total.HitSpeed or total.Speed) > 0 then
			t_insert(lines, s_format("* (%.2f / %.2f) ^8(Duration / Attack Time)", duration, total.HitTime or output.Time))
		end
		if output.DpsMultiplier ~= 1 then
			t_insert(lines, s_format("* %g ^8(DPS multiplier for this skill)", output.DpsMultiplier))
		end
	end
	t_insert(lines, s_format("/ %d ^8(max number of stacks)", maximum))
	t_insert(lines, s_format("= %.2f", total[ailment .. "StackPotential"]))
	actor.breakdown[ailment .. "StackPotential"] = lines
end

local function addRollLines(breakdown, ailment, stacks, maximum, roll)
	local lines = {
		colorCodes.CUSTOM .. "This is the average roll of an ailment affecting the enemy if you are constantly attacking",
		colorCodes.CUSTOM .. "Uses a weighted average formula when stack potential is over 100%",
		s_format(colorCodes.CUSTOM .. "If hitting constantly, your average strongest ailment currently achieves ^7%.2f%%" .. colorCodes.CUSTOM .. " of its max damage", roll),
		"",
		"Average Roll:",
	}
	if stacks >= maximum then
		t_insert(lines, s_format("%.2f - (%.2f - 1)/2", stacks, maximum))
		t_insert(lines, s_format("/ (%.2f + 1)", stacks))
		t_insert(lines, s_format("= %.2f%%", roll))
	else
		t_insert(lines, s_format("50%% (averaging <= %d applications)", maximum))
	end
	breakdown[ailment .. "RollAverage"] = lines
end

local function addSourceLines(breakdown, output, ailment, range, hitAverage, critAverage, roll)
	local explanation = "^8min combined sources + (max combined sources - min combined sources) * average roll"
	local lines = { "Non-Crit Dmg Derivation:", s_format("%.0f + (%.0f - %.0f) * %.2f%%", range.hitMin, range.hitMax, range.hitMin, roll), explanation, s_format("= %.2f", hitAverage) }
	if hitAverage ~= critAverage or output.CritChance > 0 then
		t_insert(lines, "")
		t_insert(lines, "Crit Dmg Derivation:")
		t_insert(lines, s_format("%.0f + (%.0f - %.0f) * %.2f%%", range.critMin, range.critMax, range.critMin, roll))
		t_insert(lines, explanation)
		t_insert(lines, s_format("= %.2f", critAverage))
	end
	breakdown[ailment .. "DPS"] = lines
end

-- What the enemy takes of the damage
local function getTakenMultiplier(env, actor, skill, hit, dotCfg, ailment, damageType)
	if not env.mode_effective then
		return 1
	end
	local modList, enemyDB, cfg = skill.skillModList, actor.enemy.modDB, hit.pass.cfg
	local isOther = true
	if modList:Flag(cfg, ailment .. "ToChaos") then
		damageType = "Chaos"
	elseif modList:Flag(cfg, ailment .. "ToFire") then
		damageType = "Fire"
	else
		isOther = false
	end
	local resistance = getResistance(env, actor, damageType, dotCfg)
	-- CalcOffence leaves out elemental damage taken for ailments that deal fire damage because of a modifier
	local names = { "DamageTaken", "DamageTakenOverTime", damageType .. "DamageTaken", damageType .. "DamageTakenOverTime", not isOther and rules.isElemental[damageType] and "ElementalDamageTaken" or nil }
	local inc, more = enemyDB:Sum("INC", dotCfg, unpack(names)), enemyDB:More(dotCfg, unpack(names))
	local multiplier = (1 - resistance / 100) * (1 + inc / 100) * more
	actor.output[ailment .. "EffMult"] = multiplier
	if hit.pass.breakdown and multiplier ~= 1 then
		local flag = "Enemy" .. damageType .. "ResistEqualToYours"
		local label = env.modDB:Flag(nil, flag) and "Your " .. damageType .. " Resistance" or env.partyMembers.modDB:Flag(nil, flag) and "Party Member " .. damageType .. " Resistance" or damageType
		actor.breakdown[ailment .. "EffMult"] = hit.pass.breakdown.effMult(damageType, resistance, 0, inc, multiplier, more, label, true)
	end
	return multiplier
end

-- Ground that deals part of the damage of one ailment
---@param damage number Of one ailment in a second
local function setGround(actor, skill, rule, damage, taken)
	local ground = rule.ground
	local percent = ground and m_max(skill.skillModList:Max(nil, ground.mod) or 0, actor.enemy.modDB:Max(nil, ground.mod) or 0) or 0
	if percent <= 0 then
		return
	end
	local output = actor.output
	output[ground.output] = m_min(damage * taken * percent / 100, data.misc.DotDpsCap)
	output[ground.flag] = true
	if actor.breakdown then
		actor.breakdown[ground.output] = {
			s_format("%.1f ^8(" .. ground.source .. " damage per second)", damage),
			s_format("* %.1f%% ^8(percent as " .. ground.text .. " ground)", percent),
			s_format("* %.3f ^8(effective DPS modifier)", taken),
			s_format("= %.1f ^8per second", output[ground.output]),
		}
	end
end

local function getOverLine(name, damage)
	local cap = data.misc.DotDpsCap
	return s_format("^8(Raw " .. name .. "ailment DPS is " .. colorCodes.NEGATIVE .. "overcapped ^8by^7 %.0f ^8:^7 %.1f%%^8)", damage - cap, (damage - cap) / cap * 100)
end

-- Also for the highest damage when critical hits can't inflict the ailment, which is not a number then. CalcOffence shows that as over the limit.
local function isOver(damage)
	return m_min(damage, data.misc.DotDpsCap) ~= damage
end

---@param values { base: number, effect: number, active: number, taken: number, dps: number, min: number, max: number }
local function addDpsLines(actor, hit, ailment, values, rate)
	local lines, cap = hit.pass.breakdown[ailment .. "DPS"], data.misc.DotDpsCap
	local percentage = data.misc[ailment .. "PercentBase"]
	local function addFactor(value, format)
		if value ~= 1 then
			t_insert(lines, s_format(format, value))
		end
	end
	t_insert(lines, s_format("x %.2f ^8(ailment deals %d%% per second)", percentage, percentage * 100))
	t_insert(lines, s_format("x %.2f ^8(ailment magnitude effect)", actor.output[ailment .. "MagnitudeEffect"]))
	t_insert(lines, s_format("= %.1f", values.base))
	t_insert(lines, "")
	t_insert(lines, "Average DPS for all " .. ailment .. "s:")
	if values.base ~= values.dps then
		t_insert(lines, s_format("%.1f ^8(base damage per second)", values.base))
	end
	addFactor(values.effect, "x %.2f ^8(ailment effect modifier)")
	addFactor(rate, "x %.2f ^8(rate modifier)")
	addFactor(values.active, "x %.2f ^8(avg ailment stacks)")
	addFactor(values.taken, "x %.3f ^8(effective DPS modifier from enemy debuffs)")
	if isOver(values.dps) then
		t_insert(lines, s_format("= %.1f ^8(Uncapped raw ailment DPS)", values.dps))
		t_insert(lines, getOverLine("", values.dps))
		t_insert(lines, s_format("= %d ^8(Capped ailment DPS)", cap))
	else
		t_insert(lines, s_format("= %.1f ^8per second", values.dps))
	end
	t_insert(lines, s_format("%.2f%% of Maximum ailment DPS", m_min(values.dps, cap) / m_min(values.max, cap) * 100))
	t_insert(lines, "")
	t_insert(lines, "DPS Range:")
	local isCapped = isOver(values.max) or isOver(values.min)
	t_insert(lines, s_format("%.0f to %.0f ^8(" .. (isCapped and "Uncapped " or "") .. "ailment DPS Range)", values.min, values.max))
	if isOver(values.min) then
		t_insert(lines, getOverLine("Min ", values.min))
	end
	if isOver(values.max) then
		t_insert(lines, getOverLine("Max ", values.max))
	end
	if isCapped then
		t_insert(lines, s_format("%.0f to %.0f ^8(Capped ailment DPS Range)", m_min(values.min, cap), m_min(values.max, cap)))
	end
end

local function addDurationLines(actor, hit, ailment, duration)
	if duration.total == duration.base then
		return
	end
	local debuffMult = hit.offence.debuffDurationMult
	local lines = { s_format("%.2fs ^8(base duration)", duration.base) }
	if duration.mod ~= 1 then
		t_insert(lines, s_format("x %.2f ^8(duration modifier)", duration.mod))
	end
	if duration.rate ~= 1 then
		t_insert(lines, s_format("/ %.2f ^8(burn rate modifier)", duration.rate))
	end
	if debuffMult ~= 1 then
		t_insert(lines, s_format("/ %.2f ^8(debuff expires slower/faster)", 1 / debuffMult))
	end
	t_insert(lines, s_format("= %.2fs", duration.total))
	actor.breakdown[ailment .. "Duration"] = lines
end

-- Damage of the ailments that are active
---@param values table base, min and max: damage of one ailment in a second. single: the same for one hit, without favouring the strongest
local function setDamage(env, actor, skill, flags, hit, dotCfg, rule, damageType, duration, stacks, maximum, values)
	local ailment, output, total, breakdown = rule.name, hit.pass.output, actor.output, hit.pass.breakdown
	flags[ailment:lower()] = true
	values.taken = getTakenMultiplier(env, actor, skill, hit, dotCfg, ailment, damageType)
	values.effect = calcLib.mod(skill.skillModList, dotCfg, "AilmentEffect")
	values.active = m_min(stacks, maximum)
	total[ailment .. "UnmitigatedDamage"] = values.single * values.effect * duration.rate * duration.total
	local unmitigated = values.base * values.effect * duration.rate * values.active
	if ailment == "Poison" then
		output.PoisonDPSUnmitigated = unmitigated
	end
	values.dps = unmitigated * values.taken
	values.min = values.min * values.effect * duration.rate * values.active * values.taken
	values.max = values.max * values.effect * duration.rate * values.active * values.taken
	local dps = m_min(values.dps, data.misc.DotDpsCap)
	output[ailment .. "DPS"] = dps
	setGround(actor, skill, rule, values.base * values.effect * duration.rate, values.taken)

	local canStack = flags[ailment:lower() .. "CanStack"]
	total[ailment .. "Damage"] = dps * duration.total
	if canStack then
		output[ailment .. "Damage"] = dps * duration.total
		output[ailment .. "StacksMax"] = maximum
		output["Total" .. ailment .. "DPS"] = dps
	end
	if breakdown then
		addDpsLines(actor, hit, ailment, values, duration.rate)
		if canStack then
			local lines = hit.offence.isAttack and { hit.pass.label .. ":" } or { }
			t_insert(lines, s_format("%.1f ^8(DPS of all stacks)", values.base))
			t_insert(lines, s_format("x %.2fs ^8(ailment duration)", duration.total))
			t_insert(lines, s_format("= %.1f ^8total damage of all stacks", output[ailment .. "Damage"]))
			breakdown[ailment .. "Damage"] = lines
		end
		addDurationLines(actor, hit, ailment, duration)
	end
end

---@param rule table From rules.damaging
---@param damageType string What it deals
---@param defaults table<string, boolean> What it comes from
local function setAilment(env, actor, skill, flags, hit, rule, damageType, defaults)
	local ailment, modList, output, total, breakdown = rule.name, skill.skillModList, hit.pass.output, actor.output, actor.breakdown
	local onHit, onCrit, critChance = output[ailment .. "ChanceOnHit"], output[ailment .. "ChanceOnCrit"], output.CritChance
	if not hit.offence.canDealDamageOverTime or not hit.offence.canDeal[damageType] or onHit + onCrit <= 0 then
		return
	end
	local dotCfg = createCfg(skill, hit.pass.cfg, ailment, damageType)
	skill[(hit.pass.label == "Off Hand" and "OH" or "") .. ailment:lower() .. "Cfg"] = dotCfg
	if breakdown then
		for _, from in ipairs(rules.damageTypes) do
			hit.pass.breakdown[ailment .. from] = { damageTypes = { } }
		end
	end
	total[ailment .. "ChancePerHit"] = onHit * (1 - critChance / 100) + onCrit * critChance / 100

	local kind = ailment == "Poison" and (flags.gasCloudPoison and "cloud" or flags.necroticPoison and "necrotic") or nil
	if kind then
		total[kind == "cloud" and "GasCloudPoison" or "NecroticPoison"] = true
	end
	local maximum = getMaximum(skill, flags, hit, ailment, kind)
	total[ailment .. "StacksMax"] = maximum
	local duration = getDuration(env, actor, skill, hit, dotCfg, ailment, damageType)
	total[ailment .. "Duration"] = duration.total
	local chance = onHit / 100 * (1 - critChance / 100) + onCrit / 100 * critChance / 100
	local stacks, configured = getStacks(env, actor, skill, flags, hit, ailment, kind, duration.total, chance)
	if stacks <= 1 and not skill.skillData.triggeredOnDeath then
		modList:NewMod("Condition:Single" .. ailment, "FLAG", true, ailment:lower())
	end
	local potential = stacks / maximum
	total[ailment .. "StackPotential"] = potential
	total[ailment .. "StackPotentialPercent"] = potential * 100
	-- With more than fit, the strongest ones count
	local roll = potential > 1 and (stacks - (maximum - 1) / 2) / (stacks + 1) * 100 or 50
	total[ailment .. "RollAverage"] = roll

	local range = source.getRange(skill, flags, hit, ailment, defaults)
	local hitAverage, critAverage = range.hitMin + (range.hitMax - range.hitMin) * roll / 100, range.critMin + (range.critMax - range.critMin) * roll / 100
	if breakdown then
		if kind ~= "cloud" then
			addStackLines(actor, skill, hit, ailment, chance, configured, maximum)
		end
		addRollLines(breakdown, ailment, stacks, maximum, roll)
		addSourceLines(breakdown, output, ailment, range, hitAverage, critAverage, roll)
	end

	-- With more of them it is more likely that one is from a critical hit
	local anyCritChance = 100 * (1 - m_pow(1 - critChance / 100, m_max(potential, 1)))
	total[ailment .. "MagnitudeEffect"] = calcLib.mod(modList, dotCfg, "AilmentMagnitude")
	local percentage = data.misc[ailment .. "PercentBase"] * total[ailment .. "MagnitudeEffect"]
	-- The last one also leaves the chance that is shown
	local values = {
		single = source.getDamage(skill, hit, ailment, critChance, (range.hitMin + range.hitMax) / 2, (range.critMin + range.critMax) / 2, true) * percentage,
		min = source.getDamage(skill, hit, ailment, anyCritChance, range.hitMin, 0, true) * percentage,
		max = source.getDamage(skill, hit, ailment, 100, range.hitMax, range.critMax, true) * percentage,
	}
	values.base = source.getDamage(skill, hit, ailment, anyCritChance, hitAverage, critAverage) * percentage
	if values.base > 0 then
		setDamage(env, actor, skill, flags, hit, dotCfg, rule, damageType, duration, stacks, maximum, values)
	end
end

steps.damaging = createStep(function(env, actor, skill, flags, hit)
	for _, rule in ipairs(rules.damaging) do
		local ailmentData = data.defaultAilmentDamageTypes[rule.name]
		if hit.offence.canDeal[ailmentData.DamageType] then
			setAilment(env, actor, skill, flags, hit, rule, ailmentData.DamageType, ailmentData.ScalesFrom)
		else
			-- Another type can inflict it, such as with Avatar of Fire and Blistering Bond
			for _, damageType in ipairs(rules.damageTypes) do
				if skill.skillModList:Flag(skill.skillCfg, damageType .. "Can" .. rule.name) then
					setAilment(env, actor, skill, flags, hit, rule, damageType, ailmentData.ScalesFrom)
				end
			end
		end
	end
end)

return steps
