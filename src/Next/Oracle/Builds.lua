-- Path of Building
--
-- Module: Oracle Builds
-- Loads the builds to compare, from scenarios or from build files.
--
local builds = { }

local function findNode(nodeType, name)
	local closest
	for _, node in pairs(build.spec.nodes) do
		if node.type == nodeType and (not name or node.dn == name) and node.pathDist and not node.alloc
			and (not closest or node.pathDist < closest.pathDist or (node.pathDist == closest.pathDist and node.id < closest.id)) then
			closest = node
		end
	end
	assert(closest, nodeType .. " not found: " .. tostring(name))
	return closest
end

local function equip(raw, slotName)
	build.itemsTab:CreateDisplayItemFromRaw(raw)
	assert(build.itemsTab.displayItem and build.itemsTab.displayItem.base, "item not recognised: " .. raw)
	LoadModule("Next/Oracle/Cases/Common").checkLines(build.itemsTab.displayItem)
	build.itemsTab:AddDisplayItem(slotName ~= nil)
	if slotName then
		local list = build.itemsTab.itemOrderList
		assert(build.itemsTab.slots[slotName], "slot not found: " .. slotName):SetSelItemId(list[#list])
	end
end

-- The parts of an edit. Each one changes the build the way the UI does, without calculating anything.
local actions = {
	equip = function(raw)
		equip(raw)
	end,
	equipOffHand = function(raw)
		equip(raw, "Weapon 2")
	end,
	-- Allocates the closest jewel socket and puts the jewel in it
	socketJewel = function(raw)
		local node = findNode("Socket")
		build.spec:AllocNode(node)
		build.itemsTab:UpdateSockets()
		equip(raw, "Jewel " .. node.id)
	end,
	unequip = function(slotName)
		build.itemsTab.slots[slotName]:SetSelItemId(0)
	end,
	allocateKeystone = function(name)
		build.spec:AllocNode(findNode("Keystone", name))
	end,
	deallocate = function(name)
		for _, node in pairs(build.spec.allocNodes) do
			if node.dn == name then
				build.spec:DeallocNode(node)
				return
			end
		end
		error("not allocated: " .. name)
	end,
	-- Adds a group as an older version of PoB or an import would leave it. gems: with only the fields that are saved
	group = function(fields)
		local group = copyTable(fields)
		group.enabled = group.enabled ~= false
		for _, gem in ipairs(group.gemList) do
			gem.level, gem.quality, gem.count = gem.level or 1, gem.quality or 0, gem.count or 1
			gem.enabled, gem.enableGlobal1, gem.enableGlobal2, gem.nameSpec = true, true, true, gem.nameSpec or ""
		end
		build.skillsTab:ProcessSocketGroup(group)
		table.insert(build.skillsTab.socketGroupList, group)
	end,
	-- Changes settings of the first group with this source, or that has this skill
	changeGroup = function(change)
		for index, group in ipairs(build.skillsTab.socketGroupList) do
			if group.source and group.source:match(change.source or "^$") or change.skillId and group.gemList[1] and group.gemList[1].skillId == change.skillId then
				for key, value in pairs(change.fields or { }) do
					group[key] = value
				end
				if change.isMain then
					build.mainSocketGroup, build.calcsTab.input.skill_number = index, index
				end
				if change.isDisplayed then
					build.skillsTab.displayGroup = group
				end
				return
			end
		end
		error("group not found: " .. tostring(change.source or change.skillId))
	end,
	addSupport = function(support)
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			if group.source and group.source:match(support.source) then
				table.insert(group.gemList, { skillId = support.skillId, nameSpec = support.name, level = 1, quality = 0, enabled = true, count = 1, enableGlobal1 = true, enableGlobal2 = true })
				build.skillsTab:ProcessSocketGroup(group)
				return
			end
		end
		error("group not found: " .. support.source)
	end,
	configure = function(input)
		for name, value in pairs(input) do
			build.configTab.input[name] = value
		end
		build.configTab:BuildModList()
	end,
	equipSwap = function(raw)
		equip(raw, "Weapon 1 Swap")
	end,
	paste = function(gems)
		build.skillsTab:PasteSocketGroup(gems)
	end,
	-- Changes the group granted by equipment, so that the group has settings worth keeping
	includeGrantedSkill = function(name)
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			if group.source and group.gemList[1] and group.gemList[1].nameSpec == name then
				group.includeInFullDPS = true
				return
			end
		end
		error("granted skill not found: " .. name)
	end,
}

---@param step table<string, string> Action name and its argument
function builds.applyStep(step)
	for name, argument in pairs(step) do
		actions[name](argument)
	end
end

function builds.fromScenario(scenario)
	newBuild()
	build.characterLevel = scenario.level
	build.characterLevelAutoMode = false
	build.spec:SelectClass(assert(build.spec.tree.classNameMap[scenario.class], "unknown class: " .. scenario.class))
	for _, name in ipairs(scenario.passives or { }) do
		build.spec:AllocNode(findNode("Notable", name))
	end
	for _, raw in ipairs(scenario.items or { }) do
		equip(raw)
	end
	if scenario.swapItem then
		equip(scenario.swapItem, "Weapon 1 Swap")
	end
	for _, raw in ipairs(scenario.jewels or { }) do
		actions.socketJewel(raw)
	end
	runCallback("OnFrame")
	local mainGroup
	for _, skill in ipairs(scenario.skills) do
		local groupList = build.skillsTab.socketGroupList
		local previousCount = #groupList
		build.skillsTab:PasteSocketGroup(skill.gems)
		assert(#groupList == previousCount + 1, "skill not recognised: " .. skill.gems)
		local group = groupList[#groupList]
		group.includeInFullDPS = skill.includeInFullDPS or false
		group.mainActiveSkill = skill.mainActiveSkill or 1
		group.mainActiveSkillCalcs = group.mainActiveSkill
		for set = 1, skill.weaponSet and 3 or 0 do
			group["set" .. set] = set == skill.weaponSet
		end
		mainGroup = mainGroup or group
	end
	for option, value in pairs(scenario.config or { }) do
		build.configTab.input[option] = value
	end
	build.configTab:BuildModList()
	-- Equipping a weapon adds a default attack group, so the first skill is not always group 1
	build.mainSocketGroup = isValueInArray(build.skillsTab.socketGroupList, mainGroup)
	build.calcsTab.input.skill_number = build.mainSocketGroup
	build.buildFlag = true
	runCallback("OnFrame")
	assert(build.calcsTab.mainEnv.player.mainSkill.socketGroup == mainGroup, "main skill was not selected")
end

local modTypes = { flags = "FLAG", base = "BASE", inc = "INC", more = "MORE", max = "MAX", override = "OVERRIDE" }
local function addModifiers(modList, set)
	for field, modType in pairs(modTypes) do
		-- Sorted, so that both engines get the modifiers in the same order
		for key, value in pairsSortByKey(set[field] or { }) do
			if field == "flags" then
				modList:NewMod(value, modType, true, "Probe")
			else
				modList:NewMod(key, modType, value, "Probe")
			end
		end
	end
end

-- Puts the modifiers of a probe on the loaded build, in place of those of the previous one
function builds.applyProbe(group, probe)
	local config = build.configTab
	builds.probeConfig = builds.probeConfig or { }
	for name in pairs(builds.probeConfig) do
		config.input[name] = nil
	end
	builds.probeConfig = probe.config or { }
	for name, value in pairs(builds.probeConfig) do
		config.input[name] = value
	end
	config:BuildModList()
	addModifiers(config.modList, group.always)
	addModifiers(config.modList, probe)
	addModifiers(config.enemyModList, probe.enemy or { })
	for _, mod in ipairs(probe.perStat or { }) do
		config.modList:NewMod(mod[1], mod[2], mod[3], "Probe", { type = "PerStat", stat = mod[4], div = mod[5] })
	end
	for _, name in ipairs(probe.minion or { }) do
		config.modList:NewMod("MinionModifier", "LIST", { mod = modLib.createMod(name, "FLAG", true, "Probe") }, "Probe")
	end
	for name, value in pairsSortByKey(probe.minionBase or { }) do
		config.modList:NewMod("MinionModifier", "LIST", { mod = modLib.createMod(name, "BASE", value, "Probe") }, "Probe")
	end
	local party = build.partyTab.actor.output
	wipeTable(party)
	for name, value in pairs(probe.party or { }) do
		party[name] = value
	end
end

function builds.fromFile(path)
	local file = assert(io.open(path, "r"))
	local xml = file:read("*a")
	file:close()
	-- Converts a build of an older version of the game, which PoB would ask about before it loads anything
	main:SetMode("BUILD", false, "Oracle", xml, true)
	runCallback("OnFrame")
	assert(build.targetVersion and build.calcsTab and build.calcsTab.mainOutput and not main.popups[1], "build did not load: " .. path)
end

return builds
