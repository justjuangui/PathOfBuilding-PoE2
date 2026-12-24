-- Path of Building
--
-- Module: Setup Equipment
-- Which items count: those in slots that you can use, that fit with the others and that nothing disables. Also what jewels have in their radius.
--
local ipairs = ipairs
local pairs = pairs
local m_max = math.max
local t_insert = table.insert

local rules = LoadModule("Next/Setup/Data")
local passiveMods = LoadModule("Next/Setup/PassiveMods")

local steps = { }

local function isUnique(item)
	return item.rarity == "UNIQUE" or item.rarity == "RELIC"
end

-- Passives that items grant, and runes on the character itself
function steps.startItems(env, player, context)
	local build, override, nodeMods = context.build, context.override, context.nodeMods
	local granted = env.spec:CollectGrantedPassiveNodesFromItems(build.itemsTab, env.allocNodes, env.configInput.ignoreJewelLimits, override, nodeMods, env.weaponSet)
	if env.mode == "MAIN" and build.spec:SetGrantedPassiveNodes(granted) then
		build.itemsTab:UpdateSockets()
	end
	for _, node in pairs(granted) do
		passiveMods.addGranted(env, node)
	end
	context.augmentCounts = { }
	if env.modDB:Flag(nil, "SocketRunesOnCharacter") or nodeMods:Flag(nil, "SocketRunesOnCharacter") then
		for name, slot in pairs(build.itemsTab.runeSlots) do
			local rune = name == override.repSlotName and override.repRune or name ~= override.repSlotName and slot:GetSelValue()
			if rune.name ~= "None" then
				context.augmentCounts[rune.name] = (context.augmentCounts[rune.name] or 0) + 1
			end
			for _, mod in ipairs(rune.mods) do
				env.itemModDB:AddMod(mod)
			end
		end
	end
end

local function isLocked(slot, context)
	if slot.weaponSet and slot.weaponSet > context.weaponSetCount then
		return true
	end
	for _, rule in ipairs(rules.lockedSlots) do
		if slot.slotName:match(rule.match) and not context.nodeMods:Flag(nil, rule.flag) then
			return true
		end
	end
end

-- The item in a slot, or the one it is compared with
local function getItem(env, context, slotName, selectedId)
	local override = context.override
	if slotName == override.repSlotName then
		return override.repItem
	end
	return context.build.itemsTab.items[selectedId or context.build.itemsTab.slots[slotName].selItemId]
end

-- Only Arcane Archery allows a wand with a bow. Saved builds can still have both.
local function isWandWithBow(env, context, slotName, item)
	if not item or item.type ~= "Wand" or not slotName:match("^Weapon 2") or context.weaponFlags.arcaneArchery then
		return false
	end
	local main = getItem(env, context, (slotName:gsub("^Weapon 2", "Weapon 1")))
	return main and main.type == "Bow"
end

-- A new weapon for two hands takes off what is in the other hand, unless they go together
local function isReplaced(env, context, slotName, item)
	local new, newSlot = context.override.repItem, context.override.repSlotName
	if not new or not new.base.type or (env.data.weaponTypeInfo[new.base.type] or { }).oneHand or not newSlot or not newSlot:match("^Weapon 1") or not slotName:match("^Weapon 2") then
		return false
	end
	for _, pair in ipairs(item and rules.twoHandedPairs or { }) do
		if pair.main[new.base.type] and (not pair.off or pair.off[item.base.type]) and item.type ~= pair.notOff and (not pair.flag or context.weaponFlags[pair.flag]) and not (pair.isCommon and isUnique(item)) then
			return false
		end
	end
	return true
end

-- Skills of an item count for both weapon sets
local function addGrantedSkills(env, item, slotName)
	for _, skill in ipairs(item.grantedSkills or { }) do
		local granted, skillData = copyTable(skill), env.data.skills[skill.skillId]
		granted.nameSpec = skillData and skillData.name or nil
		granted.sourceItem, granted.slotName = item, slotName
		if skill.legacySkillId then
			granted.legacySource, granted.legacySlot = skill.source, slotName
		end
		t_insert(env.grantedSkillsItems, granted)
	end
	if item.baseModList and item.baseModList:Flag(nil, "CanExplode") then
		t_insert(env.explodeSources, item)
	end
end

-- What a jewel does to the passives around it
local function addRadius(env, item, socket, func, radiusIndex, hash)
	local inRadius = socket.nodesInRadius
	t_insert(env.radiusJewelList, {
		nodes = inRadius and inRadius[radiusIndex] or { }, attributes = socket.attributesInRadius and socket.attributesInRadius[radiusIndex] or { },
		func = func.func, type = func.type, item = item, nodeId = socket.id, data = { }, jewelHash = hash,
	})
	if func.type ~= "Self" and inRadius then
		for id in pairs(inRadius[radiusIndex]) do
			if not env.allocNodes[id] then
				env.extraRadiusNodeList[id] = env.spec.nodes[id]
			end
		end
	end
end

-- Without anything else, a jewel only adds up the attributes in its radius
local countAttributes = { { type = "Self", func = function(node, mods, jewelData)
	for _, attribute in ipairs(node and rules.attributes or { }) do
		jewelData[attribute] = (jewelData[attribute] or 0) + mods:Sum("BASE", nil, attribute)
	end
end } }

