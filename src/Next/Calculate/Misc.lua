-- Path of Building
--
-- Module: Calculate Misc
-- Buffs and debuffs that aren't skills, such as Onslaught, Fortification and Rage. Runs for the player, the minion and the enemy.
--
local ipairs = ipairs
local m_floor = math.floor
local m_max = math.max
local m_min = math.min

local data = data
local rules = LoadModule("Next/Calculate/Data")
local modifiers = LoadModule("Next/Calculate/Modifiers")

local steps = { }

-- Nearly everything here needs combat
local function inCombat(func)
	return function(env, actor, context)
		if env.mode_combat then
			func(env, actor, actor.modDB, actor.output, context)
		end
	end
end

local function getEffect(modDB, ...)
	return 1 + modDB:Sum("INC", nil, "BuffEffectOnSelf", ...) / 100
end

steps.minimums = inCombat(function(env, actor, modDB)
	if env.player.mainSkill.baseSkillModList:Flag(nil, "Cruelty") then
		modDB.multipliers.Cruelty = modDB:Override(nil, "Cruelty") or 40
	end
	modDB.multipliers.Rage = m_max(modDB:Sum("BASE", nil, "MinimumRage"), modDB.multipliers.Rage or 0)
end)

steps.fortification = inCombat(function(env, actor, modDB, output)
	local party = env.partyMembers
	local allied = modDB:Flag(nil, "YourFortifyEqualToParent") and actor.parent.output.FortificationStacks
		or party.modDB:Flag(nil, "PartyMemberFortifyEqualToYours") and party.output.FortificationStacks or 0
	local minimum = modDB:Sum("BASE", nil, "MinimumFortification")
	if minimum > 0 or allied > 0 then
		modDB.conditions.Fortified = true
	end
	if not modDB:Flag(nil, "Fortified") and modDB:Sum("BASE", nil, "Multiplier:Fortification") <= 0 then
		return
	end
	local most = modDB:Override(nil, "MaximumFortification") or modDB:Sum("BASE", nil, "MaximumFortification")
	minimum = m_min(minimum, most)
	local stacks = modDB:Override(nil, "FortificationStacks") or allied > 0 and allied or minimum > 0 and minimum or most
	output.FortificationStacks = stacks
	if not modDB:Flag(nil, "Condition:NoFortificationMitigation") then
		modDB:NewMod("DamageTakenWhenHit", "MORE", -m_floor(getEffect(modDB) * stacks), "Fortification")
	end
	if stacks >= most then
		modDB:NewMod("Condition:HaveMaximumFortification", "FLAG", true, "")
	end
	modDB.multipliers.BuffOnSelf = (modDB.multipliers.BuffOnSelf or 0) + 1
end)

local function isSelfCast(actor)
	local gem = actor.mainSkill and actor.mainSkill.activeEffect.srcInstance
	return gem and gem.selfCast
end

local function getPerCharge(env, mod)
	local most = env.itemModDB.multipliers[mod.flask .. "MaxCharges"] or 0
	return m_min(env.modDB:Override(nil, mod.override) or most, most) * data.gameConstants[mod.perCharge]
end

steps.buffs = inCombat(function(env, actor, modDB, output)
	for _, buff in ipairs(rules.miscBuffs) do
		if modDB:Flag(nil, buff.flag) and (not buff.isForSelfCast or isSelfCast(actor)) then
			if buff.condition then
				modDB.conditions[buff.condition] = true
			end
			local effect = not buff.isFixed and getEffect(modDB, buff.effect) or 1
			for _, mod in ipairs(buff.mods) do
				local value = mod.perCharge and getPerCharge(env, mod) or mod[3]
				if mod.scales then
					-- Rounded before it is multiplied, for what is two or minus one times something else
					value = (mod.isExact and value * effect or m_floor(value * effect)) * (mod.times or 1)
				end
				if mod.flag then
					modDB:NewMod(mod[1], mod[2], value, buff.source, ModFlag[mod.flag])
				else
					modDB:NewMod(mod[1], mod[2], value, buff.source, mod.tag)
				end
			end
		end
	end
	if modDB:Flag(nil, "Condition:PhantasmalMight") then
		-- One of them is counted already
		modDB.multipliers.BuffOnSelf = (modDB.multipliers.BuffOnSelf or 0) + (output.ActivePhantasmLimit or 1) - 1
	end
end)

