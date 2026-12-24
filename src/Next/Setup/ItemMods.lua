-- Path of Building
--
-- Module: Setup Item Mods
-- Adds the modifiers of the items that count, and counts what the items are and have.
--
local ipairs = ipairs
local pairs = pairs
local type = type
local m_min = math.min
local t_insert = table.insert
local t_remove = table.remove

local rules = LoadModule("Next/Setup/Data")
local passiveMods = LoadModule("Next/Setup/PassiveMods")

local steps = { }

local function isUnique(item)
	return item.rarity == "UNIQUE" or item.rarity == "RELIC"
end

local function addCount(env, name, amount)
	local multipliers = env.itemModDB.multipliers
	multipliers[name] = (multipliers[name] or 0) + (amount or 1)
end

-- Flasks and charms don't do anything until they are used
local function addFlask(env, slot, name, item)
	local multipliers = env.itemModDB.multipliers
	if slot.active then
		env.flasks[item] = true
	end
	if item.base.subType == "Life" and item.flaskData.lifeTotal > (multipliers.LifeFlaskRecovery or 0) then
		multipliers.LifeFlaskRecovery = item.flaskData.lifeTotal
	end
	multipliers[item.base.subType .. name:gsub(" ", "") .. "MaxCharges"] = item.flaskData.chargesMax
end

local function addCharm(env, slot, item)
	env.equippedCharms[item] = true
	if slot.active then
		env.charms[item] = true
	end
	local name = isUnique(item) and item.title or item.baseName
	if name then
		env.charmEmpowerments[name:lower()] = name
	end
end

-- For the order of flasks and charms. The same one in several slots counts for the first slot where it is active.
local function setSlotIndex(env, slot, name, item)
	local index = tonumber(name:match("%d+")) or 0
	if not env.flasks[item] and not env.charms[item] then
		env.itemSlotIndex[item] = index
	elseif slot.active then
		env.itemSlotIndex[item] = m_min(env.itemSlotIndex[item], index)
	end
end

-- How strong a jewel is, or nothing when its socket is gone
local function getJewelScale(env, context, slot, item, socket)
	local scale = 1
	if slot.parentSlot then
		local name = slot.parentSlot.slotName
		local parent = env.player.itemList[name]
		local isHidden = name == "Ring 3" and not env.modDB:Flag(nil, "AdditionalRingSlot") and not context.nodeMods:Flag(nil, "AdditionalRingSlot")
		if isHidden or not parent or parent.jewelSocketCount < slot.slotNum then
			return
		end
		scale = parent.socketedJewelEffectModifier
		addCount(env, item.baseName:gsub(" ", "") .. "SocketedIn" .. name)
	end
	if slot.nodeId and socket then
		local perStep = item.jewelData and item.jewelData.jewelIncEffectFromClassStart
		if perStep and not socket.sinister and socket.distanceToClassStart then
			scale = scale + socket.distanceToClassStart * (perStep / 100)
		end
		if socket.containJewelSocket then
			scale = scale + socket.modList:Sum("INC", nil, "SocketedJewelEffect") / 100
		end
	end
	return scale
end

---@return Mod[]
local function getMods(context, slot, item, socket)
	local mods = item:GetActiveModListForSlotNum(slot.slotNum, context.canUseBonded)
	if context.nodeMods:Flag(nil, "CannotGainSpiritFromEquipment") then
		mods = copyTable(mods, true)
		for index = #mods, 1, -1 do
			if mods[index].name == "Spirit" and mods[index].type == "BASE" then
				t_remove(mods, index)
			end
		end
	end
	if slot.nodeId and item.type == "Jewel" and socket and socket.containJewelSocket then
		mods = copyTable(mods, false)
		for _, mod in ipairs(mods) do
			mod.sourceSlotNum = slot.slotNum
		end
	end
	return mods
end

-- What kind of augment a rune, soul core or idol is
local function getAugmentType(name)
	for _, entry in pairs(data.itemMods.Runes[name] or { }) do
		if type(entry) == "table" and entry.type then
			return entry.type
		end
	end
end

local function countAugments(env, context, item, slotName)
	local count, counts = 0, context.augmentCounts
	for index = 1, item.itemSocketCount do
		local name = item.runes[index]
		if name and name ~= "None" then
			count = count + 1
			counts[name] = (counts[name] or 0) + 1
			local kind = getAugmentType(name)
			if kind then
				addCount(env, kind == "Idol" and "IdolsInEquipment" or "NonIdolAugmentsInEquipment")
			end
		end
	end
	env.itemModDB.multipliers["RunesSocketedIn" .. slotName] = count
end

-- Adds up the same modifiers first, so that they are only rounded once
local function combine(mods)
	local combined = new("ModList"):ModList()
	for _, mod in ipairs(mods) do
		combined:MergeMod(mod)
	end
	return combined
