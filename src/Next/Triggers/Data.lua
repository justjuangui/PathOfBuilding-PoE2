-- Path of Building
--
-- Module: Trigger Data
-- What triggers each skill.
--
local ipairs = ipairs

local data = { }

data.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }

-- Skills that are triggered when another skill is used or hits, by the id of the triggered skill.
-- from: skill types that the other skill needs to have
-- best: which of several skills triggers it: "uses" for the one that is used most often, "crits" or "elementalCrits". Default is "uses".
-- onUse: triggers when the other skill is used, so whether that hits doesn't matter
-- isSupport: only skills supported by the gem that grants the triggered skill can trigger it
-- includesTriggered: skills that are triggered themselves can trigger it. Unless the wording excludes them, they can
-- isOnKill: triggers on kill, and every hit or use is assumed to kill
-- hasChance: how likely it is comes from modifiers to TriggerChance, such as ones that need an Ignited enemy
-- overlaps: keeps hitting for its duration, also when it is triggered again
-- rate: function in Events.lua for what triggers it, when that is not the uses or hits themselves
-- shares: the attribute that decides how often each of its effects is chosen
data.rules = { }
for _, rule in ipairs({
	{ skills = { "PlagueBearerNovaPlayer" }, isPlagueBearer = true },
	-- Invoker
	{ skills = { "ElementalExpressionTriggeredPlayer" }, from = { "Melee", "Attack" }, best = "crits", includesTriggered = true,
		shares = { ["Fiery Explosion"] = "Str", ["Icy Wave"] = "Int", ["Arcing Bolt"] = "Dex" } },
	-- Stormweaver. There is no storm limit
	{ skills = { "ElementalStormPlayer" }, from = { "Spell" }, best = "elementalCrits", overlaps = true, includesTriggered = true },
	-- Martial Artist. Critical Hits with other Skills
	{ skills = { "HollowResonancePlayer" }, best = "crits", includesTriggered = true },
	-- Assumes the Buff is active
	{ skills = { "RainOfBladesTriggeredPlayer" }, from = { "Projectile", "Attack" }, includesTriggered = true },
	-- Unique items
	{ skills = { "UniqueBreachLightningBoltPlayer" }, best = "crits", includesTriggered = true },
	{ skills = { "UniqueDuskVigilTriggeredBlazingClusterPlayer" }, from = { "Spell" }, onUse = true, includesTriggered = true },
	{ skills = { "UniqueEarthboundTriggeredSparkPlayer" }, isOnKill = true, hasChance = true, includesTriggered = true },
	-- Mana Flare
	{ skills = { "TriggeredManaFlarePlayer" }, isSupport = true, from = { "Spell" }, best = "crits" },
	{ skills = { "TriggeredManaFlareAttackPlayer" }, isSupport = true, from = { "Attack" }, best = "crits" },
	-- Sevira's Devotion. Attack Hits
	{ skills = { "TriggeredBloodNovaPlayer" }, isSupport = true, from = { "Attack" }, includesTriggered = true },
	-- Impending Doom. Curses you cast yourself trigger it when the Cursed enemy is killed
	{ skills = { "DoomBlastPlayer" }, isSupport = true, onUse = true, isOnKill = true },
	-- Imminent Doom. Curses you cast yourself trigger it when they are removed
	{ skills = { "DoomBlastPlayerTwo" }, isSupport = true, onUse = true, rate = "removedCurses" },
	-- Doedre's Undoing
	{ skills = { "ChaosFrogExplosionPlayer" }, isSupport = true, onUse = true, rate = "frogs" },
	-- On each enemy Cursed or in the Warcry's area, assuming a single enemy. Or once for each use
	{ skills = { "TriggeredDecayingHexPlayer", "TriggeredCorruptingCryPlayer", "TriggeredCorruptingCryTwoPlayer", "TriggeredCorruptingCryThreePlayer", "TriggeredBrambleslamPlayer", "TriggeredCraterPlayer" },
		isSupport = true, onUse = true, includesTriggered = true },
	-- On killing an Ignited, Frozen, Pinned or Electrocuted enemy
	{ skills = { "TriggeredFieryDeathPlayer", "TriggeredLightningDetonateDeadPlayer", "TriggeredSupportFrozenSpiteIceFragmentPlayer", "TriggeredBoneShrapnelPlayer" },
		isSupport = true, isOnKill = true, hasChance = true, includesTriggered = true },
	-- Volcanic Eruption. Melee Strike Skills you use yourself
	{ skills = { "TriggeredVolcanicEruptionPlayer" }, isSupport = true, hasChance = true },
	{ skills = { "TriggeredFanTheFlamesPlayer", "TriggeredFanTheFlamesPlayerTwo" }, isSupport = true, from = { "Attack" }, hasChance = true, includesTriggered = true },
	{ skills = { "TriggeredFanTheFlamesSpellPlayer", "TriggeredFanTheFlamesSpellPlayerTwo" }, isSupport = true, from = { "Spell" }, hasChance = true, includesTriggered = true },
}) do
	for _, id in ipairs(rule.skills) do
		data.rules[id] = rule
	end