steps.elusive = inCombat(function(env, actor, modDB, output)
	if not modDB:Flag(nil, "Elusive") then
		return
	end
	local fromSkill = modDB:Max({ source = "Skill" }, "ElusiveEffect") or 0
	local effect = (1 + (modDB:Sum("INC", nil, "ElusiveEffect", "BuffEffectOnSelf") + fromSkill) / 100) * modDB:More(nil, "ElusiveEffect", "BuffEffectOnSelf") * 100
	modDB:NewMod("ElusiveEffect", "INC", fromSkill, "Max Skill Effect")
	-- It wears off, so this is the average unless the configuration says something else
	local override = modDB:Override(nil, "ElusiveEffect")
	output.ElusiveEffectMod = override and m_min(override, effect) or (effect + (modDB:Override(nil, "ElusiveEffectMinThreshold") or 0)) / 2
	modDB.conditions.Elusive = true
	modDB:NewMod("AvoidAllDamageFromHitsChance", "BASE", m_floor(15 * (output.ElusiveEffectMod / 100)), "Elusive")
	modDB:NewMod("MovementSpeed", "INC", m_floor(30 * (output.ElusiveEffectMod / 100)), "Elusive")
end)

steps.withered = inCombat(function(env, actor, modDB)
	local enemyDB, stacks = actor.enemy.modDB, { type = "Multiplier", var = "WitheredStack", limit = 10 }
	local effect, onHit = modDB:Max(nil, "WitherEffectStack"), modDB:Max(nil, "WitherChaosHitEffectStack")
	if effect then
		modDB:NewMod("Condition:CanWither", "FLAG", true, "Config")
		enemyDB:NewMod("DamageTakenOverTime", "INC", effect, "Withered", stacks)
		if onHit then
			enemyDB:NewMod("ChaosDamageTaken", "INC", onHit, "Withered", ModFlag.Hit, stacks)
		end
	end
	if modDB:Flag(nil, "Condition:CanInflictIncision") then
		enemyDB:NewMod("SelfBleedChance", "BASE", 10 * (1 + modDB:Sum("INC", nil, "IncisionEffect") / 100), "Incision", { type = "Multiplier", var = "IncisionStack", limit = 10 })
	end
	if modDB:Flag(nil, "Condition:CanBeWithered") then
		modDB:NewMod("DamageTakenOverTime", "INC", 5 * (100 + modDB:Sum("INC", nil, "WitherEffectOnSelf")) / 100 * modDB:More(nil, "WitherEffectOnSelf"), "Withered", stacks)
	end
end)

steps.brokenArmour = inCombat(function(env, actor, modDB)
	local enemyDB = actor.enemy.modDB
	if not enemyDB:Flag(nil, "Condition:ArmourFullyBroken") then
		return
	end
	local effect = 25 * (1 + modDB:Sum("INC", nil, "FullyBrokenArmourEffect") / 100)
	local function add(damageType)
		enemyDB:NewMod(damageType .. "DamageTaken", "INC", effect, "Fully Broken Armour", ModFlag.Hit)
	end
	if modDB:Flag(nil, "FullyBrokenArmourIncreasesAllDamageFromHits") then
		add("")
		return
	end
	add("Physical")
	for _, element in ipairs({ "Cold", "Fire", "Lightning" }) do
		if modDB:Flag(nil, "ArmourBreak" .. element .. "DamageTaken") then
			add(element)
		end
	end
end)

steps.blind = inCombat(function(env, actor, modDB)
	if not modDB:Flag(nil, "Blind") or modDB:Flag(nil, "CannotBeBlinded") or modDB:Flag(nil, "IgnoreBlindHitChance") then
		return
	end
	local effect, override = getEffect(modDB, "BlindEffect"), modDB:Override(nil, "BlindEffect")
	effect = override and m_min(override / 100, effect) or effect
	local value = m_floor((modDB:Flag(nil, "BlindEffectReversed") and 20 or -20) * effect)
	modDB:NewMod("Accuracy", "MORE", value, "Blind")
	modDB:NewMod("Evasion", "MORE", value, "Blind")
end)

-- Chill and freeze on yourself. Chill on the enemy is with the ailments, in EnemyAilments.lua.
steps.chill = inCombat(function(env, actor, modDB)
	if modDB:Flag(nil, "Chill") and actor ~= env.enemy then
		local chill = data.nonDamagingAilment.Chill
		local fromYou = modDB:Flag(nil, "Condition:ChilledSelf") and modDB:Sum("INC", nil, "EnemyChillMagnitude") / 100 or 0
		local value = m_floor((modDB:Override(nil, "ChillVal") or chill.default) * (calcLib.mod(modDB, nil, "SelfChillEffect") + fromYou))
		value = m_min(m_max(value, 0), modDB:Override(nil, "ChillMax") or chill.max)
		modDB:NewMod("ActionSpeed", "INC", modDB:Flag(nil, "SelfChillEffectIsReversed") and value or -value * calcLib.mod(modDB, nil, "SlowEffectOnSelf"), "Chill")
	end
	if modDB:Flag(nil, "Freeze") then
		modDB:NewMod("ActionSpeed", "INC", -m_max(m_floor(70 * calcLib.mod(modDB, nil, "SelfChillEffect")), 0), "Freeze")
	end
end)

