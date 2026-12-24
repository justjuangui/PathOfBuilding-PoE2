-- Path of Building
--
-- Module: EHP Data
-- How the type of damage that is selected in the configuration changes what an enemy hit does.
--
local data = { }

data.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }
data.isElemental = { Fire = true, Cold = true, Lightning = true }
data.hitSources = { "Attack", "Spell" }

-- attack, spell: share of the hits that are attacks or spells
-- projectile: share of the hits that are projectiles
-- block: output with the chance to block them. dodgeLabel: how the breakdown shows the chance to dodge them
-- flat: modifiers that add to the damage of a hit, with the share of hits they apply to. %s is the damage type.
-- Types that are not listed, such as Untyped, are neither attacks nor spells.
data.hitCategories = {
	Melee = {
		attack = 1, spell = 0, projectile = 0, block = "EffectiveBlockChance", dodgeLabel = "x %.2f",
		flat = { { share = 1, mods = { "DamageTakenFromAttacks", "%sDamageTakenFromAttacks", "%sDamageTakenFromMeleeAttacks" } } },
	},
	Projectile = {
		attack = 1, spell = 0, projectile = 1, block = "EffectiveProjectileBlockChance", dodgeLabel = "x %.2f",
		flat = { { share = 1, mods = { "DamageTakenFromAttacks", "%sDamageTakenFromAttacks", "%sDamageTakenFromProjectileAttacks" } } },
	},
	Spell = {
		attack = 0, spell = 1, projectile = 0, block = "EffectiveSpellBlockChance", dodgeLabel = "%.2f",
		flat = { { share = 1, mods = { "DamageTakenFromSpells", "%sDamageTakenFromSpells", "%sDamageTakenFromSpellProjectiles" } } },
	},
	SpellProjectile = {
		attack = 0, spell = 1, projectile = 1, block = "EffectiveSpellProjectileBlockChance", dodgeLabel = "%.2f",
		flat = { { share = 1, mods = { "DamageTakenFromSpells", "%sDamageTakenFromSpells", "%sDamageTakenFromSpellProjectiles" } } },
	},
	Average = {
		attack = 0.5, spell = 0.5, projectile = 0.5, block = "EffectiveAverageBlockChance", dodgeLabel = "x%.2f",
		flat = {
			{ share = 1 / 2, mods = { "DamageTakenFromAttacks", "%sDamageTakenFromAttacks" } },
			{ share = 1 / 4, mods = { "%sDamageTakenFromProjectileAttacks" } },
			{ share = 1 / 2, mods = { "DamageTakenFromSpells", "%sDamageTakenFromSpells" } },
			{ share = 1 / 4, mods = { "DamageTakenFromSpellProjectiles", "%sDamageTakenFromSpellProjectiles" } },
		},
	},
}
data.otherCategory = { attack = 0, spell = 0, projectile = 0, block = "EffectiveBlockChance", dodgeLabel = "x %.2f", flat = { } }

-- What stun threshold is based on in place of Life. percent: modifier with how much of it counts
data.stunThresholds = {
	{ flag = "StunThresholdBasedOnEnergyShieldInsteadOfLife", output = "EnergyShield", percent = "StunThresholdEnergyShieldPercent", label = "Energy Shield" },
	{ flag = "StunThresholdBasedOnManaInsteadOfLife", output = "Mana", percent = "StunThresholdManaPercent", label = "Mana" },
}

-- Allies that take part of the damage first. life: output with what they can take
data.allies = {
	{ output = "SpectreAllyDamageMitigation", mod = "TakenFromSpectresBeforeYou", life = "TotalSpectreLife", canOverride = true, lifeList = "spectreLifeList" },
	{ output = "TotemAllyDamageMitigation", mod = "TakenFromTotemsBeforeYou", life = "TotalTotemLife" },
	{ output = "VaalRejuvenationTotemAllyDamageMitigation", mod = "takenFromVaalRejuvenationTotemsBeforeYou", life = "TotalVaalRejuvenationTotemLife", addedTo = "TotemAllyDamageMitigation" },
	{ output = "RadianceSentinelAllyDamageMitigation", mod = "takenFromRadianceSentinelBeforeYou", life = "TotalRadianceSentinelLife" },
}

