-- Path of Building
--
-- Module: Pipeline Recorder
-- Measures how long each step takes, and records which values it reads and writes.
-- Nothing is hooked while no recording is being made.
--
local pairs = pairs
local ipairs = ipairs
local select = select
local rawget = rawget
local rawset = rawset
local type = type
local t_insert = table.insert

local clock = LoadModule("Next/Engine/Clock")
local getOrder = LoadModule("Next/Pipeline/Order")

-- Where the first modifier name is among the arguments of each query
local queries = { Sum = 3, Tabulate = 3, HasMod = 3, More = 2, Flag = 2, Override = 2, List = 2, Max = 2 }

local function measure(runner, refresh, repetitions)
	local stats = { }
	local current, started
	local function stop()
		if current then
			current.time = current.time + clock() - started
		end
	end
	refresh() -- warms up the JIT compiler
	runner.observer = function(step, frame)
		stop()
		current = nil
		if step then
			current = stats[step.id]
			if not current then
				current = { time = 0, runs = 0 }
				stats[step.id] = current
			end
			-- Code between hooks is returned to after every hook that is optional or repeats
			frame.counted = frame.counted or { }
			if frame.inHook and frame.counted.last ~= step or not frame.inHook and not frame.counted[step] then
				current.runs = current.runs + 1
			end
			frame.counted[step] = true
			frame.counted.last = frame.inHook and step or nil
		end
		started = clock()
	end
	for _ = 1, repetitions do
		refresh()
	end
	stop()
	runner.observer = nil
	for _, stat in pairs(stats) do
		stat.time = stat.time * 1000 / repetitions
		stat.runs = stat.runs / repetitions
	end
	return stats
end

-- Follows the main skill's calculation, from its setup to its report
local function follow(runner, sequences, calculate)
	local order, access = { }, { }
	local current, env, output
	local positions, count = { }, 0
	for _, entry in ipairs(getOrder(sequences)) do
		count = count + 1
		positions[entry.step.id] = count
	end

	local function getAccess()
		local entry = access[current.id]
		if not entry then
			entry = { reads = { }, writes = { }, position = positions[current.id] }
			access[current.id] = entry
			t_insert(order, current.id)
		end
		return entry
	end
	local events = { } -- by key: { step, isWrite, was the value missing }
	local function note(isWrite, key, isMissing)
		if not current then
			return
		end
		local entry = getAccess()
		local list = isWrite and entry.writes or entry.reads
		list[key] = (list[key] or 0) + 1
		if list[key] == 1 then
			events[key] = events[key] or { }
			t_insert(events[key], { step = current.id, position = entry.position, isWrite = isWrite, isMissing = isMissing })
		end
	end

	-- Output tables are emptied into a backing table while recording, so that every access is seen
	local function watch(target, prefix)
		local values = { }
		for key, value in pairs(target) do
			values[key] = value
			target[key] = nil
		end
		setmetatable(target, {
			__index = function(_, key)
				note(false, prefix .. key, values[key] == nil)
				return values[key]
			end,
			__newindex = function(_, key, value)
				if value ~= values[key] then
					note(true, prefix .. key)
				end
				values[key] = value
			end,
		})
		return function()
			setmetatable(target, nil)
			for key, value in pairs(values) do
				rawset(target, key, value)
			end
		end
	end

	local function getOwner(store)
		if not env then
			return ""
		elseif store == env.modDB then
			return ""
		elseif store == env.enemyDB then
			return "Enemy "
		elseif env.minion and store == env.minion.modDB then
			return "Minion "
		end
	end
	local prefixes = { Condition = "condition ", Multiplier = "multiplier " }
	local function modKey(owner, name)
		local kind, var = name:match("^(%a+):(.+)$")
		return owner .. (prefixes[kind] and prefixes[kind] .. var or "mod " .. name)
	end
	local function noteQuery(store, name)
		-- Skill modifier lists fall back to the modifiers of their actor. Lists without a parent are temporary.
		local owner = getOwner(store)
		while not owner and store.parent do
			store = store.parent
			owner = getOwner(store)
		end
		if owner and type(name) == "string" then
			note(false, modKey(owner, name))
		end
	end

	local patched = { }
	local function patch(class, name, func)
		t_insert(patched, { class = class, name = name, original = class[name] })
		class[name] = func(class[name])
	end
	for _, className in ipairs({ "ModStore", "ModDB", "ModList" }) do
		local class = common.classes[className]
		for name, first in pairs(queries) do
			patch(class, name, function(original)
				return function(store, ...)
					for index = first - 1, select("#", ...) do
						noteQuery(store, (select(index, ...)))
					end
					return original(store, ...)
				end
			end)
		end
		for name, prefix in pairs({ GetCondition = "Condition:", GetMultiplier = "Multiplier:" }) do
			patch(class, name, function(original)
				return function(store, var, ...)
					noteQuery(store, prefix .. tostring(var))
					return original(store, var, ...)
				end
			end)
		end
	end
	local modDBClass = common.classes.ModDB
	local function noteMod(store, mod)
		local owner = getOwner(store)
		if owner then
			note(true, modKey(owner, mod.name))
		end
	end
	patch(modDBClass, "AddMod", function(original)
		return function(store, mod)
			noteMod(store, mod)
			return original(store, mod)
		end
	end)
	patch(modDBClass, "ReplaceModInternal", function(original)
		return function(store, mod)
			local replaced = original(store, mod)
			if replaced then
				noteMod(store, mod)
			end
			return replaced
		end
	end)
	patch(modDBClass, "AddList", function(original)
		return function(store, modList)
			for _, mod in ipairs(modList or { }) do
				noteMod(store, mod)
			end
			return original(store, modList)
		end
	end)

	-- Conditions and multipliers are also set directly on plain tables, so those are compared between steps
	local direct = { }
	local function compareDirect(shouldNote)
		if not env then
			return
		end
		for owner, store in pairs({ [""] = env.modDB, ["Enemy "] = env.enemyDB, ["Minion "] = env.minion and env.minion.modDB or nil }) do
			for prefix, values in pairs({ ["condition "] = store.conditions, ["multiplier "] = store.multipliers }) do
				local key = owner .. prefix
				local known = direct[key] or { }
				direct[key] = known
				for name, value in pairs(values) do
					if known[name] ~= value then
						known[name] = value
						if shouldNote then
							note(true, key .. name)
						end
					end
				end
			end
		end
	end

	local restore = { }
	local watchedFrame
	local mainFrames = { }
	runner.observer = function(step, frame)
		-- Only the first setup and the first calculation belong to the main skill. The others are for other skills.
		if frame and not mainFrames[frame.sequence] then
			mainFrames[frame.sequence] = frame
		elseif frame and mainFrames[frame.sequence].restarted then
			mainFrames[frame.sequence] = frame
		end
		compareDirect(current ~= nil)
		current = nil
		-- The steps inside a step are recorded for the player. For a minion they count as the step they are in.
		while frame and frame.parent and mainFrames[frame.sequence] ~= frame and mainFrames[frame.parent.sequence] == frame.parent
			and frame.parent.step and frame.parent.step.contains == frame.sequence.id do
			frame = frame.parent
			step = frame.step
		end
		if not step or mainFrames[frame.sequence] ~= frame then
			return
		end
		env = frame.env or env
		if env and env.player and env.player.output and env.player.output ~= output and frame.position > 1 then
			output = env.player.output
			watchedFrame = frame
			t_insert(restore, watch(output, "output "))
			if env.minion and env.minion.output then
				t_insert(restore, watch(env.minion.output, "Minion output "))
			end
			t_insert(restore, watch(env.enemy.output, "Enemy output "))
		end
		compareDirect(false)
		current = step
		getAccess()
	end
	runner.onEnd = function(frame)
		if frame == watchedFrame then
			current = nil
			for _, func in ipairs(restore) do
				func()
			end
			restore = { }
		end
	end

	local ok, result = xpcall(calculate, debug.traceback)
	runner.observer, runner.onEnd = nil, nil
	for _, func in ipairs(restore) do
		func()
	end
	for index = #patched, 1, -1 do
		local entry = patched[index]
		entry.class[entry.name] = entry.original
	end
	if not ok then
		error(result, 0)
	end
	return order, access, events, result
