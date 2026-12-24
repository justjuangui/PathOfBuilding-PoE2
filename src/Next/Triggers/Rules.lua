-- Path of Building
--
-- Module: Trigger Rules
-- Finds out what triggers the main skill. The other steps only run for the kind of trigger they are for.
--
local ipairs = ipairs
local s_format = string.format

local rules = LoadModule("Next/Triggers/Data")
local sources = LoadModule("Next/Triggers/Sources")

local steps = { }

-- The meta gem that the main skill is socketed in
local function findMetaSkill(env, skill)
	for _, candidate in ipairs(env.player.activeSkillList) do
		if candidate.skillTypes[SkillType.Meta] and candidate.socketGroup == skill.socketGroup and candidate.activeEffect.srcInstance == skill.triggeredBy.srcInstance then
			return candidate
		end
	end
end

function steps.rule(env, actor, context)
	local skill = actor and actor.mainSkill
	if not skill or sources.getFlags(env, skill).disable then
		return
	end
	local rule = rules.rules[skill.activeEffect.grantedEffect.id]
	if rule and rule.isPlagueBearer then
		context.plagueBearer = true
	elseif rule then
		context.events = { rule = rule }
	elseif skill.triggeredBy and skill.skillData.energyPerCastTimeMs then
		-- Other triggers, such as Blasphemy, don't use Energy and keep their own flags
		local metaGem = rules.metaGems[skill.triggeredBy.grantedEffect.id]
		local metaSkill = findMetaSkill(env, skill)
		local name = (metaSkill and metaSkill.activeEffect or skill.triggeredBy).grantedEffect.name
		if metaGem and metaSkill then
			context.energy = { metaGem = metaGem, metaSkill = metaSkill, name = name }
		else
			sources.assumeSelfCast(skill, s_format("%s is not supported yet", name))
		end
	end
end

-- Not a step: whether the results of a skill depend on other skills, so that they can't be cached by its own modifiers
function steps.hasTriggerConfig(skill)
	return rules.rules[skill.activeEffect.grantedEffect.id] ~= nil
end

return steps
