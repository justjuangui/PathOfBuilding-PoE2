-- Path of Building
--
-- Module: Setup Passives
-- Which passives count, and their modifiers. They are added after the items, but items need to know what passives do before that.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert

local rules = LoadModule("Next/Setup/Data")
local passiveMods = LoadModule("Next/Setup/PassiveMods")

local steps = { buildModListForNode = passiveMods.buildModListForNode, buildModListForNodeList = passiveMods.buildModListForNodeList }

local function count(counts, node, change)
	if node.type == "Mastery" then
		counts.mastery = counts.mastery + change
		local before = counts.masteryTypes[node.name] or 0
		counts.masteryTypes[node.name] = before + change
		if before == 0 and change > 0 then
			counts.masteryType = counts.masteryType + 1
		elseif before == 1 and change < 0 then
			counts.masteryType = counts.masteryType - 1
		end
	elseif node.type == "Notable" then
		counts.notable = counts.notable + change
		if node.applyToArmour then
			counts.connected = counts.connected + change
		end
	end
end

function steps.allocated(env, player, context)
	local spec, added, removed = env.spec, context.override.addNodes, context.override.removeNodes
	local counts = {
		notable = spec.allocatedNotableCount or 0, connected = spec.allocatedSmithBodyArmourNodeCount or 0,
		mastery = spec.allocatedMasteryCount or 0, masteryType = spec.allocatedMasteryTypeCount or 0, masteryTypes = copyTable(spec.allocatedMasteryTypes),
	}
	context.passiveCounts = counts
	if context.accelerate.nodeAlloc then
		return
	end
	local nodes = { }
	for node in pairs(added or { }) do
		node.allocMode = node.allocMode or 0
		nodes[node.id] = node
		count(counts, node, 1)
	end
	for id, node in pairs(spec.allocNodes) do
		if removed and removed[node] then
			count(counts, node, -1)
		else
			nodes[id] = node
		end
	end
	for id, node in pairs(nodes) do
		if node.isGrantedPassive and node.isFreeAllocate then
			nodes[id] = nil
		end
	end
	env.allocNodes = nodes
end

-- Before the items, because they need to know which slots and weapons the passives allow
function steps.early(env, player, context)
	local modDB, build, counts = env.modDB, context.build, context.passiveCounts
	local mods = context.calcs.buildModListForNodeList(env, env.allocNodes, true, true)
	context.nodeMods = mods
	env.useAltGemQualityStats = mods:Flag(nil, "GemlingQuality")
	context.canUseBonded = mods:Flag(nil, "CanUseBonded")
	for _, counted in ipairs({ { "AllocatedNotable", counts.notable }, { "AllocatedConnectedNotable", counts.connected }, { "AllocatedMastery", counts.mastery }, { "AllocatedMasteryType", counts.masteryType }, { "AllocatedLifeMastery", counts.masteryTypes["Life Mastery"] or 0 } }) do
		if counted[2] > 0 then
			modDB:NewMod("Multiplier:" .. counted[1], "BASE", counted[2])
		end
	end
	modDB:NewMod("Condition:WeaponSet" .. env.weaponSet, "FLAG", true, "Weapon Set")

	context.weaponFlags = { }
	local before, hasLost = build.itemsTab.lastWeaponFlagState, false
	for _, rule in ipairs(rules.weaponFlags) do
		local isActive = mods:Flag(nil, rule.flag) or modDB:Flag(nil, rule.flag) or false
		context.weaponFlags[rule.name] = isActive
		hasLost = hasLost or before and before[rule.name] and not isActive
	end
	-- Weapons that don't go together any more are only taken off for real, not for a comparison
	if env.mode == "MAIN" then
		if hasLost then
			build.itemsTab:ValidateWeaponSlots(context.weaponFlags)
		end
		build.itemsTab.lastWeaponFlagState = copyTable(context.weaponFlags)
	end
end

function steps.granted(env, player, context)
	local removed = context.override.removeNodes
	for _, passive in pairs(context.accelerate.nodeAlloc and { } or env.modDB:List(nil, "GrantedPassive")) do
		for _, node in ipairs(env.spec:ResolveGrantedPassiveNodes(passive)) do
			if node and (not removed or not removed[node.id]) then
				passiveMods.addGranted(env, node)
			end
		end
	end
end

-- Adds the modifiers of the passives. Those can add what jewels do to passives in their radius, and then everything has to start again.
function steps.passives(env, player, context)
	local override = context.override
	env.modDB:AddList(context.calcs.buildModListForNodeList(env, env.allocNodes, true))
	if not override.extraJewelFuncs then
		local funcs = new("ModList"):ModList()
		funcs.actor = env.player
		for _, entry in ipairs(env.modDB:Tabulate("LIST", nil, "ExtraJewelFunc")) do
			funcs:AddMod(entry.mod)
		end
		override.extraJewelFuncs = funcs
		if #funcs > 0 then
			context.restart(override)
		end
	end
end

-- Skills that passives grant
function steps.grantedSkills(env, player, context)
	for _, node in pairs(context.accelerate.nodeAlloc and { } or env.allocNodes) do
		for _, skill in ipairs(node.grantedSkills or { }) do
			local granted = copyTable(skill)
			granted.sourceNode = node
			t_insert(env.grantedSkillsNodes, granted)
		end
	end
	env.grantedSkills = tableConcat(env.grantedSkillsNodes, env.grantedSkillsItems)
end

return steps