local function addJewel(env, context, item, socket)
	local extra = context.override.extraJewelFuncs
	if socket.sinister or not item.jewelRadiusIndex and not (extra and #extra > 0) then
		return
	end
	local index = item.jewelRadiusIndex
	if index and item.base.subType == "Radius" and not isUnique(item) then
		-- Baryanic Leylines gives Time-Lost jewels a larger radius
		index = data.resolveTimeLostRadiusIndex(index, context.nodeMods:Sum("INC", nil, "NonUniqueTimeLostJewelRadius"))
	end
	-- For the cache of what jewels add
	local hash = getHashFromString(item.modSource .. item.raw)
	for _, func in ipairs(item.jewelData and item.jewelData.funcList or countAttributes) do
		addRadius(env, item, socket, func, index, hash)
	end
	for _, func in ipairs(extra and extra:List({ item = item }, "ExtraJewelFunc") or { }) do
		local radius
		for radiusIndex, info in pairs(data.jewelRadius) do
			if func.radius == info.label then
				radius = radiusIndex
				break
			end
		end
		addRadius(env, item, socket, func, radius)
	end
end

-- Whether a jewel in the tree counts
local function useJewel(env, context, slot, item, limits)
	local socket = env.spec.nodes[slot.nodeId]
	if not env.allocNodes[slot.nodeId] or item and not context.build.itemsTab:IsItemValidForSlot(item, slot.slotName) then
		return false
	elseif not item then
		return true
	end
	local jewelData = item.jewelData
	if jewelData then
		jewelData.limitDisabled = nil
	end
	if item.type == "Jewel" and item.name:match("The Adorned, Diamond") then
		for _, rule in ipairs(rules.corruptedJewelEffects) do
			if jewelData[rule.key] then
				env.modDB.multipliers[rule.multiplier] = jewelData[rule.key] / 100
			end
		end
	end
	if item.limit and not env.configInput.ignoreJewelLimits then
		local name = item.base.subType == "Timeless" and "Historic" or item.title
		if (limits[name] or 0) >= item.limit then
			if jewelData then
				jewelData.limitDisabled = true
			end
			env.itemWarnings.jewelLimitWarning = env.itemWarnings.jewelLimitWarning or { }
			t_insert(env.itemWarnings.jewelLimitWarning, name)
			return false
		end
		limits[name] = (limits[name] or 0) + 1
	end
	addJewel(env, context, item, socket)
	return true
end

function steps.equipped(env, player, context)
	local itemsTab, override = context.build.itemsTab, context.override
	local items, limits = { }, { }
	context.items = items
	context.weaponSetCount = m_max(itemsTab:GetWeaponSetCount(env.modDB), itemsTab:GetWeaponSetCount(context.nodeMods))
	for _, slot in ipairs(itemsTab.orderedSlots) do
		local name = slot.slotName
		if not isLocked(slot, context) then
			-- A compared tree can have other jewels
			local item = getItem(env, context, name, slot.nodeId and override.spec and (env.spec.jewels[slot.nodeId] or 0) or slot.selItemId)
			if not isWandWithBow(env, context, name, item) and not isReplaced(env, context, name, item) then
				if item then
					addGrantedSkills(env, item, name)
				end
				if (not slot.weaponSet or slot.weaponSet == env.weaponSet) and (not slot.nodeId or useJewel(env, context, slot, item, limits)) then
					items[slot.weaponSet and baseWeaponSlotName(name) or name] = item
				end
			end
		end
	end
	for _, jewel in ipairs(env.radiusJewelList) do
		local effect = passiveMods.getCorruptedJewelEffect(env, jewel.item, env.spec.nodes[jewel.nodeId])
		if effect ~= 0 then
			jewel.effectScale = 1 + effect
			jewel.jewelHash = tostring(jewel.jewelHash or getHashFromString(jewel.item.modSource .. jewel.item.raw)) .. ":" .. jewel.effectScale
		end
	end
end

-- The slots that the modifiers of an item disable
local function getDisabledSlots(items, mods)
	local disabled = { }
	for _, mod in ipairs(mods) do
		for _, tag in ipairs(mod) do
			if tag.type == "DisablesItem" then
				local other = items[tag.slotName]
				if not (tag.excludeItemType and other and other.type == tag.excludeItemType) then
					t_insert(disabled, tag.slotName)
				end
				break
			end
		end
	end
	return disabled
end

-- Items can disable each other. What a disabled item disables is enabled again, and so on.
function steps.disabledItems(env, player, context)
	if env.configInput.ignoreItemDisablers then
		return
	end
	local items, disables, disabledBy = context.items, { }, { }
	for _, slot in ipairs(context.build.itemsTab.orderedSlots) do
		local name = slot.slotName
		for _, other in ipairs(items[name] and getDisabledSlots(items, items[name]:GetActiveModListForSlotNum(slot.slotNum, context.canUseBonded)) or { }) do
			disables[name], disabledBy[other] = other, name
		end
	end
	local visited, disabled = { }, { }
	for name in pairs(disables) do
		if not visited[name] then
			-- To the start of the chain, or once around if it is a circle
			local chain = { }
			while disabledBy[name] do
				name = disabledBy[name]
				if chain[name] then
					break
				end
				chain[name] = true
			end
			repeat
				visited[name] = true
				name = disables[name]
				if name then
					visited[name], disabled[name] = true, true
					name = disables[name]
				end
			until not name or visited[name]
		end
	end
	for name in pairs(disabled) do
		items[name] = nil
	end
end

return steps
