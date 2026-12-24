-- Path of Building
--
-- Module: Engine Equipment Changes
-- What another item, tree or flask changes about the character before any skill is prepared: modifiers, conditions, items and so on.
-- For Recalculate.lua, which can keep the skills as they were when nothing about them depends on that.
--
local ipairs = ipairs
local pairs = pairs
local type = type
local t_insert = table.insert

local changes = { }

-- Compared on their own, or what a comparison always sets
local skipped = { modDB = true, itemModDB = true, enemyDB = true, player = true, enemy = true, override = true, triggerSourceCache = true }

-- Tables that belong to an actor or a store, with the prefix for their uses
local tables = {
	{ prefix = "condition ", get = function(env) return env.modDB.conditions end },
	{ prefix = "multiplier ", get = function(env) return env.modDB.multipliers end },
	{ prefix = "item ", get = function(env) return env.player.itemList end },
}
local itemTables = {
	{ prefix = "item condition ", get = function(env) return env.itemModDB.conditions end },
	{ prefix = "item multiplier ", get = function(env) return env.itemModDB.multipliers end },
}

---@param recording QueryRecording
---@param env Env Before its skills are prepared
function changes.watch(recording, env)
	for _, list in ipairs({ tables, itemTables }) do
		for _, entry in ipairs(list) do
			recording.watch(entry.get(env), entry.prefix)
		end
	end
	recording.watch(env, "env ")
end

-- Before an environment is used again
---@param recording QueryRecording
---@param env Env
function changes.unwatch(recording, env)
	recording.unwatch(env)
	for _, list in ipairs({ tables, itemTables }) do
		for _, entry in ipairs(list) do
			recording.unwatch(entry.get(env))
		end
	end
end

-- Items and passives are the same tables every time, but entries in lists are made again
local function isSame(a, b, depth)
	if a == b then
		return true
	elseif type(a) ~= "table" or type(b) ~= "table" or depth == 0 then
		return false
	end
	for key, value in pairs(a) do
		if not isSame(value, b[key], depth - 1) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end
-- For modifiers with modifiers inside, and for lists of entries
local modDepth, fieldDepth = 6, 2

-- Adds the modifiers that are only in one of the lists
function changes.compareLists(before, after, removed, added)
	local count, isEqual = #before, #before == #after
	for index = 1, isEqual and count or 0 do
		if before[index] ~= after[index] then
			isEqual = false
			break
		end
	end
	if isEqual then
		return
	end
	local rest, unmatched = { }, { }
	for index = 1, count do
		rest[before[index]] = (rest[before[index]] or 0) + 1
	end
	for index = 1, #after do
		local mod = after[index]
		if rest[mod] then
			rest[mod] = rest[mod] > 1 and rest[mod] - 1 or nil
		else
			t_insert(unmatched, mod)
		end
	end
	for _, mod in ipairs(unmatched) do
		local other
		for candidate in pairs(rest) do
			if candidate.name == mod.name and candidate.source == mod.source and isSame(candidate, mod, modDepth) then
				other = candidate
				break
			end
		end
		if other then
			rest[other] = rest[other] > 1 and rest[other] - 1 or nil
		else
			t_insert(added, mod)
		end
	end
	for mod, times in pairs(rest) do
		for _ = 1, times do
			t_insert(removed, mod)
		end
	end
end

local compareLists = changes.compareLists
changes.isSame = isSame

local none = { }
function changes.compareStores(before, after, removed, added)
	for name, list in pairs(before.mods) do
		compareLists(list, after.mods[name] or none, removed, added)
	end
	for name, list in pairs(after.mods) do
		if not before.mods[name] then
			compareLists(none, list, removed, added)
		end
	end
end

