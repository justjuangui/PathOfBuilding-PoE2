-- Path of Building
--
-- Module: Engine Gem Changes
-- What another support changes about the skills of its group. For Recalculate.lua, which can keep everything else as it was.
-- Changes that go further than the modifiers of those skills, such as for other kinds of skills or buffs, are calculated in full.
--
local ipairs = ipairs
local pairs = pairs

local equipment = LoadModule("Next/Engine/EquipmentChanges")
local offenceRules = LoadModule("Next/Offence/Data")

local changes = { }

-- Compared on their own, or different in every environment
local skipped = { actor = true, skillModList = true, baseSkillModList = true, supportList = true, effectList = true, supportCount = true }
local lists = { supportList = true, effectList = true }
local fieldDepth = 5

-- Steps that go through the supports of a skill for something that another support doesn't change:
-- one by its name (isSpecial), where an exposure comes from (isShared), and the gem that grants a triggered skill, which makes another skill
local searches = { ["buffs.skills"] = true, exposure = true, ["triggers.player"] = true, ["triggers.minion"] = true }

---@param skill ActiveSkill
---@return string? key The same in every environment
local function getKey(skill)
	local gem = skill.activeEffect.srcInstance
	return gem and tostring(gem) .. skill.activeEffect.grantedEffect.id
end

---@param recording QueryRecording
---@param env Env With its skills
function changes.watch(recording, env)
	for _, skill in ipairs(env.player.activeSkillList) do
		local key = getKey(skill)
		if key and skill.skillModList then
			recording.watchSkillMods(skill.skillModList, key)
			recording.watch(skill, "skill " .. key, lists)
		end
	end
end

---@param env Env
---@param group table
local function getSkills(env, group)
	local skills, count = { }, 0
	for _, skill in ipairs(env.player.activeSkillList) do
		if skill.socketGroup == group then
			local key = getKey(skill)
			if not key or skills[key] or skill.minion or skill.skillTypes[SkillType.CrossbowAmmoSkill] then
				return -- can't be told apart, or others use its modifiers directly
			end
			skills[key], count = skill, count + 1
		end
	end
	return skills, count
end

local function hasSameFields(before, after)
	for key, value in pairs(before) do
		if not skipped[key] and not equipment.isSame(value, after[key], fieldDepth) then
			return false
		end
	end
	for key in pairs(after) do
		if before[key] == nil and not skipped[key] then
			return false
		end
	end
	return true
end

-- Supports that something looks for by name or in other skills
---@param inOthers table<table, boolean> Supports of skills in other groups
local function isSpecial(before, after, inOthers)
	local seen = { }
	for _, skill in ipairs({ before, after }) do
		for _, support in ipairs(skill.supportList) do
			seen[support.grantedEffect] = (seen[support.grantedEffect] or 0) + (skill == before and 1 or -1)
		end
	end
	for effect, difference in pairs(seen) do
		if difference ~= 0 and (effect.name == "Combustion" or inOthers[effect]) then
			return true
		end
	end
	return false
end

---@class GemChange
---@field first table<number, number>
---@field skills table<string, { before: ActiveSkill, after: ActiveSkill }>

---@param recording QueryRecording
---@param steps table[] The steps of a calculation
---@param base Env With all skills
---@param before Env With the skills of the group
---@param after Env
---@param group table
---@return GemChange? change Nothing when the support changes more than this can tell
function changes.compare(recording, steps, base, before, after, group)
	local skills, count = getSkills(before, group)
	local newSkills, newCount = getSkills(after, group)
	if not skills or not newSkills or count == 0 or count ~= newCount then
		return
	end
	local removed, added = { }, { }
	equipment.compareStores(before.modDB, after.modDB, removed, added)
	equipment.compareStores(before.enemyDB, after.enemyDB, removed, added)
	if removed[1] or added[1] then
		return
	end
	local inOthers = { }
	for _, skill in ipairs(base.player.activeSkillList) do
		for _, support in ipairs(skill.socketGroup ~= group and skill.supportList or { }) do
			inOthers[support.grantedEffect] = true
		end
	end
	-- Those that depend on how many supports there are of a colour
	local countsColours = false
	for _, rule in ipairs(offenceRules.supportColours) do
		countsColours = countsColours or base.modDB:Flag(nil, rule.flag)
	end
	local change = { first = { }, skills = { }, env = after }
	for key, skill in pairs(skills) do
		local new = newSkills[key]
		if not new or not hasSameFields(skill, new) or isSpecial(skill, new, inOthers) then
			return
		end
		change.skills[key] = { before = skill, after = new }
		removed, added = { }, { }
		equipment.compareLists(skill.skillModList, new.skillModList, removed, added)
		for _, list in ipairs({ removed, added }) do
			for _, mod in ipairs(list) do
				recording.addFirstSteps(mod, change.first, key)
			end
		end
		for list in pairs(lists) do
			for run, used in pairs(recording.allUses["skill " .. key .. list] or { }) do
				for step in pairs(used) do
					if countsColours or not (steps[step] and searches[steps[step].id]) then
						change.first[run] = math.min(change.first[run] or step, step)
					end
				end
			end
		end
	end
	-- How many supports there are of each colour
	change.values = { }
	for _, kind in ipairs({ { field = "conditions", prefix = "condition " }, { field = "multipliers", prefix = "multiplier " } }) do
		local old, new = before.modDB[kind.field], after.modDB[kind.field]
		change.values[kind.field] = { }
		for _, values in ipairs({ old, new }) do
			for key in pairs(values) do
				if old[key] ~= new[key] then
					change.values[kind.field][key] = true
				end
			end
		end
		for key in pairs(change.values[kind.field]) do
			recording.addFirstUses(kind.prefix .. key, change.first)
		end
	end
	-- The skills have been prepared again already
	change.first[0], change.first.equipment = nil, nil
	return change
end

---@param env Env
---@param change GemChange
---@return boolean isApplied Not when something else has changed the modifiers of the skill before
function changes.apply(env, change)
	for _, skill in ipairs(env.player.activeSkillList) do
		local entry = change.skills[getKey(skill) or ""]
		if entry then
			local list, new = skill.baseSkillModList, entry.after.skillModList
			-- The calculation adds to a list of its own on top of this one
			if skill.skillModList ~= list and skill.skillModList.parent ~= list or #list ~= #entry.before.skillModList then
				return false
			end
			for index = 1, math.max(#list, #new) do
				list[index] = new[index]
			end
			skill.supportList = entry.after.supportList
			skill.effectList = { skill.activeEffect }
			for index = 2, #entry.after.effectList do
				skill.effectList[index] = entry.after.effectList[index]
			end
		end
	end
	for field, keys in pairs(change.values) do
		for key in pairs(keys) do
			env.modDB[field][key] = change.env.modDB[field][key]
		end
	end
	return true
end

-- What gems need: that of the skills as it was, with the supports as they are now
---@param requirements table[]
---@param env Env
function changes.getRequirements(requirements, env)
	local new
	for _, entry in ipairs(env.requirementsTableGems) do
		new = entry.source == "Support Gems" and entry or new
	end
	local result = { }
	for index, entry in ipairs(requirements) do
		result[index] = entry.source == "Support Gems" and new or entry
	end
	return result
end

return changes
