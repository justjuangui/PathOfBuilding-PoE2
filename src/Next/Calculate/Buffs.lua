-- Path of Building
--
-- Module: Calculate Buffs
-- Starts the lists that skills add their buffs to, and applies them once all of them are known.
--
local ipairs = ipairs
local pairs = pairs

local rules = LoadModule("Next/Calculate/Data")
local effects = LoadModule("Next/Calculate/BuffEffects")
local skills = LoadModule("Next/Calculate/Skill")

local modifiers = LoadModule("Next/Calculate/Modifiers")

local steps = { }

function steps.startBuffs(env, actor, context)
	local minion = env.minion
	env.buffs, env.minionBuffs, env.debuffs = { }, { }, { }
	context.buffs, context.minionBuffs, context.debuffs = env.buffs, env.minionBuffs, env.debuffs
	context.curses, context.minionCurses = { }, { }
	context.empoweringWarcries = { }
	context.minionGetsRemnants = minion and not minion.hostile and (not minion.modDB:Flag(nil, "HiddenMonster") or minion.modDB:Flag(nil, "CanReceiveRemnantBuffs"))
end

function steps.applyBuffs(env, actor, context)
	local modDB, minion = env.modDB, env.minion
	for _, mods in pairs(context.buffs) do
		modDB:AddList(mods)
		modDB.multipliers.BuffOnSelf = (modDB.multipliers.BuffOnSelf or 0) + 1
		if minion then
			modifiers.addToMinion(mods, env.player.mainSkill.skillCfg, minion)
		end
	end
	for _, mods in pairs(minion and context.minionBuffs or { }) do
		minion.modDB:AddList(mods)
	end
	for _, mods in pairs(context.debuffs) do
		env.enemyDB:AddList(mods)
	end
end

-- The configured number of impales, or all of them when it is left out
function steps.impaleStacks(env)
	local modDB, enemyDB, name = env.modDB, env.enemyDB, "Multiplier:ImpaleStacks"
	local most = modDB:Sum("BASE", nil, "ImpaleStacksMax") * (1 + modDB:Sum("BASE", nil, "ImpaleAdditionalDurationChance") / 100)
	if not enemyDB:HasMod("BASE", nil, name) then
		enemyDB:NewMod(name, "BASE", most, "Config", { type = "Condition", var = "Combat" })
	elseif enemyDB:Sum("BASE", nil, name) > most then
		enemyDB:ReplaceMod(name, "BASE", most, "Config", { type = "Condition", var = "Combat" })
	end
end

local function addAura(modDB, mods)
	modDB:ScaleAddList(mods, effects.combine(modDB:Sum("INC", nil, unpack(effects.names.auraOnSelf)), modDB:More(nil, unpack(effects.names.auraOnSelf))))
end

-- "You and nearby allies have", which isn't a skill
function steps.extraAuras(env, actor, context)
	local modDB, minion = env.modDB, effects.getMinion(env)
	local usesTotem, exported = skills.getFlags(env, env.player.mainSkill).totem, new("ModList"):ModList()
	context.exports.Aura.extraAura = { effectMult = 1, modList = exported }
	for _, value in ipairs(modDB:List(nil, "ExtraAura")) do
		local mod = value.mod
		if not value.onlyAllies then
			addAura(modDB, { mod })
			modDB.multipliers.BuffOnSelf = (modDB.multipliers.BuffOnSelf or 0) + (value.notBuff and 0 or 1)
		end
		if not modDB:Flag(nil, "SelfAurasCannotAffectAllies") then
			if minion then
				addAura(minion.modDB, { mod })
			end
			exported:AddMod(mod)
			if usesTotem and not rules.notForTotems[mod.name] then
				local copy = copyTable(mod)
				copy.name = mod.name:match("Condition:") and mod.name:gsub("Condition:", "Condition:Totem") or "Totem" .. mod.name
				modDB:AddMod(copy)
			end
		end
	end
	for _, aura in pairs(env.partyMembers.Aura.extraAura or { }) do
		addAura(modDB, aura.modList)
		if minion then
			addAura(minion.modDB, aura.modList)
		end
	end
end

return steps
