-- Path of Building
--
-- Module: Calculate Buff Effects
-- How strong buffs, auras, debuffs and curses are, and what your skills and those of minions have in common in applying them.
--
local ipairs = ipairs
local type = type
local m_floor = math.floor
local m_max = math.max
local m_min = math.min
local m_modf = math.modf
local t_insert = table.insert

local rules = LoadModule("Next/Calculate/Data")
local buffList = LoadModule("Next/Calculate/BuffList")
local skills = LoadModule("Next/Calculate/Skill")

local effects = { }

-- Modifiers for the effect that a buff has, by what is applied and to whom
local names = {
	buff = { "BuffEffect" },
	buffOnYou = { "BuffEffect", "BuffEffectOnSelf" },
	aura = { "AuraEffect", "BuffEffect" },
	auraOnYou = { "AuraEffect", "BuffEffect", "BuffEffectOnSelf", "AuraEffectOnSelf", "AuraBuffEffect", "SkillAuraEffectOnSelf" },
	auraOnTotem = { "AuraEffect", "BuffEffect", "AuraBuffEffect" },
	auraDebuff = { "AuraEffect", "BuffEffect", "DebuffEffect" },
	debuff = { "DebuffEffect" },
	curse = { "CurseEffect" },
	-- What whoever gets it has
	onSelf = { "BuffEffectOnSelf" },
	auraOnSelf = { "BuffEffectOnSelf", "AuraEffectOnSelf" },
	curseOnSelf = { "CurseEffectOnSelf" },
}
effects.names = names

-- Increases and multiplier of what applies it
---@param store ModStore
---@param list string[] From names
function effects.get(store, cfg, list)
	return store:Sum("INC", cfg, unpack(list)), store:More(cfg, unpack(list)) * calcLib.mod(store, cfg, "Magnitude")
end

-- The same, and those of who gets it
---@param receiver ModStore
function effects.getFor(store, cfg, list, receiver, receiverCfg, receiverList)
	local inc, more = effects.get(store, cfg, list)
	return inc + receiver:Sum("INC", receiverCfg, unpack(receiverList)), more * receiver:More(receiverCfg, unpack(receiverList))
end

---@return number multiplier
function effects.combine(inc, more)
	return (1 + inc / 100) * more
end

-- Modifiers that something else adds to auras or debuffs. The same one from several sources is added up.
---@param store ModStore
---@param name string Of the list with modifiers
---@return Mod[]
function effects.getExtraMods(store, cfg, name)
	local extra = { }
	for _, value in ipairs(store:List(cfg, name)) do
		local known
		for _, mod in ipairs(extra) do
			if modLib.compareModParams(mod, value.mod) then
				known = mod
				break
			end
		end
		if known then
			known.value = known.value + value.mod.value
		else
			t_insert(extra, copyTable(value.mod, true))
		end
	end
	return extra
end

-- Minions that aren't really there, such as your weapon in another form, get no buffs
---@return Actor? minion Of the main skill
function effects.getMinion(env)
	return env.minion and not env.minion.modDB:Flag(nil, "HiddenMonster") and env.minion or nil
end

-- Of the same aura from you and a party member only the strongest one applies
---@param kind "Aura"|"AuraDebuff"
function effects.isStrongerInParty(env, kind, name, multiplier)
	local aura = env.partyMembers.Aura[kind] and env.partyMembers.Aura[kind][name]
	return aura and (aura.effectMult / 100 > multiplier) or false
end

---@param actor Actor
---@param kind string? Such as "Aura", for modifiers that apply while affected by any of them
function effects.setAffectedBy(actor, name, kind)
	local conditions = actor.modDB.conditions
	if kind then
		conditions["AffectedBy" .. kind] = true
	end
	conditions[skills.getAffectedBy(name)] = true
end

-- Vaal auras also count as the aura that they are a version of
function effects.setAffectedByAura(actor, name)
	effects.setAffectedBy(actor, name, "Aura")
	if name:sub(1, 4) == "Vaal" then
		actor.modDB.conditions[skills.getAffectedBy(name:sub(6))] = true
	end
end

