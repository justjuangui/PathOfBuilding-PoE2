-- Path of Building
--
-- Module: Engine Recalculate
-- A trial of recalculating like a spreadsheet: what another passive, item, flask or support does, without calculating what it can't change.
-- The calculation runs twice first. Once to see which step looks up what, and once to keep copies of everything before some of the steps.
-- Each change then only needs the steps from the last copy before the first one that uses something of it.
-- What a passive changes are its modifiers. Everything else puts on the equipment again and compares (EquipmentChanges.lua). The skills only
-- have to be prepared again when they use something of that.
-- Full DPS calculates one skill after another. Each of those has its own steps and copies, so a passive for one skill leaves the others alone.
--
local ipairs = ipairs
local pairs = pairs
local m_min = math.min
local t_insert = table.insert

local copyEnv = LoadModule("Next/Engine/EnvCopy")
local recordQueries = LoadModule("Next/Engine/Queries")
local isolate = LoadModule("Next/Engine/Isolate")
local equipment = LoadModule("Next/Engine/EquipmentChanges")
local gemChanges = LoadModule("Next/Engine/GemChanges")
local fullDps = LoadModule("Next/Calculate/FullDps")

local itemPassives = { }
for _, id in pairs(LoadModule("Next/Setup/Data").itemPassives) do
	itemPassives[id] = true
end

---@class RecalculateOptions
---@field skipEHP boolean?
---@field fullDPS "also"|"only"? Full DPS as well as the main skill, or nothing else

---@class GemOverride For the override of a recalculation, instead of changing the build. Not together with anything else.
---@field group table Socket group
---@field index number Which gem of it, or one more than it has
---@field gem table? The gem to use there

