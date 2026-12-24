-- Path of Building
--
-- Module: Pipeline Runner
-- Wraps the functions named in Steps.lua and follows which step is running.
-- Every calculation has to run the steps in the order of the table. Anything else is reported as a problem.
--
local ipairs = ipairs
local s_format = string.format

-- Replaces a function in calcs, or a local that owner uses
local function wrapHook(calcs, owner, name, wrap)
	if calcs[name] then
		calcs[name] = wrap(calcs[name])
		return
	end
	local index = 1
	while true do
		local upvalue, value = debug.getupvalue(owner, index)
		assert(upvalue, "pipeline hook not found: " .. name)
		if upvalue == name then
			debug.setupvalue(owner, index, wrap(value))
			return
		end
		index = index + 1
	end
end

-- The actor that a hooked function was called for. Some take the actor first, others the environment and
-- then the actor or its modifier database.
local function getActor(frame, first, second)
	local env = frame.env or first
	for _, name in ipairs({ "player", "minion", "enemy" }) do
		local actor = env[name]
		if actor and (first == actor or second == actor or second == actor.modDB) then
			return name
		end
	end
end

---@class PipelineRunner
---@field observer? fun(step: table?, frame: table?) Called whenever another step starts running
---@field onEnd? fun(frame: table) Called when a sequence has finished
---@field problems string[]

---@param calcs Calcs An instance of the calculation code that nothing else uses
---@param sequences table[]
---@return PipelineRunner
return function(calcs, sequences)
	local runner = { problems = { }, frames = { } }
	local frames = runner.frames

	local function report(...)
		local problem = s_format(...)
		if not runner.problems[problem] then
			runner.problems[problem] = true
			table.insert(runner.problems, problem)
		end
	end

	local function switch(frame, step)
		if frame then
			frame.step = step
		end
		if runner.observer then
			runner.observer(step, frame)
		end
	end

	-- The unhooked code that follows a position. Optional steps in between may turn out not to run.
	local function nextGap(frame)
		for index = frame.position + 1, #frame.sequence.steps do
			local step = frame.sequence.steps[index]
			if not step.hook then
				return step
			elseif not step.optional then
				return
			end
		end
	end

	local function findStep(frame, name, actor)
		local steps = frame.sequence.steps
		local previous = steps[frame.position]
		if previous and previous.repeats and previous.hook == name then
			return frame.position
		end
		for index = frame.position + 1, #steps do
			local step = steps[index]
			if step.hook == name and (not step.actor or step.actor == actor) then
				return index
			elseif step.hook and not step.optional then
				return nil, step
			end
		end
	end

	local function endHook(frame, ...)
		frame.inHook = false
		switch(frame, nextGap(frame) or frame.step)
		return ...
	end

	local function wrapStep(sequence, name)
		return function(original)
			return function(first, second, ...)
				local frame = frames[#frames]
				-- Calls from inside another step belong to that step
				if not frame or frame.sequence ~= sequence or frame.inHook or frame.step and frame.step.includes and frame.step.includes[name] then
					return original(first, second, ...)
				end
				local actor = getActor(frame, first, second)
				local index, expected = findStep(frame, name, actor)
				if not index then
					report("%s: %s for %s ran before %s", sequence.id, name, actor or "no actor", expected and expected.id or "the end")
					return original(first, second, ...)
				end
				frame.position = index
				frame.inHook = true
				switch(frame, sequence.steps[index])
				return endHook(frame, original(first, second, ...))
			end
		end
	end

	local function endSequence(frame, ...)
		if runner.onEnd then
			runner.onEnd(frame)
		end
		frames[#frames] = nil
		if not frame.restarted then
			for index = frame.position + 1, #frame.sequence.steps do
				local step = frame.sequence.steps[index]
				if step.hook and not step.optional then
					report("%s: %s did not run", frame.sequence.id, step.id)
				end
			end
		end
		local parent = frames[#frames]
		switch(parent, parent and parent.step)
		return ...
	end

	-- A sequence comes after the ones that contain it, and has to be wrapped before the step it runs in
	for index = #sequences, 1, -1 do
		local sequence = sequences[index]
		local original = calcs[sequence.entry]
		local wrapped = { }
		for _, step in ipairs(sequence.steps) do
			if step.hook and not wrapped[step.hook] then
				wrapped[step.hook] = true
				wrapHook(calcs, original, step.hook, wrapStep(sequence, step.hook))
			end
		end
		calcs[sequence.entry] = function(first, ...)
			local parent = frames[#frames]
			if parent and parent.sequence == sequence then
				-- Setup starts again when an item or skill changes the weapon set
				parent.restarted = true
			end
			local frame = { sequence = sequence, position = 0, env = sequence.passesEnv and first or nil, parent = parent }
			frames[#frames + 1] = frame
			switch(frame, nextGap(frame))
			return endSequence(frame, original(first, ...))
		end
	end

	-- Clears what an interrupted calculation left behind
	function runner.reset()
		wipeTable(frames)
	end

	return runner
end
