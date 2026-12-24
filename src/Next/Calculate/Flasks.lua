-- Path of Building
--
-- Module: Calculate Flasks
-- Flasks and charms. What flasks recover is added after buffs, because those can change it.
--
local ipairs = ipairs
local pairs = pairs
local m_max = math.max
local m_min = math.min
local t_insert = table.insert

local rules = LoadModule("Next/Calculate/Data")
local buffList = LoadModule("Next/Calculate/BuffList")

local steps = { }

-- What applies to all of them. Worked out before any of them, because they can change it as well.
function steps.flaskEffects(env, actor, context)
	local modDB, output, player = env.modDB, env.player.output, { actor = "player" }
	local cfg = env.player.mainSkill.skillCfg
	context.flasks = {
		inc = modDB:Sum("INC", player, "FlaskEffect"),
		allyInc = modDB:Sum("INC", nil, "FlaskEffect"),
		rateInc = modDB:Sum("INC", nil, "FlaskRecoveryRate"),
		durationInc = modDB:Sum("INC", nil, "FlaskDuration"),
		applyToMinion = env.minion and modDB:Flag(cfg, "FlasksApplyToMinion"),
	}
	if env.player.breakdown then
		local generated = modDB:Sum("BASE", nil, "FlaskChargesGenerated")
		output.FlaskEffect = context.flasks.inc
		output.FlaskChargeGen = generated
		for _, kind in ipairs({ "Life", "Mana", "Utility" }) do
			output[kind .. "FlaskChargeGen"] = generated + modDB:Sum("BASE", nil, kind .. "FlaskChargesGenerated")
		end
	end
end

function steps.charmEffects(env, actor, context)
	local modDB, output, player = env.modDB, env.player.output, { actor = "player" }
	context.charms = {
		inc = modDB:Sum("INC", player, "CharmEffect"),
		magicInc = modDB:Sum("INC", player, "MagicCharmEffect"),
		limit = m_min(modDB:Override(nil, "CharmLimit") or modDB:Sum("BASE", nil, "CharmLimit"), 6),
	}
	output.CharmLimit = context.charms.limit
	if env.player.breakdown then
		output.CharmEffect = context.charms.inc
	end
end

-- By slot, because the ones before the limit count and the order changes nothing else
local function inSlotOrder(items, slotIndex)
	local order = { }
	for item in pairs(items) do
		t_insert(order, item)
	end
	table.sort(order, function(a, b)
		local first, second = slotIndex and slotIndex[a] or 0, slotIndex and slotIndex[b] or 0
		if first ~= second then
			return first < second
		end
		return (a.id or 0) < (b.id or 0)
	end)
	return order
end

local function isUnique(item)
	return item.rarity == "UNIQUE" or item.rarity == "RELIC"
end

-- Two of the same count once. The base of an item gives a buff with its name, uniques are the same by name, and the others by their modifiers.
local function getKey(item, mods)
	if isUnique(item) then
		return item.title
	end
	local key = ""
	for _, mod in ipairs(mods) do
		key = key .. modLib.formatModParams(mod) .. "&"
	end
	return key
end

local function getCondition(item)
	return "Using" .. item.baseName:gsub("%s+", "")
end

local function addTo(modDB, buffs, conditions)
	for name, status in pairs(conditions) do
		modDB.conditions[name] = status
	end
	for _, mods in pairs(buffs) do
		modDB:AddList(mods)
	end
end

local function canRestore(modDB, item, pool)
	return item.base.flask[pool.id] and not (pool.unless and modDB:Flag(nil, pool.unless))
end

-- Guard for part of what a flask restores
local function addGuard(modDB, item, pool, flasks)
	local percent, name = modDB:Sum("BASE", nil, "GuardFrom" .. pool.name .. "FlaskRecovery"), "Flask" .. pool.name .. "Recovery"
	if percent > 0 then
		local recovery = item.flaskData[pool.id .. "Total"] * (1 + modDB:Sum("INC", nil, name) / 100) * modDB:More(nil, name) * (1 + flasks.durationInc / 100)
		modDB:NewMod("GuardAbsorbRate", "BASE", 100, item.name)
		modDB:NewMod("GuardAbsorbLimit", "MAX", recovery * percent / 100, item.name)
	end
end

