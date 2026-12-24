-- Path of Building
--
-- Module: Offence Data
-- Which modifiers also apply to something else, and other rules that only differ in names.
--
local data = { }

data.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }

-- Modifiers that also apply to something else, in the order in which they are added. One can build on what those before it added.
-- flag: modifier that turns it on. skillData: the same, but in the data of the skill
-- withSkill: the flag can also be one that only applies to some skills
-- improved: modifier with how much of it applies, in percent. Everything does without one
-- minions: takes the modifiers that you give to your minions
-- from: name of the modifiers. types: "INC" unless given. flags, keywords: what the modifiers may be limited to, besides those without a limit
-- has: only modifiers with these flags. hasKeyword: the same for a keyword. orNone: those without any flag as well
-- to: name of the new modifiers
-- without, with: flags that the new modifiers lose and get. only: the flags they have instead. withoutKeyword: a keyword that they lose
-- halved: half of it applies, rounded down
-- isForMinion: the new modifiers are for your minion, and apply to everything it does
-- replacesStrength: takes the place of the physical damage from strength, which would count twice otherwise
data.transfers = {
	-- Spiritual Aid and The Scourge
	{ flag = "MinionDamageAppliesToPlayer", withSkill = true, improved = "ImprovedMinionDamageAppliesToPlayer", minions = "all", from = "Damage", to = "Damage" },
	-- Inspiring Ally
	{ flag = "CompanionDamageAppliesToPlayer", minions = "companions", from = "Damage", to = "Damage" },
	-- Spiritual Command
	{ flag = "MinionAttackSpeedAppliesToPlayer", improved = "ImprovedMinionAttackSpeedAppliesToPlayer", minions = "all", from = "Speed", has = { "Attack" }, orNone = true, to = "Speed", only = { "Attack" } },
	-- Crown of Eyes, Kinetic Bolt, and the Wandslinger notable
	{ flag = "SpellDamageAppliesToAttacks", improved = "ImprovedSpellDamageAppliesToAttacks", from = "Damage", flags = { "Spell" }, has = { "Spell" }, to = "Damage", without = { "Spell" }, with = { "Attack" }, replacesStrength = true },
	{ flag = "ThornsDamageApplyToAttackDamage", from = "Damage", flags = { "Thorns" }, to = "Damage", without = { "Thorns" }, with = { "Attack" } },
	{ flag = "CastSpeedAppliesToAttacks", improved = "ImprovedCastSpeedAppliesToAttacks", from = "Speed", flags = { "Cast" }, has = { "Cast" }, to = "Speed", without = { "Cast" }, with = { "Attack" } },
	{ flag = "CastSpeedAppliesToProjectileSpeed", improved = "ImprovedCastSpeedAppliesToProjectileSpeed", from = "Speed", flags = { "Cast" }, to = "ProjectileSpeed", without = { "Cast" } },
	{ flag = "ProjectileSpeedAppliesToBowDamage", from = "ProjectileSpeed", flags = { "Bow" }, to = "Damage", only = { "Bow", "Hit" } },
	-- Fortifying Cry
	{ flag = "WarcryDamageAppliesToSkill", from = "Damage", types = { "INC", "MORE" }, keywords = { "Warcry" }, hasKeyword = "Warcry", to = "Damage", withoutKeyword = "Warcry" },
	{ flag = "PinBuildupInsteadOfHeavyStunBuildup", from = "EnemyHeavyStunBuildup", types = { "INC", "MORE" }, to = "EnemyPinBuildup" },
	-- Kaltenhalt
	{ flag = "FreezeBuildupInsteadOfStunBuildup", from = "EnemyHeavyStunBuildup", types = { "INC", "MORE" }, to = "EnemyFreezeBuildup" },
	{ flag = "ProjectileSpeedAppliesToProjectileDamage", from = "ProjectileSpeed", to = "Damage", only = { "Projectile" } },
	-- Rigwald's Curse
	{ flag = "ClawDamageAppliesToUnarmed", from = "Damage", flags = { "Claw", "Hit" }, keywords = { "Hit" }, has = { "Claw" }, to = "Damage", without = { "Claw" }, with = { "Unarmed", "Melee" } },
	{ flag = "ClawAttackSpeedAppliesToUnarmed", from = "Speed", flags = { "Claw", "Attack", "Hit" }, has = { "Claw", "Attack" }, to = "Speed", without = { "Claw" }, with = { "Unarmed" } },
	{ flag = "ClawCritChanceAppliesToUnarmed", from = "CritChance", flags = { "Claw", "Hit" }, has = { "Claw" }, to = "CritChance", without = { "Claw" }, with = { "Unarmed" } },
	-- Law of the Wilds
	{ flag = "ClawCritChanceAppliesToMinions", from = "CritChance", flags = { "Claw", "Hit" }, has = { "Claw" }, to = "CritChance", isForMinion = true },
	{ flag = "ClawCritMultiplierAppliesToMinions", from = "CritMultiplier", types = { "BASE" }, flags = { "Claw", "Hit" }, has = { "Claw" }, to = "CritMultiplier", isForMinion = true },
	-- output: takes a result of the calculation so far instead of modifiers
	{ flag = "CritChanceIncreasedByUncappedLightningRes", output = "LightningResistTotal", to = "CritChance" },
	{ flag = "CritChanceIncreasedByLightningRes", output = "LightningResist", to = "CritChance" },
	{ flag = "CritChanceIncreasedByOvercappedLightningRes", output = "LightningResistOverCap", to = "CritChance" },
	{ flag = "CritChanceIncreasedBySpellSuppressChance", output = "SpellSuppressionChance", to = "CritChance" },
	-- Corona Solaris
	{ flag = "LightRadiusAppliesToAccuracy", from = "LightRadius", to = "Accuracy" },
	-- Wreath of Phrecia
	{ flag = "LightRadiusAppliesToAreaOfEffect", from = "LightRadius", to = "AreaOfEffect", halved = true },
	{ flag = "LightRadiusAppliesToDamage", from = "LightRadius", to = "Damage" },
	-- Slavedriver's Hand
	{ flag = "CastSpeedAppliesToTrapThrowingSpeed", from = "Speed", flags = { "Cast" }, has = { "Cast" }, orNone = true, to = "TrapThrowingSpeed", without = { "Cast", "Attack" } },
	-- Galvanic Arrow
	{ skillData = "arrowSpeedAppliesToAreaOfEffect", from = "ProjectileSpeed", flags = { "Bow" }, to = "AreaOfEffect" },
}

