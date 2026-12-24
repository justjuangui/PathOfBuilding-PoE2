-- Path of Building
--
-- Module: Setup Base Mods
-- Modifiers that every actor, the player and the enemy have before anything else, as { name, type, value, tags... }.
-- source: "Base" unless given, and false for none. flag, keyword: what a modifier is limited to
--
local character, game = data.characterConstants, data.gameConstants

local base = { }

local function when(condition, isMissing)
	return { type = "Condition", var = condition, neg = isMissing }
end
local function per(multiplier, limit)
	return { type = "Multiplier", var = multiplier, limit = limit }
end

base.everyone = {
	{ "BaseBlockChanceMax", "BASE", character["object_inherent_base_maximum_block_%_from_ot"] },
	{ "BaseSpellBlockChanceMax", "BASE", character["object_inherent_base_maximum_block_%_from_ot"] },
	{ "SpellDodgeChanceMax", "BASE", 75 },
	{ "ChargeDuration", "BASE", 15 },
	{ "PowerChargesMax", "BASE", character["max_power_charges"] },
	{ "FrenzyChargesMax", "BASE", character["max_frenzy_charges"] },
	{ "EnduranceChargesMax", "BASE", character["max_endurance_charges"] },
	{ "MaximumRage", "BASE", game["BaseMaximumRage"] },
	{ "SiphoningChargesMax", "BASE", 0 },
	{ "ChallengerChargesMax", "BASE", 0 },
	{ "BlitzChargesMax", "BASE", 0 },
	{ "InspirationChargesMax", "BASE", 5 },
	{ "CrabBarriersMax", "BASE", 0 },
	{ "BrutalChargesMax", "BASE", 0 },
	{ "AbsorptionChargesMax", "BASE", 0 },
	{ "AfflictionChargesMax", "BASE", 0 },
	{ "BloodChargesMax", "BASE", 5 },
	{ "ImpaleStacksMax", "BASE", 5 },
	{ "IgniteStacksMax", "BASE", 1 },
	{ "BleedStacksMax", "BASE", 1 },
	{ "PoisonStacksMax", "BASE", 1 },
	{ "ShockStacksMax", "BASE", 1 },
	{ "ChillStacksMax", "BASE", 1 },
	{ "ScorchStacksMax", "BASE", 1 },
	{ "DodgeRollDistance", "BASE", 4.6 },
	{ "DodgeRollTime", "BASE", 1 },
	{ "MonsterPower", "BASE", 20 }, -- Power of a Unique enemy
	{ "TrapThrowingTime", "BASE", 0.6 },
	{ "MineLayingTime", "BASE", 0.3 },
	{ "WarcryCastTime", "BASE", 0.8 },
	{ "TotemPlacementTime", "BASE", 0.6 },
	{ "BallistaPlacementTime", "BASE", 0.35 },
	{ "CritChanceCap", "BASE", 100 },
	{ "PresenceRadius", "BASE", character["base_presence_radius"] },
	{ "SurroundedRadius", "BASE", data.misc.SurroundedRadiusBase },
	{ "SurroundedMinimum", "BASE", game["BaseRequiredEnemiesToBeConsideredSurrounded"] },
	{ "AilmentThreshold", "BASE", 50, { type = "PercentStat", stat = "Life", percent = 1 } },
	{ "PoiseThreshold", "BASE", 50, { type = "PercentStat", stat = "Life", percent = 1 } },
	-- Debuffs
	{ "MovementSpeed", "INC", -30, when("Maimed") },
	{ "Evasion", "INC", -15, when("Maimed") },
	{ "MovementSpeed", "INC", -30, when("Hindered") },
	{ "DamageTaken", "INC", 10, when("Intimidated") },
	{ "DamageTaken", "INC", 10, when("Intimidated", true), when("Party:Intimidated") },
	{ "Damage", "INC", -10, when("Intimidated") },
	{ "Damage", "INC", -10, when("Intimidated", true), when("Party:Intimidated") },
	{ "DamageTaken", "INC", 10, when("Unnerved"), flag = "Spell" },
	{ "DamageTaken", "INC", 10, when("Unnerved", true), when("Party:Unnerved"), flag = "Spell" },
	{ "Damage", "MORE", -10, when("Debilitated") },
	{ "HeavyStunBuildup", "MORE", 50, when("Dazed") },
	{ "PhysicalDamageReduction", "BASE", -15, when("Crushed") },
	{ "ColdCannotHeavyStun", "FLAG", true, source = false },
	{ "DamageGainAsRandom", "BASE", 2, { type = "Multiplier", var = "FaerieFireStack", limit = 10, actor = "enemy" }, source = "Faerie Fire" },
	{ "ShockBase", "BASE", game["BaseShockMagnitude"], { type = "ActorCondition", actor = "enemy", var = "Shocked" } },
	{ "ChillBase", "BASE", 30, { type = "ActorCondition", actor = "enemy", var = "Chilled" } },
	{ "Condition:Burning", "FLAG", true, { type = "IgnoreCond" }, when("Ignited") },
	{ "Condition:Poisoned", "FLAG", true, { type = "IgnoreCond" }, { type = "MultiplierThreshold", var = "PoisonStack", threshold = 1 } },
	{ "Blind", "FLAG", true, when("Blinded") },
	{ "Chill", "FLAG", true, when("Chilled") },
	{ "Freeze", "FLAG", true, when("Frozen") },
}
for _, element in ipairs({ "Fire", "Cold", "Lightning", "Chaos" }) do
	table.insert(base.everyone, { element .. "ResistMax", "BASE", character["base_maximum_all_resistances_%"] })
	table.insert(base.everyone, { "Totem" .. element .. "ResistMax", "BASE", 75 })
