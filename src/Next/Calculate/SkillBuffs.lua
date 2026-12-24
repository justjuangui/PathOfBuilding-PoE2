-- Path of Building
--
-- Module: Calculate Skill Buffs
-- Buffs, warcries, auras, debuffs and curses of your skills. The steps run for one skill at a time, all of them, because the conditions that a
-- buff sets also count for the skills after it.
--
local ipairs = ipairs
local m_floor = math.floor
local m_max = math.max
local m_min = math.min
local s_format = string.format
local t_insert = table.insert

local effects = LoadModule("Next/Calculate/BuffEffects")
local skills = LoadModule("Next/Calculate/Skill")
local names, get, getFor, combine, scale, merge = effects.names, effects.get, effects.getFor, effects.combine, effects.scale, effects.merge

local steps = { }

-- What applies each type of buff
---@type table<string, fun(env: Env, skill: ActiveSkill, buff: table, context: table)>
local apply = { }

-- Buffs from a support use the modifiers of the player instead of those of the skill
local function getOwner(env, skill, buff)
	if buff.activeSkillBuff then
		return skill.skillModList, skill.skillCfg
	end
	return env.modDB
end

local function exportBuff(env, skill, buff, context, store, cfg, ownInc)
	local inc, more = get(store, cfg, names.buff)
	local effect = combine(inc + ownInc, more)
	local auras = context.exports.Aura
	auras.otherEffects = auras.otherEffects or { }
	if buff.remnantsAffectAllies then
		-- Scaled before it is exported, so that of two of them the strongest modifiers count
		auras.otherEffects[buff.name] = auras.otherEffects[buff.name] or { effectMult = 1 }
		merge(scale(effect, buff.modList), auras.otherEffects[buff.name], "modList")
	else
		auras.otherEffects[buff.name] = { effectMult = effect, modList = buff.modList }
	end
end

function apply.Buff(env, skill, buff, context)
	if not env.mode_buffs or skills.getFlags(env, skill).totem and not buff.allowTotemBuff then
		return
	end
	local modList, minion = skill.skillModList, env.minion
	local store, cfg = getOwner(env, skill, buff)
	local ownEffect = buff.name:gsub(" ", "") .. "Effect"
	if not buff.applyNotPlayer and not buff.remnantsAffectAllies then
		skill.buffSkill = true
		effects.setAffectedBy(env.player, buff.name)
		local inc, more = get(store, cfg, names.buffOnYou)
		inc = inc + store:Sum("INC", cfg, "BuffEffectOnPlayer") + modList:Sum("INC", cfg, ownEffect)
		merge(scale(combine(inc, more), buff.modList), context.buffs, buff.name)
	end
	if minion and not minion.hostile and (buff.applyMinions or buff.applyAllies or buff.remnantsAffectAllies and context.minionGetsRemnants
		or modList:Flag(nil, "BuffAppliesToAllies") and effects.getMinion(env)) then
		skill.minionBuffSkill = true
		effects.setAffectedBy(minion, buff.name)
		merge(scale(combine(getFor(store, cfg, names.buff, minion.modDB, nil, names.onSelf)), buff.modList), context.minionBuffs, buff.name)
	end
	if context.isExporting and (buff.remnantsAffectAllies or buff.applyAllies or modList:Flag(nil, "BuffAppliesToAllies", "BuffAppliesToPartyMembers")) then
		exportBuff(env, skill, buff, context, store, cfg, modList:Sum("INC", cfg, ownEffect))
	end
end