-- Increases to a pool that increase damage as well
data.transfigurations = {
	{ flag = "TransfigurationOfBody", pool = "Life", source = "Transfiguration of Body", damage = "Attack" },
	{ flag = "TransfigurationOfMind", pool = "Mana", source = "Transfiguration of Mind" },
	{ flag = "TransfigurationOfSoul", pool = "EnergyShield", source = "Transfiguration of Soul", damage = "Spell" },
}

-- Bonuses for each support of a colour. color: as in the data of gems
data.supportColours = {
	{ flag = "SkillDamageIncreasedPerRedSupport", color = 1, mods = { "Damage" } },
	{ flag = "SkillSpeedIncreasedPerGreenSupport", color = 2, mods = { "Speed", "WarcrySpeed", "TotemPlacementSpeed" } },
	{ flag = "SkillCritChanceIncreasedPerBlueSupport", color = 3, mods = { "CritChance" } },
}

-- Spells that gain part of the damage of weapons. key: skill data with how much, in percent
data.weaponSpells = {
	{ key = "gainPercentBaseWandDamageToSpells", weapon = "Wand", source = "Spellslinger" },
	{ key = "gainPercentBaseDaggerDamageToSpells", weapon = "Dagger", source = "Blade Blast of Dagger Detonation" },
}

data.flaskOutputs = { "LifeFlaskRecovery", "LifeFlask1MaxCharges", "LifeFlask2MaxCharges", "ManaFlask1MaxCharges", "ManaFlask2MaxCharges" }

