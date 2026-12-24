-- Path of Building
--
-- Module: Setup Data
-- Rules of the setup that only differ in names.
--
local data = { }

-- What the Calcs tab can leave out
data.buffModes = {
	UNBUFFED = { },
	BUFFED = { buffs = true },
	COMBAT = { buffs = true, combat = true },
	EFFECTIVE = { buffs = true, combat = true, effective = true },
}

-- Flags for which weapons go together. The items tab needs to know when one of them is gone.
data.weaponFlags = {
	{ name = "giantsBlood", flag = "GiantsBlood" },
	{ name = "instrumentsOfPower", flag = "InstrumentsOfPower" },
	{ name = "lordOfTheWilds", flag = "LordOfTheWilds" },
	{ name = "arcaneArchery", flag = "ArcaneArchery" },
}

-- What can be in the off hand with a weapon for two hands. main, off: kinds of items. flag: from the list above. isCommon: no uniques
data.twoHandedPairs = {
	{ main = { Bow = true }, off = { Quiver = true } },
	{ main = { Bow = true }, off = { Wand = true }, flag = "arcaneArchery" },
	{ main = { Talisman = true }, off = { Sceptre = true }, flag = "lordOfTheWilds", isCommon = true },
	{ main = { Staff = true }, off = { Focus = true }, flag = "instrumentsOfPower" },
	{ main = { ["Two Hand Sword"] = true, ["Two Hand Axe"] = true, ["Two Hand Mace"] = true }, notOff = "Quiver", flag = "giantsBlood" },
}

-- Passives that change what an item does without a modifier for it
data.itemPassives = { necromanticTalisman = 39935 }

-- Slots that need a modifier. match: part of their name
data.lockedSlots = {
	{ match = "^Ring 3$", flag = "AdditionalRingSlot" },
	{ match = "Prospero's Coin", flag = "EnableProsperosCoins" },
}

-- Jewels that make other corrupted jewels stronger. key: in their data
data.corruptedJewelEffects = {
	{ key = "corruptedMagicJewelIncEffect", multiplier = "CorruptedMagicJewelEffect" },
	{ key = "corruptedRareJewelIncEffect", multiplier = "CorruptedRareJewelEffect" },
}

data.rarityCounts = { UNIQUE = "UniqueItem", RELIC = "UniqueItem", RARE = "RareItem", MAGIC = "MagicItem" }
data.resistances = { "Fire", "Cold", "Lightning", "Chaos" }
data.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }
data.attributes = { "Str", "Dex", "Int" }

-- Default attacks are for the slots of each weapon set
data.attackSlots = {
	{ "Weapon 1", "Weapon 2" },
	{ "Weapon 1 Swap", "Weapon 2 Swap" },
	{ "Weapon 1 Set 3", "Weapon 2 Set 3" },
}

-- Settings of a group that are kept for when it comes back
data.groupSettings = { "label", "enabled", "includeInFullDPS", "groupCount", "set1", "set2", "set3", "mainActiveSkill", "mainActiveSkillCalcs" }

-- Colours of supports, with the attribute that each five need. tag: of the gem
data.supportColours = {
	{ color = 1, attribute = "Str", name = "Red", tag = "strength" },
	{ color = 2, attribute = "Dex", name = "Green", tag = "dexterity" },
	{ color = 3, attribute = "Int", name = "Blue", tag = "intelligence" },
}

data.motes = { Str = "StrengthMoteSkillCount", Dex = "DexterityMoteSkillCount", Int = "IntelligenceMoteSkillCount" }

-- Data of a skill that a calculation changes, and that stays when the skill is used again
data.keptSkillData = {
	"manaReservationPercent", "cooldown", "storedUses", "CritChance", "attackTime", "attackSpeedMultiplier", "additionalAttackTime", "soulPreventionDuration", "totemLevel", "damageEffectiveness",
}

return data
