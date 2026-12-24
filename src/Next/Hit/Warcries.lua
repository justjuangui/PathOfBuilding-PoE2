-- Path of Building
--
-- Module: Hit Warcries
-- What warcries and ancestral boosts do for the attacks that follow, as an average over all attacks or for the strongest one.
--
local ipairs = ipairs
local m_floor = math.floor
local m_min = math.min
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Hit/Data")
local setArea = LoadModule("Next/Offence/AreaOfEffect")
local createStep = LoadModule("Next/Hit/Step")

local steps = { }

local function isStrongest(skill)
	return skill.skillModList:Flag(nil, "Condition:WarcryMaxHit")
end

local function getCastTime(calcs, actor, warcry)
	local modList, cfg = warcry.skillModList, warcry.skillCfg
	if modList:Flag(cfg, "InstantWarcry") or warcry.skillData.SupportedByAutoexertion then
		return 0
	end
	local speed = 1 / modList:Sum("BASE", cfg, "WarcryCastTime") * calcLib.mod(modList, cfg, "WarcrySpeed") * calcs.actionSpeedMod(actor)
	-- No faster than once per server tick
	return 1 / m_min(speed, data.misc.ServerTickRate)
end

local function setTimes(calcs, env, actor, warcry, rule)
	local output = actor.output
	output[rule.name .. "Duration"] = calcSkillDuration(warcry.skillModList, warcry.skillCfg, warcry.skillData, env, actor.enemy.modDB)
	output[rule.name .. "Cooldown"] = calcSkillCooldown(warcry.skillModList, warcry.skillCfg, warcry.skillData)
	output[rule.name .. "CastTime"] = getCastTime(calcs, actor, warcry)
end

-- Part of the attacks that a warcry makes stronger
local function setUptime(env, actor, warcry, rule)
	local output, breakdown = actor.output, actor.breakdown
	local uses, cooldown, castTime = env.modDB:Sum("BASE", nil, rule.usesMod), output[rule.name .. "Cooldown"], output[rule.name .. "CastTime"]
	output[rule.uses] = uses
	local uptime = m_min((uses / output.Speed) / (cooldown + castTime), 1) * 100
	-- Uses from modifiers only count for a warcry that can't be stored by itself, as in CalcOffence
	local storedUses = warcry.skillData.storedUses or warcry.skillModList:Sum("BASE", warcry.skillCfg, "AdditionalCooldownUses")
	output[rule.uptime] = m_min(100, uptime * storedUses)
	output.GlobalWarcryUptimeRatio = output.GlobalWarcryUptimeRatio + output[rule.uptime]
	if breakdown then
		local lines = { s_format(rule.usesText or "(%d ^8(number of exerts)", uses), s_format("/ %.2f) ^8(attacks per second)", output.Speed) }
		if castTime > 0 then
			t_insert(lines, s_format("/ (%.2f ^8(warcry cooldown)", cooldown))
			t_insert(lines, s_format("+ %.2f) ^8(" .. (rule.timeText or "warcry casttime") .. ")", castTime))
		else
			t_insert(lines, s_format("/ %.2f ^8(average warcry cooldown)", cooldown))
		end
		t_insert(lines, s_format("= %d%%", output[rule.uptime]))
		breakdown[rule.uptime] = lines
	end
end

local function getEffectLines(damage, uptime, effect)
	return {
		s_format("1 + (%.2f ^8(average exerted damage)", damage),
		s_format("x %.2f) ^8(uptime %%)", uptime / 100),
		s_format("= %.2f", effect),
	}
end

local function multiply(output, average, strongest, effect, strongestEffect)
	output[average] = output[average] * effect
	output[strongest] = output[strongest] * strongestEffect
end

-- What else each warcry does
local effects = { }
effects["Infernal Cry"] = function(env, actor, skill, flags, hit)
	local gain = actor.modDB:Sum("BASE", nil, "InfernalExtraFireDamage")
	if gain > 0 then
		local uptime = isStrongest(skill) and 100 or actor.output.InfernalCryUptimeRatio
		skill.skillModList:NewMod("DamageGainAsFire", "BASE", gain * uptime / 100, "Uptime Scaled Infernal Cry", ModFlag.Melee)
	end