-- An aura and a debuff can have the same name
function effects.exportDebuff(context, name, multiplier, mods)
	local auras = context.exports.Aura
	auras[auras[name] and name .. "_Debuff" or name] = { effectMult = multiplier, modList = mods }
end

function effects.exportAura(context, name, multiplier, mods)
	local auras = context.exports.Aura
	if auras[name] then
		auras[name .. "_Debuff"] = auras[name]
	end
	auras[name] = { effectMult = multiplier, modList = mods }
end

---@return number
function effects.getStacks(skill, buff)
	local modList, cfg = skill.skillModList, skill.skillCfg
	if not buff.stackVar then
		return skill.skillData.stackCount or 1
	end
	local count = modList:Sum("BASE", cfg, "Multiplier:" .. buff.stackVar)
	local limit = buff.stackLimit or buff.stackLimitVar and modList:Sum("BASE", cfg, "Multiplier:" .. buff.stackLimitVar)
	return limit and m_min(count, limit) or count
end

local function scaleValue(value, scale)
	return m_floor(value) == value and m_modf(round(value * scale, 2)) or value * scale
end

-- The modifiers of an aura that your totems get as well, for a main skill that uses totems
---@return ModList
function effects.getTotemMods(skill, buff, extra)
	local result = new("ModList"):ModList()
	local scale = m_max(effects.combine(effects.get(skill.skillModList, skill.skillCfg, names.auraOnTotem)), 0)
	for _, list in ipairs({ extra, buff.modList }) do
		for _, mod in ipairs(list) do
			if rules.totemAuraMods[mod.name] or mod.name:match("Resist?M?a?x?$") then
				local copy = copyTable(mod)
				copy.name = "Totem" .. copy.name
				if scale ~= 1 and type(copy.value) == "number" then
					copy.value = scaleValue(copy.value, scale)
				end
				result:AddMod(copy)
			end
		end
	end
	return result
end

function effects.setTotemAffectedBy(env, name)
	local conditions = env.player.mainSkill.skillModList.conditions
	conditions[skills.getAffectedBy(name)] = true
	conditions.AffectedByAura = true
end

-- What an aura does to enemies
---@param store ModStore Whose auras may only affect themselves
---@return number multiplier
function effects.getAuraDebuffEffect(env, context, skill, store, name, mods)
	if store:Flag(nil, "SelfAurasOnlyAffectYou") then
		return 0
	end
	local multiplier = effects.combine(effects.get(skill.skillModList, skill.skillCfg, names.auraDebuff))
	effects.exportDebuff(context, name, multiplier, mods)
	return effects.isStrongerInParty(env, "AuraDebuff", name, multiplier) and 0 or multiplier
end

-- Which of two curses wins when there is only room for one
---@param name string
---@param skill ActiveSkill?
---@return number
function effects.getCursePriority(name, skill)
	local order = data.cursePriority
	local group = skill and skill.socketGroup
	local source, position = group and group.source or "", 1
	for index, gem in ipairs(group and group.gemList or { }) do
		if gem.gemData and gem.gemData.name == name then
			position = m_min(index, 8) -- anything higher gets as far as the priority of equipment
			break
		end
	end
	local slotPriority = order[baseWeaponSlotName(group and group.slot or "")] or 0
	if source ~= "" and (slotPriority == order["Ring 2"] or slotPriority == order["Ring 3"]) then
		-- Curses that rings give are equal. Only those of gems in a ring depend on which ring it is.
		slotPriority = order["Ring 1"]
	end
	local sourcePriority = skill and skill.skillTypes[SkillType.Aura] and order.CurseFromAura or source ~= "" and order.CurseFromEquipment or 0
	return (order[name] or 0) + position * order.SocketPriorityBase + slotPriority + sourcePriority
end

-- Modifiers of a warcry can count for every so much power
---@return ModList
function effects.scaleWarcry(mods, effect)
	local result = new("ModList"):ModList()
	for _, mod in ipairs(mods) do
		result:ScaleAddList({ mod }, effect * (mod[1].warcryPowerBonus or 1))
	end
	return result
end

effects.merge, effects.scale, effects.join = buffList.merge, buffList.scale, buffList.join

return effects
