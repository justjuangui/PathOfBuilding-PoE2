-- Path of Building
--
-- Module: Engine Isolate
-- Creates the input of a calculation: a view of a build that can be written to without changing the build.
--
local pairs = pairs
local ipairs = ipairs
local s_format = string.format

local contract = LoadModule("Next/Engine/Contract")

-- Registers copy as the stand-in for original, so that every reference to it resolves to the same copy
local function register(input, original, copy)
	input.copyOf[original] = copy
	input.originalOf[copy] = original
	return copy
end

local function shallowCopy(input, original)
	local copy = { }
	for key, value in pairs(original) do
		copy[key] = value
	end
	return register(input, original, setmetatable(copy, getmetatable(original)))
end

local function copyEach(input, original, copyValue)
	local copy = { }
	for key, value in pairs(original) do
		copy[key] = input.copyOf[value] or copyValue(input, value)
	end
	return register(input, original, copy)
end

local function hasWeaponSetCondition(modList)
	for _, mod in ipairs(modList) do
		for _, tag in ipairs(mod) do
			if tag.type == "Condition" and tag.var and tag.var:match("^WeaponSet") then
				return true
			end
		end
	end
end

local function copyNode(input, node)
	local copy = shallowCopy(input, node)
	copy.grantedSkills = nil -- wiped and filled again by every calculation
	if node.modList and (node.allocMode ~= 0 or hasWeaponSetCondition(node.modList)) then
		-- Weapon set conditions are written onto the modifiers themselves
		copy.modList = new("ModList"):ModList()
		for _, mod in ipairs(node.modList) do
			local modCopy = copyTable(mod, true)
			for index, tag in ipairs(mod) do
				modCopy[index] = copyTable(tag, true)
			end
			copy.modList:AddMod(modCopy)
		end
	end
	return copy
end

local function copyItem(input, item)
	if item.type == "Flask" or item.type == "Charm" then
		return item
	elseif item.type ~= "Jewel" then
		-- A calculation with a passive for bonded modifiers builds the lists of an item again
		return shallowCopy(input, item)
	end
	local copy = shallowCopy(input, item)
	copy.jewelData = item.jewelData and copyTable(item.jewelData, true)
	copy.jewelRadiusData = nil
	return copy
end

local function copySlot(input, slot)
	local copy = shallowCopy(input, slot)
	copy.itemsTab = input.build.itemsTab
	copy.parentSlot = slot.parentSlot and (input.copyOf[slot.parentSlot] or copySlot(input, slot.parentSlot))
	return copy
end

local function copyItemSet(input, itemSet)
	local copy = shallowCopy(input, itemSet)
	for key, value in pairs(itemSet) do
		if type(value) == "table" then
			copy[key] = copyTable(value, true)
		end
	end
	return copy
end

local function copyGroup(input, group)
	local copy = shallowCopy(input, group)
	copy.gemList = copyEach(input, group.gemList, shallowCopy)
	copy.displayGemList = nil
	return copy
end

local function copyGroupList(input, list)
	return copyEach(input, list, copyGroup)
end

local function copySkillSet(input, skillSet)
	local copy = shallowCopy(input, skillSet)
	copy.socketGroupList = input.copyOf[skillSet.socketGroupList] or copyGroupList(input, skillSet.socketGroupList)
	copy.removedSocketGroupList = skillSet.removedSocketGroupList and copyGroupList(input, skillSet.removedSocketGroupList)
	return copy
end

-- Only the active set is ever written to
local function copySets(input, sets, activeId, copySet)
	local copy = copyTable(sets, true)
	if sets[activeId] then
		copy[activeId] = input.copyOf[sets[activeId]] or copySet(input, sets[activeId])
	end
	return copy
end

local function copySpec(input, spec)
	local copy = shallowCopy(input, spec)
	copy.build = input.build
	copy.jewels = copyTable(spec.jewels, true)
	copy.allocNodes = copyEach(input, spec.allocNodes, copyNode)
	-- A calculation touches few of the unallocated nodes, so those are copied when first used
	copy.nodes = setmetatable({ }, { __index = function(nodes, nodeId)
		local node = spec.nodes[nodeId]
		if node then
			nodes[nodeId] = input.copyOf[node] or copyNode(input, node)
			return nodes[nodeId]
		end
	end })
	-- Granting passives rebuilds the paths of the whole tree. That is an edit of the build, so it is
	-- recorded here and carried out by Effects.lua.
	copy.SetGrantedPassiveNodes = function(_, grantedNodes)
		input.grantedNodes = grantedNodes
		return false
	end
	return copy
end