end
effects["Intimidating Cry"] = function(env, actor, skill, flags, hit)
	local output, breakdown, cfg = actor.output, actor.breakdown, hit.pass.cfg
	local chance = m_min(skill.skillModList:Sum("BASE", cfg, "DoubleDamageChance") + (env.mode_effective and actor.enemy.modDB:Sum("BASE", cfg, "SelfDoubleDamageChance") or 0) + env.modDB:Sum("BASE", cfg, "ExertDoubleDamageChance"), 100)
	local damage = 2 * (1 - chance / 100)
	output.IntimidatingAvgDmg = damage
	output.IntimidatingHitEffect = 1 + damage * output.IntimidatingUpTimeRatio / 100
	output.IntimidatingMaxHitEffect = 1 + damage
	if breakdown then
		breakdown.IntimidatingAvgDmg = {
			"Average Intimidating Cry Damage:",
			s_format("%.2f%% ^8(base double damage increase to hit 100%%)", (1 - chance / 100) * 100),
			s_format("x %d ^8(double damage multiplier)", 2),
			s_format("= %.2f", damage),
		}
		breakdown.IntimidatingHitEffect = getEffectLines(damage, output.IntimidatingUpTimeRatio, output.IntimidatingHitEffect)
	end
	multiply(output, "TheoreticalOffensiveWarcryEffect", "TheoreticalMaxOffensiveWarcryEffect", output.IntimidatingHitEffect, output.IntimidatingMaxHitEffect)
end
effects["Rallying Cry"] = function(env, actor, skill, flags, hit)
	local output, breakdown = actor.output, actor.breakdown
	local allies = m_min(env.modDB:Sum("BASE", hit.pass.cfg, "Multiplier:NearbyAlly"), 5)
	local perAlly = env.modDB:Sum("BASE", nil, "RallyingExertMoreDamagePerAlly") / 100
	local damage = allies * perAlly
	output.RallyingAvgDmg = damage
	output.RallyingHitEffect = 1 + damage * output.RallyingUpTimeRatio / 100
	output.RallyingMaxHitEffect = 1 + damage
	if breakdown then
		breakdown.RallyingAvgDmg = {
			"Average Rallying Cry Damage:",
			s_format("%.2f ^8(average damage multiplier per ally)", perAlly),
			s_format("x %d ^8(number of nearby allies (max=5))", allies),
			s_format("= %.2f", damage),
		}
		breakdown.RallyingHitEffect = getEffectLines(damage, output.RallyingUpTimeRatio, output.RallyingHitEffect)
	end
	multiply(output, "OffensiveWarcryEffect", "MaxOffensiveWarcryEffect", output.RallyingHitEffect, output.RallyingMaxHitEffect)
	multiply(output, "TheoreticalOffensiveWarcryEffect", "TheoreticalMaxOffensiveWarcryEffect", output.RallyingHitEffect, output.RallyingMaxHitEffect)
end
effects["Seismic Cry"] = function(env, actor, skill, flags, hit)
	local modList, area = skill.skillModList, env.modDB:Sum("BASE", nil, "SeismicMoreAoE")
	if isStrongest(skill) then
		modList:NewMod("AreaOfEffect", "MORE", area, "Max Seismic Exert AoE")
	else
		modList:NewMod("AreaOfEffect", "MORE", m_floor(area / 100 * actor.output.SeismicUpTimeRatio), "Avg Seismic Exert AoE")
	end
	setArea(actor, skill, flags)
end

steps.warcries = createStep(function(env, actor, skill, flags, hit)
	local output, skillTypes = actor.output, skill.skillTypes
	-- These start again for the second weapon, but each warcry only counts once. So the second weapon doesn't get their effect, as in CalcOffence.
	for _, name in ipairs({ "OffensiveWarcryEffect", "MaxOffensiveWarcryEffect", "TheoreticalOffensiveWarcryEffect", "TheoreticalMaxOffensiveWarcryEffect", "RallyingHitEffect", "AilmentWarcryEffect" }) do
		output[name] = 1
	end
	output.GlobalWarcryUptimeRatio = 0
	-- CalcOffence also leaves out the types NeverExertable and OtherThingUsesSkill, but there are no such types
	if not env.mode_buffs or skillTypes[SkillType.Triggered] or skillTypes[SkillType.Retaliation] then
		return
	end
	for _, warcry in ipairs(actor.activeSkillList) do
		local name = warcry.activeEffect.grantedEffect.name
		local rule = rules.warcries[name]
		if rule and not output[rule.name .. "Calculated"] and (not rule.type or skillTypes[SkillType[rule.type]]) then
			if rule.hasSection then
				output.CreateWarcryOffensiveCalcSection = true
			end
			setTimes(hit.calcs, env, actor, warcry, rule)
			if not rule.usesType or skillTypes[SkillType[rule.usesType]] then
				setUptime(env, actor, warcry, rule)
			end
			if effects[name] then
				effects[name](env, actor, skill, flags, hit)
			end
			output[rule.name .. "Calculated"] = true
		end
	end
	if isStrongest(skill) then
		output.AilmentWarcryEffect = output.MaxOffensiveWarcryEffect
		skill.skillData.showAverage = true
		flags.showAverage = true
		flags.notAverage = false
	else
		output.AilmentWarcryEffect = output.OffensiveWarcryEffect
	end
end)