end
-- Buffs that a condition turns on
for _, name in ipairs({ "Fortify", "Fortified", "Fanaticism", "Onslaught", "UnholyMight", "ChaoticMight", "Adrenaline", "LesserMassiveShrine", "LesserBrutalShrine", "DiamondShrine", "MassiveShrine", "AlchemistsGenius", "LuckyHits", "Convergence" }) do
	table.insert(base.everyone, { name, "FLAG", true, when(name) })
end

local perRampage = { type = "Multiplier", var = "Rampage", limit = character["max_rampage_stacks"] / 20, div = 20 }
local boost, isSlam, boosted = per("AncestralBoostEffect"), { type = "SkillType", skillType = SkillType.Slam }, when("AncestrallyBoosted")
base.player = {
	{ "Life", "BASE", character["life_per_level"], { type = "Multiplier", var = "Level", base = 16 } },
	{ "Mana", "BASE", character["mana_per_level"], { type = "Multiplier", var = "Level", base = 30 } },
	{ "ManaRegen", "BASE", data.misc.ManaRegenBase, { type = "PerStat", stat = "Mana", div = 1 }, when("NoInherentManaRegen", true) },
	{ "WardRegenPercent", "BASE", game["BaseWardRegenerationPercentPerMinute"] / 60 },
	{ "Spirit", "BASE", 0 },
	{ "Devotion", "BASE", 0 },
	{ "Tribute", "BASE", 0 },
	{ "Evasion", "BASE", character["base_evasion_rating"] },
	{ "Accuracy", "BASE", character["accuracy_rating_per_level"], { type = "Multiplier", var = "Level", base = -character["accuracy_rating_per_level"] } },
	{ "CritMultiplier", "BASE", character["base_critical_hit_damage_bonus"] },
	{ "DotMultiplier", "BASE", 50, when("CriticalStrike") },
	{ "ChaosResist", "BASE", 0 },
	{ "TotemFireResist", "BASE", 40 },
	{ "TotemColdResist", "BASE", 40 },
	{ "TotemLightningResist", "BASE", 40 },
	{ "TotemChaosResist", "BASE", 20 },
	{ "MaximumFortification", "BASE", character["base_max_fortification"] },
	{ "MaximumValour", "BASE", 50 },
	{ "SoulEaterMax", "BASE", 45 },
	{ "Multiplier:IntensityLimit", "BASE", 3 },
	{ "Multiplier:DemonFlameMaximum", "BASE", 10 },
	{ "ActiveTrapLimit", "BASE", character["base_number_of_traps_allowed"] or character["TrapBaseLimit"] or 0 },
	{ "ActiveMineLimit", "BASE", character["base_number_of_remote_mines_allowed"] or 0 },
	{ "MineThrowCount", "BASE", 1 },
	{ "TrapThrowCount", "BASE", 1 },
	{ "ActiveBrandLimit", "BASE", 3 },
	{ "EnemyCurseLimit", "BASE", 1 },
	{ "EnemyMarkLimit", "BASE", 1 },
	{ "SocketedCursesHexLimitValue", "BASE", 1 },
	{ "ProjectileCount", "BASE", 1 },
	{ "CharmLimit", "BASE", 0 },
	{ "SkillSlots", "BASE", 9 },
	{ "MaxLineageCount", "BASE", 1 },
	{ "WeaponSwapSpeed", "BASE", character["base_weapon_swap_duration_ms"] },
	{ "PhysicalHeavyStunBuildup", "MORE", character["physical_hit_damage_stun_multiplier_+%_final_from_ot"], source = "Physical Damage" },
	{ "EnemyHeavyStunBuildup", "MORE", character["melee_hit_damage_stun_multiplier_+%_final_from_ot"], flag = "Melee", source = "Melee Damage" },
	{ "AilmentMagnitude", "MORE", 100, { type = "ActorCondition", actor = "enemy", varList = { "Moving", "BleedAggravated" } }, when("NoExtraBleedDamageToMovingEnemy", true), keyword = "Bleed" },
	{ "Condition:BloodStance", "FLAG", true, when("SandStance", true) },
	{ "Condition:PrideMinEffect", "FLAG", true, when("PrideMaxEffect", true) },
	{ "MovementSpeed", "INC", 50, when("Sprinting") },
	{ "Condition:CanSprint", "FLAG", true, when("CannotSprint", true) },
	{ "PerBrutalTripleDamageChance", "BASE", character["chance_to_deal_triple_damage_%_per_brutal_charge"] },
	{ "PerAfflictionAilmentDamage", "BASE", 8 },
	{ "PerAfflictionNonDamageEffect", "BASE", 8 },
	{ "PerAbsorptionElementalEnergyShieldRecoup", "BASE", character["elemental_damage_taken_goes_to_energy_shield_over_4_seconds_%_per_absorption_charge"] },
	{ "ManaDegenPercent", "BASE", 1, per("EffectiveManaBurnStacks") },
	{ "LifeDegenPercent", "BASE", 1, per("WeepingWoundsStacks") },
	-- Rampage and Soul Eater
	{ "Damage", "INC", character["damage_+%_per_10_rampage_stacks"], perRampage },
	{ "MovementSpeed", "INC", character["movement_velocity_+%_per_10_rampage_stacks"], perRampage },
	{ "Speed", "INC", 1, per("SoulEater"), flag = "Attack" },
	{ "Speed", "INC", 1, per("SoulEater"), flag = "Cast" },
	{ "WarcrySpeed", "INC", 1, per("SoulEater"), keyword = "Warcry" },
	-- Tailwind
	{ "Speed", "INC", 2, per("Tailwind", 10), flag = "Attack" },
	{ "Speed", "INC", 2, per("Tailwind", 10), flag = "Cast" },
	{ "MovementSpeed", "INC", 1, per("Tailwind", 10) },
	{ "DeflectEffect", "INC", 1, per("Tailwind", 10) },
	{ "Evasion", "INC", 10, per("Tailwind", 10) },
	-- Ancestral boosts
	{ "Multiplier:AncestralBoostEffect", "BASE", 1, boosted },
	{ "AncestralBoostMoreDamage", "BASE", 30, boost, isSlam, boosted },
	{ "AncestralBoostAreaOfEffect", "INC", 25, boost, isSlam, boosted },
	{ "AdditionalStrikeTarget", "BASE", 2, boost, { type = "SkillType", skillType = SkillType.Slam, neg = true }, boosted },
	{ "Condition:Empowered", "FLAG", 1, boosted },
}

base.enemy = {
	{ "Condition:AgainstDamageOverTime", "FLAG", true, { type = "ActorCondition", actor = "player", var = "Combat" }, flag = "Dot" },
}

---@param modDB ModDB
---@param mods table[]
function base.add(modDB, mods)
	for _, mod in ipairs(mods) do
		local source = mod.source == nil and "Base" or mod.source or nil
		modDB:NewMod(mod[1], mod[2], mod[3], source, mod.flag and ModFlag[mod.flag] or 0, mod.keyword and KeywordFlag[mod.keyword] or 0, mod[4], mod[5], mod[6])
	end
end

return base