-- Damage gained as or converted to a random type, spread over the types it can be. The configuration can pick one.
data.randomTypes = {
	{ from = "DamageGainAsRandom", to = "DamageGainAs", types = { "Fire", "Cold", "Lightning" } },
	{ from = "PhysicalDamageGainAsRandom", to = "PhysicalDamageGainAs", types = { "Fire", "Cold", "Lightning" } },
	{ from = "PhysicalDamageConvertToRandom", to = "PhysicalDamageConvertTo", types = { "Fire", "Cold", "Lightning" } },
	{ from = "PhysicalDamageGainAsColdOrLightning", to = "PhysicalDamageGainAs", types = { "Cold", "Lightning" } },
}

-- Skill types that can't be repeated
data.neverRepeated = { "Instant", "Channel", "Triggered", "Retaliation", "NonRepeatable" }

-- Modifiers of repeats. perRepeat: counts once for each repeat before the last one. average: part of it that is left on average
-- over all uses, for a number of uses
data.repeatMods = {
	{ from = "RepeatAreaOfEffect", type = "INC", to = "AreaOfEffect", average = function(uses) return (uses - 1) / uses end },
	{ from = "RepeatFinalAreaOfEffect", type = "INC", to = "AreaOfEffect", average = function(uses) return 1 / uses end },
	{ from = "RepeatPerRepeatAreaOfEffect", type = "INC", to = "AreaOfEffect", perRepeat = true, average = function() return 1 / 2 end },
	{ from = "RepeatFinalDoubleDamageChance", type = "BASE", to = "DoubleDamageChance", average = function(uses) return 1 / uses end },
}
data.numberedRepeats = { [2] = "RepeatOneDamage", [3] = "RepeatTwoDamage", [4] = "RepeatThreeDamage" }

-- Effects of skills of a type, for modifiers that only scale it.
data.effects = {
	{ type = "Mark", output = "MarkEffectMod", mods = { "MarkEffect" } },
	{ type = "Link", output = "LinkEffectMod", mods = { "LinkEffect", "BuffEffect" } },
}

-- What each Remnant gives. mod: also the name of the output
data.remnants = {
	{ mod = "LifeGainPerRemnant", format = "%d", label = "life per remnant" },
	{ mod = "ManaGainPerRemnant", format = "%d", label = "mana per remnant" },
	{ mod = "BreachFlameLifeLeech", format = "%d%%", label = "life leech per flame" },
	{ mod = "BreachFlameManaLeech", format = "%d%%", label = "mana leech per flame" },
}

-- Durations of a skill. base, debuff: in the skill data. mods: modifiers for only this duration, besides those for all durations
data.durations = {
	{ output = "Duration", base = "duration", mods = "PrimaryDuration", debuff = "debuff", modOutput = "DurationMod", label = "Primary duration:", isPrimary = true },
	{ output = "DurationSecondary", base = "durationSecondary", mods = "SecondaryDuration", debuff = "debuffSecondary", modOutput = "SecondaryDurationMod", label = "Secondary duration:" },
	{ output = "DurationTertiary", base = "durationTertiary", mods = "TertiaryDuration", debuff = "debuffTertiary", modOutput = "TertiaryDurationMod", label = "Tertiary duration:" },
}
-- Uptime is worked out for these. "reserveDuration" doesn't exist as an output, so it never shows up, as in CalcOffence
data.uptimes = { "Duration", "DurationSecondary", "DurationTertiary", "AuraDuration", "reserveDuration" }