-- Attacks that are ancestrally boosted by one source.
-- This sets the effect in the outputs of the actor, but the damage of an attack uses the one of its weapon, which stays at 1.
-- So the damage of attacks doesn't get higher, as in CalcOffence.
---@param uptime number? Percentage of the attacks, for a source without a cooldown
---@param other string? Another source that works together with it
local function addBoost(actor, skill, flags, hit, label, damage, uptime, other)
	local output, breakdown = actor.output, actor.breakdown
	output.CreateWarcryOffensiveCalcSection = true
	local name = label:gsub(" ", "")
	output[name .. "DamageMultiplier"] = damage
	local cooldown = output[name .. "Cooldown"]
	if other then
		name = name .. "Combined"
		output[name .. "DamageMultiplier"] = damage
	end
	local ratio = uptime or m_min((1 / output.Speed) / cooldown, 1) * 100
	local otherName = other and other:gsub(" ", "")
	if other then
		ratio = m_min(ratio + output[otherName .. "UptimeRatio"], 100)
	end
	output[name .. "UptimeRatio"] = ratio
	output["Avg" .. name .. "Damage"] = damage
	local average, strongest = 1 + damage * (ratio / 100), 1 + damage
	output["Avg" .. name .. "DamageEffect"] = average
	output["Max" .. name .. "DamageEffect"] = strongest
	output[name .. "DamageEffect"] = isStrongest(skill) and strongest or average
	if breakdown then
		local perAttack = s_format("min( (1 / %.2f) ^8(second per attack)", output.Speed)
		local lines = { perAttack, s_format("/ %.2f, 1) ^8(" .. label:lower() .. " cooldown)", uptime and (1 / output.Speed / (uptime / 100)) or cooldown) }
		if other then
			t_insert(lines, "+")
			t_insert(lines, perAttack)
			t_insert(lines, s_format("/ %.2f, 1) ^8(" .. other:lower() .. " cooldown)", output[otherName .. "Cooldown"]))
			t_insert(lines, "capped at 100%")
		end
		t_insert(lines, s_format("= %d%%", ratio))
		breakdown[name .. "UptimeRatio"] = lines
		breakdown["Avg" .. name .. "DamageEffect"] = other and {
			s_format("1 + (%.2f x %.2f) ^8(combined ancestral boost damage multiplier x uptime ratio)", damage, ratio / 100),
			s_format("= %.2f", average),
		} or {
			s_format("1 + (%.2f ^8(" .. label:lower() .. " damage multiplier)", damage),
			s_format("x %.2f) ^8(" .. label:lower() .. " uptime ratio)", ratio / 100),
			s_format("= %.2f", average),
		}
	end
	setArea(actor, skill, flags)
	multiply(output, "TheoreticalOffensiveWarcryEffect", "TheoreticalMaxOffensiveWarcryEffect", average, strongest)
end

local function addRuthlessBlows(env, skill, cfg)
	local modList = skill.skillModList
	local count = modList:Sum("BASE", cfg, "RuthlessBlowMaxCount")
	local chance = 0
	if count > 0 and (not skill.skillCfg.skillCond.usedByMirage or (skill.skillData.mirageUses or 0) > count) then
		if env.configInput.ruthlessSupportMode == "MAX" then
			chance = 100
			modList:NewMod("DPS", "MORE", -100 + 100 / count, "Only Ruthless Blows")
		else
			chance = round(100 / count)
		end
	end
	modList:NewMod("EnemyHeavyStunBuildup", "MORE", (chance / 100) * (modList:Sum("BASE", cfg, "RuthlessBlowStunMultiplier") / 100) * 100, "Ruthless Blows")
end

