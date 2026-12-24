-- Path of Building
--
-- Module: Calculate Data
-- Rules of the steps before defence and offence that only differ in names.
--
local data = { }

data.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }

-- What each legacy of Mageblood gives, as { modifier, type, value }
data.legacies = {
	{ name = "LegacyOfAmethyst", mods = { { "ChaosResist", "BASE", 45 } } },
	{ name = "LegacyOfBasalt", mods = { { "Armour", "INC", 150 } } },
	{ name = "LegacyOfBismuth", mods = { { "ElementalResist", "BASE", 45 } } },
	{ name = "LegacyOfDiamond", mods = { { "CritChance", "INC", 75 } } },
	{ name = "LegacyOfGold", mods = { { "LootRarity", "INC", 45 } } },
	{ name = "LegacyOfGranite", mods = { { "Armour", "BASE", 2000 } } },
	{ name = "LegacyOfJade", mods = { { "Evasion", "BASE", 2000 } } },
	{ name = "LegacyOfQuicksilver", mods = { { "MovementSpeed", "INC", 30 } } },
	{ name = "LegacyOfRuby", mods = { { "FireResist", "BASE", 60 }, { "FireResistMax", "BASE", 5 } } },
	{ name = "LegacyOfSapphire", mods = { { "ColdResist", "BASE", 60 }, { "ColdResistMax", "BASE", 5 } } },
	{ name = "LegacyOfSilver", mods = { { "Speed", "INC", 30 }, { "WarcrySpeed", "INC", 30 }, { "TotemPlacementSpeed", "INC", 30 } } },
	{ name = "LegacyOfStibnite", mods = { { "Evasion", "INC", 150 } } },
	{ name = "LegacyOfSulphur", mods = { { "Damage", "INC", 60 } } },
	{ name = "LegacyOfTopaz", mods = { { "LightningResist", "BASE", 60 }, { "LightningResistMax", "BASE", 5 } } },
}

-- What each kind of skeleton in Umbral Well increases, by variant of its gem. flag: what the increase is limited to
data.umbralWell = {
	SkeletalWarrior = { mods = { "Damage" }, flag = "Attack" },
	SkeletalSniper = { mods = { "ProjectileSpeed" } },
	SkeletalCleric = { mods = { "EnergyShieldRecharge" } },
	SkeletalArsonist = { mods = { "AreaOfEffect" } },
	SkeletalStormMage = { mods = { "Damage" }, flag = "Spell" },
	SkeletalFrostMage = { mods = { "EnergyShield" } },
	SkeletalBrute = { mods = { "EnemyHeavyStunBuildup" } },
	SkeletalReaver = { mods = { "Speed", "WarcrySpeed", "TotemPlacementSpeed", "ReloadSpeed" } },
}

-- How many different skills of a kind there are. types: what a skill needs to count
data.skillKinds = {
	{ multiplier = "PersistentMinionTypes", types = { "Minion", "Persistent" } },
	{ multiplier = "PersistentUndeadMinionTypes", types = { "Minion", "Persistent", "CreatesUndeadMinion" } },
	{ multiplier = "AmmoTypes", types = { "CrossbowAmmoSkill" } },
	{ multiplier = "GrenadeTypes", types = { "Grenade" } },
}

-- Equipment whose energy shield can be converted to life
data.armourSlots = { "Helmet", "Gloves", "Boots", "Body Armour", "Weapon 2", "Weapon 3" }

-- Outputs with the bonus against some enemies, which are only there if there is a bonus
data.lootBonuses = {
	{ mod = "LootQuantityNormalEnemies", base = "LootQuantity" },
	{ mod = "LootRarityMagicEnemies", base = "LootRarity" },
}

-- bonus: what each point gives. amount: how much, or constant: which value of data.misc that is
data.attributes = {
	{ id = "Str", support = "Strength", colour = "STRENGTH", bonus = { to = "Life", unless = "NoStrBonusToLife", amount = 2, halvedBy = "HalvesLifeFromStrength" } },
	{ id = "Dex", support = "Dexterity", colour = "DEXTERITY", hasSingle = true, bonus = { to = "Accuracy", unless = "NoDexBonusToAccuracy", constant = "AccuracyPerDexBase", override = "DexAccBonusOverride" } },
	{ id = "Int", support = "Intelligence", colour = "INTELLIGENCE", hasSingle = true, bonus = { to = "Mana", unless = "NoIntBonusToMana", amount = 2 } },
}

