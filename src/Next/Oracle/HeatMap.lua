-- Path of Building
--
-- Module: Oracle Heat Map
-- Compares the trial in Engine/Recalculate.lua with the current engine. Every passive that the heat map of the tree tries: adding one,
-- removing one, and whole paths. What the lists of items try: uniques in every slot, empty slots, and flasks and charms on or off.
-- What the list of gems tries: supports in every group, other levels, and without a gem. For the main skill and for Full DPS.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert

local engine = LoadModule("Next/Engine/Instance")
local snapshot = LoadModule("Next/Oracle/Snapshot")
local compare = LoadModule("Next/Oracle/Compare")
local createRecalculation = LoadModule("Next/Engine/Recalculate")

-- calculate: what the current heat map calls for the same results
local modes = {
	{ name = "main skill", options = { }, calculate = function(calculate, override) return calculate(override, false) end },
	{ name = "main skill and Full DPS", options = { fullDPS = "also", skipEHP = true }, needsFullDPS = true, calculate = function(calculate, override) return calculate(override, true, nil, true) end },
	{ name = "Full DPS", options = { fullDPS = "only" }, needsFullDPS = true, calculate = function(calculate, override) return calculate(override, true, { fullDPSOnly = true }) end },
	-- The most runs and copies that a build can have. That takes long, so with fewer passives. Comes last, since it changes the build.
	{ name = "Full DPS of every skill", options = { fullDPS = "also", skipEHP = true }, isEverySkill = true, interval = 8, calculate = function(calculate, override) return calculate(override, true, nil, true) end },
}

-- Paths have the same passives as the rest, so not every one is needed
local pathInterval = 10
local uniqueInterval = 3
local supportInterval = 5

local function toSet(nodes)
	local set = { }
	for _, node in pairs(nodes) do
		set[node] = true
	end
	return set
end

