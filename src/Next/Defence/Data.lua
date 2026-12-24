-- Path of Building
--
-- Module: Defence Data
-- What the defence steps apply to, and the rules that only differ in which modifiers they connect.
--
local data = { }

data.armourSlots = { "Helmet", "Gloves", "Boots", "Body Armour", "Weapon 2", "Weapon 3" }
data.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }
data.resistances = { "Fire", "Cold", "Lightning", "Chaos" }
data.isElemental = { Fire = true, Cold = true, Lightning = true }

-- Defences found on armour.
-- doubledBy: groups of flags that each double what the body armour has, when all of the group is present
-- mods: what scales it, for the breakdown. slotMod: ending of a modifier that only scales one slot
-- partlyToWard: the body armour's value can be converted to Ward
data.gearDefences = {
	{ name = "Ward", doubledBy = { { "DoubleBodyArmourDefence" } }, mods = { "Ward", "Defences" } },
	{ name = "EnergyShield", doubledBy = { { "DoubleBodyArmourDefence" } }, mods = { "EnergyShield", "Defences" }, slotMod = "ESAndArmour" },
	{ name = "Armour", doubledBy = { { "DoubleBodyArmourDefence" }, { "Unbreakable" } }, mods = { "Armour", "ArmourAndEvasion", "Defences" }, slotMod = "ESAndArmour", partlyToWard = true },
	{ name = "Evasion", doubledBy = { { "DoubleBodyArmourDefence" }, { "Unbreakable", "IronReflexes" } }, mods = { "Evasion", "ArmourAndEvasion", "Defences" }, partlyToWard = true },
}

-- Everything that can be converted to or gained as something else, in the order the game converts it
data.convertedResources = {
	{ name = "Armour", mods = { "Armour", "ArmourAndEvasion", "Defences" }, isDefence = true },
	{ name = "Evasion", mods = { "Evasion", "ArmourAndEvasion", "Defences" }, isDefence = true },
	{ name = "EnergyShield", mods = { "EnergyShield", "Defences" }, isDefence = true },
	{ name = "Life", mods = { "Life" } },
	{ name = "Mana", mods = { "Mana" } },
	{ name = "Ward", mods = { "Ward", "Defences" }, increasedByEnergyShield = "EnergyShieldToWard", isDefence = true },
}

-- With the flag, increases to one thing also apply to another. The order matters, since a rule can feed the next one.
-- multiplier: modifier with the percentage of the increase that applies
data.increasesAlsoApply = {
	{ flag = "ArmourAppliesToEnergyShieldRecharge", from = { "Armour", "ArmourAndEvasion", "Defences" }, to = "EnergyShieldRecharge", multiplier = "ImprovedArmourAppliesToEnergyShieldRecharge" },
	{ flag = "MovementSpeedAppliesToEnergyShieldRecharge", from = { "MovementSpeed" }, to = "EnergyShieldRecharge" },
	{ flag = "ManaRegenAppliesToEnergyShieldRecharge", from = { "ManaRegen" }, to = "EnergyShieldRecharge" },
	{ flag = "LifeRegenAppliesToManaRegen", from = { "LifeRegen" }, to = "ManaRegen" },
}

-- With the flag, something is increased by a resistance
data.increasedByResistance = {
	{ flag = "EnergyShieldIncreasedByOvercappedColdRes", to = "EnergyShield", output = "ColdResistOverCap" },
	{ flag = "EnergyShieldIncreasedByUncappedColdRes", to = "EnergyShield", output = "ColdResistTotal" },
	{ flag = "ArmourIncreasedByUncappedFireRes", to = "Armour", output = "FireResistTotal" },
	{ flag = "ArmourIncreasedByOvercappedFireRes", to = "Armour", output = "FireResistOverCap" },
	{ flag = "EvasionRatingIncreasedByUncappedColdRes", to = "Evasion", output = "ColdResistTotal" },
	{ flag = "EvasionRatingIncreasedByUncappedLightningRes", to = "Evasion", output = "LightningResistTotal" },
	{ flag = "EvasionRatingIncreasedByOvercappedColdRes", to = "Evasion", output = "ColdResistOverCap" },
	{ flag = "EvasionRatingIncreasedByOvercappedLightningRes", to = "Evasion", output = "LightningResistOverCap" },
	{ flag = "AilmentThresholdIncreasedByUncappedChaosRes", to = "AilmentThreshold", output = "ChaosResistTotal" },
}

data.blockTypes = { "BlockChance", "ProjectileBlockChance", "SpellBlockChance", "SpellProjectileBlockChance" }

data.evadeTypes = {
	{ name = "Melee", label = "melee", mods = { "EvadeChance", "MeleeEvadeChance" } },
	{ name = "Projectile", label = "projectile", mods = { "EvadeChance", "ProjectileEvadeChance" } },
	{ name = "Spell", label = "spell", mods = { "EvadeChance", "SpellEvadeChance" } },
	{ name = "SpellProjectile", label = "spell projectile", mods = { "EvadeChance", "ProjectileEvadeChance", "SpellProjectileEvadeChance" } },
}

-- In this order, because regeneration can only be moved to a resource further down
data.regeneratedResources = {
	{ name = "Mana", label = "Mana" },
	{ name = "Life", label = "Life" },
	{ name = "EnergyShield", label = "Energy Shield" },
	{ name = "Rage", label = "Rage" },
	{ name = "Ward", label = "Ward" },
}

data.recoupedResources = { "Life", "Mana", "EnergyShield" }

-- Outputs that are the sum of the modifier with the same name.
-- needsLifeRecovery: zero while Life can only be recovered with leech
data.recoveryOnDefence = {
	{ name = "LifeOnBlock", needsLifeRecovery = true },
	{ name = "LifeOnSuppress", needsLifeRecovery = true },
	{ name = "ManaOnBlock" },
	{ name = "WardOnBlock" },
	{ name = "EnergyShieldOnBlock" },
	{ name = "EnergyShieldOnSpellBlock" },
	{ name = "EnergyShieldOnSuppress" },
}

-- Outputs that are whether a flag is present
data.immunities = {
	{ output = "CorruptedBloodImmunity", flag = "CorruptedBloodImmune" },
	{ output = "MaimImmunity", flag = "MaimImmune" },
	{ output = "HinderImmunity", flag = "HinderImmune" },
	{ output = "KnockbackImmunity", flag = "KnockbackImmune" },
}

-- Chances to avoid something, up to 100%. The flag makes it certain.
data.avoidances = {
	{ output = "BlindAvoidChance", mod = "AvoidBlind", flag = "BlindImmune" },
	{ output = "ImpaleAvoidChance", mod = "AvoidImpale", flag = "ImpaleImmune" },
}

-- Effects on self as a percentage. Only curses can't go below zero.
data.effectsOnSelf = {
	{ name = "CurseEffectOnSelf", min = 0 },
	{ name = "ExposureEffectOnSelf" },
	{ name = "WitherEffectOnSelf" },
}

return data