-- Results of both weapons that are combined after the damage, and how. See Hands.lua
data.combinedDamage = {
	{ "PreEffectiveCritChance", "AVERAGE" }, { "CritChance", "CRIT" }, { "PreEffectiveCritMultiplier", "AVERAGE" }, { "CritMultiplier", "AVERAGE" }, { "CritBifurcates", "AVERAGE" },
	{ "AverageDamage", "DPS" }, { "PvpAverageDamage", "DPS" }, { "DpsMultiplier", "DPS" }, { "AftershockChance", "AVERAGE" }, { "AftershockEffect", "AVERAGE" }, { "TotalDPS", "DPS" }, { "PvpTotalDPS", "DPS" },
}
for _, resource in ipairs({ "Life", "EnergyShield", "Mana" }) do
	for _, gain in ipairs({ "OnHit", "OnHitRate", "OnKill" }) do
		data.combinedDamage[#data.combinedDamage + 1] = { resource .. gain, "DPS" }
	end
end
for _, damageType in ipairs(data.damageTypes) do
	data.combinedDamage[#data.combinedDamage + 1] = { damageType .. "StoredCombinedAvg", "DPS" }
end
-- The same for crossbows, always as an average
data.combinedReload = { "FiringRate", "ReloadTime", "EffectiveReloadTime", "ReloadRate", "BoltCount", "EffectiveBoltCount", "TotalFiringTime", "ChanceToNotConsumeAmmo", "ChanceToReloadInstantly" }

-- The same for ailments. The third one is what decides how much each weapon counts. flag: only when several of the ailment can be active
data.combinedAilments = { { "PoisonDPSUnmitigated", "CHANCE_AILMENT", "PoisonStacks" } }
for _, ailment in ipairs({ "Bleed", "Poison", "Ignite" }) do
	local flag = ailment:lower() .. "CanStack"
	for _, combined in ipairs({
		{ ailment .. "Chance", "AVERAGE" }, { ailment .. "DPS", "CHANCE_AILMENT", ailment .. "Stacks" },
		{ ailment .. "Damage", "CHANCE", ailment .. "Chance", flag = flag }, { "Total" .. ailment .. "DPS", "DPS", flag = flag }, { ailment .. "StacksMax", "DPS", flag = flag },
	}) do
		data.combinedAilments[#data.combinedAilments + 1] = combined
	end
end
for _, name in ipairs({ "ChillEffectMod", "ChillDuration", "ShockChance", "ShockDuration", "ShockEffectMod", "FreezeChance", "FreezeDurationMod", "ImpaleChance", "ImpaleStoredDamage" }) do
	data.combinedAilments[#data.combinedAilments + 1] = { name, "AVERAGE" }
end
data.combinedAilments[#data.combinedAilments + 1] = { "ImpaleModifier", "CHANCE", "ImpaleChance" }

-- Damage over time of a skill, of which the first output that there is counts
data.damageOverTime = {
	{ "TotalDot" }, { "TotalPoisonDPS", "PoisonDPS" }, { "CausticGroundDPS" }, { "TotalIgniteDPS", "IgniteDPS" }, { "BurningGroundDPS" }, { "TotalBleedDPS", "BleedDPS" }, { "DecayDPS" },
}

-- What skills can cost, in the order in which one can turn into another
-- isPerUse: paid for every use, or else for every minute. pool: which modifiers apply. isFixed: only modifiers for this pool apply
-- isExact: the cost before rounding is shown too
data.costs = {
	{ name = "Mana", pool = "Mana", isPerUse = true, text = "mana", isExact = true },
	{ name = "Life", pool = "Life", isPerUse = true, text = "life" },
	{ name = "ES", pool = "ES", isPerUse = true, text = "ES" },
	{ name = "Ward", pool = "Ward", isPerUse = true, text = "runic ward" },
	{ name = "Soul", pool = "Soul", isPerUse = true, text = "soul", isFixed = true },
	{ name = "Rage", pool = "Rage", isPerUse = true, text = "rage" },
	{ name = "ManaPercent", pool = "Mana", isPerUse = true, isPercent = true, text = "mana" },
	{ name = "ESPercent", pool = "ES", isPerUse = true, isPercent = true, text = "ES" },
	{ name = "LifePercent", pool = "Life", isPerUse = true, isPercent = true, text = "life" },
	{ name = "WardPercent", pool = "Ward", isPerUse = true, isPercent = true, text = "runic ward" },
	{ name = "ManaPerMinute", pool = "Mana", text = "mana/s" },
	{ name = "ESPerMinute", pool = "ES", text = "ES/s" },
	{ name = "LifePerMinute", pool = "Life", text = "life/s" },
	{ name = "WardPerMinute", pool = "Ward", text = "runic ward/s" },
	{ name = "ManaPercentPerMinute", pool = "Mana", isPercent = true, text = "mana/s" },
	{ name = "ESPercentPerMinute", pool = "ES", isPercent = true, text = "ES/s" },
	{ name = "LifePercentPerMinute", pool = "Life", isPercent = true, text = "life/s" },
}

return data
