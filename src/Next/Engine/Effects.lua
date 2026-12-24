-- Path of Building
--
-- Module: Engine Effects
-- The changes a calculation wants to make to its build, as a list that the caller can inspect and apply.
-- Applying them can change the next result, so calculate again until there are none left.
--
local pairs = pairs
local ipairs = ipairs
local t_insert = table.insert

local results = LoadModule("Next/Engine/Contract").results

-- Replaces copies with the build's own objects. Groups and gems the calculation created are rebuilt without results.
local function toBuild(input, value, depth)
	if type(value) ~= "table" or input.originalOf[value] then
		return input.originalOf[value] or value
	elseif depth == 0 then
		return value
	end
	local converted = { }
	for key, field in pairs(value) do
		if not results[key] then
			converted[key] = toBuild(input, field, key == "gemList" and 2 or key == "explodeSource" and 0 or depth - 1)
		end
	end
	return converted
end

local function isSameObject(a, b)
	for key, value in pairs(a) do
		if not results[key] and b[key] ~= value then
			return false
		end
	end
	for key in pairs(b) do
		if not results[key] and a[key] == nil then
			return false
		end
	end
	return true
end

-- Converts a list, keeping the build's object where the calculation replaced it with an identical one
local function convertList(input, list, original, depth)
	local converted, changed = { }, #list ~= #original
	for index, value in ipairs(list) do
		local object = toBuild(input, value, depth)
		if object ~= original[index] and not input.originalOf[value] and original[index] and isSameObject(object, original[index]) then
			object = original[index]
		end
		converted[index] = object
		changed = changed or object ~= original[index]
	end
	return converted, changed
end

local apply = {
	set = function(effect)
		effect.target[effect.key] = effect.value
	end,
	list = function(effect)
		wipeTable(effect.target)
		for index, value in ipairs(effect.value) do
			effect.target[index] = value
		end
	end,
	equip = function(effect)
		effect.target:SetSelItemId(effect.value)
	end,
	grantPassives = function(effect, build)
		if build.spec:SetGrantedPassiveNodes(effect.value) then
			build.itemsTab:UpdateSockets()
		end
	end,
	exportBuffs = function(effect, build)
		build.partyTab:setBuffExports(effect.value)
	end,
}

---@class EngineEffect
---@field type string Key of apply
---@field label string
---@field target? table
---@field key? any
---@field value any

---@param input EngineInput
---@return EngineEffect[]
local function collect(input)
	local build, view = input.source, input.build
	local effects = { }
	local function set(label, target, key, value)
		if target[key] ~= value then
			t_insert(effects, { type = "set", label = label .. "." .. tostring(key), target = target, key = key, value = value })
		end
	end
	local function setFields(label, original, copy, skipped)
		for key, value in pairs(copy) do
			if not results[key] and key ~= skipped then
				set(label, original, key, toBuild(input, value, 0))
			end
		end
		for key in pairs(original) do
			if not results[key] and key ~= skipped and rawget(copy, key) == nil then
				set(label, original, key, nil)
			end
		end
	end

	for name, slot in pairs(build.itemsTab.slots) do
		local selItemId = view.itemsTab.slots[name].selItemId
		if selItemId ~= slot.selItemId then
			t_insert(effects, { type = "equip", label = name, target = slot, value = selItemId })
		end
	end
	for _, item in pairs(build.itemsTab.items) do
		local copy = input.copyOf[item]
		if copy and copy.jewelData then
			set(item.name, item.jewelData, "limitDisabled", copy.jewelData.limitDisabled)
		end
	end
	local flags, previousFlags = view.itemsTab.lastWeaponFlagState, build.itemsTab.lastWeaponFlagState
	if flags ~= previousFlags and not (previousFlags and isSameObject(flags, previousFlags)) then
		set("itemsTab", build.itemsTab, "lastWeaponFlagState", flags)
	end

	local function collectGroup(group)
		local copy = input.copyOf[group]
		local label = "socket group '" .. (group.displayLabel or group.label or "") .. "'"
		setFields(label, group, copy, "gemList")
		for _, gem in ipairs(group.gemList) do
			setFields(label .. " gem '" .. (gem.nameSpec or "") .. "'", gem, input.copyOf[gem])
		end
		local gemList, changed = convertList(input, copy.gemList, group.gemList, 1)
		if changed then
			t_insert(effects, { type = "list", label = label .. " gems", target = group.gemList, value = gemList })
		end
	end
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		collectGroup(group)
	end
	local skillSetId = build.skillsTab.activeSkillSetId
	local removed = build.skillsTab.skillSets[skillSetId].removedSocketGroupList
	local removedCopy = view.skillsTab.skillSets[skillSetId].removedSocketGroupList
	for key, group in pairs(removed or { }) do
		if not removedCopy[key] then
			collectGroup(group)
			set("removed socket groups", removed, key, nil)
		end
	end
	for key, group in pairs(removedCopy or { }) do
		if input.originalOf[group] ~= removed[key] or not removed[key] then
			set("removed socket groups", removed, key, toBuild(input, group, 1))
		end
	end
	local groupList, changed = convertList(input, view.skillsTab.socketGroupList, build.skillsTab.socketGroupList, 1)
	if changed then
		t_insert(effects, { type = "list", label = "socket groups", target = build.skillsTab.socketGroupList, value = groupList })
	end
	set("skillsTab", build.skillsTab, "displayGroup", toBuild(input, rawget(view.skillsTab, "displayGroup"), 0))
	set("build", build, "mainSocketGroup", view.mainSocketGroup)
	set("calcsTab.input", build.calcsTab.input, "skill_number", view.calcsTab.input.skill_number)

	if input.grantedNodes then
		local granted, isChanged = { }, false
		for nodeId, node in pairs(input.grantedNodes) do
			granted[nodeId] = toBuild(input, node, 0)
			isChanged = isChanged or not build.spec.allocNodes[nodeId]
		end
		for nodeId, node in pairs(build.spec.allocNodes) do
			isChanged = isChanged or (node.isGrantedPassive and node.isFreeAllocate and not granted[nodeId])
		end
		if isChanged then
			t_insert(effects, { type = "grantPassives", label = "granted passives", value = granted })
		end
	end
	return effects
end

-- What a calculation reports besides its output. Unlike effects, these do not change later results.
---@param input EngineInput
---@return EngineEffect[]
local function collectReports(input)
	local reports = { }
	local mainEnv = input.source.calcsTab.mainEnv
	if mainEnv then
		for name, warnings in pairs(input.build.calcsTab.mainEnv.itemWarnings) do
			local previous = mainEnv.itemWarnings[name]
			if type(warnings) == "table" and #warnings ~= (previous and #previous or 0) then
				t_insert(reports, { type = "set", label = "itemWarnings." .. name, target = mainEnv.itemWarnings, key = name, value = warnings })
			end
		end
	end
	if input.buffExports then
		t_insert(reports, { type = "exportBuffs", label = "buff exports", value = input.buffExports })
	end
	return reports
end

---@param build Build
---@param effects EngineEffect[]
local function applyAll(build, effects)
	for _, effect in ipairs(effects) do
		apply[effect.type](effect, build)
	end
end

return { collect = collect, collectReports = collectReports, apply = applyAll }
