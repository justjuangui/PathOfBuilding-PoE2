-- Path of Building
--
-- Module: Oracle Setup Cases
-- Items, jewels, passives, supports and skills before the calculation. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/Setup.lua --full=yes, which also compares the main calculation, what is shown, and comparisons with other items.
--
describe("Setup", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local paste, equip, select, changeSkill, tryMods, configure = common.paste, common.equip, common.select, common.changeSkill, common.tryMods, common.configure

	before_each(function()
		newBuild()
	end)
	after_each(function()
		common.restore()
		build.oracleOverrides = nil
	end)

	local function flag(name)
		return { name, "FLAG", true }
	end
	local function useSpell()
		paste("Spark 20/0  1\nRapid Casting I 1/0  1")
		select("SparkPlayer")
	end
	local function findNode(nodeType, name)
		local closest
		for _, node in pairs(build.spec.nodes) do
			if node.type == nodeType and (not name or node.dn == name) and node.pathDist and node.pathDist < 1000 and not node.alloc and (not closest or node.pathDist < closest.pathDist or node.pathDist == closest.pathDist and node.id < closest.id) then
				closest = node
			end
		end
		return assert(closest, name or nodeType)
	end
	local function allocate(nodeType, name)
		local node = findNode(nodeType, name)
		build.spec:AllocNode(node)
		build.itemsTab:UpdateSockets()
		return node
	end
	-- change: called with the item before it is used
	local function socket(raw, change)
		local node = allocate("Socket")
		build.itemsTab:CreateDisplayItemFromRaw(raw)
		local item = build.itemsTab.displayItem
		build.itemsTab:AddDisplayItem(true)
		if change then
			change(item)
		end
		build.itemsTab.slots["Jewel " .. node.id]:SetSelItemId(item.id)
		build.itemsTab:PopulateSlots()
		runCallback("OnFrame")
		return node, item
	end
	local function allocateAround(node, count)
		for _, nodeType in ipairs({ "Notable", "Normal" }) do
			for id, other in pairs(build.spec.nodes[node.id].nodesInRadius[3]) do
				if other.type == nodeType and not other.alloc and other.pathDist and other.pathDist < 9 and count > 0 then
					build.spec:AllocNode(other)
					count = count - 1
				end
			end
		end
	end
	local function addOverride(name, create)
		build.oracleOverrides = build.oracleOverrides or { }
		table.insert(build.oracleOverrides, { name = name, create = create })
	end
	local function newItem(raw)
		local item = new("Item"):Item(raw)
		item:BuildModList()
		return item
	end

	it("buff modes", function()
		useSpell()
		for _, mode in ipairs({ "UNBUFFED", "BUFFED", "COMBAT", "EFFECTIVE" }) do
			build.calcsTab.input.misc_buffMode = mode
			common.calculate()
		end
		addOverride("conditions", function() return { conditions = { "FullLife", "Onslaught" } } end)
		common.calculate()
	end)
	it("other penalties and levels", function()
		useSpell()
		for _, level in ipairs({ 1, 50, 100 }) do
			build.characterLevel, build.characterLevelAutoMode = level, false
			configure({ resistancePenalty = -30 })
			configure({ resistancePenalty = 0 })
		end
	end)

	local timeLost = "Rarity: RARE\nLost\nTime-Lost Sapphire\nRadius: Large\n"
	for _, lines in ipairs({
		"Small Passive Skills in Radius also grant 5% increased Cold Damage\nNotable Passive Skills in Radius also grant 7% increased Damage",
		"30% increased Effect of Small Passive Skills in Radius\n20% increased Effect of Notable Passive Skills in Radius",
		"Small Passive Skills in Radius also grant +5 to Dexterity",
	}) do
		it("Time-Lost jewels: " .. lines:match("[^\n]+"), function()
			useSpell()
			local node = socket(timeLost .. lines)
			allocateAround(node, 5)
			common.calculate()
			node.modList:NewMod("NonUniqueTimeLostJewelRadius", "INC", 40, "Case")
			common.calculate()
			for _, other in pairs(build.spec.allocNodes) do
				if other.pathDist == 0 and other.type == "Notable" then
					other.allocMode = 1
				end
			end
			common.calculate()
			socket(timeLost .. "Small Passive Skills in Radius also grant 5% increased Cold Damage")
			common.calculate()
		end)
	end
	-- What a jewel does to passives, with functions that no jewel in the game has at the moment
	local effects = {
		noEffect = function(node, mods, jewelData) if node and node.type == "Normal" then mods:NewMod("PassiveSkillHasNoEffect", "FLAG", true, jewelData.modSource) end end,
		noAllocated = function(node, mods, jewelData) if node and node.type == "Normal" then mods:NewMod("AllocatedPassiveSkillHasNoEffect", "FLAG", true, jewelData.modSource) end end,
		stronger = function(node, mods, jewelData) if node then mods:NewMod("PassiveSkillEffect", "INC", 50, jewelData.modSource) end end,
		other = function(node, mods, jewelData)
			if node and node.type == "Normal" then
				mods:NewMod("PassiveSkillHasOtherEffect", "FLAG", true, jewelData.modSource)
				mods:NewMod("NodeModifier", "LIST", { mod = modLib.createMod("Damage", "INC", 9, jewelData.modSource) }, jewelData.modSource)
				mods:NewMod("NodeModifier", "LIST", { mod = modLib.createMod("ExtraSkill", "LIST", { skillId = "FlameWallPlayer", level = 3 }, jewelData.modSource) }, jewelData.modSource)
				mods:NewMod("NodeModifier", "LIST", { mod = modLib.createMod("CanExplode", "FLAG", true, jewelData.modSource) }, jewelData.modSource)
			end
		end,
		adds = function(node, mods, jewelData)
			if node then
				mods:NewMod("Damage", "INC", 7, jewelData.modSource)
				mods[#mods].parsedLine = "7% increased Damage"
				mods:NewMod("ExtraSkill", "LIST", { skillId = "FlameWallPlayer", level = 3 }, jewelData.modSource)
				mods:NewMod("CanExplode", "FLAG", true, jewelData.modSource)
			else
				mods:NewMod("Life", "BASE", 5, jewelData.modSource)
			end
		end,
		attributes = function(node, mods, jewelData)
			if node then
				jewelData.Str = (jewelData.Str or 0) + mods:Sum("BASE", nil, "Str")
			else
				mods:NewMod("Life", "BASE", jewelData.Str or 0, jewelData.modSource)
			end
		end,
		counts = function(node, mods, jewelData) if node then jewelData.count = (jewelData.count or 0) + 1 else mods:NewMod("Life", "BASE", jewelData.count or 0, jewelData.modSource) end end,
	}
	for name, func in pairsSortByKey(effects) do
		it("jewels that change passives: " .. name, function()
			useSpell()
			for _, kind in ipairs({ "Other", "Self", "SelfUnalloc", "Threshold" }) do
				newBuild()
				useSpell()
				local node = socket("Rarity: RARE\nOdd\nSapphire\n10% increased Cold Damage", function(item)
					item.jewelRadiusIndex = 3
					item.jewelData = item.jewelData or { }
					item.jewelData.funcList = { { type = kind, func = func } }
				end)
				allocateAround(node, 4)
				-- Buying another item builds the modifiers of the jewel again, so this is as far as it goes
				common.calculate()
			end
		end)
	end
	it("jewels that are corrupted, with The Adorned", function()
		useSpell()
		for _, key in ipairs({ "corruptedMagicJewelIncEffect", "corruptedRareJewelIncEffect" }) do
			newBuild()
			useSpell()
			socket("Rarity: UNIQUE\nThe Adorned\nDiamond\nCorrupted", function(item)
				item.jewelData = item.jewelData or { }
				item.jewelData[key] = 40
			end)
			socket("Rarity: MAGIC\nSapphire\n10% increased Cold Damage\nCorrupted")
			local node = socket("Rarity: RARE\nBig\nTime-Lost Sapphire\nRadius: Large\nSmall Passive Skills in Radius also grant 5% increased Cold Damage\n11% increased Cold Damage\nCorrupted")
			allocateAround(node, 3)
			common.calculate()
		end
	end)
	it("jewels that are stronger further from the start", function()
		useSpell()
		local _, item = socket("Rarity: UNIQUE\nFar\nDiamond\n+20 to maximum Life", function(item)
			item.jewelData = item.jewelData or { }
			item.jewelData.jewelIncEffectFromClassStart = 10
		end)
		common.calculate()
	end)
	it("jewels in more than their limit", function()
		useSpell()
		local limited = "Rarity: UNIQUE\nLimited Jewel\nRuby\nLimited to: 1\n10% increased Fire Damage"
		socket(limited)
		socket(limited)
		common.calculate()
		configure({ ignoreJewelLimits = true })
	end)
	it("a jewel for attributes in its radius", function()
		useSpell()
		local node, item = socket("Rarity: RARE\nPlain\nSapphire\n10% increased Cold Damage", function(item)
			item.jewelRadiusIndex = 3
		end)
		allocateAround(node, 5)
		for _, other in pairs(build.spec.allocNodes) do
			if other.type == "Normal" then
				other.modList:NewMod("Str", "BASE", 5, "Case")
			end
		end
		common.calculate()
	end)
	it("two timeless jewels", function()
		useSpell()
		for index, name in ipairs({ "First", "Second" }) do
			socket("Rarity: UNIQUE\n" .. name .. "\nTimeless Jewel\nLimited to: 1", function(item)
				table.insert(item.modList or item.slotModList[1], modLib.createMod("Life", "BASE", index * 7, item.modSource))
			end)
		end
		common.calculate()
	end)
	it("Time-Lost jewels with a larger radius", function()
		useSpell()
		for _, plan in ipairs({ { "RARE", "Time-Lost Sapphire" }, { "UNIQUE", "Time-Lost Sapphire" }, { "RELIC", "Time-Lost Sapphire" }, { "RARE", "Sapphire" } }) do
			newBuild()
			useSpell()
			local node = socket("Rarity: " .. plan[1] .. "\nLost\n" .. plan[2] .. "\nRadius: Small\nSmall Passive Skills in Radius also grant 5% increased Cold Damage", function(item)
				item.jewelRadiusIndex = 1
			end)
			node.modList:NewMod("NonUniqueTimeLostJewelRadius", "INC", 40, "Case")
			allocateAround(node, 9)
			common.calculate()
		end
	end)
	it("runes of the character", function()
		useSpell()
		equip("Rarity: RARE\nPlate\nRusted Cuirass\nSockets: S S S")
		local names = { }
		for name, slot in pairsSortByKey(build.itemsTab.runeSlots) do
			table.insert(names, name)
			slot:SetSel(#names + 1)
		end
		local other = build.itemsTab.runeSlots[names[1]].list[7]
		addOverride("another rune", function() return { repSlotName = names[1], repRune = other } end)
		tryMods({ { flag("SocketRunesOnCharacter") } })
	end)
	it("jewels in another radius", function()
		useSpell()
		local node = socket("Rarity: RARE\nPlain\nSapphire\n10% increased Cold Damage")
		allocateAround(node, 3)
		for _, radius in ipairs({ "Large", "Small" }) do
			for _, kind in ipairs({ "Self", "Other" }) do
				tryMods({ { { "ExtraJewelFunc", "LIST", { radius = radius, type = kind, func = effects.adds } } } })
			end
		end
	end)
	it("sockets in another tree", function()
		useSpell()
		socket("Rarity: RARE\nPlain\nSapphire\n10% increased Cold Damage")
		allocate("Notable")
		build.treeTab.specList[2] = new("PassiveSpec"):PassiveSpec(build, latestTreeVersion)
		build.treeTab.specList[2].jewels = { }
		common.calculate()
	end)

	it("jewels in sockets of one weapon set", function()
		useSpell()
		equip("Withered Wand", "Weapon 1")
		for set = 0, 2 do
			for _, stat in ipairs({ "JewelSmallPassiveSkillEffect", "JewelNotablePassiveSkillEffect" }) do
				newBuild()
				useSpell()
				local node = socket(timeLost .. "Small Passive Skills in Radius also grant 5% increased Cold Damage\nNotable Passive Skills in Radius also grant 7% increased Damage")
				build.spec.nodes[node.id].allocMode = set
				allocateAround(node, 5)
				for _, other in pairs(build.spec.allocNodes) do
					if other.type == "Notable" or other.type == "Normal" then
						other.modList:NewMod(stat, "INC", 30, "Case")
						other.modList:NewMod(stat, "INC", 40, "Case", { type = "Condition", var = "WeaponSet1" })
						other.modList:NewMod("Damage", "INC", 3, "Case", { type = "Condition", var = "WeaponSet1" })
						other.allocMode = set
					end
				end
				common.calculate()
			end
		end
	end)
	it("jewels in sockets of a passive", function()
		useSpell()
		local node = socket("Rarity: RARE\nPlain\nSapphire\n10% increased Cold Damage")
		node.containJewelSocket = true
		node.modList:NewMod("SocketedJewelEffect", "INC", 45, "Case")
		common.calculate()
		node.containJewelSocket = nil
	end)
	it("items for one class", function()
		useSpell()
		for _, class in ipairs({ build.spec.curClassName, "Nobody" }) do
			equip("Rarity: UNIQUE\nOnly Mine\nTorn Gloves\n+31 to maximum Life", "Gloves")
			build.itemsTab.items[build.itemsTab.slots.Gloves.selItemId].classRestriction = class
			tryMods({ { { "Damage", "INC", 9, { type = "Condition", var = "OnlyMine" } } } })
		end
	end)
	it("a skill of the tree with only high levels", function()
		useSpell()
		allocate("Notable").modList:NewMod("ExtraSkill", "LIST", { skillId = "PinnacleOfPowerPlayer", level = 1 }, "Tree:1")
		for _, level in ipairs({ 1, 100 }) do
			build.characterLevel, build.characterLevelAutoMode = level, false
			common.calculate()
		end
	end)
	it("Kalandra's Touch with modifiers for what is socketed", function()
		useSpell()
		equip("Rarity: RARE\nGold\nIron Ring\n+31 to maximum Life", "Ring 2")
		local item = build.itemsTab.items[build.itemsTab.slots["Ring 2"].selItemId]
		for _, list in ipairs(item.slotModList or { item.modList }) do
			table.insert(list, modLib.createMod("Damage", "INC", 12, "Case", { type = "SocketedIn", slotName = "Ring 2" }))
		end
		equip("Rarity: UNIQUE\nKalandra's Touch\nRing\nReflects opposite Ring", "Ring 1")
		common.calculate()
	end)
	it("passives", function()
		useSpell()
		for _, name in ipairs({ "Pure Energy", "Raw Power" }) do
			pcall(allocate, "Notable", name)
		end
		local perNotable = { "Damage", "INC", 2, { type = "Multiplier", var = "AllocatedNotable" } }
		tryMods({ { perNotable }, { { "GrantedPassive", "LIST", "raw power" } }, { { "GrantedPassive", "LIST", "open mind" } } })
		local notable, small = findNode("Notable"), findNode("Normal")
		notable.applyToArmour = true
		-- Only what-ifs use this passive, so that the condition is still there when they are compared
		notable.modList:NewMod("Damage", "INC", 6, "Case", { type = "Condition", var = "WeaponSet2" })
		addOverride("add a notable", function() return { addNodes = { [notable] = true } } end)
		addOverride("add a small passive", function() return { addNodes = { [small] = true } } end)
		addOverride("add and remove", function()
			local removed = { }
			for _, node in pairs(build.spec.allocNodes) do
				if node.type == "Notable" then
					removed[node] = true
				end
			end
			return { addNodes = { [notable] = true }, removeNodes = removed }
		end)
		-- There are no masteries in the tree any more, but both engines still count them
		local second
		for _, node in pairs(build.spec.nodes) do
			if node.type == "Mastery" and (not second or node.id < second.id) then
				second = node
			end
		end
		small.type = "Mastery"
		addOverride("add two masteries", function() return { addNodes = { [small] = true, [second or small] = true } } end)
		tryMods({ { { "Damage", "INC", 4, { type = "Multiplier", var = "AllocatedMastery" } }, { "Life", "BASE", 7, { type = "Multiplier", var = "AllocatedMasteryType" } } } })
		local spec = build.spec
		local count, types, typeCount = spec.allocatedMasteryCount, spec.allocatedMasteryTypes, spec.allocatedMasteryTypeCount
		spec.allocNodes[small.id] = small
		spec.allocatedMasteryCount, spec.allocatedMasteryTypes, spec.allocatedMasteryTypeCount = 1, { [small.name or small.dn] = 1 }, 1
		addOverride("remove a mastery", function() return { removeNodes = { [small] = true } } end)
		tryMods({ { { "Damage", "INC", 4, { type = "Multiplier", var = "AllocatedMastery" } }, { "Life", "BASE", 7, { type = "Multiplier", var = "AllocatedMasteryType" } } } })
		spec.allocNodes[small.id], small.type = nil, "Normal"
		spec.allocatedMasteryCount, spec.allocatedMasteryTypes, spec.allocatedMasteryTypeCount = count, types, typeCount
		tryMods({ { perNotable, { "Damage", "INC", 3, { type = "Multiplier", var = "AllocatedConnectedNotable" } } } })
		notable.applyToArmour = nil
	end)
	it("small passives that are stronger", function()
		useSpell()
		pcall(allocate, "Notable", "Pure Energy")
		local node = findNode("Notable")
		node.modList:NewMod("SmallPassiveSkillEffect", "INC", 35, "Case")
		build.spec:AllocNode(node)
		common.calculate()
	end)
	it("passives with an explosion or a skill", function()
		useSpell()
		local node = allocate("Notable")
		node.modList:NewMod("CanExplode", "FLAG", true, "Tree:" .. node.id)
		node.modList:NewMod("ExtraSkill", "LIST", { skillId = "FlameWallPlayer", level = 7 }, "Tree:" .. node.id)
		node.modList:NewMod("ExtraSkill", "LIST", { name = "Unknown" }, "Tree:" .. node.id)
		common.calculate()
		common.calculate()
		-- With an explosion that has a chance
		equip("Rarity: RARE\nHands\nTorn Gloves\nEnemies you kill have a 10% chance to explode, dealing a tenth of their maximum Life as Physical Damage")
		common.calculate()
		select("EnemyExplode")
	end)
	it("passives for one weapon set", function()
		useSpell()
		for set = 1, 2 do
			local node = allocate("Notable")
			node.allocMode = set
			local other = allocate("Notable")
			other.modList:NewMod("Damage", "INC", 5, "Case", { type = "Condition", var = "WeaponSet1" })
		end
		equip("Withered Wand", "Weapon 1")
		equip("Ashen Staff", "Weapon 1 Swap")
		common.calculate()
		build.itemsTab.activeItemSet.useSecondWeaponSet = true
		common.calculate()
	end)

	local weapons = { Bow = "Warmonger Bow", Quiver = "Broadhead Quiver", Wand = "Withered Wand", Focus = "Twig Focus", Staff = "Ashen Staff", Sceptre = "Rattling Sceptre", Maul = "Felled Greatclub", Shield = "Splintered Tower Shield", Mace = "Wooden Club", Talisman = "Changeling Talisman" }
	it("comparing with weapons for two hands", function()
		local flags = { "GiantsBlood", "InstrumentsOfPower", "LordOfTheWilds", "ArcaneArchery" }
		for _, off in ipairs({ "Quiver", "Wand", "Focus", "Sceptre", "Shield" }) do
			newBuild()
			useSpell()
			equip(off == "Quiver" and weapons.Bow or weapons.Mace, "Weapon 1")
			equip("Rarity: RARE\nOff\n" .. weapons[off] .. "\n+20 to maximum Life", "Weapon 2")
			for _, main in ipairs({ "Bow", "Staff", "Maul", "Talisman", "Mace" }) do
				local ok, item = pcall(newItem, "Rarity: RARE\nMain\n" .. weapons[main] .. "\n+20 to maximum Mana")
				if ok and item.base then
					addOverride("replace with " .. main, function() return { repSlotName = "Weapon 1", repItem = item } end)
				end
			end
			local unique = newItem("Rarity: UNIQUE\nOdd\n" .. weapons.Sceptre)
			addOverride("replace off hand with a unique", function() return { repSlotName = "Weapon 2", repItem = unique } end)
			common.calculate()
			local lists = { }
			for index, name in ipairs(flags) do
				lists[index] = { flag(name) }
			end
			tryMods(lists)
		end
	end)
	it("a wand with a bow", function()
		useSpell()
		equip(weapons.Bow, "Weapon 1")
		build.itemsTab:CreateDisplayItemFromRaw("New Item\n" .. weapons.Wand)
		local wand = build.itemsTab.displayItem
		build.itemsTab:AddDisplayItem(true)
		build.itemsTab.slots["Weapon 2"].selItemId = wand.id
		build.itemsTab.activeItemSet["Weapon 2"].selItemId = wand.id
		tryMods({ { }, { flag("ArcaneArchery") } })
	end)
	it("items that disable others", function()
		local function disabling(raw, slots, slot)
			equip(raw, slot)
			local item = build.itemsTab.items[build.itemsTab.slots[slot].selItemId]
			for _, disabled in ipairs(slots) do
				table.insert(item.modList or item.slotModList[1], modLib.createMod("CanNotUse", "Flag", 1, { type = "DisablesItem", slotName = disabled[1], excludeItemType = disabled[2] }))
				if item.slotModList and item.slotModList[2] then
					table.insert(item.slotModList[2], modLib.createMod("CanNotUse", "Flag", 1, { type = "DisablesItem", slotName = disabled[1], excludeItemType = disabled[2] }))
				end
			end
		end
		local life = "\n+31 to maximum Life"
		for _, plan in ipairs({ { Gloves = { { "Boots" } } }, { Gloves = { { "Boots" } }, Boots = { { "Helmet" } } }, { Gloves = { { "Boots" } }, Boots = { { "Helmet" } }, Helmet = { { "Gloves" } } }, { Gloves = { { "Boots" } }, Boots = { { "Gloves" } } }, { Gloves = { { "Boots", "Boots" } } }, { Gloves = { { "Boots" }, { "Helmet" } } } }) do
			newBuild()
			useSpell()
			disabling("Torn Gloves" .. life, plan.Gloves or { }, "Gloves")
			disabling("Straw Sandals" .. life, plan.Boots or { }, "Boots")
			disabling("Twig Circlet" .. life, plan.Helmet or { }, "Helmet")
			common.calculate()
			configure({ ignoreItemDisablers = true })
		end
	end)
	it("counts of items", function()
		useSpell()
		for index, item in ipairs({ "Rarity: NORMAL\nTorn Gloves", "Rarity: MAGIC\nStraw Sandals\n+10% to Fire Resistance", "Rarity: RARE\nHat\nTwig Circlet\n+10% to all Elemental Resistances\n+5% to Chaos Resistance\nCorrupted", "Rarity: UNIQUE\nBelt\nRawhide Belt\n+10% to Cold Resistance" }) do
			equip(item)
			common.calculate()
		end
		tryMods({ { flag("CannotGainSpiritFromEquipment") } })
		equip("Rarity: RARE\nRod\nRattling Sceptre\n+30 to Spirit")
		tryMods({ { }, { { "Keystone", "LIST", "Oasis" } } })
		equip("Rarity: RARE\nNeck\nCrimson Amulet\n+30 to Spirit")
		allocate("Notable").modList:NewMod("CannotGainSpiritFromEquipment", "FLAG", true, "Case")
		common.calculate()
	end)
	it("runes and idols", function()
		useSpell()
		local runes, idols = { }, { }
		for name, entries in pairsSortByKey(data.itemMods.Runes) do
			for _, entry in pairs(entries) do
				if type(entry) == "table" and entry.type then
					table.insert(entry.type == "Idol" and idols or runes, name)
					break
				end
			end
		end
		equip("Rarity: RARE\nPlate\nRusted Cuirass\nSockets: S S S\nRune: " .. runes[1] .. "\nRune: " .. runes[1] .. "\nRune: " .. (idols[1] or runes[2]))
		equip("Rarity: RARE\nHat\nTwig Circlet\nSockets: S\nRune: " .. runes[3])
		common.calculate()
		for name, entries in pairsSortByKey(data.itemMods.Runes) do
			local _, entry = next(entries)
			if type(entry) == "table" and entry.limit then
				equip("Rarity: RARE\nPlate\nRusted Cuirass\nSockets: S S S\nRune: " .. name .. "\nRune: " .. name .. "\nRune: " .. name, "Body Armour")
				common.calculate()
				break
			end
		end
		tryMods({ { flag("SocketRunesOnCharacter") }, { flag("CanUseBonded") } })
		allocate("Notable").modList:NewMod("CanUseBonded", "FLAG", true, "Case")
		common.calculate()
	end)
	it("bonuses of wands, foci, quivers and amulets", function()
		useSpell()
		equip("Rarity: RARE\nRod\nWithered Wand\n13% increased Spell Damage\n12% increased Spell Damage\n+17 to maximum Mana")
		equip("Rarity: RARE\nBall\nTwig Focus\n13% increased Spell Damage\n12% increased Spell Damage\n+17 to maximum Mana", "Weapon 2")
		equip("Rarity: RARE\nNeck\nCrimson Amulet\n+31 to maximum Life")
		local node = allocate("Notable")
		tryMods({ { { "EffectOfBonusesFromWand", "INC", -30 } }, { { "EffectOfBonusesFromWand", "MORE", -20 } }, { { "EffectOfBonusesFromAmulet", "INC", 25 } } })
		node.modList:NewMod("EffectOfBonusesFromWand", "INC", -15, "Case")
		common.calculate()
		node.modList:NewMod("EffectOfBonusesFromFocus", "INC", 35, "Case")
		common.calculate()
		equip("Warmonger Bow", "Weapon 1")
		equip("Rarity: RARE\nArrows\nBroadhead Quiver\n30% increased Damage with Bows\n+20 to maximum Life", "Weapon 2")
		tryMods({ { }, { { "EffectOfBonusesFromQuiver", "INC", 35 } } })
	end)
	it("Kalandra's Touch and three rings", function()
		useSpell()
		local touch = "Rarity: UNIQUE\nKalandra's Touch\nRing\nReflects opposite Ring"
		for _, corrupted in ipairs({ "", "\nCorrupted" }) do
			newBuild()
			useSpell()
			equip(touch .. corrupted, "Ring 1")
			common.calculate()
			equip("Rarity: RARE\nGold\nIron Ring\n+31 to maximum Life\nAdds 3 to 9 Fire Damage to Attacks", "Ring 2")
			common.calculate()
			equip(touch, "Ring 2")
			common.calculate()
		end
		equip("Rarity: RARE\nThird\nIron Ring\n+31 to maximum Life", "Ring 3")
		tryMods({ { }, { flag("AdditionalRingSlot") } })
		allocate("Notable").modList:NewMod("AdditionalRingSlot", "FLAG", true, "Case")
		common.calculate()
	end)
	it("Necromantic Talisman", function()
		paste("Skeletal Sniper 20/0  1")
		select("SummonSkeletalSnipersPlayer")
		equip("Rarity: RARE\nNeck\nCrimson Amulet\n+31 to maximum Life\n20% increased Damage")
		build.spec.allocNodes[39935] = build.spec.nodes[39935]
		common.calculate()
	end)
	it("flasks and charms", function()
		useSpell()
		equip("Rarity: MAGIC\nUltimate Life Flask\n30% increased Amount Recovered", "Flask 1")
		equip("Rarity: MAGIC\nUltimate Mana Flask", "Flask 2")
		for index, raw in ipairs({ "Rarity: UNIQUE\nNgamahu's Chosen\nRuby Charm", "Rarity: MAGIC\nThawing Charm", "Rarity: MAGIC\nStone Charm" }) do
			equip(raw, "Charm " .. index)
		end
		common.calculate()
		for _, slot in pairs(build.itemsTab.slots) do
			if slot.slotName:match("^Flask") or slot.slotName:match("^Charm") then
				slot.active = true
				build.itemsTab.activeItemSet[slot.slotName].active = true
			end
		end
		tryMods({ { { "CharmLimit", "BASE", 3 } }, { flag("WildwoodEmpowermentsFromCharms"), { "CharmLimit", "BASE", 3 } } })
		build.itemsTab.slots["Flask 2"]:SetSelItemId(build.itemsTab.slots["Flask 1"].selItemId)
		common.calculate()
		allocate("Notable").modList:NewMod("WildwoodEmpowermentsFromCharms", "FLAG", true, "Tree:5")
		common.calculate()
	end)
	it("items with sockets for jewels", function()
		useSpell()
		equip("Rarity: RARE\nBig Belt\nRawhide Belt\n+31 to maximum Life")
		for _, slot in ipairs(build.itemsTab.orderedSlots) do
			if slot.parentSlot and slot.parentSlot.slotName == "Belt" then
				local item = build.itemsTab.items[slot.parentSlot.selItemId]
				build.itemsTab:CreateDisplayItemFromRaw("Rarity: RARE\nIn\nSapphire\n10% increased Cold Damage")
				local jewel = build.itemsTab.displayItem
				build.itemsTab:AddDisplayItem(true)
				slot.selItemId = jewel.id
				for _, count in ipairs({ 0, 1, 6 }) do
					item.jewelSocketCount, item.socketedJewelEffectModifier = count, 1.5
					common.calculate()
				end
				break
			end
		end
	end)

	it("weapons of an unarmed character", function()
		paste("skillId:MeleeUnarmedPlayer Punch 1/0  1")
		tryMods({ { }, { { "Keystone", "LIST", "Hollow Palm Technique" } }, { flag("CanAttackAsOneHandMaceUnarmed") }, { flag("UseFacebreakerItemDamage"), { "FacebreakerPhysicalMin", "BASE", 5 }, { "FacebreakerPhysicalMax", "BASE", 9 }, { "FacebreakerColdMax", "BASE", 7 } } })
		equip("Splintered Tower Shield", "Weapon 2")
		tryMods({ { { "Keystone", "LIST", "Hollow Palm Technique" } } })
		equip("Wooden Club", "Weapon 1")
		tryMods({ { { "Keystone", "LIST", "Hollow Palm Technique" } } })
		build.itemsTab.slots["Weapon 2"]:SetSelItemId(0)
		local item = build.itemsTab.items[build.itemsTab.slots["Weapon 1"].selItemId]
		item.weaponData[1].countsAsDualWielding = true
		common.calculate()
	end)
	it("levels of skills from items", function()
		equip("Rarity: RARE\nRod\nRattling Sceptre\nGrants Skill: Level 20 Skeletal Warrior Minion")
		equip("Rarity: RARE\nGold\nIron Ring\nGrants Skill: Level 9 Despair", "Ring 1")
		useSpell()
		for _, level in ipairs({ 1, 30, 90 }) do
			build.characterLevel, build.characterLevelAutoMode = level, false
			tryMods({ { }, { { "Int", "BASE", 300 } } })
		end
	end)
	it("bonuses to gems", function()
		paste("Spark 20/10  1\nRapid Casting I 1/0  1\nPierce I 1/0  1")
		paste("Lightning Arrow 11/0  1\nRapid Attacks I 1/0  1")
		select("SparkPlayer")
		local function bonus(keyword, key, value, extra)
			local list = { keyword = keyword, key = key, value = value }
			for name, field in pairs(extra or { }) do
				list[name] = field
			end
			return { "GemProperty", "LIST", list }
		end
		tryMods({
			{ bonus("all", "level", 2) }, { bonus("spell", "level", 3), bonus("bow", "level", 5) }, { bonus("support", "level", 1) }, { bonus("all", "quality", 7) }, { bonus(nil, "level", 1, { keywordList = { "spell", "lightning" } }) }, { bonus(nil, "level", 1, { keywordList = { "spell", "fire" } }) }, { bonus("all", "level", 2, { gemRequirements = { reqInt = 50 } }) }, { bonus("all", "level", 2, { gemRequirements = { reqStr = 50 } }) },
			{ { "SocketProperty", "LIST", { value = modLib.createMod("FireResist", "BASE", 9, "Case") } } }, { { "GroupProperty", "LIST", { value = modLib.createMod("ColdResist", "BASE", 9, "Case") } } },
		})
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			group.gemList[1].corruptLevel = group.gemList[1].nameSpec == "Spark" and 1 or -30
			group.gemList[1].corrupted = true
		end
		common.calculate()
	end)
	it("items with coloured sockets for gems", function()
		paste("Spark 20/10  1\nRapid Casting I 1/0  1")
		equip("Twig Circlet")
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			group.slot = "Helmet"
		end
		local item = build.itemsTab.items[build.itemsTab.slots.Helmet.selItemId]
		item.sockets = { { color = "R", group = 1 }, { color = "B", group = 1 } }
		tryMods({ { { "GemProperty", "LIST", { keyword = "all", key = "level", value = 2 } } }, { { "SocketProperty", "LIST", { value = modLib.createMod("FireResist", "BASE", 9, "Case") } } }, { { "GroupProperty", "LIST", { value = modLib.createMod("ColdResist", "BASE", 9, "Case") } } } })
	end)
	it("supports", function()
		local lists = {
			"Spark 20/0  1\nRapid Casting I 1/0  1\nRapid Casting I 1/0  1", "Spark 20/0  1\nRapid Casting I 1/0  1\nRapid Casting II 1/0  1", "Spark 20/0  1\nRapid Casting II 1/0  1\nRapid Casting I 1/0  1",
			"Spark 20/0  1\nPierce I 1/0  1\nPierce II 1/0  1\nPierce III 1/0  1", "Spark 20/0  1\nMana Flare 20/0  1", "Cast on Critical 20/0  1\nComet 20/0  1\nSpark 20/0  1", "Whirling Assault 20/0  1\nRage I 1/0  1\nCombustion 1/0  1",
		}
		for _, gems in ipairs(lists) do
			newBuild()
			paste(gems)
			common.calculate()
			for index, gem in ipairs(build.skillsTab.socketGroupList[1].gemList) do
				if index > 1 then
					gem.quality = index
				end
			end
			common.calculate()
			build.skillsTab.socketGroupList[1].gemList[1].enabled = false
			common.calculate()
		end
	end)
	it("supports from items and other slots", function()
		paste("Spark 20/0  1")
		paste("Flame Wall 20/0  1\nRapid Casting I 1/0  1\nPierce I 1/0  1")
		paste("Comet 20/0  1\nMultishot I 1/0  1")
		local groups = build.skillsTab.socketGroupList
		for index, slot in ipairs({ "Helmet", "Gloves", "Gloves" }) do
			groups[index].slot = slot
		end
		select("SparkPlayer")
		tryMods({ { { "ExtraSupport", "LIST", { skillId = "SupportPiercePlayer", level = 1 } } }, { { "ExtraSupport", "LIST", { skillId = "SupportRapidCastingPlayerTwo", level = 1 } } }, { { "ExtraSupport", "LIST", { skillId = "SupportRapidCastingPlayer", level = 2 } } }, { { "ExtraSupport", "LIST", { skillId = "BarragePlayer", level = 1 } } }, { { "ExtraSupport", "LIST", { skillId = "NotThere", level = 1 } } } })
		common.configure({ }, function(modList)
			for _, target in ipairs({ "Helmet", "Boots" }) do
				local mod = modLib.createMod("LinkedSupport", "LIST", { targetSlotName = target }, "Case")
				mod.sourceSlot = "Gloves"
				modList:AddMod(mod)
			end
		end)
		groups[1].noSupports = true
		common.calculate()
	end)
	it("supports that grant an attack or a spell", function()
		for id, skill in pairsSortByKey(data.skills) do
			if skill.supportContext then
				for gemId, gem in pairsSortByKey(data.gems) do
					for _, effect in ipairs(gem.additionalGrantedEffects) do
						if effect == skill and gem.grantedEffect.support then
							for _, first in ipairs({ "Spark", "Whirling Assault", "Skeletal Sniper", "Spark 20/0  1\nWhirling Assault" }) do
								newBuild()
								equip("Wrapped Quarterstaff")
								if pcall(paste, first .. " 20/0  1\n" .. gem.name .. " 1/0  1") then
									common.calculate()
								end
							end
							return
						end
					end
				end
			end
		end
	end)
	it("groups that are off, and the skills of a group", function()
		paste("Spark 20/0  1\nFlame Wall 20/0  1\nRapid Casting I 1/0  1")
		paste("Comet 20/0  1")
		paste("Spectre: Lightless Abomination 20/0  1")
		local groups = build.skillsTab.socketGroupList
		for _, index in ipairs({ 1, 2, 5 }) do
			groups[1].mainActiveSkill, groups[1].mainActiveSkillCalcs = index, index
			common.calculate()
		end
		groups[1].enabled, groups[2].enabled = false, false
		common.calculate()
		groups[2].label = "Mine"
		build.mainSocketGroup, build.calcsTab.input.skill_number = 2, 9
		common.calculate()
		for _, group in ipairs(groups) do
			for _, gem in ipairs(group.gemList) do
				gem.enabled = false
			end
		end
		common.calculate()
	end)
	it("skills for each weapon set", function()
		equip("Withered Wand", "Weapon 1")
		equip("Ashen Staff\n50% increased Fire Damage", "Weapon 1 Swap")
		for index, gems in ipairs({ "Spark 20/0  1", "Fireball 20/0  1", "Despair 20/0  1", "skillId:PurityOfFirePlayer Purity of Fire 20/0  1" }) do
			paste(gems)
			local group = build.skillsTab.socketGroupList[#build.skillsTab.socketGroupList]
			group.set1, group.set2 = index % 2 == 1, index % 2 == 0
		end
		for _, id in ipairs({ "SparkPlayer", "FireballPlayer" }) do
			select(id)
			common.calculate()
		end
		tryMods({ { flag("GrenadesUseMainHandMartialWeapon") }, { { "Keystone", "LIST", "Trarthan Ingenuity" } } })
	end)
	it("motes, and too many supports", function()
		paste("Spark 20/0  1\nRapid Casting I 1/0  1\nPierce I 1/0  1\nMultishot I 1/0  1\nRage I 1/0  1\nCombustion 1/0  1\nChain I 1/0  1")
		paste("Leap Slam 20/0  1\nRage I 1/0  1")
		paste("Whirling Assault 20/0  1\nRapid Attacks I 1/0  1\nRage II 1/0  1")
		select("SparkPlayer")
		local lists = { }
		for _, name in ipairs({ "StrengthMoteSkillCount", "DexterityMoteSkillCount", "IntelligenceMoteSkillCount", "RedSupportGems", "GreenSupportGems", "BlueSupportGems" }) do
			table.insert(lists, { { "Damage", "INC", 1, { type = "Multiplier", var = name } } })
		end
		tryMods(lists)
	end)
end)