steps.leeching = inCombat(function(env, actor, modDB)
	if modDB:Flag(nil, "Unravelling") then
		for _, rule in ipairs(rules.unravelling) do
			modDB:NewMod(rule.flag, "FLAG", true, { type = "Condition", var = rule.condition })
		end
	end
	if modDB:Flag(nil, "CanLeechLifeOnFullLife") and not modDB:Flag(nil, "GhostReaver") then
		modDB.conditions.Leeching = true
		modDB.conditions.LeechingLife = true
	end
	if modDB:Flag(nil, "CanLeechEnergyShieldOnFullEnergyShield") then
		modDB.conditions.Leeching = true
		modDB.conditions.LeechingEnergyShield = true
	end
end)

steps.rage = inCombat(function(env, actor, modDB, output)
	if not modDB:Flag(nil, "Condition:CanGainRage") and modDB:Sum("BASE", nil, "RageRegen") <= 0 then
		return
	end
	local most = modDB:Sum("BASE", nil, "MaximumRage") * calcLib.mod(modDB, nil, "MaximumRage")
	local minimum = m_min(modDB:Sum("BASE", nil, "MinimumRage"), most)
	output.Rage = m_max(m_min(modDB:Sum("BASE", nil, "Multiplier:RageStack"), most), minimum, 0)
	output.MaximumRage = most
	output.RageEffect = modDB:Override(nil, "RageEffect") or m_floor(output.Rage * calcLib.mod(modDB, nil, "RageEffect"))
	modDB:NewMod("Multiplier:RageEffect", "BASE", output.RageEffect, "Base")
	modDB:NewMod("Multiplier:Rage", "BASE", output.Rage, "Base")
	modDB:NewMod("Damage", "MORE", output.RageEffect, "Rage", ModFlag[modDB:Flag(nil, "Condition:RageSpellDamage") and "Spell" or "Attack"])
	if output.Rage == most then
		modDB:NewMod("Condition:HaveMaximumRage", "FLAG", true, "")
	end
	output.InherentRageLossDelay = 2 + modDB:Sum("BASE", nil, "InherentRageLossDelay")
	output.InherentRageLoss = modDB:Flag(nil, "InherentRageLossIsPrevented") and 0 or 10 * (1 + modDB:Sum("INC", nil, "InherentRageLoss") / 100)
end)

steps.manaBurn = inCombat(function(env, actor, modDB)
	local stacks = env.configInput.multiplierManaBurnStacks or 0
	if stacks > 0 then
		local most = modDB:Sum("BASE", nil, "MaxManaBurnStacks")
		stacks = m_min(stacks, most == 0 and 9999 or most)
		modDB:NewMod("Multiplier:ManaBurnStacks", "BASE", stacks, "Config")
		modDB:NewMod("Multiplier:EffectiveManaBurnStacks", "BASE", stacks + modDB:Sum("BASE", { actor = "player" }, "EffectiveManaBurnStacks"), "Config")
	end
end)

steps.debuffs = inCombat(function(env, actor, modDB)
	for _, cover in ipairs(rules.covers) do
		local effect = modDB:Sum("BASE", nil, cover.mod)
		if effect > 0 then
			actor.enemy.modDB:NewMod(cover.to, "INC", m_min(effect, 20), cover.source)
		end
	end
	for _, presence in ipairs(rules.presences) do
		if modDB:Flag(nil, presence.flag) then
			for _, mod in ipairs(presence.mods) do
				modDB:NewMod(mod[1], mod[2], mod[3], presence.source)
			end
		end
	end
	if modDB:Flag(nil, "Condition:CanHaveSoulEater") then
		local most = modDB:Override(nil, "SoulEaterMax") or modDB:Sum("BASE", nil, "SoulEaterMax")
		modDB:NewMod("Multiplier:SoulEater", "BASE", 1, "Base", { type = "Multiplier", var = "SoulEaterStack", limit = most })
	end
end)

-- Those that buffs have added since the first time
function steps.enemyModifiers(env, actor)
	modifiers.applyToEnemy(actor)
end

-- Anything that lowers speed counts as a slow, since there are too many of them to list
function steps.slowed(env, actor)
	local modDB, slow = actor.modDB, 0
	if actor == env.player or actor == env.minion or modDB:Flag(nil, "UnaffectedBySlows") then
		return
	end
	for _, name in ipairs({ "ActionSpeed", "MovementSpeed", "TemporalChainsActionSpeed" }) do
		slow = slow + modDB:SumNegativeValues("INC", nil, name)
	end
	if slow ~= 0 then
		modDB:NewMod("Condition:Slowed", "FLAG", true)
	end
end

return steps