end

local function isSocketed(mod)
	for _, tag in ipairs(mod) do
		if tag.type == "SocketedIn" then
			return true
		end
	end
end

-- Kalandra's Touch has the modifiers of the other ring
local function reflectRing(env, context, slot, slotName, item, mods, scale)
	local itemModDB = env.itemModDB
	local other = context.items[slotName == "Ring 1" and "Ring 2" or slotName == "Ring 2" and "Ring 1" or nil]
	local hasOther = other and not other.name:match("Kalandra's Touch")
	if not hasOther then
		-- One less if it is corrupted, but one more if it isn't, which looks like a mistake in CalcSetup
		addCount(env, item.corrupted and "CorruptedItem" or "NonCorruptedItem", item.corrupted and -1 or 1)
	else
		addCount(env, item.corrupted and "CorruptedItem" or "NonCorruptedItem", 0)
		for _, mod in ipairs(other.modList or other.slotModList[slot.slotNum] or { }) do
			if not isSocketed(mod) then
				itemModDB:ScaleAddMod(modLib.setSource(copyTable(mod), item.modSource), scale)
			end
		end
	end
	for _, mod in ipairs(mods) do
		if mod.name == "ExtraSkill" then
			itemModDB:ScaleAddMod(mod, scale)
		end
	end
end

local function addMods(env, context, slot, slotName, item, socket, mods, scale)
	local modDB, nodeMods, itemModDB = env.modDB, context.nodeMods, env.itemModDB
	local necromantic = env.allocNodes[rules.itemPassives.necromanticTalisman]
	if item.type == "Amulet" and necromantic and necromantic.dn == "Necromantic Talisman" then
		-- For your minions instead of you
		env.talismanModList = new("ModList"):ModList()
		env.talismanModList:ScaleAddList(mods, scale)
		return
	end
	if item.type == "Wand" then
		local name = "EffectOfBonusesFromWand"
		local effect = (1 + (nodeMods:Sum("INC", nil, name) + modDB:Sum("INC", nil, name)) / 100) * nodeMods:More(nil, name) * modDB:More(nil, name)
		if effect ~= 1 then
			itemModDB:ScaleAddList(combine(mods), scale * effect)
			return
		end
	elseif item.type == "Focus" then
		local effect = calcLib.mod(nodeMods, nil, "EffectOfBonusesFromFocus")
		if effect ~= 1 then
			-- The difference is rounded on its own
			local combined, change = combine(mods), new("ModList"):ModList()
			change:ScaleAddList(combined, effect - 1)
			for _, mod in ipairs(change) do
				combined:MergeMod(mod, true)
			end
			itemModDB:AddList(combined)
			return
		end
	end
	if item.name:match("Kalandra's Touch") then
		reflectRing(env, context, slot, slotName, item, mods, scale)
		return
	end
	local jewelEffect = slot.nodeId and passiveMods.getCorruptedJewelEffect(env, item, socket) or 0
	if jewelEffect ~= 0 then
		itemModDB:ScaleAddList(combine(mods), scale + jewelEffect)
	else
		itemModDB:ScaleAddList(mods, scale)
	end
end

local function hasResistance(item, resistance)
	for _, lines in ipairs({ item.implicitModLines or { }, item.explicitModLines or { } }) do
		for _, line in ipairs(lines) do
			if line.modList and item:CheckModLineVariant(line) then
				for _, mod in ipairs(line.modList) do
					if mod.type == "BASE" and (mod.name == resistance .. "Resist" or resistance ~= "Chaos" and mod.name == "ElementalResist") then
						return true
					end
				end
			end
		end
	end
	return false
end

-- For modifiers that count items of a kind
local function countItem(env, item, slotName)
	local rarity = rules.rarityCounts[item.rarity] or "NormalItem"
	addCount(env, rarity)
	env.itemModDB.conditions[rarity .. "In" .. slotName] = true
	addCount(env, item.corrupted and "CorruptedItem" or "NonCorruptedItem")
	addCount(env, item.type:gsub(" ", ""):gsub(".+Handed", "") .. "Item")
	-- Each kind of modifier counts once for an item
	local tags = { }
	for _, lines in ipairs({ item.implicitModLines, item.explicitModLines }) do
		for _, line in ipairs(lines) do
			for _, tag in ipairs(item:CheckModLineVariant(line) and line.modTags or { }) do
				tags[tag] = true
			end
		end
	end
	for tag in pairs(tags) do
		addCount(env, "AffinityItem" .. tag)
	end
	for _, resistance in ipairs(rules.resistances) do
		if hasResistance(item, resistance) then
			addCount(env, resistance .. "ResistModItem")
		end
	end
end