-- Attacks that a warcry empowers. The first weapon that attacks uses them, see Hit/Warcries.lua.
local function addEmpowers(env, skill, buff, context, name, power)
	local modList, modDB, breakdown = skill.skillModList, env.modDB, env.player.breakdown
	local cap, per = modList:Sum("BASE", nil, "WarcryPowerCap"), modList:Sum("BASE", nil, "WarcryPowerPer")
	local base = modList:Sum("BASE", env.player.mainSkill.skillCfg, name .. "EmpoweredAttacks") + m_floor(m_min(power, cap) / per)
	-- Not a number for a warcry that has no power
	if not (base > 0) then
		return
	end
	local extra, more = modList:Sum("BASE", nil, "ExtraEmpoweredAttacks"), modList:More(nil, "ExtraEmpoweredAttacks")
	local total = (base + extra) * more
	modDB:NewMod("Num" .. name .. "Empowers", "BASE", total)
	if not context.empoweringWarcries[buff.name] then
		context.empoweringWarcries[buff.name] = true
		modDB:NewMod("Multiplier:EmpoweringWarcryCount", "BASE", 1, buff.name)
	end
	if breakdown then
		breakdown[name .. "EmpoweringWarcryCount"] = {
			s_format("(%d / %d) ^8(Power / per = base)", m_min(power, cap), per),
			s_format("= ((%.2f + %.2f) x %.2f) ^8((base + extra) x more)", base, extra, more),
			s_format("= %.2f", total),
		}
	end
end

function apply.Warcry(env, skill, buff, context)
	if not env.mode_buffs then
		return
	end
	local modDB, modList, cfg = env.modDB, skill.skillModList, skill.skillCfg
	local power = modDB:Override(nil, "WarcryPower") or m_max(modDB:Sum("BASE", nil, "WarcryPower") * (1 + modDB:Sum("INC", nil, "WarcryPower") / 100), modDB:Sum("BASE", nil, "MinimumWarcryPower"))
	local name = buff.name:gsub(" Cry", ""):gsub("'s", ""):gsub(" ", "")
	addEmpowers(env, skill, buff, context, name, power)
	if modList:Flag(nil, "CannotShareWarcryBuffs") then
		return
	end
	for _, mod in ipairs(buff.modList) do
		local tag = mod[1]
		if tag and tag.effectType == "Warcry" and tag.div then
			tag.warcryPowerBonus = m_floor((tag.limit and m_min(power, tag.limit) or power) / tag.div)
		end
	end
	local uptime = modDB:Flag(nil, "Condition:WarcryMaxHit") and 1
		or m_min(calcSkillDuration(modList, cfg, skill.skillData, env, env.enemyDB) / calcSkillCooldown(modList, cfg, skill.skillData), 1)
	if not buff.applyNotPlayer and not modDB:Flag(nil, "CannotGainWarcryBuffs") then
		skill.buffSkill = true
		effects.setAffectedBy(env.player, name)
		local inc, more = get(modList, cfg, names.buffOnYou)
		merge(effects.scaleWarcry(buff.modList, combine(inc + modList:Sum("INC", cfg, "BuffEffectOnPlayer"), more) * uptime), context.buffs, buff.name)
	end
	local minion = effects.getMinion(env)
	if minion then
		skill.minionBuffSkill = true
		effects.setAffectedBy(minion, name)
		merge(effects.scaleWarcry(buff.modList, combine(getFor(modList, cfg, names.buff, minion.modDB, cfg, names.onSelf)) * uptime), context.minionBuffs, buff.name)
	end
	if context.isExporting then
		context.exports.Warcry[buff.name] = { effectMult = combine(get(modList, cfg, names.buff)) * uptime, modList = effects.join(buff.modList) }
	end
end

-- Modifiers that make an aura affect enemies, for one that doesn't do that by itself
local function applyExtraDebuff(env, skill, buff, context)
	local modDB, cfg = env.modDB, skill.skillCfg
	local extra = effects.getExtraMods(modDB, cfg, "ExtraAuraDebuffEffect")
	if not env.mode_effective or not extra[1] or modDB:Flag(nil, "SelfAurasOnlyAffectYou") then
		return
	end
	for _, other in ipairs(skill.buffList) do
		if other.type == "AuraDebuff" then
			return
		end
	end
	skill.debuffSkill = true
	-- The effect of the aura only counts for party members
	local mods = effects.join(extra)
	effects.getAuraDebuffEffect(env, context, skill, modDB, buff.name, mods)
	merge(mods, context.debuffs, buff.name)
end

