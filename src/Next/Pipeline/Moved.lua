-- Path of Building
--
-- Module: Pipeline Moved
-- Replaces functions of the current code with the steps of their sequence in Steps.lua. The table decides what runs and in which order.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert

local createSections = LoadModule("Next/Pipeline/Sections")

-- Where the steps of a sequence are. functions: other functions in calcs that the files replace.
local parts = {
	setup = {
		folder = "Setup", files = { "Start", "Passives", "Equipment", "ItemMods", "GrantedGroups", "Supports", "Skills" },
		functions = { "initModDB", "buildModListForNode", "buildModListForNodeList" },
	},
	calculate = { folder = "Calculate", files = { "Start", "Items", "Flasks", "Charges", "Decay", "Conditions", "Requirements", "Buffs", "PartyBuffs", "Curses", "EnemyAilments", "Allies", "Report" } },
	attributes = { folder = "Calculate", files = { "Attributes" } },
	misc = { folder = "Calculate", files = { "Misc" } },
	count = { folder = "Calculate", files = { "SkillCounts" } },
	buff = { folder = "Calculate", files = { "SkillBuffs", "MinionBuffs" } },
	defence = { folder = "Defence", files = { "Resistances", "Chances", "Primary", "Recovery", "Misc" } },
	ehp = { folder = "EHP", files = { "Hits", "Pools", "Survival", "Recoup", "MaximumHit", "Degens" } },
	triggers = { folder = "Triggers", files = { "Rules", "PlagueBearer", "Energy", "Events" }, functions = { "hasTriggerConfig" } },
	offence = { folder = "Offence", files = { "Preparation", "Transfers", "Repeats", "Shape", "Effects", "Placement", "Duration", "Costs", "Explosions", "Conversion", "Hands", "Accuracy", "Speed", "Multipliers", "Damage", "Leech", "Ailments", "DamageOverTime", "Totals" } },
	hit = { folder = "Hit", files = { "Warcries", "Critical", "Damage", "Leech", "Results" } },
	ailment = { folder = "Ailments", files = { "Chances", "Damaging", "Effects" } },
}

-- Puts the steps in calcs, so that the pipeline can follow them like any other function
local function installSteps(calcs, sequence, part)
	local behaviours = { }
	for _, file in ipairs(part.files) do
		for name, func in pairs(LoadModule("Next/" .. part.folder .. "/" .. file)) do
			behaviours[sequence.id .. "." .. name] = func
		end
	end
	-- Steps that have not been moved yet run a section of the current function. A moved step also names the comment
	-- where its section starts, because that is where the section before it ends.
	local starts = { }
	for _, step in ipairs(sequence.steps) do
		if step.section then
			t_insert(starts, step.section)
		end
	end
	local sections = #starts > 0 and createSections(calcs[sequence.entry], starts) or { }
	for _, step in ipairs(sequence.steps) do
		local func = behaviours[step.hook] or sections[step.section]
		-- The entry of a sequence that the step consists of is set by that sequence
		assert(func or step.contains, "unknown step: " .. step.hook)
		calcs[step.hook] = func or calcs[step.hook]
	end
	if sequence.entry == "initEnv" then
		calcs["setup.createEnv"] = behaviours["setup.createEnv"]
	end
	for _, name in ipairs(part.functions or { }) do
		calcs[name] = behaviours[sequence.id .. "." .. name]
	end
end

-- Runs the steps for one actor or skill
local function createRun(calcs, sequence)
	---@param context table? Values for the steps
	return function(env, actor, activeSkill, context)
		-- What a step leaves for a later one without it being a result
		context = context or { }
		context.calcs, context.activeSkill = calcs, activeSkill
		for _, step in ipairs(sequence.steps) do
			calcs[step.hook](env, actor, context)
		end
	end
end

-- Runs the calculation as a whole: each step for its own actor, or for every skill. Steps for a minion are left out when there is none.
local function createPerform(calcs, sequence)
	---@param env Env
	---@param skipEHP boolean?
	---@param options { first: number?, context: table?, onStep: fun(index: number, context: table)? }? To continue a calculation from a step, with
	---  the context that it had there. onStep is called before every step.
	return function(env, skipEHP, options)
		local context = options and options.context or { }
		context.calcs, context.skipEHP = calcs, skipEHP
		for index = options and options.first or 1, #sequence.steps do
			local step = sequence.steps[index]
			if options and options.onStep then
				options.onStep(index, context)
			end
			local actor = env[step.actor or "player"]
			if step.forEach == "skill" then
				for _, skill in ipairs(env.player.activeSkillList) do
					calcs[step.hook](env, actor, skill, context)
				end
			elseif step.contains == "ehp" and skipEHP or not actor then
				-- Not needed, or not there
			elseif step.contains then
				calcs[step.hook](env, actor, actor.mainSkill)
			else
				calcs[step.hook](env, actor, context)
			end
		end
	end
end

-- Prepares an environment. Steps can ask to start again with another override. When there is a calcs.onSetupStep, it is called before every
-- step and can pause. specEnv.start then goes on from there: { env, index, context }, with the values of the context that it needs.
local function createSetup(calcs, sequence)
	---@param build Build
	---@param mode CalcEnvMode
	---@param override CalcOverride?
	---@param specEnv table? The base modifiers of an earlier calculation, and an environment to use again
	---@return Env, ModDB, ModDB, ModDB? When paused, the environment, the context and the index of the next step
	return function(build, mode, override, specEnv)
		local restartWith
		local context = {
			calcs = calcs, build = build, mode = mode, override = override or { }, specEnv = specEnv or { }, accelerate = specEnv and specEnv.accelerate or { },
			restart = function(newOverride) restartWith = newOverride end,
		}
		local start = context.specEnv.start
		for key, value in pairs(start and start.context or { }) do
			if context[key] == nil then
				context[key] = value
			end
		end
		local env = start and start.env or calcs["setup.createEnv"](context)
		for index = start and start.index or 1, #sequence.steps do
			local step = sequence.steps[index]
			if calcs.onSetupStep and calcs.onSetupStep(step, env, context) then
				return env, context, index
			end
			if (not step.onlyMode or step.onlyMode == mode) and not context.accelerate[step.unless] and (not step.onlyWith or context.accelerate[step.onlyWith]) then
				calcs[step.hook](env, env.player, context)
				if restartWith then
					return calcs.initEnv(build, mode, restartWith, not start and specEnv or nil)
				end
			end
		end
		return env, context.cachedPlayerDB, context.cachedEnemyDB, context.cachedMinionDB
	end
end

---@param calcs Calcs
---@param sequences table[]? Steps.lua. The steps are looked up while they run, so changing the list of a sequence changes the next calculation.
return function(calcs, sequences)
	for _, sequence in ipairs(sequences or LoadModule("Next/Pipeline/Steps")) do
		local part = parts[sequence.id]
		if part then
			local create = sequence.entry == "perform" and createPerform or sequence.entry == "initEnv" and createSetup or createRun
			local run = create(calcs, sequence)
			installSteps(calcs, sequence, part)
			-- One loop that calls dozens of different functions makes LuaJIT compile them all again as part of the loop. The steps themselves are still compiled.
			jit.off(run)
			calcs[sequence.entry] = run
		end
	end
end