-- Recovery per second of a flask whose effect stays when life or mana is full
local function getRecovery(modDB, item, pool, flasks)
	local data, mods = item.flaskData, { }
	if not data[pool.id .. "EffectNotRemoved"] and not modDB:Flag(nil, pool.name .. "FlaskEffectNotRemoved") then
		return mods
	end
	local name, isLife = "Flask" .. pool.name .. "Recovery", pool.id == "life"
	-- A longer duration gives more in total, so it doesn't change how much there is per second
	local total = data[pool.id .. "Base"] * (1 - data.instantPerc / 100) * (1 + modDB:Sum("INC", nil, name) / 100) * modDB:More(nil, name)
	local time = data.duration / (1 + flasks.rateInc / 100) / (1 + modDB:Sum("INC", nil, name .. "Rate") / 100)
	local lowLifeMore = modDB:More(nil, "FlaskLifeRecoveryLowLife")
	if isLife and lowLifeMore > 1 then
		-- Flask effect doesn't apply to this (verified ingame). All of it is multiplied with that later, so it is taken out here.
		total = total * ((lowLifeMore - 1) / (1 + flasks.inc / 100) + 1)
	end
	local rate = total / time
	local function add(stat, value)
		t_insert(mods, modLib.createMod(stat .. "Recovery", "BASE", value, item.name))
	end
	if not modDB:Flag(nil, pool.name .. "FlaskDoesNotApply") then
		add(pool.name, rate)
	end
	for _, other in ipairs({ "EnergyShield", "Life" }) do
		if modDB:Flag(nil, pool.name .. "FlaskAppliesTo" .. other) then
			add(other, rate)
		end
	end
	local ward = isLife and modDB:Sum("BASE", nil, "LifeFlaskRecoveryAppliesToWard") or 0
	if ward > 0 then
		add("Ward", rate * ward / 100)
	end
	return mods
end

-- pass: buffs of the player and of the minion. forMinion: whether the minion can get it as well
local function addFlask(flasks, item, name, mods, forMinion, pass)
	if not mods[1] then
		return
	end
	buffList.merge(buffList.scale(1 + (flasks.inc + item.flaskData.effectInc) / 100, mods), pass.buffs, name)
	if forMinion and flasks.applyToMinion then
		buffList.merge(buffList.scale(1 + (flasks.allyInc + item.flaskData.effectInc) / 100, mods), pass.minionBuffs, name)
	end
end

local function finishFlasks(env, flasks, pass)
	if not env.modDB:Flag(nil, "FlasksDoNotApplyToPlayer") then
		addTo(env.modDB, pass.buffs, pass.conditions)
	end
	if flasks.applyToMinion then
		addTo(env.minion.modDB, pass.minionBuffs, pass.conditions)
	end
end

local function startFlasks(env)
	local modDB = env.modDB
	local pass = { buffs = { }, minionBuffs = { }, conditions = { }, order = inSlotOrder(env.flasks, env.itemSlotIndex) }
	for _, item in ipairs(pass.order) do
		-- A mana flask without recovery is used, but never active
		local isActive = item.flaskData.manaTotal ~= 0
		if isActive then
			pass.conditions.UsingFlask = true
			pass.conditions[getCondition(item)] = true
		end
		for _, pool in ipairs(rules.flaskPools) do
			if canRestore(modDB, item, pool) then
				pass.conditions[not isActive and pool.withoutEffect or "Using" .. pool.name .. "Flask"] = true
			end
		end
	end
	return pass
end

function steps.flasks(env, actor, context)
	if not env.mode_combat then
		return
	end
	local modDB, flasks = env.modDB, context.flasks
	local pass = startFlasks(env)
	for _, item in ipairs(pass.order) do
		for _, pool in ipairs(modDB:Flag(nil, "FlasksDoNotApplyToPlayer") and { } or rules.flaskPools) do
			if canRestore(modDB, item, pool) then
				addGuard(modDB, item, pool, flasks)
			end
		end
		addFlask(flasks, item, item.baseName, item.buffModList, true, pass)
		addFlask(flasks, item, getKey(item, item.modList), item.modList, true, pass)
	end
	finishFlasks(env, flasks, pass)
end

function steps.flaskRecovery(env, actor, context)
	if not env.mode_combat then
		return
	end
	local modDB, flasks = env.modDB, context.flasks
	local pass = startFlasks(env)
	for _, item in ipairs(pass.order) do
		for _, pool in ipairs(rules.flaskPools) do
			if canRestore(modDB, item, pool) then
				addFlask(flasks, item, pool.name .. "Flask", getRecovery(modDB, item, pool, flasks), false, pass)
			end
		end
	end
	finishFlasks(env, flasks, pass)
end

function steps.charms(env, actor, context)
	if not env.mode_combat then
		return
	end
	local modDB, charms = env.modDB, context.charms
	local canUse, buffs, conditions = not modDB:Flag(nil, "CannotUseCharms"), { }, { }
	-- Charms that you can't use still take the place of others
	for index, item in ipairs(inSlotOrder(env.charms, env.itemSlotIndex)) do
		if canUse and index < charms.limit + 1 then
			conditions.UsingCharm = true
			conditions[getCondition(item)] = true
			local effect = 1 + (charms.inc + item.charmData.effectInc + (item.rarity == "MAGIC" and charms.magicInc or 0)) / 100
			if item.buffModList[1] then
				buffList.merge(buffList.scale(effect, item.buffModList), buffs, item.baseName)
			end
			if item.modList[1] then
				buffList.merge(buffList.scale(effect, item.modList), buffs, getKey(item, item.modList))
			end
		end
	end
	local equipped = 0
	for _ in pairs(env.equippedCharms or { }) do
		equipped = equipped + 1
	end
	env.player.output.EmptyCharms = m_max(0, charms.limit - equipped)
	addTo(modDB, buffs, conditions)
end

return steps
