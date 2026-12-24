-- Path of Building
--
-- Module: Offence Ailments
-- Runs the ailment calculations for each weapon that attacks, or once for anything else, and combines the results.
--
local ipairs = ipairs

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

steps.ailmentThreshold = createStep(function(env, actor, skill, flags, context)
	-- Until something inflicts them. Impale isn't worked out: CalcOffence still has code for it, but with a chance that is always 0.
	for _, ailment in ipairs(data.ailmentTypeList) do
		flags[ailment:lower()] = false
	end
	flags.impale = false
	context.enemyThreshold = data.monsterAilmentThresholdTable[env.enemyLevel] * calcLib.mod(actor.enemy.modDB, nil, "EnemyAilmentThreshold")
	actor.output.EnemyAilmentThreshold = context.enemyThreshold
end)

steps.ailments = createStep(function(env, actor, skill, flags, context)
	for _, pass in ipairs(context.passList) do
		context.calcs.ailment(env, actor, skill, { pass = pass, offence = context })
	end
end)

steps.combinedEffects = createStep(function(env, actor, skill, flags, context)
	if not context.isAttack then
		return
	end
	for _, combined in ipairs(rules.combinedAilments) do
		if not combined.flag or flags[combined.flag] then
			context.combineStat(combined[1], combined[2], combined[3])
		end
	end
end)

return steps