---@param engine table A staged engine
---@param build Build
---@param options RecalculateOptions?
---@return fun(override: CalcOverride?): Output, string calculate Also returns how: "unchanged", "partial", "full" or "skills", which only keeps the equipment
---@return table stats
return function(engine, build, options)
	options = options or { }
	local calcs, skipEHP = engine.calcs, options.skipEHP
	local input = isolate.createInput(build)
	local stats = { copies = 0, unchanged = 0, partial = 0, full = 0, skills = 0 }

	-- Prepares until the skills need the equipment
	---@param start table? What specEnv.start needs
	---@return table front The same, to go on
	local function prepareEquipment(override, start)
		local env, context, index
		calcs.onSetupStep = function(step) return step.hook == "setup.weapons" end
		local ok, message = pcall(function()
			env, context, index = calcs.initEnv(input.build, "CALCULATOR", override, { start = start })
		end)
		calcs.onSetupStep = nil
		if not ok then
			error(message, 0)
		end
		return { env = env, context = context, index = index }
	end

	---@param front table? From prepareEquipment
	local function prepare(override, front)
		local env, playerDB, enemyDB, minionDB = calcs.initEnv(input.build, "CALCULATOR", override, front and { start = front })
		env.triggerSourceCache = { }
		return env, { cachedPlayerDB = playerDB, cachedEnemyDB = enemyDB, cachedMinionDB = minionDB, triggerSourceCache = env.triggerSourceCache }
	end

	-- Everything there is to calculate, in runs of the steps. The first one is the main skill, unless only Full DPS is needed.
	---@param around fun(run: number, env: Env, calculate: fun(options: table?))? Calls calculate, and can look at the environment before and after
	---@param front table? The equipment for this override, if that is ready
	local function calculateAll(override, around, front)
		local run, hasMain = 0, options.fullDPS ~= "only"
		local perform = calcs.perform
		local function runSteps(env, skip)
			run = run + 1
			around(run, env, function(performOptions) perform(env, skip, performOptions) end)
		end
		local env, specEnv
		if hasMain then
			env, specEnv = prepare(override, front)
			if around then
				runSteps(env, skipEHP)
			else
				perform(env, skipEHP)
			end
		end
		local full
		if options.fullDPS then
			-- Skills that are calculated for another one, such as for triggers, are part of the step that needs them
			local isInside = false
			if around then
				function calcs.perform(skillEnv, skip, performOptions)
					if isInside then
						return perform(skillEnv, skip, performOptions)
					end
					isInside = true
					runSteps(skillEnv, skip)
					isInside = false
				end
			end
			local ok, result = xpcall(function() return calcs.calcFullDPS(input.build, "CALCULATOR", override, specEnv) end, debug.traceback)
			calcs.perform = perform
			if not ok then
				error(result, 0)
			end
			full = result
		end
		return env, full
	end

	-- Full DPS becomes part of the results of the main skill, if any skill counts for it
	local hasFullDPS = false
	local function finish(output, full)
		output = output or { }
		if full and hasFullDPS then
			for key, value in pairs(full) do
				output[key] = value
			end
		end
		return output
	end

	local recording, stop = recordQueries()
	-- Passives add their modifiers to the finished setup, so they need to know what the equipment looks up as well
	local equipmentRun = "equipment"
	calcs.onSetupStep = function(step, env)
		local isOutside = recording.run == 0 or recording.run == equipmentRun
		if step.hook == "setup.base" and isOutside then
			recording.run = equipmentRun
		elseif step.hook == "setup.weapons" then
			recording.run = isOutside and 0 or recording.run
			equipment.watch(recording, env)
		elseif step.hook == "setup.supportCounts" then
			gemChanges.watch(recording, env) -- the skills are ready
		end
	end
	local createEnv = calcs["setup.createEnv"]
	calcs["setup.createEnv"] = function(context)
		if context.specEnv.env then
			equipment.unwatch(recording, context.specEnv.env)
		end
		return createEnv(context)
	end
	local ok, err = pcall(calculateAll, { }, function(run, env, calculate)
		recording.run = run
		-- Not shared with the other runs, so that each one looks up everything that its own results depend on
		env.triggerSourceCache = { }
		calculate({ onStep = function(index) recording.step = index end })
		recording.run, recording.step = 0, 0
	end)
	calcs.onSetupStep, calcs["setup.createEnv"] = nil, createEnv
	stop()
	if not ok then
		error(err, 0)
	end

	local base = prepare({ })
	local small = 0
	for _, node in pairs(base.allocNodes) do
		small = small + node.modList:Sum("INC", nil, "SmallPassiveSkillEffect")
	end

	-- The modifiers of a passive as the setup adds them, or nothing if the setup does more with it than that
	local function getMods(node, isRemoved)
		if node.type == "Keystone" or node.type == "Mastery" or node.type == "Socket" or node.containJewelSocket or node.applyToArmour
			or node.grantedSkills and node.grantedSkills[1] or itemPassives[node.id] or base.grantedPassives[node.id] then
			return
		elseif (base.allocNodes[node.id] == node) ~= isRemoved or not isRemoved and base.allocNodes[node.id] then
			return
		end
		for _, jewel in ipairs(base.radiusJewelList) do
			if jewel.nodes[node.id] then
				return
			end
		end
		local explosions = #base.explodeSources
		local mods = calcs.buildModListForNode(base, node, nil, small)
		if #base.explodeSources > explosions then
			base.explodeSources[#base.explodeSources] = nil
			return
		end
		return mods
	end

	local changes = { }
	-- What one passive does, and where that starts in each run
	local function getChange(node, isRemoved)
		local change = changes[node]
		if not change then
			change = { first = { }, isRemoved = isRemoved }
			changes[node] = change
			-- Anointed passives are only an id
			if type(node) == "table" then
				local copy = next(isolate.isolateOverride(input, { addNodes = { [node] = true } }).addNodes)
				copy.allocMode = copy.allocMode or 0
				change.mods = getMods(copy, isRemoved)
			end
			if change.mods then
				if node.type == "Notable" then
					-- The count is one modifier for all of them, so removing one lowers it
					change.count = modLib.createMod("Multiplier:AllocatedNotable", "BASE", isRemoved and -1 or 1)
					recording.addFirstSteps(change.count, change.first)
				end
				for _, mod in ipairs(change.mods) do
					recording.addFirstSteps(mod, change.first)
				end
			end
			change.isFull = not change.mods or change.first[0] ~= nil or change.first[equipmentRun] ~= nil
		end
		return change
	end

	---@return table[] changes
	---@return table<number, number> first
	---@return boolean isFull
	local function plan(override)
		local list, first, isFull = { }, { }, false
		for _, kind in ipairs({ "addNodes", "removeNodes" }) do
			for node in pairs(override[kind] or { }) do
				local change = getChange(node, kind == "removeNodes")
				t_insert(list, change)
				isFull = isFull or change.isFull
				for run, step in pairs(change.first) do
					first[run] = m_min(first[run] or step, step)
				end
			end
		end
		return list, first, isFull
	end

	-- What is not part of the calculation stays out of the copies
	---@param isRunning boolean? Whether the original goes on calculating
	local function copyState(env, context, isRunning)
		local owned = { }
		for key, value in pairs(context) do
			owned[key] = value
		end
		owned.calcs = nil
		local state = copyEnv({ env = env, context = owned }, isRunning)
		return state.env, state.context
	end

	local steps
	for _, sequence in ipairs(LoadModule("Next/Pipeline/Steps")) do
		steps = sequence.entry == "perform" and sequence.steps or steps
	end
	-- A copy costs about as much as several of the short steps, so only before the first one and before those with steps of their own
	local function keepsCopy(index, env)
		local step = steps[index]
		return index == 1 or step.contains and not step.forEach and env[step.actor or "player"] and not (step.contains == "ehp" and skipEHP)
	end

	-- The start of every comparison: what doesn't depend on the equipment
	local start
	do
		calcs.onSetupStep = function(_, env) return next(env.modDB.mods) ~= nil end
		local env, context, index = calcs.initEnv(input.build, "CALCULATOR", { })
		calcs.onSetupStep = nil
		start = { env = env, index = index, context = { cachedPlayerDB = context.cachedPlayerDB, cachedEnemyDB = context.cachedEnemyDB, cachedMinionDB = context.cachedMinionDB } }
	end
	-- The passives are the same for every item, unless one has an effect on them
	local buildNodeList, nodeLists = calcs.buildModListForNodeList, { }
	local function hasSameNodes(known, nodes)
		local count = 0
		for id, node in pairs(nodes) do
			if known.nodes[id] ~= node then
				return false
			end
			count = count + 1
		end
		return count == known.count
	end
	local function withNodeLists(func)
		calcs.buildModListForNodeList = function(env, nodes, finishJewels, includeKeystoneMods)
			local id = includeKeystoneMods and "early" or "late"
			local known = nodeLists[id]
			local isUsable = #env.radiusJewelList == 0
			if known and isUsable and hasSameNodes(known, nodes) then
				return known.mods
			end
			local explosions = #env.explodeSources
			local mods = buildNodeList(env, nodes, finishJewels, includeKeystoneMods)
			if not known and isUsable and #env.explodeSources == explosions then
				nodeLists[id] = { nodes = { }, count = 0, mods = mods }
				for nodeId, node in pairs(nodes) do
					nodeLists[id].nodes[nodeId], nodeLists[id].count = node, nodeLists[id].count + 1
				end
			end
			return mods
		end
		local ok, message = xpcall(func, debug.traceback)
		calcs.buildModListForNodeList = buildNodeList
		if not ok then
			error(message, 0)
		end
	end

	-- The equipment of each weapon set, and the override that prepares it
	local sets = { }
	local function prepareSet(set, override)
		local copy = copyTable(override, true)
		for key, value in pairs(sets[set].override) do
			copy[key] = value
		end
		local newStart = copyEnv(start)
		newStart.env.override = copy
		newStart.env.requirementsTableItems = { } -- copies share these, since only the setup adds to them
		return prepareEquipment(copy, newStart)
	end
	local function addSet(env)
		if not sets[env.weaponSet] then
			local override = env.override
			sets[env.weaponSet] = { override = { weaponSet = override.weaponSet, mainSocketGroup = override.mainSocketGroup, skipWeaponSetContexts = override.skipWeaponSetContexts } }
			withNodeLists(function() sets[env.weaponSet].front = prepareSet(env.weaponSet, { }) end)
		end
	end

	local requirementEnv -- as it is for the attribute requirements, for changes of gems
	local runs = { }
	local hasMain = options.fullDPS ~= "only"
	local usedEnvs = { }
	local _, baseFull = calculateAll({ }, function(run, env, calculate)
		local entry = { states = { }, isReused = usedEnvs[env] or false }
		usedEnvs[env] = true
		runs[run] = entry
		addSet(env)
		for _, other in pairs(env.weaponSetEnvs or { }) do
			addSet(other)
		end
		entry.isFullDPS = run > 1 or not hasMain
		entry.count = entry.isFullDPS and calcs.getActiveSkillCount(env.player.mainSkill)
		calculate({ onStep = function(index, context)
			if keepsCopy(index, env) then
				local copy, copiedContext = copyState(env, context, true)
				entry.states[index] = { env = copy, context = copiedContext, skipEHP = context.skipEHP }
				stats.copies = stats.copies + 1
			end
			if hasMain and run == 1 and steps[index].hook == "calculate.requirements" then
				requirementEnv = copyState(env, context, true)
			end
		end })
		entry.output = env.player.output
		entry.results = entry.isFullDPS and fullDps.read(calcs, env, entry.count)
	end)
	stats.runs = #runs
	hasFullDPS = not hasMain or baseFull ~= nil and baseFull.skills[1] ~= nil

	-- The character in each weapon set that a skill uses. Skills for another set have the modifiers of that set underneath.
	local function getCharacters(env)
		local characters = { [env.player] = env.weaponSet }
		for _, skill in ipairs(env.player.activeSkillList) do
			if not characters[skill.actor] then
				characters[skill.actor] = skill.socketGroup.usingSkillSet
			end
		end
		return characters
	end

	local function applyPassives(env, list)
		for actor in pairs(getCharacters(env)) do
			local store = actor.modDB
			for _, change in ipairs(list) do
				if change.isRemoved then
					for _, mod in ipairs(change.mods) do
						if not store:RemoveMod(mod) then
							error("modifier of a removed passive not found: " .. mod.name)
						end
					end
				else
					store:AddList(change.mods)
				end
				if change.count then
					store:AddMod(change.count)
				end
			end
		end
	end

	local function restore(kind, output)
		stats[kind] = stats[kind] + 1
		isolate.restoreSharedData(input)
		return output, kind
	end

	-- Continues every calculation from where a change starts
	---@param first table<number, number>
	---@param apply fun(env: Env, isReused: boolean)
	local function continue(override, first, apply)
		local triggerSourceCache, results, output = { }, { }, nil
		for index, run in ipairs(runs) do
			local runOutput, runResults = run.output, run.results
			if first[index] then
				local from = first[index]
				while not run.states[from] do
					from = from - 1
				end
				local state = run.states[from]
				local env, context = copyState(state.env, state.context)
				-- Skills that other skills need, such as for triggers, are calculated with the change as well
				env.override = override
				env.triggerSourceCache = triggerSourceCache
				apply(env, run.isReused)
				calcs.perform(env, state.skipEHP, { first = from, context = context })
				runOutput, runResults = env.player.output, run.isFullDPS and fullDps.read(calcs, env, run.count)
			end
			if run.isFullDPS then
				for _, result in ipairs(runResults) do
					t_insert(results, result)
				end
			else
				output = runOutput
			end
		end
		if options.fullDPS and output == runs[1].output then
			output = copyTable(output, true) -- the same results of the main skill for several changes
		end
		local isChanged = false
		for index in ipairs(runs) do
			isChanged = isChanged or first[index] ~= nil
		end
		return restore(isChanged and "partial" or "unchanged", finish(output, options.fullDPS and fullDps.total(results)))
	end

	local function calculateFull(override, front)
		local env, full = calculateAll(override, nil, front)
		return restore(front and "skills" or "full", finish(hasMain and env.player.output, full and { SkillDPS = full.skills, FullDPS = full.combinedDPS, FullDotDPS = full.TotalDotDPS }))
	end

	-- What the override can have for these. Anything else is calculated in full.
	local passiveFields = { addNodes = true, removeNodes = true }
	local fullFields = { spec = true, conditions = true, extraJewelFuncs = true, weaponSet = true, mainSocketGroup = true, skipWeaponSetContexts = true }

	-- Changes the group that the calculation gets, only for func
	local function withGem(change, func)
		local gems = input.copyOf[change.group].gemList
		local before = { }
		for index, gem in ipairs(gems) do
			before[index] = gem
		end
		if change.gem then
			gems[change.index] = copyTable(change.gem, true)
		else
			table.remove(gems, change.index)
		end
		local ok, message = xpcall(func, debug.traceback)
		wipeTable(gems)
		for index, gem in ipairs(before) do
			gems[index] = gem
		end
		if not ok then
			error(message, 0)
		end
	end

	-- Prepares the skills of one group with the equipment as it was
	local function prepareGroup(group, set)
		local front = sets[set].front
		local copy = copyEnv({ env = front.env })
		local context = { onlyGroup = group }
		for key, value in pairs(front.context) do
			context[key] = context[key] or value
		end
		local override = { weaponSet = set, mainSocketGroup = isValueInArray(input.build.skillsTab.socketGroupList, group), skipWeaponSetContexts = true, extraJewelFuncs = front.env.override.extraJewelFuncs }
		copy.env.override = override
		context.override = nil
		return (calcs.initEnv(input.build, "CALCULATOR", override, { start = { env = copy.env, context = context, index = front.index } }))
	end

	-- What gems need is not used by anything else, so that only has to be done again for itself
	local requirementOutputs
	local function getRequirementOutputs(requirements)
		local env, own = requirementEnv, { }
		local output, before = env.player.output, env.requirementsTable
		env.player.output = setmetatable(own, { __index = output })
		env.requirementsTable = requirements or before
		calcs["calculate.requirements"](env)
		env.player.output, env.requirementsTable = output, before
		return setmetatable(own, nil)
	end

	local groups = { }
	local function calculateGem(change)
		local group = input.copyOf[change.group]
		local set = group.usingSkillSet or base.weaponSet
		local output, how
		if sets[set] and group.enabled and not next(base.crossLinkedSupportGroups) then
			groups[group] = groups[group] or prepareGroup(group, set)
			local found
			withGem(change, function()
				local after = prepareGroup(group, set)
				found = gemChanges.compare(recording, steps, base, groups[group], after, group)
			end)
			if found then
				local isApplied = true
				withGem(change, function()
					output, how = continue({ }, found.first, function(env)
						isApplied = isApplied and gemChanges.apply(env, found)
						env.requirementsTable = gemChanges.getRequirements(env.requirementsTable, found.env)
					end)
				end)
				if isApplied and not hasMain then
					return output, how
				elseif isApplied then
					requirementOutputs = requirementOutputs or getRequirementOutputs()
					local new = getRequirementOutputs(gemChanges.getRequirements(requirementEnv.requirementsTable, found.env))
					output = how == "unchanged" and copyTable(output, true) or output
					for key in pairs(requirementOutputs) do
						output[key] = new[key]
					end
					for key, value in pairs(new) do
						output[key] = value
					end
					return output, how
				end
				stats[how] = stats[how] - 1
			end
		end
		withGem(change, function()
			withNodeLists(function()
				local front = hasMain and prepareSet(base.weaponSet, { })
				output, how = calculateFull(front and front.env.override or { }, front or nil)
			end)
		end)
		return output, how
	end

	return function(override)
		override = override or { }
		if override.gem then
			return calculateGem(override.gem)
		end
		local isPassives, isFull = true, false
		for field in pairs(override) do
			isPassives = isPassives and passiveFields[field]
			isFull = isFull or fullFields[field]
		end
		local isolated = isolate.isolateOverride(input, override)
		if isFull then
			return calculateFull(isolated)
		end
		if isPassives then
			local list, first, needsEquipment = plan(override)
			if not needsEquipment then
				return continue(isolated, first, function(env) applyPassives(env, list) end)
			end
		end
		local output, how
		withNodeLists(function()
			local first, bySet = { }, { }
			for set, entry in pairs(sets) do
				local front = prepareSet(set, isolated)
				local change = equipment.compare(recording, entry.front.env, front.env)
				bySet[set] = { front = front, change = change }
				for run, step in pairs(change.first) do
					first[run] = m_min(first[run] or step, step)
				end
			end
			if first[0] then
				local own = hasMain and bySet[base.weaponSet]
				output, how = calculateFull(own and own.front.env.override or isolated, own and own.front)
				return
			end
			output, how = continue(isolated, first, function(env, isReused)
				for actor, set in pairs(getCharacters(env)) do
					equipment.apply(env, actor, bySet[set].change, isReused)
				end
			end)
		end)
		return output, how
	end, stats
end
