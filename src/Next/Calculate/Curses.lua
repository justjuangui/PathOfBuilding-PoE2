-- Path of Building
--
-- Module: Calculate Curses
-- Curses that something else than a skill gives, those of party members, and which curses fit on the enemy.
--
local ipairs = ipairs
local pairs = pairs
local m_max = math.max
local t_insert = table.insert

local effects = LoadModule("Next/Calculate/BuffEffects")

local steps = { }

-- What a level of a curse gives
---@return Mod[] mods, ModList all
local function getCurseMods(env, context, grantedEffect, level)
	local all, mods = new("ModList"):ModList(), { }
	context.calcs.mergeSkillInstanceMods(env, all, { grantedEffect = grantedEffect, level = level, quality = 0 })
	for _, mod in ipairs(all) do
		for _, tag in ipairs(mod) do
			if tag.type == "GlobalEffect" and tag.effectType == "Curse" then
				t_insert(mods, mod)
				break
			end
		end
	end
	return mods, all
end

-- There is no limit for curses on you
local function curseSelf(modDB, grantedEffect, mods, all)
	if modDB:Sum("BASE", nil, "AvoidCurse") >= 100 then
		return
	end
	modDB.conditions.Cursed = true
	modDB.multipliers.CurseOnSelf = (modDB.multipliers.CurseOnSelf or 0) + 1
	modDB.conditions["AffectedBy" .. grantedEffect.name:gsub(" ", "")] = true
	local cfg = { skillName = grantedEffect.name }
	local inc = modDB:Sum("INC", cfg, "CurseEffectOnSelf") + all:Sum("INC", nil, "CurseEffectAgainstPlayer")
	local more = modDB:More(cfg, "CurseEffectOnSelf") * all:More(nil, "CurseEffectAgainstPlayer")
	modDB:ScaleAddList(mods, m_max(effects.combine(inc, more), 0), true)
end

function steps.extraCurses(env, actor, context)
	local enemyDB = env.enemyDB
	for _, source in ipairs({ { modDB = env.modDB, curses = context.curses }, env.minion and { modDB = env.minion.modDB, curses = context.minionCurses } or nil }) do
		for _, value in ipairs(source.modDB:List(nil, "ExtraCurse")) do
			local grantedEffect = env.data.skills[value.skillId]
			if grantedEffect then
				local mods, all = getCurseMods(env, context, grantedEffect, value.level)
				if value.applyToPlayer then
					curseSelf(source.modDB, grantedEffect, mods, all)
				elseif not enemyDB:Flag(nil, "Hexproof") or source.modDB:Flag(nil, "CursesIgnoreHexproof") then
					local curse = { name = grantedEffect.name, priority = effects.getCursePriority(grantedEffect.name), modList = new("ModList"):ModList() }
					curse.modList:ScaleAddList(mods, effects.combine(enemyDB:Sum("INC", nil, "CurseEffectOnSelf"), enemyDB:More(nil, "CurseEffectOnSelf")), true)
					t_insert(source.curses, curse)
				end
			end
		end
	end
end

function steps.partyCurses(env, actor, context)
	context.partyCurses = { }
	for name, curse in pairs(env.partyMembers.Curse.Curse or { }) do
		local effect = curse.effectMult / 100
		if not curse.isMark then
			effect = effect * env.enemyDB:More(nil, "CurseEffectOnSelf")
		end
		local mods = new("ModList"):ModList()
		mods:ScaleAddList(curse.modList, effect, true)
		t_insert(context.partyCurses, { name = name, priority = 0, isMark = curse.isMark or nil, modList = mods })
	end
end

-- The place that a curse takes: an empty one, that of the same curse, or the last one with a lower priority
---@return number?
local function findSlot(slots, limit, curse)
	local found
	for index = 1, limit do
		local other = slots[index]
		if not other then
			return index
		elseif other.name == curse.name then
			return other.priority < curse.priority and index or nil
		elseif other.priority < curse.priority then
			found = index
		end
	end
	return found
end

-- Curses of an aura that only affects you don't do anything, and don't take a place either
local function isKeptToYourself(env, curse)
	for _, skill in ipairs(env.player.activeSkillList) do
		if skill.buffList[1] and skill.buffList[1].name == curse.name and skill.skillTypes[SkillType.Aura] then
			return env.modDB:Flag(nil, "SelfAurasOnlyAffectYou")
		end
	end
	return false
end

-- Adds a curse that doesn't count for the limit
---@param limit number? How many curses there may be with it
local function addOverLimit(slots, curse, limit)
	for index, other in ipairs(slots) do
		if other.name == curse.name then
			if other.priority < curse.priority then
				slots[index] = curse
			end
			return
		end
	end
	if not limit or #slots == 0 or #slots < limit then
		t_insert(slots, curse)
	end
end

function steps.curseLimits(env, actor, context)
	local modDB, output = env.modDB, env.player.output
	output.EnemyCurseLimit = modDB:Flag(nil, "CurseLimitIsMaximumPowerCharges") and output.PowerChargesMax or modDB:Sum("BASE", nil, "EnemyCurseLimit")
	output.EnemyMarkLimit = modDB:Sum("BASE", nil, "EnemyMarkLimit")
	context.exports.CurseLimit = output.EnemyCurseLimit + output.EnemyMarkLimit
	local slots, markSlots = { }, { }
	for _, source in ipairs({ context.curses, context.minionCurses, context.partyCurses }) do
		for _, curse in ipairs(source) do
			if not curse.ignoreCurseLimit and not curse.socketedCursesHexLimit and not isKeptToYourself(env, curse) then
				local kind = curse.isMark and markSlots or slots
				local slot = findSlot(kind, curse.isMark and output.EnemyMarkLimit or output.EnemyCurseLimit, curse)
				if slot then
					kind[slot] = curse
				end
			end
		end
	end
	env.curseSlots = tableConcat(slots, markSlots)
	for _, source in ipairs({ context.curses, context.minionCurses }) do
		for _, curse in ipairs(source) do
			if curse.ignoreCurseLimit then
				addOverLimit(env.curseSlots, curse)
			end
			if curse.socketedCursesHexLimit then
				addOverLimit(env.curseSlots, curse, modDB:Sum("BASE", nil, "SocketedCursesHexLimitValue"))
			end
		end
	end
end

function steps.applyCurses(env)
	local count = 0
	for _, curse in ipairs(env.curseSlots) do
		env.enemyDB.conditions[curse.isMark and "Marked" or "Cursed"] = true
		env.enemyDB:AddList(curse.modList)
		count = count + (curse.isMark and 0 or 1)
	end
	env.modDB.multipliers.CurseOnEnemy = count
end

return steps
