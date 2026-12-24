-- Path of Building
--
-- Module: Defence Misc
-- Pools, speed, damage reduction, avoidance, and what affects the actor itself.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local s_format = string.format

local rules = LoadModule("Next/Defence/Data")

local steps = { }

function steps.actionSpeed(env, actor, context)
	actor.output.ActionSpeedMod = context.calcs.actionSpeedMod(actor)
end

-- Maximum block can depend on the pools and on what is reserved
function steps.poolsEarly(env, actor, context)
	if actor.breakdown then
		for _, name in ipairs({ "Ward", "EnergyShield", "Armour", "Evasion", "Life", "Mana", "Spirit" }) do
			actor.breakdown[name] = { slots = { } }
		end
	end
	if actor == env.minion or actor == env.player then
		context.calcs.doActorLifeManaSpirit(actor, true)
		context.calcs.doActorLifeManaSpiritReservation(actor)
	end
end

-- Beidat's Hand gives energy shield per life, among others
function steps.poolsBeforeDefences(env, actor, context)
	context.calcs.doActorLifeManaSpirit(actor, true)
end

function steps.pools(env, actor, context)
	context.calcs.doActorLifeManaSpirit(actor)
	context.calcs.doActorLifeManaSpiritReservation(actor)
	context.calcs.doActorNightguard(actor)
end

function steps.enemySpeed(env, actor, context)
	local time = env.configInput.enemySpeed or env.configPlaceholder.enemySpeed or 700
	actor.output.enemySkillTime = time / (1 + actor.enemy.modDB:Sum("INC", nil, "Speed") / 100) / 1000 / context.calcs.actionSpeedMod(actor.enemy)
end

function steps.damageReduction(env, actor)
	local modDB, output = actor.modDB, actor.output
	local cap = data.misc.DamageReductionCap
	output.DamageReductionMax = modDB:Max(nil, "DamageReductionMax") or cap
	modDB:NewMod("ArmourAppliesToPhysicalDamageTaken", "BASE", 100)
	for _, damageType in ipairs(rules.damageTypes) do
		local name = damageType .. "DamageReduction"
		local maximum = m_min(modDB:Max(nil, name .. "Max") or cap, output.DamageReductionMax)
		local base = m_min(m_max(0, modDB:Sum("BASE", nil, name, rules.isElemental[damageType] and "ElementalDamageReduction")), maximum)
		output[name .. "Max"] = maximum
		output["Base" .. name] = base
		output["Base" .. name .. "WhenHit"] = m_min(base + modDB:Sum("BASE", nil, name .. "WhenHit"), maximum)
	end
end

function steps.speed(env, actor)
	local modDB, enemyDB, output, breakdown = actor.modDB, actor.enemy.modDB, actor.output, actor.breakdown
	output.MovementSpeedMod = modDB:Override(nil, "MovementSpeed")
		or modDB:Flag(nil, "MovementSpeedEqualHighestLinkedPlayers") and actor.partyMembers.output.MovementSpeedMod
		or round((1 + modDB:Sum("BASE", nil, "MovementSpeed")) * calcLib.mod(modDB, nil, "MovementSpeed"), 3)
	if modDB:Flag(nil, "MovementSpeedCannotBeBelowBase") then
		output.MovementSpeedMod = m_max(output.MovementSpeedMod, 1)
	end
	output.EffectiveMovementSpeedMod = round(output.MovementSpeedMod * output.ActionSpeedMod, 3)
	if breakdown then
		breakdown.EffectiveMovementSpeedMod = { }
		breakdown.multiChain(breakdown.EffectiveMovementSpeedMod, {
			{ "%.3f ^8(movement speed modifier)", output.MovementSpeedMod },
			{ "%.2f ^8(action speed modifier)", output.ActionSpeedMod },
			total = s_format("= %.3f ^8(effective movement speed modifier)", output.EffectiveMovementSpeedMod),
		})
	end
	if enemyDB:Flag(nil, "Blind") then
		output.BlindEffectMod = calcLib.mod(enemyDB, nil, "BlindEffect", "BuffEffectOnSelf") * 100
	end
	output.WeaponSwapSpeedMod = calcLib.mod(modDB, nil, "WeaponSwapSpeed")
	output.WeaponSwapSpeed = modDB:Sum("BASE", nil, "WeaponSwapSpeed") / output.WeaponSwapSpeedMod
end

