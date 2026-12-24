-- Path of Building
--
-- Module: Calculate Allies
-- Life of the allies that take damage before you, and what Abyssal Wasting gives.
--
local ipairs = ipairs
local pairs = pairs
local m_modf = math.modf
local t_insert = table.insert

local getFlags = LoadModule("Next/Calculate/Skill").getFlags

local modifiers = LoadModule("Next/Calculate/Modifiers")

local steps = { }

-- A minion that isn't the one of the main skill has no modifiers yet
local function prepareMinion(env, context, skill)
	local minion = skill.minion
	minion.output = minion.output or { }
	modifiers.startMinion(context.calcs, env, skill)
	modifiers.addToMinion(skill.skillModList, skill.skillCfg, minion)
	modifiers.addMinionKeystones(env, minion)
	for _, mods in pairs(context.buffs) do
		modifiers.addToMinion(mods, skill.skillCfg, minion)
	end
	context.calcs.actorAttributes(env, minion, minion.mainSkill)
end

---@param isIncluded fun(skill: ActiveSkill, flags: table<string, boolean>): any
---@return number total, { name: string, life: number, loyaltyRedirect: number? }[]
local function getLife(env, context, isIncluded)
	local total, list, seen = 0, { }, { }
	for _, skill in ipairs(env.player.activeSkillList) do
		local minion, flags = skill.minion, getFlags(env, skill)
		if minion and not seen[minion] and not flags.disable and isIncluded(skill, flags) then
			seen[minion] = true
			if minion ~= env.minion then
				prepareMinion(env, context, skill)
			end
			context.calcs.doActorLifeManaSpirit(minion, true)
			total = total + minion.output.Life
			t_insert(list, {
				name = minion.minionData and minion.minionData.name or skill.activeEffect.grantedEffect.name,
				life = minion.output.Life,
				loyaltyRedirect = skill.skillData.loyaltyRedirect,
			})
		end
	end
	return total, list
end

local function canBeDamaged(skill)
	return not skill.skillTypes[SkillType.MinionsAreUndamagable]
end

-- Only EHP needs the life of allies, so it is left out along with it
function steps.allyLife(env, actor, context)
	local modDB, redirect = env.modDB, context.loyaltyRedirect
	if not context.skipEHP and modDB:HasMod("BASE", nil, "TakenFromSpectresBeforeYou") and not modDB:Override(nil, "TotalSpectreLife") then
		local total, list = getLife(env, context, function(skill, flags) return flags.spectre and canBeDamaged(skill) end)
		modDB:NewMod("TotalSpectreLife", "BASE", total, "Spectres")
		env.player.spectreLifeList = list
	end
	local forAll = modDB:HasMod("BASE", nil, "TakenFromCompanionBeforeYou", "TakenFromCompanionBeforeYouFromDeflected")
	if not context.skipEHP and (forAll or redirect) and not modDB:Override(nil, "TotalCompanionLife") then
		local total, list = getLife(env, context, function(skill)
			return skill.skillTypes[SkillType.Companion] and canBeDamaged(skill) and (forAll or skill.skillData.loyaltyRedirect)
		end)
		modDB:NewMod("TotalCompanionLife", "BASE", total, "Companions")
		env.player.companionLifeList = list
	end
	-- Loyalty and Romira's Requital share damage across all supported companions
	if redirect then
		modDB:NewMod("TakenFromCompanionBeforeYou", "BASE", redirect, "Supported Companions")
	end
end

function steps.abyssalWastingBonuses(env)
	local modDB, enemyDB = env.modDB, env.enemyDB
	if not enemyDB:Flag(env.player.mainSkill.skillCfg, "AbyssalWasted") then
		return
	end
	local effect = 1 + modDB:Sum("INC", nil, "AbyssalWastingEffect") / 100
	for _, value in ipairs(modDB:List(nil, "AbyssalWastingAlsoGrants")) do
		local mod = copyTable(value.mod)
		if not value.unscalable then
			mod.value = m_modf(round(mod.value * effect, 2))
		end
		(value.applyToEnemy and enemyDB or modDB):AddMod(mod)
	end
end

return steps
