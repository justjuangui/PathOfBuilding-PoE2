-- Path of Building
--
-- Module: Trigger Plague Bearer
-- Stores part of the damage of your poison, and releases it in a nova.
--
local ipairs = ipairs
local s_format = string.format

local sources = LoadModule("Next/Triggers/Sources")

local steps = { }

-- Assumes that it is released when it is full, and that one skill at a time poisons a single target
function steps.plagueBearer(env, actor, context)
	if not context.plagueBearer then
		return
	end
	local calcs, skill, output = context.calcs, actor.mainSkill, actor.output
	local capacity = actor.modDB:Sum("BASE", nil, "PlagueBearerMaxDamage")
	local percent = actor.modDB:Sum("BASE", nil, "PlagueBearerStorageRate")
	local source, damage = nil, 0
	for _, candidate in ipairs(capacity > 0 and percent > 0 and env.player.activeSkillList or { }) do
		if candidate.activeEffect.grantedEffect.id ~= skill.activeEffect.grantedEffect.id and sources.isHitting(env, candidate, { includesFakeHits = true }) then
			local results = sources.getResults(calcs, env, candidate)
			local poison = results and results.Env.player.output.PoisonDPSUnmitigated or 0
			if poison > damage then
				source, damage = candidate, poison
			end
		end
	end
	output.PlagueBearerStored = source and capacity or 0
	output.PlagueBearerStorage = damage * percent / 100
	skill.skillData.unscalableDamage = true
	skill.skillData.PhysicalMin = output.PlagueBearerStored
	skill.skillData.PhysicalMax = output.PlagueBearerStored
	if not source then
		skill.infoMessage = "No active poison source for Plague Bearer"
		return
	end
	local name = calcs.getActiveSkillDisplayName(source)
	skill.infoMessage = "Plague Bearer source: " .. name
	output.PlagueBearerChargeTime = capacity / output.PlagueBearerStorage
	skill.skillModList:NewMod("AreaOfEffect", "MORE", skill.skillData.areaPerStoredPercent * 100, skill.activeEffect.grantedEffect.modSource)
	if actor.breakdown then
		actor.breakdown.PlagueBearerStorage = {
			"Strongest poison source on one target: " .. name,
			s_format("%.2f ^8(poison DPS before mitigation)", damage),
			s_format("x %g%% ^8(stored per second)", percent),
			s_format("= %.2f", output.PlagueBearerStorage),
		}
		actor.breakdown.PlagueBearerChargeTime = {
			s_format("%d ^8(maximum stored damage)", capacity),
			s_format("/ %.2f ^8(damage stored per second)", output.PlagueBearerStorage),
			s_format("= %.2fs ^8(time to fully charge)", output.PlagueBearerChargeTime),
		}
	end
end

return steps