local compareStores = changes.compareStores
local function compareKeys(before, after, prefix, recording, first, depth)
	local keys = { }
	for key, value in pairs(before) do
		if not isSame(value, after[key], depth) then
			keys[key] = true
		end
	end
	for key in pairs(after) do
		if before[key] == nil then
			keys[key] = true
		end
	end
	for key in pairs(keys) do
		if key ~= "requirementsTableItems" then
			recording.addFirstUses(prefix .. tostring(key), first)
		end
	end
	return keys
end

---@class EquipmentChange
---@field added Mod[]
---@field removed Mod[]
---@field first table<number, number> The first step of each calculation that uses something of this. 0 is the preparation of the skills.

---@param recording QueryRecording
---@param before Env
---@param after Env
---@return EquipmentChange
function changes.compare(recording, before, after)
	local change = { removed = { }, added = { }, first = { }, keys = { }, before = before, env = after }
	local first = change.first
	compareStores(before.modDB, after.modDB, change.removed, change.added)
	-- Items add theirs to the others as well, so these are only for what reads them apart
	local removed, added = { }, { }
	compareStores(before.itemModDB, after.itemModDB, removed, added)
	for _, list in ipairs({ change.removed, change.added, removed, added }) do
		for _, mod in ipairs(list) do
			recording.addFirstSteps(mod, first)
			if mod.name == "Keystone" then
				first[0] = 0 -- the weapons look at these directly
			end
		end
	end
	for index, entry in ipairs(tables) do
		change.keys[index] = compareKeys(entry.get(before), entry.get(after), entry.prefix, recording, first, 0)
	end
	for _, entry in ipairs(itemTables) do
		compareKeys(entry.get(before), entry.get(after), entry.prefix, recording, first, 0)
	end
	local beforeFields, afterFields = { }, { }
	for key, value in pairs(before) do
		beforeFields[key] = not skipped[key] and value or nil
	end
	for key, value in pairs(after) do
		afterFields[key] = not skipped[key] and value or nil
	end
	change.fields = compareKeys(beforeFields, afterFields, "env ", recording, first, fieldDepth)
	if change.fields.requirementsTableItems then
		-- The skills only add what gems need to it, so that can be done again
		local uses = { }
		recording.addFirstUses("env requirementsTable", uses)
		uses[0] = nil
		for run, step in pairs(uses) do
			first[run] = first[run] and first[run] < step and first[run] or step
		end
		change.fields.requirementsTableItems = nil
		change.hasOtherRequirements = true
	end
	return change
end

-- Items add these to the character directly, and nothing adds them again when their other modifiers are used once more
local direct = { CharmLimit = true, Spirit = true }
local function isLost(mod, env)
	return direct[mod.name] and mod.source and mod.source:match("^Item:") and not isValueInArray(env.itemModDB.mods[mod.name] or { }, mod)
end

-- Puts a change into a calculation that hasn't used anything of it
---@param env Env The environment with the skills
---@param actor Actor The character as it is in this weapon set
---@param change EquipmentChange
---@param isReused boolean? Whether the environment was used for another skill before. Full DPS then doesn't add everything of the items again.
function changes.apply(env, actor, change, isReused)
	local store = actor.modDB
	for _, mod in ipairs(change.removed) do
		if not (isReused and isLost(mod, change.before)) and not store:RemoveMod(mod) then
			error("modifier of the previous equipment not found: " .. mod.name)
		end
	end
	for _, mod in ipairs(change.added) do
		if not (isReused and isLost(mod, change.env)) then
			store:AddMod(mod)
		end
	end
	local character = { modDB = store, player = actor }
	for index, entry in ipairs(tables) do
		local target, source = entry.get(character), entry.get(change.env)
		for key in pairs(change.keys[index]) do
			target[key] = source[key]
		end
	end
	if actor == env.player then
		for key in pairs(change.fields) do
			env[key] = change.env[key]
		end
		env.itemModDB = change.env.itemModDB
		if change.hasOtherRequirements then
			env.requirementsTableItems = change.env.requirementsTableItems
			env.requirementsTable = tableConcat(env.requirementsTableItems, env.requirementsTableGems)
		end
	end
end

return changes