data.oneHandedWeapons = { "Axe", "Sword", "Dagger", "Mace", "Claw", "Spear" }
data.wornSlots = { "Helmet", "Body Armour", "Gloves", "Boots" }

-- Conditions from the type of the skill that you use
data.usedSkills = {
	{ type = "Movement", condition = "UsedMovementSkillRecently" },
	{ type = "Vaal", condition = "UsedVaalSkillRecently" },
	{ type = "CanGainGlory", condition = "UsedGlorySkillInPast20Sec" },
	{ type = "Channel", condition = "Channelling" },
}

-- Animals that skills turn you into, by the type of those skills
data.forms = {
	{ type = "Bear", mods = {
		{ "ArmourAppliesToFireDamageTaken", "BASE", 30 }, { "ArmourAppliesToColdDamageTaken", "BASE", 30 }, { "ArmourAppliesToLightningDamageTaken", "BASE", 30 },
		{ "Armour", "BASE", 10, { type = "Multiplier", var = "Level", base = 10 } },
	} },
	{ type = "Wolf", mods = { { "MovementSpeed", "INC", 30 } } },
	{ type = "Wyvern", mods = { { "EnergyShieldRechargeFaster", "INC", 50 }, { "StunThreshold", "INC", 50 }, { "AilmentThreshold", "INC", 50 } } },
}

-- flag: another modifier that allows it
data.alternateAilments = { { name = "Scorch", flag = "IgniteCanScorch" }, { name = "Brittle" }, { name = "Sap" } }

-- scales: with the effect of shrines
data.shrines = {
	{ flag = "LesserMassiveShrine", source = "Lesser Massive Shrine", mods = { { "Life", "INC", 20, scales = true }, { "AreaOfEffect", "INC", 20, scales = true } } },
	{ flag = "LesserBrutalShrine", source = "Lesser Brutal Shrine", mods = { { "Damage", "INC", 20, scales = true }, { "EnemyStunDuration", "INC", 20, scales = true }, { "EnemyKnockbackChance", "INC", 100 } } },
	{ flag = "DiamondShrine", source = "Diamond Shrine", mods = { { "CritChance", "OVERRIDE", 100 } } },
	{ flag = "MassiveShrine", source = "Massive Shrine", mods = { { "Life", "INC", 40, scales = true }, { "AreaOfEffect", "INC", 40, scales = true } } },
	{ flag = "Gigantic", source = "Gigantic", mods = { { "Life", "MORE", 20 }, { "Damage", "MORE", 20 } } },
}

-- Buffs that aren't from a skill. effect: another modifier for how strong it is. isFixed: nothing makes it stronger.
-- mods: scales: with the effect of the buff, rounded unless isExact, and then multiplied with times. flag: what it is limited to
-- perCharge: which value of data.gameConstants it is for each charge that a flask used. flask: its slot. override: how many it used, if not all
data.miscBuffs = {
	-- The description says "and similar stats", so it may apply to more than this
	{ flag = "Onslaught", source = "Onslaught", effect = "OnslaughtEffect", mods = {
		{ "Speed", "INC", 10, scales = true, times = 2, flag = "Attack" }, { "Speed", "INC", 10, scales = true, times = 2, flag = "Cast" },
		{ "WarcrySpeed", "INC", 10, scales = true, times = 2 }, { "MovementSpeed", "INC", 10, scales = true },
	} },
	{ flag = "Fanaticism", source = "Fanaticism", isForSelfCast = true, mods = {
		{ "Speed", "MORE", 75, scales = true, flag = "Cast" }, { "Cost", "INC", 75, scales = true, times = -1, flag = "Cast" }, { "AreaOfEffect", "INC", 75, scales = true, flag = "Cast" },
	} },
	-- A multiplier, because modifiers to its magnitude can depend on mana, which isn't known yet
	{ flag = "UnholyMight", source = "Unholy Might", mods = {
		{ "Multiplier:UnholyMightMagnitude", "BASE", 100 }, { "DamageGainAsChaos", "BASE", 0.3, scales = true, isExact = true, tag = { type = "Multiplier", var = "UnholyMightMagnitude" } },
	} },
	{ flag = "Mysticism", source = "Mysticism", effect = "MysticismEffect", mods = { { "Damage", "MORE", 15, scales = true, flag = "Spell" }, { "SpellCostESInsteadOfMana", "FLAG", true } } },
	{ flag = "ChaoticMight", source = "Chaotic Might", mods = { { "PhysicalDamageGainAsChaos", "BASE", 30, scales = true } } },
	{ flag = "Bloodwell", source = "Bloodwell", mods = { { "DamageGainAsPhysical", "BASE", scales = true, perCharge = "BloodwellMagnitudePerChargesMultiplier", flask = "ManaFlask2", override = "BloodwellChargesConsumed" } } },
	{ flag = "Adrenaline", source = "Adrenaline", mods = {
		{ "Damage", "INC", 100, scales = true }, { "Speed", "INC", 25, scales = true, flag = "Attack" }, { "Speed", "INC", 25, scales = true, flag = "Cast" },
		{ "MovementSpeed", "INC", 25, scales = true }, { "PhysicalDamageReduction", "BASE", 10, scales = true },
	} },
	{ flag = "Convergence", source = "Convergence", mods = { { "ElementalDamage", "MORE", 30, scales = true } } },
	{ flag = "HerEmbrace", source = "Her Embrace", condition = "HerEmbrace", isFixed = true, mods = {
		{ "AvoidStun", "BASE", 100 }, { "PhysicalDamageGainAsFire", "BASE", 123, flag = "Sword" }, { "AvoidFreeze", "BASE", 100 }, { "AvoidChill", "BASE", 100 }, { "AvoidIgnite", "BASE", 100 },
		{ "Speed", "INC", 20, flag = "Attack" }, { "Speed", "INC", 20, flag = "Cast" }, { "MovementSpeed", "INC", 20 },
	} },
}