function apply.Aura(env, skill, buff, context)
	if not env.mode_buffs then
		return
	end
	local modDB, modList, cfg, minion = env.modDB, skill.skillModList, skill.skillCfg, effects.getMinion(env)
	local extra = effects.getExtraMods(modDB, cfg, "ExtraAuraEffect")
	if not skill.skillData.auraCannotAffectSelf then
		local effect = combine(get(modList, cfg, names.auraOnYou))
		if modDB:Flag(nil, "AlliesAurasCannotAffectSelf") or not effects.isStrongerInParty(env, "Aura", buff.name, effect) then
			skill.buffSkill = true
			effects.setAffectedByAura(env.player, buff.name)
			merge(scale(effect, buff.modList, extra), context.buffs, buff.name)
		end
	end
	local canAffectAllies = not modDB:Flag(nil, "SelfAurasCannotAffectAllies", "SelfAuraSkillsCannotAffectAllies")
	if canAffectAllies and not modDB:Flag(nil, "SelfAurasOnlyAffectYou") then
		if minion and (not minion.hostile or modDB:Flag(nil, "AurasAffectEnemies")) then
			local effect = combine(getFor(modList, cfg, names.aura, minion.modDB, cfg, names.auraOnSelf))
			if not effects.isStrongerInParty(env, "Aura", buff.name, effect) then
				skill.minionBuffSkill = true
				effects.setAffectedBy(minion, buff.name, "Aura")
				merge(scale(effect, buff.modList, extra), context.minionBuffs, buff.name)
			end
		end
		effects.exportAura(context, buff.name, combine(get(modList, cfg, names.aura)), effects.join(buff.modList, extra))
	end
	if canAffectAllies and skills.getFlags(env, env.player.mainSkill).totem then
		skill.totemBuffSkill = true
		effects.setTotemAffectedBy(env, buff.name)
		merge(effects.getTotemMods(skill, buff, extra), context.buffs, "Totem " .. buff.name)
	end
	applyExtraDebuff(env, skill, buff, context)
end

function apply.Debuff(env, skill, buff, context)
	local modList, cfg, stacks = skill.skillModList, skill.skillCfg, effects.getStacks(skill, buff)
	if not env.mode_effective or stacks <= 0 then
		return
	end
	skill.debuffSkill = true
	effects.setAffectedBy(env.enemy, buff.name)
	effects.setAffectedBy(env.player, buff.name)
	local effect, extra = 0, { }
	if buff.type == "AuraDebuff" then
		extra = effects.getExtraMods(env.modDB, cfg, "ExtraAuraDebuffEffect")
		-- A plain list, since copying a ModList goes wrong for auras of mines
		local mods = { }
		for _, list in ipairs({ buff.modList, extra }) do
			for _, mod in ipairs(list) do
				t_insert(mods, mod)
			end
		end
		effect = effects.getAuraDebuffEffect(env, context, skill, env.modDB, buff.name, mods)
	else
		-- Some debuffs have a magnitude of their own
		effect = combine(get(modList, cfg, names.debuff)) * calcLib.mod(modList, cfg, buff.name:gsub(" ", "") .. "Magnitude")
	end
	local mods = scale(effect * stacks, buff.modList, extra)
	if skill.skillData.stackCount or buff.stackVar then
		mods:NewMod("Multiplier:" .. buff.name .. "Stack", "BASE", stacks, buff.name)
	end
	merge(mods, context.debuffs, buff.name)
end
apply.AuraDebuff = apply.Debuff

