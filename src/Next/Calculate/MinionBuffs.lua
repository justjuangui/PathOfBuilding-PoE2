-- Path of Building
--
-- Module: Calculate Minion Buffs
-- Buffs, debuffs and curses of the skills of your minions, for those that are turned on in the configuration.
-- Auras of minions are missing: CalcPerform stops with an error for those, and no minion has one at the moment.
--
local ipairs = ipairs
local t_insert = table.insert

local effects = LoadModule("Next/Calculate/BuffEffects")
local names, get, getFor, combine, scale, merge = effects.names, effects.get, effects.getFor, effects.combine, effects.scale, effects.merge

local steps = { }

---@type table<string, fun(env: Env, skill: ActiveSkill, buff: table, context: table, minion: Actor)> minion: who uses the skill
local apply = { }

function apply.Buff(env, skill, buff, context, minion)
	if not env.mode_buffs or not skill.skillData.enable then
		return
	end
	local modDB, cfg, store = env.modDB, buff.activeSkillBuff and skill.skillCfg, buff.activeSkillBuff and skill.skillModList or minion.modDB
	if buff.applyAllies then
		skill.buffSkill = true
		effects.setAffectedBy(env.player, buff.name)
		local inc = store:Sum("INC", cfg, "BuffEffect", "BuffEffectOnPlayer") + modDB:Sum("INC", nil, "BuffEffectOnSelf")
		local more = store:More(cfg, "BuffEffect", "BuffEffectOnPlayer") * modDB:More(nil, "BuffEffectOnSelf") * calcLib.mod(skill.skillModList, cfg, "Magnitude")
		merge(scale(combine(inc, more), buff.modList), context.buffs, buff.name)
		-- Without its effect as well, so a buff never gets weaker than it was
		merge(buff.modList, context.buffs, buff.name)
		if context.isExporting then
			local auras = context.exports.Aura
			auras.otherEffects = auras.otherEffects or { }
			auras.otherEffects[buff.name] = { effectMult = combine(store:Sum("INC", cfg, "BuffEffect"), store:More(cfg, "BuffEffect")), modList = buff.modList }
		end
	end
	local receiver = effects.getMinion(env)
	if receiver and receiver ~= minion and not buff.applyAllies then
		receiver = nil
	end
	if receiver or buff.applyMinions then
		skill.minionBuffSkill = true
		effects.setAffectedBy(receiver or minion, buff.name)
		merge(scale(combine(get(store, cfg, env.minion == minion and names.buffOnYou or names.buff)), buff.modList), context.minionBuffs, buff.name)
		merge(buff.modList, context.minionBuffs, buff.name)
	end
end

function apply.Curse(env, skill, buff, context)
	local enemyDB = env.enemyDB
	if env.mode_effective and skill.skillData.enable and (not enemyDB:Flag(nil, "Hexproof") or skill.skillTypes[SkillType.Mark]) then
		t_insert(context.minionCurses, {
			name = buff.name,
			priority = effects.getCursePriority(buff.name, skill),
			modList = scale(combine(getFor(skill.skillModList, skill.skillCfg, names.curse, enemyDB, nil, names.curseOnSelf)), buff.modList),
		})
	end
end

function apply.Debuff(env, skill, buff, context, minion)
	local modList, cfg, stacks = skill.skillModList, skill.skillCfg, effects.getStacks(skill, buff)
	if not env.mode_effective or stacks <= 0 then
		return
	end
	skill.debuffSkill = true
	local effect
	if buff.type == "AuraDebuff" then
		-- Yours already applies, or that of another minion
		local isActive = env.enemyDB.conditions["AffectedBy" .. buff.name:gsub(" ", "")]
		effect = isActive and 0 or effects.getAuraDebuffEffect(env, context, skill, modList, buff.name, buff.modList)
	else
		effect = combine(modList:Sum("INC", cfg, "DebuffEffect"), modList:More(cfg, "DebuffEffect"))
	end
	effects.setAffectedBy(env.enemy, buff.name)
	if effects.getMinion(env) == minion then
		effects.setAffectedBy(minion, buff.name)
	end
	local mods = scale(effect * stacks, buff.modList)
	if skill.skillData.stackCount or buff.stackVar then
		-- Nothing for a debuff that counts its stacks itself
		mods:NewMod("Multiplier:" .. buff.name .. "Stack", "BASE", skill.skillData.stackCount, buff.name)
	end
	merge(mods, context.debuffs, buff.name)
end
apply.AuraDebuff = apply.Debuff

function steps.minions(env, actor, context)
	local minion = context.activeSkill.minion
	for _, skill in ipairs(minion and minion.activeSkillList or { }) do
		for _, buff in ipairs(skill.buffList) do
			if apply[buff.type] then
				apply[buff.type](env, skill, buff, context, minion)
			end
		end
	end
end

return steps