data.unravelling = {
	{ flag = "ChaosCanFreeze", condition = "ColdUnravel" },
	{ flag = "ChaosCanIgnite", condition = "FireUnravel" },
	{ flag = "ChaosCanShock", condition = "LightningUnravel" },
}

-- What the enemy can be covered in, for up to 20% more damage taken
data.covers = {
	{ mod = "CoveredInAshEffect", to = "FireDamageTaken", source = "Covered in Ash" },
	{ mod = "CoveredInFrostEffect", to = "ColdDamageTaken", source = "Covered in Frost" },
}

data.presences = {
	{ flag = "HasMalediction", source = "Malediction", mods = { { "DamageTaken", "INC", 10 }, { "Damage", "INC", -10 } } },
	{ flag = "HasMaddeningPresence", source = "Maddening Presence", mods = { { "ActionSpeed", "INC", -10 }, { "Damage", "INC", -10 } } },
	{ flag = "HasShapersPresence", source = "Shapers Presence", mods = { { "BuffExpireFaster", "MORE", -20 } } },
}

data.charges = {
	-- replacedBy: the charges that they can be converted to. maximumFrom: the charge whose maximum can count for this one as well
	-- party: modifier of party members that shares their maximum. isNeverNegative: also when something else decides the maximum
	main = {
		{ name = "Power", replacedBy = "Absorption", extraConsumable = "Multiplier:ExtraConsumablePowerCharges" },
		{ name = "Frenzy", replacedBy = "Affliction", maximumFrom = "Power" },
		{ name = "Endurance", replacedBy = "Brutal", maximumFrom = "Frenzy", party = "PartyMemberMaximumEnduranceChargesEqualToYours", isNeverNegative = true },
	},
	simpleLimits = { "SiphoningCharges", "ChallengerCharges", "BlitzCharges", "InspirationCharges", "CrabBarriers", "BloodCharges", "SpiritCharges" },
	-- All of them once they are turned on. amount: how many, for those without a maximum
	optional = {
		{ name = "SiphoningCharges", flag = "UseSiphoningCharges" },
		{ name = "ChallengerCharges", flag = "UseChallengerCharges" },
		{ name = "BlitzCharges", flag = "UseBlitzCharges" },
		{ name = "InspirationCharges", isForPlayer = true },
		{ name = "GhostShrouds", flag = "UseGhostShrouds", amount = 3 },
	},
	-- Up to their maximum. default: how many without a configuration, if not all
	limited = { { name = "BloodCharges" }, { name = "SpiritCharges", default = 0 }, { name = "CrabBarriers" } },
	-- By output, for modifiers that count them
	multipliers = {
		PowerCharges = "PowerCharge", PowerChargesMax = "PowerChargeMax", RemovablePowerCharges = "RemovablePowerCharge", FrenzyCharges = "FrenzyCharge", RemovableFrenzyCharges = "RemovableFrenzyCharge",
		EnduranceCharges = "EnduranceCharge", RemovableEnduranceCharges = "RemovableEnduranceCharge", TotalCharges = "TotalCharges", RemovableTotalCharges = "RemovableTotalCharges",
		SiphoningCharges = "SiphoningCharge", ChallengerCharges = "ChallengerCharge", BlitzCharges = "BlitzCharge", InspirationCharges = "InspirationCharge", GhostShrouds = "GhostShroud", CrabBarriers = "CrabBarrier",
		BrutalCharges = "BrutalCharge", AbsorptionCharges = "AbsorptionCharge", AfflictionCharges = "AfflictionCharge", BloodCharges = "BloodCharge", SpiritCharges = "SpiritCharge",
	},
}

