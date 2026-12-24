-- Path of Building
--
-- Module: Offence Multipliers
-- Small things that apply to the whole skill: final repeats, stacks that count as buffs, quantity and movement speed.
--
local ipairs = ipairs
local m_max = math.max
local s_format = string.format

local createStep = LoadModule("Next/Offence/Step")

local steps = { }

steps.multipliers = createStep(function(env, actor, skill, flags, context)
	local modList, output = skill.skillModList, actor.output
	if env.configInput.repeatMode == "FINAL" or modList:Flag(nil, "OnlyFinalRepeat") then
		modList:NewMod("DPS", "MORE", -100 / (output.Repeats or 1), "Only Final Repeat")
	end
	if modList:Flag(nil, "TriggeredBySnipe") then
		flags.channelRelease = true
	end
	if actor.breakdown then
		actor.breakdown.SustainableTrauma = context.traumaLines or { }
	end
	output.SustainableTrauma = modList:Flag(nil, "HasTrauma") and modList:Sum("BASE", skill.skillCfg, "Multiplier:SustainableTraumaStacks")
	-- For Mantra of Flames. Without the configuration of the skill, as in CalcOffence, which names a variable that doesn't exist there
	local multipliers = actor.modDB.multipliers
	for _, name in ipairs({ "TraumaStacks", "VoltaxicWaitingStages" }) do
		multipliers.BuffOnSelf = (multipliers.BuffOnSelf or 0) + modList:Sum("BASE", nil, "Multiplier:" .. name)
	end
	context.quantityMultiplier = m_max(modList:Sum("BASE", skill.skillCfg, "QuantityMultiplier"), 1)
	if context.quantityMultiplier > 1 then
		output.QuantityMultiplier = context.quantityMultiplier
	end
end)

steps.movement = createStep(function(env, actor, skill)
	if not skill.skillTypes[SkillType.UsableWhileMoving] then
		return
	end
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local inc, more = modList:Sum("INC", cfg, "MovementSpeedPenalty"), modList:More(cfg, "MovementSpeedPenalty")
	local penaltyMod = m_max(0, modList:Override(cfg, "MovementSpeedPenalty") or (1 + inc / 100) * more)
	local base = calcLib.mod(modList, cfg, "SkillMovementSpeed")
	local speed = 1 - (1 - base) * penaltyMod
	output.MovementSpeedWhileUsingSkill = speed * output.MovementSpeedMod
	output.MovementSpeedWhileUsingSkillPercent = speed * 100
	if actor.breakdown then
		actor.breakdown.MovementSpeedWhileUsingSkill = {
			"Minimum Movement Speed while using this skill",
			"^8(This is the lowest movement speed you will reach while using this skill,",
			"^8subject to acceleration and deceleration)",
			"",
			s_format("%d%% ^8(movement speed penalty from using skill)", 100 - base * 100),
			s_format("x %.2f) ^8(increased/reduced penalty)", 1 + inc / 100),
			s_format("x %.2f) ^8(more/less penalty)", more),
			s_format("= %.1f%% ^8(movement speed penalty)", 100 - speed * 100),
			"",
			s_format("100%% - %.1f%% ^8(100 - movement speed penalty)", 100 - speed * 100),
			s_format("= %.1f%% ^8(movement speed while casting)", speed * 100),
		}
	end
end)

return steps
