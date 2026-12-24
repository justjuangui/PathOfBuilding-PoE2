-- Path of Building
--
-- Module: Offence Explosions
-- Damage from the life of corpses and enemies, and damage that a skill can't deal.
--
local ipairs = ipairs

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

steps.explosions = createStep(function(env, actor, skill, flags, context)
	local skillData = skill.skillData
	local prepare = skill.activeEffect.grantedEffect.preDamageFunc
	if prepare then
		prepare(skill, actor.output, actor.breakdown)
	end
	local life = skillData.corpseLife or env.enemyLevel and data.monsterLifeTable[env.enemyLevel] or 100
	context.monsterLife = life
	if skillData.explodeCorpse then
		local damage = life * (skillData.corpseExplosionLifeMultiplier or skillData.selfFireExplosionLifeMultiplier)
		local damageType = skillData.corpseExplosionDamageType or "Physical"
		skillData[damageType .. "BonusMin"] = damage
		skillData[damageType .. "BonusMax"] = damage
	end
	if flags.monsterExplode then
		for _, damageType in ipairs(rules.damageTypes) do
			local damage = (skillData[damageType .. "EffectiveExplodePercentage"] or 0) * life / 100
			skillData[damageType .. "Min"] = damage
			skillData[damageType .. "Max"] = damage
		end
	end
end)

steps.disabledDamage = createStep(function(env, actor, skill, flags, context)
	local modList, cfg = skill.skillModList, skill.skillCfg
	context.canDealDamageOverTime = not modList:Flag(cfg, "DealNoDamageOverTime")
	context.canDeal = { }
	context.damageDisableMods = actor.breakdown and { }
	for _, damageType in ipairs(rules.damageTypes) do
		context.canDeal[damageType] = not modList:Flag(cfg, "DealNo" .. damageType, "DealNoDamage")
		if actor.breakdown and not context.canDeal[damageType] then
			context.damageDisableMods[damageType] = modList:Tabulate("FLAG", cfg, "DealNo" .. damageType, "DealNoDamage")
		end
	end
end)

return steps