-- Everything that takes a share of the damage before you do. The last one takes its share first. The order is not confirmed in the game:
-- it is the one that the maximum hit in CalcDefence implies. life: what it can take, mitigation: the share in percent.
-- canTakeAll: works when the share is 100%. The others divide by zero then in CalcDefence, which is kept.
-- isHiddenByType: missing in the breakdown of a single damage type, as in CalcDefence
data.protectors = {
	{ key = "frostShield", life = "FrostShieldLife", mitigation = "FrostShieldDamageMitigation", label = "Frost Shield Life" },
	{ key = "spectres", life = "TotalSpectreLife", mitigation = "SpectreAllyDamageMitigation", label = "Total Spectre Life" },
	{ key = "totems", life = "TotalTotemLife", mitigation = "TotemAllyDamageMitigation", label = "Total Totem Life" },
	{ key = "vaalRejuvenationTotems", life = "TotalVaalRejuvenationTotemLife", mitigation = "VaalRejuvenationTotemAllyDamageMitigation", label = "Total Vaal Rejuvenation Totem Life" },
	{ key = "radianceSentinel", life = "TotalRadianceSentinelLife", mitigation = "RadianceSentinelAllyDamageMitigation", label = "Total Sentinel of Radiance Life" },
	{ key = "companion", life = "TotalCompanionLife", mitigation = "CompanionAllyDamageMitigation", label = "Total Companion Life", canTakeAll = true, isHiddenByType = true },
	{ key = "soulLink", life = "AlliedEnergyShield", mitigation = "SoulLinkMitigation", label = "Total Allied Energy shield" },
}

-- What the damage of one type is taken from, in the order it is listed. %s is the damage type.
-- isUncounted: not part of the total. isPositive: not listed when it is 0. isSeparate: has an empty line before it
data.drained = {
	{ key = "aegis", color = "GEM", label = "%s Aegis charge" },
	{ key = "sharedElementalAegis", color = "GEM", label = "Elemental Aegis charge" },
	{ key = "sharedAegis", color = "GEM", label = "Shared Aegis charge" },
	{ key = "guard", color = "SCOURGE", label = "%s Guard charge", isSeparate = true },
	{ key = "sharedGuard", color = "SCOURGE", label = "Shared Guard charge" },
	{ key = "energyShield", color = "ES", label = "Energy Shield" },
	{ key = "eternalLifePrevented", color = "POSITIVE", label = "Life change prevented by Eternal Life", isUncounted = true },
	{ key = "mana", color = "MANA", label = "Mana" },
	{ key = "lifeLossPrevented", color = "LIFE", label = "Life ^7Loss Prevented" },
	{ key = "life", color = "LIFE", label = "Life", isPositive = true },
	{ key = "runicWard", color = "WARD", label = "Runic Ward" },
	{ key = "overkill", color = "NEGATIVE", label = "Overkill damage" },
}

data.recoupedPools = { "Life", "Mana", "EnergyShield" }

-- Damaging ailments that the enemy can inflict. Bleeding is missing because CalcDefence never gives the enemy a chance to inflict it.
-- isFromCrits: critical hits always inflict it
data.enemyAilments = {
	{ name = "Ignite", damageType = "Fire", sources = { "Fire" }, chances = { "IgniteChance", "ElementalAilmentChance", "AilmentChance" }, isFromCrits = true, allDamageFlag = "AllDamageIgnites" },
	{ name = "Poison", damageType = "Chaos", sources = { "Physical", "Chaos" }, chances = { "PoisonChance" } },
}
-- Critical hits only count for ailments above this chance, so that ailments don't show up for enemies that hardly ever crit
data.enemyCritAilmentThreshold = 10.1

return data