data.minion = {
	-- key: in the data of the minion. companion: the same for beasts that you tamed
	resistances = {
		{ name = "FireResist", key = "fireResist", companion = "companionFireResist" },
		{ name = "ColdResist", key = "coldResist", companion = "companionColdResist" },
		{ name = "LightningResist", key = "lightningResist", companion = "companionLightningResist" },
		{ name = "ChaosResist", key = "chaosResist", companion = "companionChaosResist" },
	},
	-- Attributes that you share with your minions. part: how much of it
	attributes = {
		{ flag = "StrengthAddedToMinions", attribute = "Str", source = "Player" },
		{ flag = "StrengthAddedToCompanions", attribute = "Str", source = "Sturdy Ally", companions = true },
		{ flag = "HalfStrengthAddedToMinions", attribute = "Str", source = "Player", part = 0.5 },
		{ flag = "DexterityAddedToMinions", attribute = "Dex", source = "Dead can Dance" },
		{ flag = "DexterityAddedToCompanions", attribute = "Dex", source = "Tandem Assault", companions = true },
	},
}

-- Multipliers for requirements, by what has them
data.requirements = {
	{ of = "Item", mods = { "GlobalAttributeRequirements", "GlobalItemAttributeRequirements" } },
	{ of = "Gem", mods = { "GlobalAttributeRequirements", "GlobalGemAttributeRequirements" } },
	{ of = "Weapon", mods = { "GlobalAttributeRequirements", "GlobalItemAttributeRequirements", "GlobalWeaponAttributeRequirements" } },
}

-- Life and mana that flasks restore. guard: a flask can also give guard for part of it
-- withoutEffect: the condition instead, for a flask that can be used but restores none of it
data.flaskPools = {
	{ id = "life", name = "Life", unless = "CannotRecoverLifeOutsideLeech" },
	{ id = "mana", name = "Mana", withoutEffect = "UsedManaFlaskInPast8Sec" },
}

-- Modifiers of an aura that also apply to your totems, besides resistances
data.totemAuraMods = { EnergyShield = true, Armour = true, Evasion = true }
-- Modifiers of extra auras that don't
data.notForTotems = { Speed = true, CritMultiplier = true, CritChance = true }

-- Chill and shock on the enemy
data.enemyAilments = {
	{ id = "Chill", condition = "Chilled" },
	{ id = "Shock", condition = "Shocked" },
}

-- hit: Elemental Equilibrium keeps exposure away from an enemy with this condition
data.exposures = {
	{ element = "Fire", hit = "Condition:HitByFireDamage" },
	{ element = "Cold", hit = "Condition:HitByColdDamage" },
	{ element = "Lightning", hit = "Condition:HitByLightningDamage" },
}

-- Where the level and quality of a gem come from. source: as the breakdown calls it
data.gemStats = {
	{
		output = "GemLevel", has = "level", unit = "level", base = "GemLevel", minimum = 1, inherits = true,
		parts = { { mod = "GemSupportLevel", source = "support" }, { mod = "GemGlobalLevel", source = "items" }, { mod = "GemCorruptionLevel", source = "corruption", canLower = true } },
	},
	{
		output = "GemQuality", has = "quality", unit = "quality", base = "GemQuality",
		parts = { { mod = "GemSupportQuality", source = "supports" }, { mod = "GemGlobalQuality", source = "global modifiers" } },
	},
}

return data