function steps.avoidance(env, actor, context)
	local modDB, output = actor.modDB, actor.output
	local cap = data.misc.AvoidChanceCap
	output.specificTypeAvoidance = false
	for _, damageType in ipairs(rules.damageTypes) do
		local name = "Avoid" .. damageType .. "DamageChance"
		output[name] = m_min(modDB:Sum("BASE", nil, name), cap)
		output.specificTypeAvoidance = output.specificTypeAvoidance or output[name] > 0
	end
	for _, name in ipairs({ "AvoidProjectilesChance", "AvoidAllDamageFromHitsChance" }) do
		output[name] = m_min(modDB:Sum("BASE", nil, name), cap)
	end
	for _, rule in ipairs(rules.avoidances) do
		output[rule.output] = modDB:Flag(nil, rule.flag) and 100 or m_min(modDB:Sum("BASE", nil, rule.mod), 100)
	end
	for _, rule in ipairs(rules.immunities) do
		output[rule.output] = modDB:Flag(nil, rule.flag)
	end

	if modDB:Flag(nil, "SpellSuppressionAppliesToAilmentAvoidance") then
		local percent = (modDB:Sum("BASE", nil, "SpellSuppressionAppliesToAilmentAvoidancePercent") or 0) / 100
		modDB:NewMod("AvoidElementalAilments", "BASE", m_floor(percent * context.spellSuppressionChance), "Ancestral Vision")
	end
	local shockAppliesToAll = modDB:Flag(nil, "ShockAvoidAppliesToElementalAilments")
	if shockAppliesToAll and modDB:Sum("BASE", nil, "AvoidShock") ~= 0 then
		-- Only used by the breakdown
		modDB:NewMod("AvoidShockAppliesToElementalAilments", "BASE", modDB:Sum("BASE", nil, "AvoidShock"), "Stormshroud")
	end
	output.AilmentThreshold = calcLib.val(modDB, "AilmentThreshold")
	for _, ailment in ipairs(data.nonElementalAilmentTypeList) do
		output[ailment .. "AvoidChance"] = modDB:Flag(nil, ailment .. "Immune") and 100 or m_floor(m_min(modDB:Sum("BASE", nil, "Avoid" .. ailment, "AvoidAilments"), 100))
	end
	for _, ailment in ipairs(data.elementalAilmentTypeList) do
		local shared = shockAppliesToAll and ailment ~= "Shock" and modDB:Sum("BASE", nil, "AvoidShock") or 0
		output[ailment .. "AvoidChance"] = modDB:Flag(nil, ailment .. "Immune", "ElementalAilmentImmune") and 100
			or m_floor(m_min(modDB:Sum("BASE", nil, "Avoid" .. ailment, "AvoidAilments", "AvoidElementalAilments") + shared, 100))
	end
	output.CurseAvoidChance = modDB:Flag(nil, "CurseImmune") and 100 or m_min(modDB:Sum("BASE", nil, "AvoidCurse"), 100)
	output.SilenceAvoidChance = modDB:Flag(nil, "SilenceImmune") and 100 or output.CurseAvoidChance
	output.CritExtraDamageReduction = m_min(modDB:Sum("BASE", nil, "ReduceCritExtraDamage"), 100)
end

function steps.effectsOnSelf(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	output.LightRadiusMod = calcLib.mod(modDB, nil, "LightRadius")
	if breakdown then
		breakdown.LightRadiusMod = breakdown.mod(modDB, nil, "LightRadius")
	end
	for _, rule in ipairs(rules.effectsOnSelf) do
		local effect = modDB:More(nil, rule.name) * (100 + modDB:Sum("INC", nil, rule.name))
		output[rule.name] = rule.min and m_max(effect, rule.min) or effect
	end
	output.DebuffExpirationRate = modDB:Sum("BASE", nil, "SelfDebuffExpirationRate")
	output.DebuffExpirationModifier = 10000 / (100 + output.DebuffExpirationRate)
	output.showDebuffExpirationModifier = output.DebuffExpirationModifier ~= 100
	output.SelfBlindDuration = modDB:More(nil, "SelfBlindDuration") * (100 + modDB:Sum("INC", nil, "SelfBlindDuration")) * output.DebuffExpirationModifier / 100
end

function steps.ailmentsOnSelf(env, actor)
	local modDB, enemyDB, output = actor.modDB, actor.enemy.modDB, actor.output
	-- Firesong
	local igniteAppliesToAll = modDB:Flag(nil, "IgniteDurationAppliesToElementalAilments")
	local igniteInc, igniteMore = 0, 1
	if igniteAppliesToAll then
		igniteInc, igniteMore = modDB:Sum("INC", nil, "SelfIgniteDuration"), modDB:More(nil, "SelfIgniteDuration")
		-- Only used by the breakdown
		if igniteInc ~= 0 then
			modDB:NewMod("SelfIgniteDurationToElementalAilments", "INC", igniteInc, "Firesong")
		end
		if igniteMore ~= 1 then
			modDB:NewMod("SelfIgniteDurationToElementalAilments", "MORE", igniteMore, "Firesong")
		end
	end
	local function setDuration(ailment, sharedInc, sharedMore, elementalMod)
		local name = "Self" .. ailment .. "Duration"
		local more = modDB:More(nil, name, "SelfAilmentDuration", elementalMod) * sharedMore
		local inc = (100 + modDB:Sum("INC", nil, name, "SelfAilmentDuration", elementalMod) + sharedInc) * 100
		output[name] = more * inc / (100 + output.DebuffExpirationRate + modDB:Sum("BASE", nil, "Self" .. ailment .. "DebuffExpirationRate"))
	end
	for _, ailment in ipairs(data.nonElementalAilmentTypeList) do
		setDuration(ailment, 0, 1)
	end
	for _, ailment in ipairs(data.elementalAilmentTypeList) do
		local isShared = igniteAppliesToAll and ailment ~= "Ignite"
		setDuration(ailment, isShared and igniteInc or 0, isShared and igniteMore or 1, "SelfElementalAilmentDuration")
	end
	for _, ailment in ipairs(data.ailmentTypeList) do
		-- Ailments the actor inflicts on itself use its own magnitude
		local source = modDB:Flag(nil, "Condition:" .. ailment .. "edSelf") and modDB or enemyDB
		output["Self" .. ailment .. "Effect"] = calcLib.mod(modDB, nil, "Self" .. ailment .. "Effect") * calcLib.mod(source, nil, "Enemy" .. ailment .. "Magnitude", "AilmentMagnitude") * 100
	end
end

return steps