local behaviours
local function createSection(input, name, original)
	local fields = contract.fields[name]
	local section = { }
	register(input, original, section)
	if name == "build" then
		input.build = section
	else
		input.build[name] = section
	end
	for key, behaviour in pairs(fields) do
		if original[key] ~= nil or behaviour == "recordBuffExports" then
			section[key] = behaviours[behaviour](input, original[key], original, key)
		end
	end
	return setmetatable(section, {
		__index = function(_, key)
			if not fields[key] then
				error(s_format("calculation read %s.%s, which is not in the engine contract", name, tostring(key)), 2)
			end
		end,
		__newindex = function(self, key, value)
			if not fields[key] then
				error(s_format("calculation wrote %s.%s, which is not in the engine contract", name, tostring(key)), 2)
			end
			rawset(self, key, value)
		end,
	})
end

behaviours = {
	value = function(input, value) return value end,
	copy = function(input, value) return copyTable(value, true) end,
	input = function(input) return input.build end,
	section = function(input, value, _, key) return createSection(input, key, value) end,
	spec = copySpec,
	items = function(input, items) return copyEach(input, items, copyItem) end,
	itemSet = function(input, itemSet) return input.copyOf[itemSet] or copyItemSet(input, itemSet) end,
	itemSets = function(input, sets, itemsTab) return copySets(input, sets, itemsTab.activeItemSetId, copyItemSet) end,
	slotMap = function(input, slots) return copyEach(input, slots, copySlot) end,
	group = function(input, group) return input.copyOf[group] or copyGroup(input, group) end,
	groupList = function(input, list) return input.copyOf[list] or copyGroupList(input, list) end,
	skillSets = function(input, sets, skillsTab) return copySets(input, sets, skillsTab.activeSkillSetId, copySkillSet) end,
	-- Item warnings are added to the previous result
	previousResult = function(input, env)
		local copy = shallowCopy(input, env)
		copy.itemWarnings = { }
		for name, warnings in pairs(env.itemWarnings or { }) do
			copy.itemWarnings[name] = type(warnings) == "table" and copyTable(warnings, true) or warnings
		end
		return copy
	end,
	recordBuffExports = function(input)
		return function(_, buffExports)
			input.buffExports = buffExports
		end
	end,
	-- Processing a triggered skill removes its cost from the shared skill data. The calculation relies on that,
	-- so the cost is put back by restoreSharedData once it has finished.
	processGroup = function(input, method)
		return function(skillsTab, group)
			for _, gem in ipairs(group.gemList) do
				local grantedEffect = gem.triggered and gem.skillId and data.skills[gem.skillId]
				local level = grantedEffect and grantedEffect.levels[gem.level]
				if level and input.sharedCosts[level] == nil then
					input.sharedCosts[level] = level.cost or false
				end
			end
			return method(skillsTab, group)
		end
	end,
	-- Follows from an effect, so the calculation never gets to it
	effectOnly = function(_, _, _, key)
		return function()
			error(key .. " changes the build and can only be used by an effect", 2)
		end
	end,
	-- For tooltips, which are drawn from the build after the calculation has finished
	forward = function(_, method, original)
		return function(_, ...)
			return method(original, ...)
		end
	end,
}

---@class EngineInput
---@field source Build The build this was created from
---@field build table What the calculation receives in place of the build
---@field copyOf table<table, table>
---@field originalOf table<table, table>
---@field sharedCosts table<table, table|false> Costs to put back, by skill level
---@param build Build
---@return EngineInput
local function createInput(build)
	local input = { source = build, copyOf = { }, originalOf = { }, sharedCosts = { } }
	createSection(input, "build", build)
	return input
end

-- Points a calculator override at the copies. The caller's table is never passed on, since calculations add to it.
---@param input EngineInput
---@param override CalcOverride?
---@return CalcOverride
local function isolateOverride(input, override)
	local copy = copyTable(override or { }, true)
	for _, field in ipairs({ "addNodes", "removeNodes" }) do
		if copy[field] then
			local nodes = { }
			for node, value in pairs(copy[field]) do
				-- Anointed nodes are keyed by id
				nodes[type(node) == "table" and (input.copyOf[node] or copyNode(input, node)) or node] = value
			end
			copy[field] = nodes
		end
	end
	copy.conditions = copy.conditions and copyTable(copy.conditions, true)
	copy.repItem = copy.repItem and (input.copyOf[copy.repItem] or copyItem(input, copy.repItem))
	copy.spec = copy.spec and (input.copyOf[copy.spec] or copySpec(input, copy.spec))
	return copy
end

---@param input EngineInput
local function restoreSharedData(input)
	for level, cost in pairs(input.sharedCosts) do
		level.cost = cost or nil
	end
	wipeTable(input.sharedCosts)
end

return { createInput = createInput, isolateOverride = isolateOverride, restoreSharedData = restoreSharedData }