end

-- What gives meta gems Energy, by the id of the hidden support that each one applies to its socketed skills.
-- Energy can't be gained from triggered skills.
-- event: what gives Energy, for the breakdown
-- gain: function in Energy.lua for how much Energy there is and how often. "hits" and "ailments" come from the best of your other skills.
-- amount: Energy for each event, or for each point of Monster Power, in the skill data of the meta gem
data.metaGems = { }
for _, metaGem in ipairs({
	{ supports = { "SupportMetaCastOnCritPlayer" }, event = "Critical Hit", gain = "hits", amount = "energyPerPowerOnCrit", onlyCrits = true },
	{ supports = { "SupportMetaCastFireSpellOnHitPlayer", "SupportMetaCastLightningSpellOnHitPlayer" }, event = "melee Hit", gain = "hits", amount = "energyPerPowerOnMeleeHit", from = { "Melee", "Attack" } },
	{ supports = { "SupportMetaCastOnElementalAilmentPlayer", "SupportElementalInvocationPlayer" }, event = "Elemental Ailment", gain = "ailments", includesFakeHits = true },
	{ supports = { "SupportMetaCastOnBlockPlayer", "SupportMetaCastCurseOnBlockPlayer" }, event = "Block", gain = "blocks", amount = "energyOnBlock" },
	{ supports = { "SupportMetaCastOnDodgePlayer" }, event = "dodge roll metre", gain = "dodgeRolls", amount = "energyPerMetreDodgeRolling" },
	{ supports = { "SupportMetaCastOnCharmUsePlayer" }, event = "Charm Charge", gain = "charms", amount = "energyPerCharmCharge" },
}) do
	for _, id in ipairs(metaGem.supports) do
		data.metaGems[id] = metaGem
	end
end

-- Hits of the enemy, with the outputs for avoiding them. "Average" is an equal mix of the ones that are part of it
data.enemyHits = {
	{ name = "Melee", evade = "MeleeEvadeChance", dodge = "EffectiveAttackDodgeChance", block = "EffectiveBlockChance", isInAverage = true },
	{ name = "Projectile", evade = "ProjectileEvadeChance", dodge = "EffectiveAttackDodgeChance", block = "EffectiveProjectileBlockChance", isInAverage = true },
	{ name = "Spell", evade = "SpellEvadeChance", dodge = "EffectiveSpellDodgeChance", block = "EffectiveSpellBlockChance", isInAverage = true },
	{ name = "SpellProjectile", evade = "SpellProjectileEvadeChance", dodge = "EffectiveSpellDodgeChance", block = "EffectiveSpellProjectileBlockChance", isInAverage = true },
	{ name = "Untyped", block = "EffectiveBlockChance" },
}

return data
