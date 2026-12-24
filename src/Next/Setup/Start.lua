-- Path of Building
--
-- Module: Setup Start
-- The environment of a calculation, with the actors in it, and what applies to every build.
--
local ipairs = ipairs
local m_max = math.max
local m_min = math.min

local baseMods = LoadModule("Next/Setup/BaseMods")
local rules = LoadModule("Next/Setup/Data")

local steps = { }

-- Stats and conditions that all actors have
---@param env Env
---@param modDB ModDB
function steps.initModDB(env, modDB)
	baseMods.add(modDB, baseMods.everyone)
	modDB.conditions.Buffed = env.mode_buffs
	modDB.conditions.Combat = env.mode_combat
	modDB.conditions.Effective = env.mode_effective
end

local function createEnv(context)
	local build, mode, override = context.build, context.mode, context.override
	local env = {
		build = build, data = build.data, mode = mode, override = override,
		configInput = build.configTab.input, configPlaceholder = build.configTab.placeholder, calcsInput = build.calcsTab.input,
		buildBreakdown = mode == "MAIN" or mode == "CALCS",
		spec = override.spec or build.spec,
		modDB = new("ModDB"):ModDB(), enemyDB = new("ModDB"):ModDB(), itemModDB = new("ModDB"):ModDB(),
		enemyLevel = build.configTab.enemyLevel or m_min(data.misc.MaxEnemyLevel, build.characterLevel),
		requirementsTableItems = { }, requirementsTableGems = { },
		radiusJewelList = { }, extraRadiusNodeList = { },
		grantedSkills = { }, grantedSkillsNodes = { }, grantedSkillsItems = { }, grantedPassives = { },
		explodeSources = { }, itemWarnings = { },
		flasks = { }, charms = { }, equippedCharms = { },
		auxSkillList = { },
	}
	env.classId = env.spec.curClassId
	env.player = { modDB = env.modDB, level = build.characterLevel, itemList = { }, activeSkillList = { } }
	env.enemy = { modDB = env.enemyDB, level = env.enemyLevel }
	env.modDB.actor, env.enemyDB.actor = env.player, env.enemy
	env.player.enemy, env.enemy.enemy = env.enemy, env.player
	env.player.player, env.enemy.player = env.player, env.player
	return env
end

local function wipeStore(store)
	for _, field in ipairs({ "mods", "conditions", "multipliers" }) do
		wipeTable(store[field])
	end
end

-- Uses an environment again. What is common to every calculation comes back as the parent of its databases.
local function wipeEnv(env, accelerate)
	wipeStore(env.modDB)
	wipeStore(env.enemyDB)
	if env.minion then
		wipeStore(env.minion.modDB)
	end
	if accelerate.everything then
		return
	end
	local function wipe(owner, ...)
		for _, name in ipairs({ ... }) do
			wipeTable(owner[name])
		end
	end
	if not accelerate.nodeAlloc then
		wipe(env, "allocNodes", "grantedPassives", "grantedSkillsNodes")
	end
	if not accelerate.requirementsItems then
		wipeStore(env.itemModDB)
		wipe(env, "radiusJewelList", "extraRadiusNodeList", "grantedSkillsItems", "flasks", "charms", "equippedCharms", "requirementsTableItems")
		wipe(env.player, "itemList")
		if env.talismanModList then
			wipeTable(env.talismanModList)
		end
	end
	if not accelerate.requirementsGems then
		wipe(env, "requirementsTableGems")
	end
	if not accelerate.skills then
		wipe(env.player, "activeSkillList")
		wipe(env, "auxSkillList")
		env.sourceGemPropertyInfo = { }
	end
end

---@return Env
function steps.createEnv(context)
	local env = context.specEnv.env
	if env then
		wipeEnv(env, context.accelerate)
	else
		env = createEnv(context)
	end
	local mode = rules.buffModes[context.mode == "CALCS" and env.calcsInput.misc_buffMode or "EFFECTIVE"] or rules.buffModes.UNBUFFED
	env.mode_buffs, env.mode_combat, env.mode_effective = mode.buffs or false, mode.combat or false, mode.effective or false
	return env
end

local function addBase(env, context)
	local build, modDB, enemyDB = context.build, env.modDB, env.enemyDB
	local tree = env.spec.tree
	local class = tree.characterData and tree.characterData[env.classId] or tree.classes[env.classId]
	for _, attribute in ipairs(rules.attributes) do
		modDB:NewMod(attribute, "BASE", class["base_" .. attribute:lower()], "Base")
	end
	modDB.multipliers.Level = m_max(1, m_min(100, build.characterLevel))
	context.calcs.initModDB(env, modDB)
	baseMods.add(modDB, baseMods.player)
	for _, element in ipairs({ "Fire", "Cold", "Lightning" }) do
		modDB:NewMod(element .. "Resist", "BASE", env.configInput.resistancePenalty or -60, "Base")
	end
	context.calcs.initModDB(env, enemyDB)
	enemyDB:NewMod("Accuracy", "BASE", env.data.monsterAccuracyTable[env.enemyLevel], "Base")
	baseMods.add(enemyDB, baseMods.enemy)
	modDB:AddList(build.configTab.modList)
	enemyDB:AddList(build.configTab.enemyModList)
	enemyDB:AddList(build.partyTab.enemyModList)
end

-- What doesn't depend on the build that is compared, such as the configuration. The first calculation passes it on to the others.
function steps.base(env, player, context)
	local cached = context.specEnv
	if not cached.cachedPlayerDB then
		addBase(env, context)
		context.cachedPlayerDB, context.cachedEnemyDB, context.cachedMinionDB = specCopy(env)
	else
		context.cachedPlayerDB, context.cachedEnemyDB, context.cachedMinionDB = cached.cachedPlayerDB, cached.cachedEnemyDB, cached.cachedMinionDB
		env.modDB.parent, env.enemyDB.parent = cached.cachedPlayerDB, cached.cachedEnemyDB
		if cached.cachedMinionDB and env.minion then
			env.minion.modDB.parent = cached.cachedMinionDB
		end
	end
	for _, condition in ipairs(context.override.conditions or { }) do
		env.modDB.conditions[condition] = true
	end
end

-- The group with the main skill, and the weapon set that it uses. A group for both sets uses the one that is selected on the items tab.
function steps.mainGroup(env, player, context)
	local build, override = context.build, context.override
	local groups, isCalcs = build.skillsTab.socketGroupList, env.mode == "CALCS"
	local selected = isCalcs and env.calcsInput.skill_number or not isCalcs and build.mainSocketGroup or 1
	env.mainSocketGroup = m_min(m_max(#groups, 1), override.mainSocketGroup or selected)
	if not override.mainSocketGroup then
		if isCalcs then
			env.calcsInput.skill_number = env.mainSocketGroup
		else
			build.mainSocketGroup = env.mainSocketGroup
		end
	end
	env.weaponSet = override.weaponSet or build.skillsTab:GetSocketGroupWeaponSet(groups[env.mainSocketGroup])
	env.outputRevision = build.outputRevision
	if not context.accelerate.skills then
		env.weaponSetEnvs, env.weaponSetValidationSkillList = nil, nil
	end
end

return steps
