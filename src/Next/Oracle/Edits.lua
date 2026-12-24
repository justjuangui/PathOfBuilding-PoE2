-- Path of Building
--
-- Module: Oracle Edits
-- Edits after which the engine has to change the build itself, such as adding a socket group for a skill
-- granted by an item. The actions are in Builds.lua.
--
-- expect: pattern the saved build must contain, so that an edit that did nothing can't pass.
local caster = { class = "Witch", level = 65, skills = { { gems = "Spark 15/0  1" } } }
local warrior = { class = "Warrior", level = 80, skills = { { gems = "Leap Slam 15/0  1" } } }
local sceptre = "Test Sceptre\nRattling Sceptre\nImplicits: 1\nGrants Skill: Level 10 Skeletal Warrior Minion"
local mace, sword = "Test Mace\nWooden Club", "Test Dagger\nGlass Shank"
local function gem(skillId, level)
	return { skillId = skillId, level = level }
end
local maceStrike, fireSupport = gem("Melee1HMacePlayer"), gem("SupportBrutalityPlayer")
local ofItem = "^Item:"
local buckler = "Test Buckler\nLeather Buckler"
return {
	{
		name = "Equip an item that grants a skill",
		scenario = caster,
		steps = { { equip = sceptre } },
		expect = 'source="Item:',
	},
	{
		name = "Remove and restore a customised granted skill",
		scenario = caster,
		steps = { { equip = sceptre }, { includeGrantedSkill = "Skeletal Warrior" }, { unequip = "Weapon 1" }, { equip = sceptre } },
	},
	{
		name = "Unequip the weapon behind a default attack",
		scenario = warrior,
		steps = { { equip = "Test Mace\nWooden Club" }, { unequip = "Weapon 1" } },
	},
	{
		name = "Lose Giant's Blood with a two hander and shield",
		scenario = warrior,
		steps = {
			{ allocateKeystone = "Giant's Blood" },
			{ equip = "Test Maul\nFelled Greatclub" },
			{ equipOffHand = "Test Shield\nSplintered Tower Shield" },
			{ deallocate = "Giant's Blood" },
		},
	},
	{
		name = "Allocate jewel sockets from an item",
		scenario = caster,
		steps = { { equip = "Test Amulet\nStellar Amulet\nAllocates 2 Sinister Jewel sockets" }, { unequip = "Amulet" } },
	},
	{
		name = "Exceed a jewel limit",
		scenario = caster,
		steps = {
			{ socketJewel = "Rarity: Unique\nLimited Jewel\nRuby\nLimited to: 1\n10% increased Fire Damage" },
			{ socketJewel = "Rarity: Unique\nLimited Jewel\nRuby\nLimited to: 1\n10% increased Fire Damage" },
		},
	},
	{
		name = "Skills of an item that was saved before",
		scenario = caster,
		steps = { { group = { gemList = { gem("SummonSkeletalWarriorsPlayer", 10), fireSupport }, label = "Mine" } }, { equip = sceptre } },
	},
	{
		name = "Skills of an item that was saved with another level",
		scenario = caster,
		steps = { { group = { gemList = { gem("SummonSkeletalWarriorsPlayer", 3) } } }, { equip = sceptre } },
	},
	{
		name = "Default attack that was saved without a source",
		scenario = warrior,
		steps = { { group = { gemList = { maceStrike, fireSupport }, includeInFullDPS = true } }, { equip = mace } },
	},
	{
		name = "Default attack that was saved for one weapon set",
		scenario = warrior,
		steps = { { group = { gemList = { maceStrike }, set1 = false } }, { equip = mace }, { equipSwap = mace } },
	},
	{
		name = "Supports that were saved in a group for the slot",
		scenario = warrior,
		steps = { { group = { gemList = { fireSupport, gem("SupportRagePlayer") }, slot = "Weapon 1" } }, { group = { gemList = { fireSupport }, slot = "Weapon 1" } }, { equip = mace } },
	},
	{
		name = "Supports for the skill of an item in a group for the slot",
		scenario = caster,
		steps = { { group = { gemList = { fireSupport }, slot = "Weapon 1" } }, { equip = sceptre } },
	},
	{
		name = "Lose and restore a default attack with supports",
		scenario = warrior,
		steps = { { equip = mace }, { addSupport = { source = "Default Attack", skillId = "SupportBrutalityPlayer", name = "Brutality I" } }, { changeGroup = { source = "Default Attack", isMain = true, isDisplayed = true } }, { unequip = "Weapon 1" }, { equip = sword }, { equip = mace } },
	},
	{
		name = "Every setting of a granted group",
		scenario = caster,
		steps = { { equip = sceptre }, { changeGroup = { source = ofItem, fields = { label = "Mine", groupCount = 3, set2 = false, mainActiveSkill = 2, mainActiveSkillCalcs = 2, enabled = false } } }, { unequip = "Weapon 1" }, { equip = sceptre } },
	},
	{
		name = "A granted group with only another weapon set",
		scenario = caster,
		steps = { { equip = sceptre }, { equip = "Test Ring\nIron Ring\nGrants Skill: Level 9 Despair" }, { changeGroup = { source = ofItem, fields = { set2 = false } } }, { changeGroup = { skillId = "DespairPlayer", fields = { set1 = false } } }, { unequip = "Ring 1" }, { unequip = "Weapon 1" } },
	},
	{
		name = "A granted group with only another skill selected",
		scenario = caster,
		steps = { { equip = sceptre }, { changeGroup = { source = ofItem, fields = { mainActiveSkill = 2 } } }, { unequip = "Weapon 1" }, { equip = sceptre }, { changeGroup = { source = ofItem, fields = { mainActiveSkill = 1, mainActiveSkillCalcs = 2 } } }, { unequip = "Weapon 1" } },
	},
	{
		name = "Dual wielding with a default attack for both hands",
		scenario = warrior,
		steps = { { equip = mace }, { equipOffHand = mace }, { unequip = "Weapon 2" }, { equipOffHand = "Test Shield\nSplintered Tower Shield" } },
	},
	{
		name = "Default attacks that were saved by item",
		scenario = warrior,
		steps = { { equip = mace }, { equipOffHand = "Test Buckler\nLeather Buckler" }, { group = { gemList = { gem("ParrySwordTwoHandPlayer"), fireSupport }, source = "Item:2:Test Buckler, Leather Buckler", slot = "Weapon 2" } }, { group = { gemList = { gem("Melee1HMacePlayer") }, source = "Item:1:Test Mace, Wooden Club", slot = "Weapon 1", label = "Old" } } },
	},
	{
		name = "Two groups for one skill, both customised",
		scenario = warrior,
		steps = { { equipOffHand = buckler }, { changeGroup = { source = "Default Attack", isMain = true, isDisplayed = true, fields = { label = "New" } } }, { addSupport = { source = "Default Attack", skillId = "SupportRapidAttacksPlayer", name = "Rapid Attacks I" } }, { group = { gemList = { gem("ParrySwordTwoHandPlayer"), fireSupport }, source = "Item:1:Test Buckler, Leather Buckler", slot = "Weapon 2", label = "Old" } } },
	},
	{
		name = "Explosions",
		scenario = warrior,
		steps = { { equip = "Test Gloves\nTorn Gloves\nEnemies you kill have a 10% chance to explode, dealing a tenth of their maximum Life as Physical Damage" }, { equip = "Test Boots\nStraw Sandals\nEnemies you kill have a 10% chance to explode, dealing a tenth of their maximum Life as Fire Damage" }, { unequip = "Gloves" }, { unequip = "Boots" } },
	},
	{
		name = "Explosions that stay",
		scenario = warrior,
		steps = { { equip = "Test Boots\nStraw Sandals\nEnemies you kill have a 10% chance to explode, dealing a tenth of their maximum Life as Fire Damage" }, { equip = "Test Gloves\nTorn Gloves\nEnemies you kill have a 10% chance to explode, dealing a tenth of their maximum Life as Physical Damage" } },
		expect = 'source="Explode"',
	},
	{
		name = "Default attack that has the support of the old group already",
		scenario = warrior,
		steps = { { equipOffHand = buckler }, { addSupport = { source = "Default Attack", skillId = fireSupport.skillId, name = "Brutality I" } }, { group = { gemList = { gem("ParrySwordTwoHandPlayer"), fireSupport }, source = "Item:1:Test Buckler, Leather Buckler", slot = "Weapon 2" } } },
	},
	{
		name = "Thorns",
		scenario = warrior,
		steps = { { configure = { customMods = "5 to 10 Physical Thorns damage" } }, { configure = { customMods = "" } }, { equip = "Test Plate\nRusted Cuirass\n5 to 10 Physical Thorns damage" }, { unequip = "Body Armour" } },
	},
	{
		name = "A main group that a weapon of the other set grants",
		scenario = { class = "Warrior", level = 80, skills = { { gems = "Leap Slam 15/0  1", weaponSet = 1 } } },
		steps = { { equipSwap = mace }, { changeGroup = { skillId = "Melee1HMacePlayer", isMain = true } }, { unequip = "Weapon 1 Swap" } },
	},
}
