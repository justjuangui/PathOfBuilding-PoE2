-- Path of Building
--
-- Module: Ailment Data
-- What the ailments differ in. Which damage they come from is in data.defaultAilmentDamageTypes and data.buildupTypes.
--
local s_format = string.format

local rules = { }

rules.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }
rules.isElemental = { Fire = true, Cold = true, Lightning = true }

-- Have a chance from modifiers only
rules.flatChance = { "Bleed", "Poison" }
-- Have a chance from the size of the hit as well. isAfterMitigation: from the damage that the enemy takes
-- addsUp: what other hits left on the enemy counts too
rules.scalingChance = {
	{ name = "Ignite", addsUp = true },
	{ name = "Shock", isAfterMitigation = true },
}
-- Build up over several hits. thresholds: modifiers for how much the enemy can take. taken: modifiers on the enemy for how much it gets
-- insteadFlag: another kind of buildup gets the increases of this one
rules.buildup = {
	{ name = "Freeze", thresholds = { "PoiseThreshold", "FreezeThreshold", "EnemyAilmentThreshold" }, taken = { "FreezeBuildup", "ImmobilisationBuildup" } },
	{ name = "Electrocute", thresholds = { "PoiseThreshold", "ElectrocuteThreshold", "EnemyAilmentThreshold" }, taken = { "ElectrocuteBuildup", "ImmobilisationBuildup" } },
	{ name = "HeavyStun", thresholds = { "PoiseThreshold", "HeavyStunThreshold", "EnemyStunThreshold" }, taken = { "HeavyStunBuildup", "ImmobilisationBuildup", "StunBuildup" }, insteadFlag = "PinBuildupInsteadOfHeavyStunBuildup" },
	{ name = "Pin", thresholds = { "PoiseThreshold", "PinThreshold" }, taken = { "PinBuildup", "ImmobilisationBuildup" } },
}

-- Deal damage over time. group: modifiers for the duration of several ailments. dealtAs: flags that change the type of the damage
-- ground: some of the damage of one of them also comes from the ground
rules.damaging = {
	{ name = "Bleed" },
	{ name = "Poison", ground = { mod = "PoisonDpsAsCausticGround", output = "CausticGroundDPS", flag = "CausticGroundFromPoison", source = "single poison", text = "Caustic" } },
	{ name = "Ignite", ground = { mod = "IgniteDpsAsBurningGround", output = "BurningGroundDPS", flag = "BurningGroundFromIgnite", source = "ignite", text = "Burning" } },
}
rules.durationGroups = { Physical = "Physical", Chaos = "Chaos", Fire = "Elemental", Cold = "Elemental", Lightning = "Elemental" }

-- Only have an effect, which is stronger when they come from more damage
-- effects: what the breakdown lists the threshold for. getEffect: percentage, for damage as a part of the ailment threshold
-- getThreshold: the highest ailment threshold at which this damage still has an effect
rules.nonDamaging = {
	{
		name = "Chill",
		effects = { 10, 20 },
		getEffect = function(part, effectMod) return data.gameConstants.ChillEffectMultiplier * part * effectMod end,
		getThreshold = function(damage, value, effectMod) return damage * (data.gameConstants.ChillEffectMultiplier * effectMod / value) end,
	},
	{
		name = "Shock",
		effects = { 10, 20, 40 },
		getEffect = function(part, effectMod) return 50 * (part ^ 0.4) * effectMod end,
		getThreshold = function(damage, value, effectMod) return damage * ((50 * effectMod / value) ^ 2.5) end,
		showsCurrent = true,
	},
}

-- Outputs of ailments that no longer exist, or that nothing sets. Others still read them.
rules.unused = { "ImpaleChance", "ImpaleChanceOnCrit", "ScorchChance", "BrittleChance", "SappedChance", "ChaosPoisonChance" }

---@return string Whether ailments come from all hits
function rules.getModeLine(env)
	return s_format("Ailment mode: %s ^8(can be changed in the Configuration tab)", env.configInput.ailmentMode == "CRIT" and "Crits Only" or "Average Damage")
end

return rules
