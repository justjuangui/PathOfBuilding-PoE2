-- Path of Building
--
-- Module: Calculate Decay
-- Decay is a debuff of some chaos skills. Others remove it from the enemy to deal more damage for as long as there is some left.
--
local ipairs = ipairs
local m_max = math.max
local m_min = math.min
local s_format = string.format
local t_insert = table.insert

local steps = { }

local keys = { decayPerSecond = true, decayRemovedPerSecond = true }

local function isDecay(statSet, stat)
	for _, entry in ipairs(statSet.statMap[stat] or { }) do
		for _, mod in ipairs(entry.name and { entry } or entry) do
			if mod.name == "SkillData" and keys[mod.value.key] then
				return true
			end
		end
	end
end

local function hasDecay(statSet)
	for _, stat in ipairs(statSet.stats or { }) do
		if isDecay(statSet, stat) then
			return true
		end
	end
	for _, stat in ipairs(statSet.constantStats or { }) do
		if isDecay(statSet, stat[1]) then
			return true
		end
	end
end

-- The data of the part of a skill that has to do with Decay, also when another part is selected
---@return table?
local function getData(env, calcs, skill)
	local skillData, effect = skill.skillData, skill.activeEffect
	if skillData.decayPerSecond or skillData.decayRemovedPerSecond then
		return skillData
	end
	local cache = skill.decaySkillDataCache
	if cache and cache.level == effect.level and cache.quality == effect.quality then
		return cache.skillData
	end
	cache = { level = effect.level, quality = effect.quality }
	skill.decaySkillDataCache = cache
	for _, statSet in ipairs(effect.grantedEffect.statSets or { }) do
		if hasDecay(statSet) then
			local mods = new("ModList"):ModList()
			calcs.mergeSkillInstanceMods(env, mods, effect, statSet)
			cache.skillData = { }
			for _, value in ipairs(mods:List(skill.skillCfg, "SkillData")) do
				cache.skillData[value.key] = value.value
			end
			break
		end
	end
	return cache.skillData
end

-- What skills inflict and remove per second. Using the same skill more often doesn't add up.
local function getSkills(env, calcs)
	local list, byId = { }, { }
	for _, skill in ipairs(env.player.activeSkillList) do
		local skillData = getData(env, calcs, skill)
		if skillData then
			local effect = skill.activeEffect.grantedEffect
			local entry = byId[effect.id]
			if not entry then
				entry = { name = effect.name, inflicted = 0, removed = 0 }
				byId[effect.id] = entry
				t_insert(list, entry)
			end
			skill.decayInflicted = (skillData.decayPerSecond or 0) * calcLib.mod(skill.skillModList, skill.skillCfg, "DecayInflicted")
			skill.decayRemoved = skillData.decayRemovedPerSecond or 0
			entry.inflicted = m_max(entry.inflicted, skill.decayInflicted)
			entry.removed = m_max(entry.removed, skill.decayRemoved)
		end
	end
	return list
end

local function getLines(skills, field, extra, total)
	local lines = { }
	for _, skill in ipairs(skills) do
		if skill[field] > 0 then
			t_insert(lines, s_format("%.1f ^8(%s)", skill[field], skill.name))
		end
	end
	if extra > 0 then
		t_insert(lines, s_format("%.1f ^8(from other sources)", extra))
	end
	t_insert(lines, s_format("= %.1f ^8per second", total))
	return lines
end

function steps.decay(env, actor, context)
	local modDB, output, breakdown = env.modDB, env.player.output, env.player.breakdown
	local skills, isAlways = getSkills(env, context.calcs), modDB:Flag(nil, "EnemyAlwaysDecayed")
	local extra = modDB:Sum("BASE", nil, "DecayInflictedPerSecond")
	local inflicted, removed = extra, 0
	for _, skill in ipairs(skills) do
		inflicted, removed = inflicted + skill.inflicted, removed + skill.removed
	end
	if inflicted == 0 and removed == 0 and not isAlways then
		return
	end
	local uptime = isAlways and 1 or removed > 0 and m_min(inflicted / removed, 1) or inflicted > 0 and 1 or 0
	output.DecayInflictedTotal, output.DecayRemovedTotal, output.DecayUptimeRatio = inflicted, removed, uptime * 100
	if uptime > 0 then
		env.enemyDB.conditions.Decayed = true
	end
	modDB:NewMod("DecayInteraction", "FLAG", true, "Decay")
	if breakdown then
		breakdown.DecayInflictedTotal = getLines(skills, "inflicted", extra, inflicted)
		breakdown.DecayRemovedTotal = getLines(skills, "removed", 0, removed)
		if isAlways then
			breakdown.DecayUptimeRatio = { "100% ^8(enemy is always Decayed)" }
		elseif removed > 0 then
			breakdown.DecayUptimeRatio = {
				s_format("%.1f ^8(Decay inflicted per second)", inflicted),
				s_format("/ %.1f ^8(Decay removed per second)", removed),
				s_format("= %d%% ^8(capped at 100%%)", output.DecayUptimeRatio),
			}
		end
	end
end

return steps
