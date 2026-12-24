-- Path of Building
--
-- Module: Calculate Start
-- Keystones, minions, warcry power and what enemies and players do to each other, before anything is worked out.
--
local ipairs = ipairs
local m_floor = math.floor
local m_min = math.min
local s_format = string.format

local modifiers = LoadModule("Next/Calculate/Modifiers")

local steps = { }

-- Keystones that are not there yet. Runs again after everything that can grant them.
function steps.keystones(env, actor, context)
	env.keystonesAdded = context.hasKeystones and env.keystonesAdded or { }
	context.hasKeystones = true
	modifiers.addKeystones(env)
end

-- After flasks, which only apply in combat
function steps.flaskKeystones(env)
	if env.mode_combat then
		modifiers.addKeystones(env)
	end
end

function steps.minionSkills(env, actor, context)
	for _, skill in ipairs(env.player.activeSkillList) do
		skill.skillModList = new("ModList"):ModList(skill.baseSkillModList)
		local minion = skill.minion
		if minion then
			minion.modDB = new("ModDB"):ModDB()
			minion.modDB.actor = minion
			context.calcs.createMinionSkills(env, skill)
			skill.skillPartName = minion.mainSkill.activeEffect.grantedEffect.name
		end
	end
end

-- The results of every actor, and the minion of the main skill
function steps.actors(env, actor, context)
	local calcs, party = context.calcs, env.build.partyTab
	env.player.output, env.enemy.output = { }, { }
	env.partyMembers = party.actor
	env.player.partyMembers = env.partyMembers
	-- Buffs, curses and so on that the party tab passes on to other players
	context.exports = { Aura = { }, Curse = { }, Warcry = { }, Link = { }, EnemyMods = { }, EnemyConditions = { }, PlayerMods = { } }
	context.isExporting = party.enableExportBuffs and env.mode ~= "CALCULATOR"
	env.minion = env.player.mainSkill.minion
	if env.minion then
		env.player.output.Minion = { }
		env.minion.output = env.player.output.Minion
		modifiers.startMinion(calcs, env, env.player.mainSkill)
	end
	if env.talismanModList then
		-- Necromantic Talisman gives the amulet to your minions
		env.player.itemList["Amulet"] = nil
	end
	for _, owner in ipairs(env.buildBreakdown and { env.player, env.minion } or { }) do
		owner.breakdown = LoadModule(calcs.breakdownModule)(owner.modDB, owner.output, owner)
	end
end

function steps.alchemistsGenius(env)
	local modDB = env.modDB
	if modDB:Flag(nil, "AlchemistsGenius") then
		local effect = 1 + modDB:Sum("INC", nil, "BuffEffectOnSelf") / 100
		modDB:NewMod("FlaskEffect", "INC", m_floor(10 * effect), "Alchemist's Genius")
		modDB:NewMod("FlaskChargesGained", "INC", m_floor(20 * effect), "Alchemist's Genius")
	end
end

function steps.warcryPower(env)
	local modDB = env.modDB
	if modDB:Flag(nil, "Condition:BannerPlanted") then
		modDB:NewMod("Multiplier:BannerValour", "BASE", m_min(modDB:Sum("BASE", nil, "Multiplier:ValourStacks"), modDB:Sum("BASE", nil, "MaximumValour")), "Base")
	end
	if modDB:Flag(nil, "CryWolfMinimumPower") and modDB:Sum("BASE", nil, "WarcryPower") < 10 then
		modDB:NewMod("WarcryPower", "OVERRIDE", 10, "Minimum Warcry Power from CryWolf")
	end
	if modDB:Flag(nil, "WarcryInfinitePower") then
		modDB:NewMod("WarcryPower", "OVERRIDE", 999999, "Warcries have infinite power")
	end
	env.player.output.WarcryPower = modDB:Override(nil, "WarcryPower") or modDB:Sum("BASE", nil, "WarcryPower")
	modDB.multipliers.WarcryPower = env.player.output.WarcryPower
end

-- Modifiers that one side has for the other one. For the player first, then the minion and the enemy.
function steps.enemyModifiers(env, actor)
	modifiers.applyToEnemy(actor, true)
end

-- Conditions that come with Abyssal Wasting. They are set as a modifier with and without "Condition:" in its name.
function steps.abyssalWasting(env)
	local modDB, enemyDB = env.modDB, env.enemyDB
	if enemyDB:Flag(env.player.mainSkill.skillCfg, "AbyssalWasted") then
		for _, implied in ipairs(modDB:List(nil, "AbyssalWastingImpliesCondition")) do
			local target = implied.applyToEnemy and enemyDB or modDB
			target:NewMod(implied.condition, "FLAG", true, "Abyssal Wasting")
			target:NewMod(s_format("Condition:%s", implied.condition), "FLAG", true, "Abyssal Wasting")
		end
	end
end

-- The first time, for modifiers to ailments that depend on maximum life
function steps.lifeEarly(env, actor, context)
	context.calcs.doActorLifeManaSpirit(actor, true)
end

return steps