end

-- Values that a step reads although a later step still writes them.
-- Each one is either an order problem or a dependency that goes both ways, so these are for review.
local function findEarlyReads(events)
	local early = { }
	for key, list in pairs(events) do
		for _, read in ipairs(list) do
			if not read.isWrite then
				for _, write in ipairs(list) do
					if write.isWrite and write.position > read.position then
						t_insert(early, { key = key, reader = read.step, writer = write.step, wasMissing = read.isMissing or false })
						break
					end
				end
			end
		end
	end
	table.sort(early, function(a, b)
		if a.reader ~= b.reader then
			return a.reader < b.reader
		end
		return a.key < b.key
	end)
	return early
end

---@class PipelineRecording
---@field order string[] Ids of the steps that ran for the main skill, in the order they started
---@field access table<string, { reads: table<string, number>, writes: table<string, number>, position: number }>
---@field stats table<string, { time: number, runs: number }> Milliseconds and runs per refresh, over all skills
---@field early { key: string, reader: string, writer: string, wasMissing: boolean }[]
---@field total number Milliseconds per refresh
---@field env Env The recorded calculation

---@param engine table A pipeline engine
---@param build Build
---@param repetitions? number
---@return PipelineRecording
return function(engine, build, repetitions)
	local function refresh()
		wipeGlobalCache()
		engine.refresh(build)
	end
	local stats = measure(engine.runner, refresh, repetitions or 10)
	wipeGlobalCache()
	local order, access, events, env = follow(engine.runner, engine.steps, function()
		return (engine.buildOutput(build, "MAIN"))
	end)
	wipeGlobalCache()
	local total = 0
	for _, stat in pairs(stats) do
		total = total + stat.time
	end
	return { order = order, access = access, stats = stats, early = findEarlyReads(events), total = total, env = env }
end