function apply.Curse(env, skill, buff, context)
	local modDB, enemyDB, modList, cfg, skillData = env.modDB, env.enemyDB, skill.skillModList, skill.skillCfg, skill.skillData
	local isMark, isAura = skill.skillTypes[SkillType.Mark], skill.skillTypes[SkillType.Aura]
	modDB.conditions["SelfCast" .. buff.name:gsub(" ", "")] = not (skill.skillTypes[SkillType.Triggered] or isAura)
	local canCurse = not enemyDB:Flag(nil, "Hexproof") or modDB:Flag(nil, "CursesIgnoreHexproof") or skillData.ignoreCurseLimit or skillData.ignoreHexproof
	if not isMark and not (env.mode_effective and canCurse) then
		return
	end
	local inc, more = get(modList, cfg, names.curse)
	inc = inc + enemyDB:Sum("INC", nil, "CurseEffectOnSelf") + (isAura and modList:Sum("INC", cfg, "AuraEffect") or 0)
	-- What makes curses weaker on bosses, which doesn't count for marks
	local onEnemy = isMark and 1 or enemyDB:More(nil, "CurseEffectOnSelf")
	-- Blasphemy does nothing when your auras only affect you
	local effect = isAura and modDB:Flag(nil, "SelfAurasOnlyAffectYou") and 0 or combine(inc, more * onEnemy)
	local mods = new("ModList"):ModList()
	mods:ScaleAddList(buff.modList, effect, true)
	t_insert(context.curses, {
		name = buff.name,
		priority = effects.getCursePriority(buff.name, skill),
		isMark = isMark,
		ignoreCurseLimit = not isMark and (modDB:Flag(cfg, "CursesIgnoreCurseLimit") or skillData.ignoreCurseLimit or modList:Flag(nil, "CursesIgnoreCurseLimit")) or false,
		socketedCursesHexLimit = modDB:Flag(cfg, "SocketedCursesAdditionalLimit"),
		modList = mods,
	})
	if context.isExporting then
		context.exports.Curse[buff.name] = { isMark = isMark, effectMult = isMark and effect or combine(inc, more), modList = buff.modList }
	end
end

function steps.buffs(env, actor, context)
	local skill = context.activeSkill
	for _, buff in ipairs(context.calcs.getSkillBuffs(env, skill, skill.skillModList)) do
		local isActive = (not buff.cond or skill.skillModList:GetCondition(buff.cond, skill.skillCfg)) and (not buff.enemyCond or env.enemyDB:GetCondition(buff.enemyCond))
		if isActive and apply[buff.type] then
			apply[buff.type](env, skill, buff, context)
		end
	end
end

-- Debuffs that a skill can apply with its hits
function steps.appliedByHits(env, actor, context)
	local skill, modDB, modList = context.activeSkill, env.modDB, context.activeSkill.skillModList
	if modList:Flag(nil, "Condition:CanWither") or skill.minion and env.minion and env.minion.modDB:Flag(nil, "Condition:CanWither") then
		local effect = skill.minion and 5 or m_floor(5 * (1 + modDB:Sum("INC", nil, "WitherEffect") / 100))
		modDB:NewMod("WitherEffectStack", "MAX", effect)
		if not skill.minion and modDB:Flag(nil, "WitheredAddsChaosHitDamageTaken") then
			modDB:NewMod("WitherChaosHitEffectStack", "MAX", effect)
		end
	end
	for _, name in ipairs({ "ApplyCriticalWeakness", "CanParry" }) do
		if modList:Flag(nil, name) then
			modDB:NewMod(name, "FLAG", true)
		end
	end
end

-- Lowers the fire resistance of ignited enemies, once
function steps.combustion(env, actor, context)
	local skill = context.activeSkill
	local isHitting = skill.skillTypes[SkillType.Damage] or skill.skillTypes[SkillType.Attack]
	if context.hasCombustion or not isHitting or not env.enemyDB:Flag(nil, "Condition:Ignited") then
		return
	end
	for _, support in ipairs(skill.supportList) do
		if support.grantedEffect.name == "Combustion" then
			if not skill.skillModList:Flag(skill.skillCfg, "CannotIgnite") then
				env.enemyDB:NewMod("FireResist", "BASE", skill.skillModList:Sum("BASE", skill.skillCfg, "CombustionFireResist"), "Combustion", { type = "GlobalEffect", effectType = "Debuff", effectName = "Combustion" }, { type = "Condition", var = "Ignited" })
				context.hasCombustion = true
			end
			break
		end
	end
end

return steps