steps.boosts = createStep(function(env, actor, skill, flags, hit)
	local modList, cfg, output, skillTypes = skill.skillModList, hit.pass.cfg, actor.output, skill.skillTypes
	for _, boost in ipairs(rules.boosts) do
		hit.pass.output[boost.output] = 1
	end
	if not env.mode_combat then
		return
	end
	addRuthlessBlows(env, skill, cfg)

	local damage = modList:Sum("BASE", cfg, "AncestralBoostMoreDamage") / 100
	local isSlam = skillTypes[SkillType.Slam] and not skillTypes[SkillType.Vaal]
	output.FistOfWarCooldown = modList:Sum("BASE", cfg, "FistOfWarCooldown")
	local hasFistOfWar = isSlam and output.FistOfWarCooldown ~= 0
	if isSlam and modList:Flag(cfg, "AncestralEmpowerment") then
		if hasFistOfWar then
			addBoost(actor, skill, flags, hit, "Fist Of War", damage)
			-- Only the combination of both counts
			output.TheoreticalOffensiveWarcryEffect = 1
			output.TheoreticalMaxOffensiveWarcryEffect = 1
			addBoost(actor, skill, flags, hit, "Ancestral Empowerment", damage, 50, "Fist Of War")
			output.FistOfWarUptimeRatio = nil
			hit.pass.output.FistOfWarDamageEffect = 1
		else
			addBoost(actor, skill, flags, hit, "Ancestral Empowerment", damage, 50)
		end
	elseif hasFistOfWar then
		addBoost(actor, skill, flags, hit, "Fist Of War", damage)
	end

	output.AncestralCallCooldown = modList:Sum("BASE", cfg, "AncestralCallCooldown")
	if output.AncestralCallCooldown ~= 0 and not skillTypes[SkillType.Vaal] and not skillTypes[SkillType.Channel] then
		addBoost(actor, skill, flags, hit, "Ancestral Call", damage)
	end
end)

-- Adds the bonus of attacks that are only stronger for part of the time. Both weapons use the same modifiers, so this is only done once.
local function addBonus(actor, skill, flags, hit, rule, uptime)
	local modList, cfg, output = skill.skillModList, hit.pass.cfg, actor.output
	local always = isStrongest(skill)
	local source = always and "" or "Uptime Scaled "
	local function getPart(value)
		return always and value or value * uptime / 100
	end
	local damage, area = modList:Sum("INC", cfg, rule.mod), rule.area and modList:Sum("INC", cfg, rule.area)
	modList:NewMod("Damage", "INC", getPart(damage), source .. rule.source, ModFlag.Attack)
	if area then
		modList:NewMod("AreaOfEffect", "INC", getPart(area), always and rule.source or rule.averageAreaSource)
		setArea(actor, skill, flags)
	end
	local average = calcLib.mod(modList, skill.skillCfg, rule.mod)
	output[rule.name .. "AvgDmg"] = average
	output[rule.name .. "HitEffect"] = average * uptime / 100
	output[rule.name .. "MaxHitEffect"] = average
	if actor.breakdown then
		actor.breakdown[rule.name .. "HitEffect"] = {
			s_format("(%.2f ^8(" .. rule.text .. ")", average),
			s_format("x %.2f) ^8(uptime %%)", uptime / 100),
			s_format("= %.2f", output[rule.name .. "HitEffect"]),
		}
	end
	output[rule.name .. "UptimeRatioCalculated"] = true
end

steps.strongerAttacks = createStep(function(env, actor, skill, flags, hit)
	local output, breakdown = actor.output, actor.breakdown
	for _, rule in ipairs(rules.strongerAttacks) do
		local isAlways = false
		for _, name in ipairs(rule.always) do
			isAlways = isAlways or skill.skillModList:Flag(hit.pass.cfg, name)
		end
		local name = rule.name .. "UptimeRatio"
		local uptime = output[name] or 0
		local lines = { "Maximum of:" }
		for _, source in ipairs(rule.uptimes) do
			if output[source] then
				uptime = m_max(uptime, output[source])
				t_insert(lines, s_format("%d%% ^8(%s Uptime)", isAlways and 100 or output[source], isAlways and "Override" or source:match("(.+)Up")))
			end
		end
		uptime = isAlways and 100 or uptime
		output[name] = uptime
		if breakdown then
			t_insert(lines, s_format("= %d%%", uptime))
			breakdown[name] = lines
		end
		if uptime > 0 and not output[name .. "Calculated"] then
			addBonus(actor, skill, flags, hit, rule, uptime)
		end
	end
end)

return steps
