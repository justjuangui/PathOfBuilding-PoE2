-- Path of Building
--
-- Module: Oracle Scenarios
-- Reference builds, described as data and created the way a user would create them.
--
-- passives: notables to allocate, by name. The path to each one is allocated too.
-- swapItem: weapon for the second set. weaponSet: the only set a skill can be used with.
-- expect: outputs that must be above zero, so that a broken scenario can't pass by comparing nothing.
return {
	{
		name = "Spark Sorceress",
		class = "Sorceress", level = 70,
		passives = { "Pure Energy", "Raw Power", "Practiced Signs" },
		skills = {
			{ gems = "Spark 20/0  1\nMultishot I 1/0  1" },
			{ gems = "Flame Wall 15/0  1" },
			{ gems = "Elemental Weakness 15/0  1" },
		},
		expect = { "TotalDPS", "Life", "TotalEHP" },
	},
	{
		name = "Quarterstaff Monk",
		class = "Monk", level = 60,
		passives = { "Step Like Mist", "Flow Like Water", "Crashing Wave" },
		items = { "Test Staff\nWrapped Quarterstaff\nAdds 20 to 40 Lightning Damage\n25% increased Attack Speed" },
		skills = {
			{ gems = "Falling Thunder 15/0  1" },
			{ gems = "Killing Palm 15/0  1\nLightning Attunement 1/0  1" },
		},
		expect = { "TotalDPS", "MainHand.CritChance", "Life" },
	},
	{
		name = "Skeletal Sniper Witch",
		class = "Witch", level = 65,
		passives = { "Living Death", "Power of the Dead" },
		skills = {
			{ gems = "Skeletal Sniper 20/0  1" },
			{ gems = "Soul Offering 15/0  1" },
		},
		expect = { "Minion.TotalDPS", "Minion.Life", "Life" },
	},
	{
		name = "Essence Drain Full DPS",
		class = "Witch", level = 75,
		passives = { "Raw Destruction", "Open Mind" },
		skills = {
			{ gems = "Essence Drain 20/0  1", includeInFullDPS = true },
			{ gems = "Contagion 20/0  1", includeInFullDPS = true },
			{ gems = "Fireball 20/0  1", includeInFullDPS = true },
			{ gems = "Withering Presence 15/0  1" },
		},
		expect = { "FullDPS", "TotalDPS" },
	},
	{
		name = "Armoured Warrior",
		class = "Warrior", level = 80,
		passives = { "Brutal", "Sturdy Metal", "Defender's Resolve" },
		items = {
			"Test Mace\nWooden Club\nAdds 30 to 60 Physical Damage\n+5% to Critical Hit Chance",
			"Test Plate\nRusted Cuirass\n150% increased Armour\n+100 to maximum Life\n+40% to Fire Resistance",
		},
		skills = {
			{ gems = "Leap Slam 20/0  1\nRage I 1/0  1" },
			{ gems = "War Banner 20/0  1" },
		},
		config = { customMods = "10% of Physical Damage taken as Fire Damage\nRegenerate 50 Life per second" },
		expect = { "TotalDPS", "Armour", "LifeRegenRecovery" },
	},
	{
		name = "Cast on Critical Comet",
		class = "Sorceress", level = 85,
		passives = { "Raw Power", "Mana Blessing" },
		skills = {
			{ gems = "Cast on Critical 20/0  1\nComet 20/0  1", mainActiveSkill = 2 },
			{ gems = "Spark 20/0  1" },
		},
		config = { customMods = "+50% to Critical Hit Chance" },
		expect = { "SkillTriggerRate", "TotalDPS" },
	},
	{
		name = "Infernal Cry Warrior",
		class = "Warrior", level = 60,
		passives = { "Relentless" },
		items = { "Test Mace\nWooden Club\nAdds 30 to 60 Physical Damage" },
		skills = {
			{ gems = "Infernal Cry 15/0  1" },
			{ gems = "Leap Slam 15/0  1" },
		},
		expect = { "Cooldown", "Duration" },
	},
	{
		name = "Two Weapon Sets",
		class = "Sorceress", level = 75,
		passives = { "Raw Power" },
		items = { "Test Wand\nWithered Wand\n60% increased Spell Damage\n+20 to Intelligence" },
		swapItem = "Test Staff\nAshen Staff\n120% increased Fire Damage\n+60 to maximum Mana",
		skills = {
			{ gems = "Spark 20/0  1", weaponSet = 1, includeInFullDPS = true },
			{ gems = "Fireball 20/0  1", weaponSet = 2, includeInFullDPS = true },
			{ gems = "Flame Wall 15/0  1", weaponSet = 2 },
		},
		expect = { "TotalDPS", "FullDPS" },
	},
	{
		-- What a passive can do besides its own modifiers, for the comparison of the heat map
		name = "Radius Jewel and Curse of the Other Set",
		class = "Sorceress", level = 75,
		passives = { "Raw Power" },
		jewels = { "Rarity: RARE\nLost\nTime-Lost Sapphire\nRadius: Large\nSmall Passive Skills in Radius also grant 5% increased Cold Damage\nNotable Passive Skills in Radius also grant 7% increased Damage" },
		items = { "Test Wand\nWithered Wand\n60% increased Spell Damage\n+20 to Intelligence" },
		swapItem = "Test Staff\nAshen Staff\n120% increased Fire Damage\n+60 to maximum Mana",
		skills = {
			{ gems = "Spark 20/0  1", weaponSet = 1, includeInFullDPS = true },
			{ gems = "Elemental Weakness 20/0  1", weaponSet = 2 },
			{ gems = "Fireball 20/0  1", weaponSet = 2, includeInFullDPS = true },
		},
		config = { customMods = "Primal Aegis can take 100 Elemental Damage per Allocated Notable Passive Skill\n10% increased Damage" },
		expect = { "TotalDPS", "FullDPS" },
	},
}