local function addItem(env, context, slot, slotName, item, socket, scale)
	env.player.itemList[slotName] = item
	if item.requirements then
		t_insert(env.requirementsTableItems, { source = "Item", sourceItem = item, sourceSlot = slotName, Str = item.requirements.strMod, Dex = item.requirements.dexMod, Int = item.requirements.intMod })
	end
	countAugments(env, context, item, slotName)
	addMods(env, context, slot, slotName, item, socket, getMods(context, slot, item, socket), scale)
	if item.classRestriction then
		env.itemModDB.conditions[item.title:gsub(" ", "")] = item.classRestriction
	end
	if item.charmLimit then
		env.modDB:NewMod("CharmLimit", "BASE", item.charmLimit, item.modSource)
	end
	if item.spiritValue and not context.nodeMods:Flag(nil, "CannotGainSpiritFromEquipment") then
		env.modDB:NewMod("Spirit", "BASE", item.spiritValue, item.modSource)
	end
	if item.type ~= "Jewel" then
		countItem(env, item, slotName)
	end
end

function steps.items(env, player, context)
	env.itemSlotIndex, env.charmEmpowerments = { }, { }
	for _, slot in ipairs(context.build.itemsTab.orderedSlots) do
		local name = slot.slotName
		local item, socket = context.items[name], slot.nodeId and env.spec.nodes[slot.nodeId]
		if item then
			setSlotIndex(env, slot, name, item)
			if item.type == "Flask" then
				addFlask(env, slot, name, item)
			elseif item.type == "Charm" then
				addCharm(env, slot, item)
			else
				local scale = item.type ~= "Jewel" and 1 or getJewelScale(env, context, slot, item, socket)
				if scale then
					addItem(env, context, slot, name, item, socket, scale)
				end
			end
		end
	end
end

-- Bonuses for the charms that you have, from whatever gives them
function steps.charmEmpowerments(env, player, context)
	local source
	for _, store in ipairs({ env.itemModDB, env.modDB, context.nodeMods }) do
		local entry = store:Tabulate("FLAG", nil, "WildwoodEmpowermentsFromCharms")[1]
		if entry then
			source = entry.mod.source
			break
		end
	end
	for name in pairs(source and env.charmEmpowerments or { }) do
		for _, line in ipairs(data.charmEmpowerments[name] or { }) do
			local mods, extra = modLib.parseMod(line)
			for _, mod in ipairs(mods and not extra and mods or { }) do
				env.itemModDB:AddMod(modLib.setSource(mod, source))
			end
		end
	end
end

-- Flasks and charms that are turned on or off for a comparison
function steps.toggled(env, player, context)
	local override = context.override
	for _, toggled in ipairs({ { env.flasks, override.toggleFlask }, { env.charms, override.toggleCharm } }) do
		if toggled[2] then
			toggled[1][toggled[2]] = not toggled[1][toggled[2]] or nil
		end
	end
end

-- Some augments can only be used so often. The warning is shown with the previous results.
function steps.augmentLimits(env, player, context)
	local limits, previous = { }, env.build.calcsTab.mainEnv
	for name, count in pairs(context.augmentCounts) do
		local _, augment = next(data.itemMods.Runes[name] or { })
		if augment and augment.limit then
			local id = augment.limitId or name
			limits[id] = limits[id] or { count = 0, max = augment.limit, names = { } }
			limits[id].count = limits[id].count + count
			t_insert(limits[id].names, name)
		end
	end
	for _, limit in pairs(limits) do
		if limit.count > limit.max and previous then
			table.sort(limit.names)
			previous.itemWarnings.augmentLimitWarning = previous.itemWarnings.augmentLimitWarning or { }
			t_insert(previous.itemWarnings.augmentLimitWarning, table.concat(limit.names, ", "))
		end
	end
end

function steps.mergeItems(env)
	mergeDB(env.modDB, env.itemModDB)
end

-- A quiver and an amulet can give more. Their modifiers are added again for the difference.
function steps.itemEffects(env, player, context)
	for _, rule in ipairs({ { slot = "Weapon 2", type = "Quiver", number = 2 }, { slot = "Amulet", type = "Amulet" } }) do
		local item = player.itemList[rule.slot]
		if item and item.type == rule.type then
			local effect = env.modDB:Sum("INC", nil, "EffectOfBonusesFrom" .. rule.type) / 100
			for _, mod in ipairs(item:GetActiveModListForSlotNum(rule.number, context.canUseBonded)) do
				local copy = copyTable(mod)
				copy.source = "Many Sources:" .. colorCodes.SOURCE .. tostring(effect * 100) .. "% " .. rule.type .. " Bonus Effect"
				env.modDB:ScaleAddMod(copy, effect)
			end
		end
	end
end

return steps
