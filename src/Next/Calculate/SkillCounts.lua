-- Path of Building
--
-- Module: Calculate Skill Counts
-- What having a skill does by itself: limits for totems and minions, how many kinds of a skill there are, chilling areas and Infernal Cry.
-- The steps run for one skill at a time, all of them, because the modifiers that they add also apply to the skills after it.
--
local ipairs = ipairs
local m_max = math.max
local m_floor = math.floor

local rules = LoadModule("Next/Calculate/Data")
local getFlags = LoadModule("Next/Calculate/Skill").getFlags

local steps = { }

function steps.loyalty(env, actor, context)
	local skill = context.activeSkill
	if not context.loyaltyRedirect and skill.skillData.loyaltyRedirect and skill.minion and not getFlags(env, skill).disable then
		context.loyaltyRedirect = skill.skillData.loyaltyRedirect
	end
end

-- The limit is that of the main skill, also when another skill places the totems
function steps.totems(env, actor, context)
	if not getFlags(env, context.activeSkill).totem then
		return
	end
	local main, output, multipliers = env.player.mainSkill, env.player.output, env.enemyDB.multipliers
	local modList, cfg = main.skillModList, main.skillCfg
	local limit = modList:Override(cfg, "ActiveTotemLimit", "ActiveBallistaLimit")
		or modList:Sum("BASE", cfg, "ActiveTotemLimit", "ActiveBallistaLimit") * calcLib.mod(modList, cfg, "ActiveTotemLimit")
	output.ActiveTotemLimit = m_max(limit, output.ActiveTotemLimit or 0)
	output.TotemsSummoned = env.modDB:Override(nil, "TotemsSummoned") or output.ActiveTotemLimit
	multipliers.TotemsSummoned = m_max(output.TotemsSummoned, multipliers.TotemsSummoned or 0)
end

-- Skills that chill without a hit
function steps.chillingAreas(env, actor, context)
	local skill = context.activeSkill
	local types, modList, name = skill.skillTypes, skill.skillModList, skill.activeEffect.grantedEffect.name
	local canChill = not modList:Flag(nil, "CannotChill")
	local isChilling = types[SkillType.ChillingArea] or types[SkillType.NonHitChill] and canChill
	if skill.skillData.supportBonechill and (canChill or types[SkillType.ChillingArea] or types[SkillType.NonHitChill]) then
		env.player.output.HasBonechill = true
	end
	if isChilling then
		env.modDB:NewMod("ChillOverride", "BASE", data.nonDamagingAilment.Chill.default * calcLib.mod(modList, skill.skillCfg, "EnemyChillMagnitude"), name)
		env.enemyDB:NewMod("Condition:Chilled", "FLAG", true, name)
		context.isBonechillGuaranteed = context.isBonechillGuaranteed or skill.skillData.supportBonechill
	end
end

function steps.minionLimit(env, actor, context)
	local skill, modDB, output = context.activeSkill, env.modDB, env.player.output
	local limitName = skill.minion and skill.minion.minionData and skill.minion.minionData.limit
	if not limitName then
		return
	end
	local modList = skill.skillModList
	local limit = m_floor(modDB:Override(nil, limitName) or calcLib.val(modList, limitName) * modList:More(skill.skillCfg, "ActiveMinionLimit"))
	output[limitName] = m_max(modList:Sum("BASE", nil, limitName), limit, output[limitName] or 0)
	-- Only the first skill with a limit counts, even when a later one raises it
	context.minionLimits = context.minionLimits or { count = 0 }
	if not context.minionLimits[limitName] then
		context.minionLimits[limitName] = true
		context.minionLimits.count = context.minionLimits.count + 1
		for _, multiplier in ipairs({ "Multiplier:SummonedMinion", "Multiplier:MinionPresenceCount" }) do
			modDB:NewMod(multiplier, "BASE", output[limitName], "Config", { type = "Condition", var = "Combat" })
		end
	end
end

-- Skeletons that give you a buff instead of dealing damage
function steps.umbralWell(env, actor, context)
	local skill, modDB = context.activeSkill, env.modDB
	if not (skill.minion and skill.minion.minionData and skill.minion.minionData.limit and modDB:Flag(nil, "UmbralWell")) then
		return
	end
	local value = skill.skillModList:Sum("BASE", env.player.mainSkill.skillCfg, "UmbralWellBuffValue")
	if value <= 0 then
		return
	end
	skill.infoMessage = "Disabled by Umbral Well"
	skill.minion.modDB:NewMod("DealNoDamage", "FLAG", 1, "Umbral Well")
	local gem, rule = skill.activeEffect.gemData, rules.umbralWell[skill.activeEffect.gemData.variantId]
	for _, name in ipairs(rule and rule.mods or { }) do
		local total, source = value * (context.calcs.getActiveSkillCount(skill)), "Umbral Well - " .. value .. "% per " .. gem.name
		local tag = { type = "GlobalEffect", effectType = "Buff" }
		if rule.flag then
			-- CalcPerform passes nothing for the keywords, which puts the tag where it doesn't count
			modDB:NewMod(name, "INC", total, source, ModFlag[rule.flag], nil, tag)
		else
			modDB:NewMod(name, "INC", total, source, tag)
		end
	end
end

function steps.kinds(env, actor, context)
	local skill = context.activeSkill
	local id = skill.activeEffect.grantedEffect.id
	context.skillKinds = context.skillKinds or { }
	for _, kind in ipairs(rules.skillKinds) do
		local seen = context.skillKinds[kind] or { count = 0 }
		context.skillKinds[kind] = seen
		local belongs = not seen[id]
		for _, name in ipairs(kind.types) do
			belongs = belongs and skill.skillTypes[SkillType[name]]
		end
		if belongs then
			seen[id] = true
			seen.count = seen.count + 1
		end
		env.modDB.multipliers[kind.multiplier] = seen.count
	end
	if skill.skillTypes[SkillType.CreatesCompanion] then
		env.modDB:NewMod("Condition:HaveCompanion", "FLAG", true, skill.activeEffect.grantedEffect.name)
	end
end

function steps.infernalCry(env, actor, context)
	local skill, modDB = context.activeSkill, env.modDB
	if env.mode_buffs and getFlags(env, skill).warcry and skill.activeEffect.grantedEffect.name == "Infernal Cry" and not modDB:Flag(nil, "InfernalActive") then
		modDB:NewMod("InfernalExtraFireDamage", "BASE", skill.skillModList:Sum("BASE", env.player.mainSkill.skillCfg, "InfernalExtraFireDamageMultiplier"))
		modDB:NewMod("InfernalActive", "FLAG", true) -- so that it only counts once
	end
end

-- Skills that something else than another skill of yours triggers
function steps.triggered(env, actor, context)
	local skill = context.activeSkill
	if skill.skillData.triggeredOnDeath and not getFlags(env, skill).minion then
		skill.skillData.triggered = true
		-- Once a minute, or any other time that is long enough
		skill.skillData.triggerTime = 60 * 1000
	end
	if skill.activeEffect.grantedEffect.name == "Reflection" or skill.skillData.triggeredBySaviour then
		skill.infoMessage = "Triggered by a Crit from The Saviour"
		skill.infoTrigger = "Saviour"
	end
end

return steps
