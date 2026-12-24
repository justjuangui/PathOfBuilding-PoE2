-- Path of Building
--
-- Module: Engine Contract
-- Everything a calculation may read from a build, and how each field is handed over.
-- The behaviours are in Isolate.lua. Using a field that is not listed here is an error.
--
-- value: passed as it is. The calculation must not change it.
-- The other behaviours pass a copy, because the calculation writes to it.
return {
	fields = {
		build = {
			data = "value",
			characterLevel = "value",
			mainSocketGroup = "value",
			outputRevision = "value",
			spectreList = "copy",
			beastList = "copy",
			configTab = "section",
			calcsTab = "section",
			partyTab = "section",
			itemsTab = "section",
			skillsTab = "section",
			spec = "spec",
		},
		configTab = {
			input = "copy",
			placeholder = "copy",
			enemyLevel = "value",
			modList = "value",
			enemyModList = "value",
		},
		calcsTab = {
			input = "copy",
			mainEnv = "previousResult",
		},
		partyTab = {
			actor = "value",
			enemyModList = "value",
			enableExportBuffs = "value",
			setBuffExports = "recordBuffExports",
		},
		itemsTab = {
			build = "input",
			items = "items",
			itemSets = "itemSets",
			itemSetOrderList = "value",
			activeItemSetId = "value",
			activeItemSet = "itemSet",
			slots = "slotMap",
			orderedSlots = "slotMap",
			sockets = "slotMap",
			runeSlots = "slotMap",
			lastWeaponFlagState = "value",
			GetWeaponSetCount = "value",
			IsItemValidForSlot = "value",
			ValidateWeaponSlots = "value",
			UpdateSockets = "effectOnly",
			AddItemTooltip = "forward",
		},
		skillsTab = {
			build = "input",
			skillSets = "skillSets",
			activeSkillSetId = "value",
			socketGroupList = "groupList",
			displayGroup = "group",
			FindSkillGem = "value",
			ProcessSocketGroup = "processGroup",
			GetSocketGroupWeaponSet = "value",
			IsSocketGroupInAllWeaponSets = "value",
		},
	},
	-- Fields the calculation leaves on groups and gems that are results, not part of the build.
	-- They stay on the copies, where input.copyOf[object] finds them.
	results = {
		displayEffect = true,
		supportEffect = true,
		displayGemList = true,
		displayLabel = true,
		displaySkillList = true,
		displaySkillListCalcs = true,
		explodeSources = true,
		thornsSources = true,
		usingSkillSet = true,
	},
}
