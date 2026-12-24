-- Path of Building
--
-- Module: Trigger Sources
-- Which skills can trigger others, and what is known about them.
--
local ipairs = ipairs

local sources = { }

---@return table<string, boolean>
function sources.getFlags(env, skill)
	local statSet = env.mode == "CALCS" and skill.activeEffect.statSetCalcs or skill.activeEffect.statSet
	return statSet and statSet.skillFlags or { }
end

local function isTriggered(skill)
	local effect, types = skill.activeEffect, skill.skillTypes
	return skill.skillData.triggeredByUnique or skill.skillData.triggered or types[SkillType.InbuiltTrigger] or types[SkillType.Triggered]
		or effect.grantedEffect.triggered or effect.srcInstance and effect.srcInstance.triggered
end

-- Whether you use a skill yourself, with the weapon set that the triggered skill is used in
---@param condition { from: string[]?, includesTriggered: boolean? } A rule or meta gem from Data.lua
function sources.isUsed(env, skill, condition)
	local flags, types = sources.getFlags(env, skill), skill.skillTypes
	if flags.disable or flags.totem or flags.trap or flags.mine or types[SkillType.OtherThingUsesSkill] or types[SkillType.UsedByProxy] then
		return false
	end
	local weaponSet = skill.socketGroup and skill.socketGroup.usingSkillSet
	if weaponSet and weaponSet ~= env.weaponSet or isTriggered(skill) and not condition.includesTriggered then
		return false
	end
	-- A skill whose calculation waits for this one can't trigger it, or they would trigger each other forever
	if env.limitedSkills and env.limitedSkills[cacheSkillUUID(skill, env)] then
		return false
	end
	for _, name in ipairs(condition.from or { }) do
		if not types[SkillType[name]] then
			return false
		end
	end
	return true
end

-- includesFakeHits: skills that only inflict Ailments as though Hitting count too
function sources.isHitting(env, skill, condition)
	local flags = sources.getFlags(env, skill)
	return flags.hit and (condition.includesFakeHits or not flags.fakeHit) and sources.isUsed(env, skill, condition)
end

-- Results of another skill. Several passes with the same changes to the build share them.
---@return CachedSkillData?
function sources.getResults(calcs, env, skill)
	local uuid = cacheSkillUUID(skill, env)
	local shared = env.triggerSourceCache
	local results = shared and shared[uuid]
	if not results then
		if env.mode == "CALCULATOR" or not GlobalCache.cachedData[env.mode][uuid] then
			calcs.buildActiveSkill(env, env.mode, skill, uuid, { [cacheSkillUUID(env.player.mainSkill, env)] = true })
		end
		results = GlobalCache.cachedData[env.mode][uuid]
		if shared then
			shared[uuid] = results
		end
	end
	return results
end

-- How well a skill triggers others, or nothing if it can't
local scores = { }
function scores.uses(results)
	return results.HitSpeed or results.Speed
end
-- A fast skill that rarely crits triggers less often than a slower one that crits more
function scores.crits(results)
	return (results.HitSpeed or results.Speed or 0) * (results.CritChance or 0)
end
function scores.elementalCrits(results)
	local output = results.Env.player.output
	local elemental = (output.FireHitAverage or 0) + (output.ColdHitAverage or 0) + (output.LightningHitAverage or 0)
	return elemental > 0 and scores.crits(results) or nil
end

-- The best of the skills for which isSource is true
---@param best string? "uses", "crits" or "elementalCrits"
---@return ActiveSkill? skill, CachedSkillData? results
function sources.findBest(calcs, env, best, isSource)
	local found, foundResults, foundScore
	for _, skill in ipairs(env.player.activeSkillList) do
		local results = isSource(skill) and sources.getResults(calcs, env, skill)
		local score = results and scores[best or "uses"](results)
		if score and (not found or score > foundScore) then
			found, foundResults, foundScore = skill, results, score
		end
	end
	return found, foundResults
end

-- Modifiers that a skill grants to the skills it triggers, such as from its quality or supports
function sources.addGrantedMods(skill, from)
	local source = "Skill:" .. from.activeEffect.grantedEffect.id
	for _, value in ipairs(from.skillModList:List(from.skillCfg, "TriggeredSkillMod")) do
		local mod = value.mod
		skill.skillModList:NewMod(mod.name, mod.type, mod.value, mod.source or source, mod.flags, mod.keywordFlags, unpack(mod))
	end
end

-- When nothing triggers a skill, it is shown as if you use it yourself
function sources.assumeSelfCast(skill, message)
	skill.skillData.triggered = nil
	skill.infoMessage = message
	skill.infoMessage2 = "DPS reported assuming Self-Cast"
	skill.infoTrigger = ""
end

return sources
