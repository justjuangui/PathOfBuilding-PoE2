-- Path of Building
--
-- Module: Calculate Modifiers
-- Modifiers that come with something else: with a keystone, with an enemy, or with whoever owns a minion.
--
local ipairs = ipairs
local pairs = pairs
local m_floor = math.floor

local rules = LoadModule("Next/Calculate/Data").minion

local modifiers = { }

-- Adds what the keystones of the player do, for those that aren't there yet
---@param env Env
function modifiers.addKeystones(env)
	for _, entry in ipairs(env.modDB:Tabulate("LIST", nil, "Keystone")) do
		local keystone = env.spec.tree.keystoneMap[entry.value]
		if keystone and not env.keystonesAdded[entry.value] then
			env.keystonesAdded[entry.value] = true
			-- The ones that you didn't allocate show where they are from
			local isGranted = entry.mod.source and not entry.mod.source:lower():match("tree")
			for _, mod in ipairs(keystone.modList) do
				env.modDB:AddMod(isGranted and modLib.setSource(mod, entry.mod.source) or mod)
			end
		end
	end
end

---@param env Env
---@param minion Actor
function modifiers.addMinionKeystones(env, minion)
	for _, name in ipairs(minion.modDB:List(nil, "Keystone")) do
		local keystone = env.spec.tree.keystoneMap[name]
		if keystone then
			minion.modDB:AddList(keystone.modList)
		end
	end
end

-- Modifiers that an actor has for its enemy. Runs twice, and only adds those that are new since the first time.
---@param actor Actor
---@param isFirst boolean?
function modifiers.applyToEnemy(actor, isFirst)
	if isFirst or not actor.appliedEnemyModifiers then
		actor.appliedEnemyModifiers = { }
	end
	local applied = actor.appliedEnemyModifiers
	for _, entry in ipairs(actor.modDB:Tabulate(nil, nil, "EnemyModifier")) do
		local mod = entry.value and entry.value.mod
		if mod and not applied[mod] then
			applied[mod] = true
			actor.enemy.modDB:AddMod(modLib.setSource(mod, mod.source or entry.mod.source))
		end
	end
end

-- What a list has for minions, or for one kind of them
---@param modList ModStore
---@param minion Actor
function modifiers.addToMinion(modList, cfg, minion)
	for _, value in ipairs(modList:List(cfg, "MinionModifier")) do
		if not value.type or value.type == minion.type then
			minion.modDB:AddMod(value.mod)
		end
	end
end

-- Items of the player, or of the item set that is for the minion
local function addItems(env, minion)
	for name, slot in pairs((minion.itemSet or minion.uses) and env.build.itemsTab.slots or { }) do
		if minion.uses[name] then
			local item
			if minion.itemSet then
				name = slot.weaponSet and weaponSetSlotName(name, minion.itemSet.weaponSet) or name
				item = env.build.itemsTab.items[minion.itemSet[name].selItemId]
			else
				item = env.player.itemList[name]
			end
			if item then
				minion.itemList[name] = item
				minion.modDB:AddList(item.modList or item.slotModList[slot.slotNum])
			end
		end
	end
end

-- Base stats of a minion, and what it gets from its kind, its skill and its owner
---@param calcs Calcs
---@param env Env
---@param skill ActiveSkill The skill that summons it
function modifiers.startMinion(calcs, env, skill)
	local minion, modDB = skill.minion, skill.minion.modDB
	local kind, level = minion.minionData, minion.level
	local flags = (env.mode == "CALCS" and skill.activeEffect.statSetCalcs or skill.activeEffect.statSet).skillFlags
	local function base(name, value, source)
		modDB:NewMod(name, "BASE", value, source or "Base")
	end
	modDB.multipliers.Level = level
	calcs.initModDB(env, modDB)
	base("Life", m_floor(minion.lifeTable[level] * kind.life * (minion.hostile and env.data.mapLevelLifeMult[env.enemyLevel] or 1)))
	if kind.energyShield then
		base("LifeConvertToEnergyShield", kind.energyShield * 100)
	end
	base("Armour", round(env.data.monsterArmourTable[level] * (kind.armour or 1)))
	base("Evasion", round(env.data.monsterEvasionTable[level] * (kind.evasion or 1)))
	-- Minions don't need accuracy since patch 0.3.0
	modDB:NewMod("CannotBeEvaded", "FLAG", 1, "Minion Attacks always hit")
	base("CritMultiplier", env.data.monsterConstants["base_critical_hit_damage_bonus"] + env.data.playerMinionIntrinsicStats["base_critical_hit_damage_bonus"])
	for _, resistance in ipairs(rules.resistances) do
		base(resistance.name, kind[flags.summonBeast and resistance.companion or resistance.key])
	end
	base("ProjectileCount", 1)
	modDB:NewMod("PhysicalHeavyStunBuildup", "MORE", data.monsterConstants["physical_hit_damage_stun_multiplier_+%_final_from_ot"], "Physical Damage")
	modDB:NewMod("EnemyHeavyStunBuildup", "MORE", data.monsterConstants["melee_hit_damage_stun_multiplier_+%_final_from_ot"], "Melee Damage", ModFlag.Melee)
	modDB:NewMod("Damage", "MORE", minion.hiddenDamageFixup * 100, "Hidden Level Scaling")
	for _, list in ipairs({ kind.modList, skill.extraSkillModList }) do
		for _, mod in ipairs(list) do
			modDB:AddMod(mod)
		end
	end
	if env.talismanModList then
		modDB:AddList(env.talismanModList)
	end
	addItems(env, minion)
	for _, rule in ipairs(rules.attributes) do
		if env.modDB:Flag(nil, rule.flag) and (not rule.companions or skill.skillTypes[SkillType.Companion]) then
			base(rule.attribute, round(calcLib.val(env.modDB, rule.attribute) * (rule.part or 1)), rule.source)
		end
	end
end

return modifiers