---@param share number Which part of the changes, out of shares
local function getChanges(share, shares)
	local nodes, changes = { }, { }
	for id, node in pairs(build.spec.nodes) do
		if node.modKey ~= "" and not build.calcsTab.mainEnv.grantedPassives[id] and (node.alloc or node.pathDist ~= 1000) then
			t_insert(nodes, node)
		end
	end
	table.sort(nodes, function(a, b) return a.id < b.id end)
	for index, node in ipairs(nodes) do
		if node.alloc then
			t_insert(changes, { name = "remove " .. node.dn, kind = "remove", override = { removeNodes = { [node] = true } } })
			if node.depends and #node.depends > 1 then
				t_insert(changes, { name = "remove all after " .. node.dn, kind = "path", override = { removeNodes = toSet(node.depends) } })
			end
		else
			t_insert(changes, { name = "add " .. node.dn, kind = "add", override = { addNodes = { [node] = true } } })
			if node.path and #node.path > 1 and index % pathInterval == 0 then
				t_insert(changes, { name = "add the path to " .. node.dn, kind = "path", override = { addNodes = toSet(node.path) } })
			end
		end
	end
	local uniques = { }
	for _, item in pairs(main.uniqueDB.list) do
		t_insert(uniques, item)
	end
	table.sort(uniques, function(a, b) return a.name .. a.raw < b.name .. b.raw end)
	for _, slot in ipairs(build.itemsTab.orderedSlots) do
		local name, item = slot.slotName, build.itemsTab.items[slot.selItemId]
		if item then
			t_insert(changes, { name = "empty " .. name, kind = "item", override = { repSlotName = name } })
			if item.type == "Flask" or item.type == "Charm" then
				t_insert(changes, { name = "toggle " .. name, kind = "item", override = { ["toggle" .. item.type] = item } })
			end
		end
		if not slot.inactive and (not slot.nodeId or build.spec.allocNodes[slot.nodeId]) then
			for index = #name % uniqueInterval + 1, #uniques, uniqueInterval do
				if build.itemsTab:IsItemValidForSlot(uniques[index], name) then
					t_insert(changes, { name = uniques[index].name .. " in " .. name, kind = "item", override = { repSlotName = name, repItem = uniques[index] } })
				end
			end
		end
	end
	local supports = { }
	for _, gemData in pairs(build.data.gems) do
		if gemData.grantedEffect.support then
			t_insert(supports, gemData)
		end
	end
	table.sort(supports, function(a, b) return a.id < b.id end)
	for groupIndex, group in ipairs(build.skillsTab.socketGroupList) do
		local function addGem(name, index, gem)
			t_insert(changes, { name = name .. " in group " .. groupIndex, kind = "gem", override = { gem = { group = group, index = index, gem = gem } } })
		end
		for index, gem in ipairs(group.gemList) do
			addGem("no " .. gem.nameSpec, index)
			if gem.gemData then
				local other = copyTable(gem, true)
				other.level = math.max(gem.level - 3, 1)
				addGem("lower " .. gem.nameSpec, index, other)
			end
		end
		for index = groupIndex % supportInterval + 1, #supports, supportInterval do
			local gemData = supports[index]
			local gem = { level = gemData.naturalMaxLevel, quality = 0, count = 1, enabled = true, enableGlobal1 = true, enableGlobal2 = true,
				gemId = gemData.id, nameSpec = gemData.name, skillId = gemData.grantedEffectId, gemData = gemData }
			addGem(gemData.name, #group.gemList + 1, gem)
			if #group.gemList > 1 then
				addGem(gemData.name .. " as the last", #group.gemList, copyTable(gem, true))
			end
		end
	end
	local own = { }
	for index = share, #changes, shares do
		t_insert(own, changes[index])
	end
	return own
end

-- Changes gems of the build itself, which is how the current engine gets them
local function calculateCurrent(mode, calculate, override)
	if not override.gem then
		return mode.calculate(calculate, copyTable(override, true)) -- calculations add to it
	end
	local group, index = override.gem.group, override.gem.index
	local before, displayed = copyTable(group.gemList, true), group.displayGemList
	if override.gem.gem then
		group.gemList[index] = copyTable(override.gem.gem, true)
	else
		table.remove(group.gemList, index)
	end
	local output
	if mode.options.fullDPS == "only" then
		-- The shortcut that the gem list has for this misses supports that change what a curse does for other skills
		local full = calculate(nil, true, nil, true)
		output = { SkillDPS = full.SkillDPS, FullDPS = full.FullDPS, FullDotDPS = full.FullDotDPS }
	else
		output = mode.calculate(calculate, nil)
	end
	wipeTable(group.gemList)
	for gemIndex, gem in ipairs(before) do
		group.gemList[gemIndex] = gem
	end
	group.displayGemList = displayed
	return output
end

---@param reference table An instance of the current engine
---@param candidate table An instance of a staged engine
---@return number differences
return function(reference, candidate, name, share, shares)
	local all, total = getChanges(share, shares), 0
	local hasFullDPS = false
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		hasFullDPS = hasFullDPS or group.enabled and group.includeInFullDPS
	end
	for _, mode in ipairs(modes) do
		if mode.isEverySkill then
			for _, group in ipairs(build.skillsTab.socketGroupList) do
				group.includeInFullDPS = true
			end
			build.buildFlag = true
			runCallback("OnFrame")
		end
		if hasFullDPS or not mode.needsFullDPS then
			local changes, overrides, kinds = { }, { }, { }
			for index = 1, #all, mode.interval or 1 do
				local change = all[index]
				t_insert(changes, change)
				t_insert(overrides, change.override)
				kinds[change.kind] = (kinds[change.kind] or 0) + 1
			end
			local expected, differences = { }, 0
			local currentTime, trialTime, stats, memory = 0, 0, nil, nil
			engine.run(reference, function()
				local start = os.clock()
				local calculate = reference.calcs.getMiscCalculator(build)
				currentTime = os.clock() - start
				for index, override in ipairs(overrides) do
					start = os.clock()
					local output = calculateCurrent(mode, calculate, override)
					currentTime = currentTime + os.clock() - start
					expected[index] = snapshot(output)
				end
			end)
			engine.run(candidate, function()
				collectgarbage()
				local before, start = collectgarbage("count"), os.clock()
				local calculate
				calculate, stats = createRecalculation(candidate.calcs, build, mode.options)
				trialTime = os.clock() - start
				collectgarbage()
				memory = (collectgarbage("count") - before) / 1024
				for index, override in ipairs(overrides) do
					start = os.clock()
					local output, how = calculate(override)
					trialTime = trialTime + os.clock() - start
					local found = compare(expected[index], snapshot(output))
					expected[index] = false
					if #found > 0 then
						differences = differences + 1
						if differences <= 5 then
							print(string.format("    HEAT MAP: %s (%s), %d values: %s  current=%s  trial=%s", changes[index].name, how, #found, found[1].key, tostring(found[1].reference), tostring(found[1].candidate)))
						end
					end
				end
			end)
			total = total + differences
			print(string.format("%-5s heat map of %s, %s: %d added, %d removed, %d paths, %d items, %d gems. %d unchanged, %d in part, %d with skills, %d in full. %d runs, %d copies, %.0f MB. current %.1f s, trial %.1f s",
				differences == 0 and "OK" or "FAIL", name, mode.name, kinds.add or 0, kinds.remove or 0, kinds.path or 0, kinds.item or 0, kinds.gem or 0, stats.unchanged, stats.partial, stats.skills, stats.full, stats.runs, stats.copies, memory, currentTime, trialTime))
		end
	end
	return total
end
