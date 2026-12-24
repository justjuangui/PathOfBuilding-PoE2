-- Path of Building
--
-- Module: Engine Env Copy
-- Copies a calculation environment, so that one setup can be used for several calculations.
-- Only what a calculation writes to is copied. The oracle checks that the original stays unchanged.
--
local next = next
local type = type
local getmetatable = getmetatable
local setmetatable = setmetatable

-- Build and game data that is reachable from an environment. Both copies refer to the same tables.
local shared = {
	build = true, data = true, spec = true, override = true,
	configInput = true, configPlaceholder = true, calcsInput = true,
	grantedEffect = true, skillGrantedEffect = true, grantedEffectLevel = true, gemData = true,
	srcInstance = true, socketGroup = true, sourceGem = true, sourceItem = true, sourceNode = true,
	item = true, itemSet = true, minionData = true, nodes = true, grantedSkills = true,
	requirementsTable = true, requirementsTableItems = true,
	triggerSourceCache = true,
	_parentInit = true, ModStore = true,
}
-- Tables that calculations add to or remove from, while what is in them is build data
local shallow = {
	itemList = true, allocNodes = true, extraRadiusNodeList = true, grantedPassives = true, flasks = true, charms = true, equippedCharms = true,
	explodeSources = true, grantedSkillsNodes = true, grantedSkillsItems = true, requirementsTableGems = true,
	modList = true, extraSkillModList = true, sourceGemPropertyInfo = true, minionList = true,
}

local copyValue

local function shallowCopy(source)
	local copy = { }
	for key, value in next, source do
		copy[key] = value
	end
	return setmetatable(copy, getmetatable(source))
end

-- A database has hundreds of lists and a calculation adds to about twenty of them, so a list is only copied
-- when something is added to it.
local function ownList(store, name)
	if store.ownLists[name] then
		return
	end
	store.ownLists[name] = true
	local list = store.mods[name]
	if list then
		local copy = { }
		for index = 1, #list do
			copy[index] = list[index]
		end
		store.mods[name] = copy
	end
end

local ownedMethods = {
	AddMod = function(store, mod)
		ownList(store, mod.name)
		return getmetatable(store).AddMod(store, mod)
	end,
	AddList = function(store, modList)
		for index = 1, modList and #modList or 0 do
			ownList(store, modList[index].name)
		end
		return getmetatable(store).AddList(store, modList)
	end,
	AddDB = function(store, other)
		for name in next, other.mods do
			ownList(store, name)
		end
		return getmetatable(store).AddDB(store, other)
	end,
	ReplaceModInternal = function(store, mod)
		ownList(store, mod.name)
		return getmetatable(store).ReplaceModInternal(store, mod)
	end,
	ConvertModInternal = function(store, oldName, mod)
		ownList(store, oldName)
		ownList(store, mod.name)
		return getmetatable(store).ConvertModInternal(store, oldName, mod)
	end,
}

-- Takes a modifier out again, or one that is the same, such as when each calculation makes its own. Only databases of a copy can do this.
---@param mod Mod
---@return boolean isFound
function ownedMethods.RemoveMod(store, mod)
	local list = store.mods[mod.name] or { }
	for index = 1, #list do
		local other = list[index]
		if other == mod or other.source == mod.source and other.type == mod.type and tableDeepEquals(other, mod) and tableDeepEquals(mod, other) then
			ownList(store, mod.name)
			table.remove(store.mods[mod.name], index)
			return true
		end
	end
	return false
end

-- Makes a database copy each of its lists before it adds to it, because something else uses them as well
local function shareLists(store)
	store.ownLists = { }
	for name, method in next, ownedMethods do
		store[name] = method
	end
end

-- Modifiers themselves are never changed by a calculation, only the lists they are in
local function copyStore(source, copies)
	local copy = shallowCopy(source)
	copies[source] = copy
	copy.Object = copy
	copy.conditions = shallowCopy(source.conditions)
	copy.multipliers = shallowCopy(source.multipliers)
	copy.actor = source.actor and copyValue(source.actor, copies)
	copy.parent = source.parent and copyValue(source.parent, copies)
	if source.mods then
		copy.mods = shallowCopy(source.mods)
		shareLists(copy)
	end
	return copy
end

copyValue = function(source, copies)
	if copies[source] then
		return copies[source]
	end
	if source.GetCondition and source.multipliers then
		return copyStore(source, copies)
	elseif source.statSets or source.levels then
		return source -- a skill or one of its stat sets, which are also reachable under other names
	end
	local copy = { }
	copies[source] = copy
	for key, value in next, source do
		if type(value) ~= "table" or shared[key] then
			copy[key] = value
		elseif shallow[key] and not value.GetCondition then
			copy[key] = copies[value] or shallowCopy(value)
			copies[value] = copy[key]
		else
			copy[key] = copyValue(value, copies)
		end
	end
	return setmetatable(copy, getmetatable(source))
end

---@param env Env
---@return Env copy
---@param isRunning boolean? The original goes on calculating after this, so it has to leave the lists of the copy alone as well
---@return table<table, table> copies The copy of every table, by original
return function(env, isRunning)
	local copies = { }
	local copy = copyValue(env, copies)
	if isRunning then
		for source in next, copies do
			if source.GetCondition and source.multipliers and source.mods then
				shareLists(source)
			end
		end
	end
	return copy, copies
end
