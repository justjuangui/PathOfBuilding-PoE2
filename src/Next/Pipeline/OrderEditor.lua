-- Path of Building
--
-- Module: Pipeline Order Editor
-- Changes the order of the steps in Steps.lua, and turns steps off, with undo. It calculates and draws nothing.
-- A step only moves within its own sequence, since another one runs it for something else.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert
local t_remove = table.remove

local function copyList(list)
	local copy = { }
	for index, value in ipairs(list) do
		copy[index] = value
	end
	return copy
end

-- The fewest steps that explain another order: all but the longest run of steps that are still one after another
local function findMoved(list, defaultIndex)
	local best, previous, last = { }, { }, nil
	for index, step in ipairs(list) do
		best[index] = 1
		for other = 1, index - 1 do
			if defaultIndex[list[other].id] < defaultIndex[step.id] and best[other] + 1 > best[index] then
				best[index], previous[index] = best[other] + 1, other
			end
		end
		if not last or best[index] > best[last] then
			last = index
		end
	end
	local stays = { }
	while last do
		stays[list[last].id] = true
		last = previous[last]
	end
	local moved = { }
	for _, step in ipairs(list) do
		moved[step.id] = not stays[step.id] or nil
	end
	return moved
end

---@class PipelineOrderEditor
---@field sequences table[] The sequences with every step in its current order, also those that are off
---@field version number Changes with every edit

---@param defaults table[] Steps.lua
---@return PipelineOrderEditor
return function(defaults)
	local editor = { sequences = { }, version = 0 }
	local sequenceOf, defaultIndex, moved = { }, { }, { }
	local off = { }
	local undo, redo = { }, { }

	for index, default in ipairs(defaults) do
		local sequence = { }
		for name, value in pairs(default) do
			sequence[name] = value
		end
		sequence.steps = copyList(default.steps)
		sequence.default = copyList(default.steps)
		editor.sequences[index] = sequence
		for stepIndex, step in ipairs(sequence.steps) do
			sequenceOf[step.id], defaultIndex[step.id] = sequence, stepIndex
		end
	end

	local function getState()
		local state = { off = { }, lists = { } }
		for id in pairs(off) do
			state.off[id] = true
		end
		for index, sequence in ipairs(editor.sequences) do
			state.lists[index] = copyList(sequence.steps)
		end
		return state
	end

	local function update()
		editor.version = editor.version + 1
		moved = { }
		for _, sequence in ipairs(editor.sequences) do
			for id in pairs(findMoved(sequence.steps, defaultIndex)) do
				moved[id] = true
			end
		end
	end

	local function setState(state)
		off = state.off
		for index, sequence in ipairs(editor.sequences) do
			sequence.steps = state.lists[index]
		end
		update()
	end

	-- Everything that change does can be undone at once
	local function edit(change)
		local state = getState()
		if change() == false then
			return false
		end
		t_insert(undo, state)
		redo = { }
		update()
		return true
	end

	local function getPosition(id)
		for index, step in ipairs(sequenceOf[id].steps) do
			if step.id == id then
				return index
			end
		end
	end

	local function moveTo(id, position)
		local steps, from = sequenceOf[id].steps, getPosition(id)
		position = math.max(1, math.min(#steps, position))
		if position == from then
			return false
		end
		t_insert(steps, position, t_remove(steps, from))
	end

	-- After the step that comes before it by default
	local function putBack(id)
		local steps, default = sequenceOf[id].steps, sequenceOf[id].default
		local step = t_remove(steps, getPosition(id))
		for index = defaultIndex[id] - 1, 1, -1 do
			if not moved[default[index].id] then
				t_insert(steps, getPosition(default[index].id) + 1, step)
				return
			end
		end
		t_insert(steps, 1, step)
	end

	function editor.canMove(id, offset)
		local position = getPosition(id) + offset
		return position >= 1 and position <= #sequenceOf[id].steps
	end

	---@param offset number Such as -1 to run one step earlier
	function editor.move(id, offset)
		return edit(function() return moveTo(id, getPosition(id) + offset) end)
	end

	---@param otherId string A step of the same sequence
	---@param isAfter boolean
	function editor.moveNextTo(id, otherId, isAfter)
		if id == otherId or sequenceOf[id] ~= sequenceOf[otherId] then
			return false
		end
		return edit(function()
			local from, to = getPosition(id), getPosition(otherId)
			return moveTo(id, to + (isAfter and 1 or 0) - (from < to and 1 or 0))
		end)
	end

	function editor.setOff(id, isOff)
		return edit(function()
			if (off[id] or false) == isOff then
				return false
			end
			off[id] = isOff or nil
		end)
	end

	function editor.restore(id)
		return edit(function()
			if not moved[id] and not off[id] then
				return false
			end
			off[id] = nil
			if moved[id] then
				putBack(id)
			end
		end)
	end

	function editor.reset()
		return edit(function()
			if not editor.isChanged() then
				return false
			end
			off = { }
			for _, sequence in ipairs(editor.sequences) do
				sequence.steps = copyList(sequence.default)
			end
		end)
	end

	local function step(from, to)
		local state = t_remove(from)
		if state then
			t_insert(to, getState())
			setState(state)
		end
		return state ~= nil
	end
	function editor.undo() return step(undo, redo) end
	function editor.redo() return step(redo, undo) end
	function editor.canUndo() return #undo > 0 end
	function editor.canRedo() return #redo > 0 end

	function editor.isOff(id) return off[id] or false end
	function editor.isMoved(id) return moved[id] or false end
	function editor.isChanged() return next(off) ~= nil or next(moved) ~= nil end
	function editor.getSequence(id) return sequenceOf[id] end

	---@return { step: table, sequence: table, isOff: boolean, isMoved: boolean }[] changes In the order they run
	function editor.getChanges()
		local changes = { }
		for _, sequence in ipairs(editor.sequences) do
			for _, changed in ipairs(sequence.steps) do
				if off[changed.id] or moved[changed.id] then
					t_insert(changes, { step = changed, sequence = sequence, isOff = editor.isOff(changed.id), isMoved = editor.isMoved(changed.id) })
				end
			end
		end
		return changes
	end

	-- Makes an engine use this order, or the one from Steps.lua
	---@param sequences table[] The table that the engine runs from
	---@param isDefault boolean?
	function editor.apply(sequences, isDefault)
		for index, sequence in ipairs(sequences) do
			local edited = editor.sequences[index]
			wipeTable(sequence.steps)
			for _, listed in ipairs(isDefault and edited.default or edited.steps) do
				if isDefault or not off[listed.id] then
					t_insert(sequence.steps, listed)
				end
			end
		end
	end

	-- Only the sequences that are changed: their steps by line, with a "-" in front of those that are off
	---@return string
	function editor.export()
		local lines = { "# Order of the calculation, from the pipeline editor. Steps with a - are off." }
		for _, sequence in ipairs(editor.sequences) do
			local isChanged = false
			for _, listed in ipairs(sequence.steps) do
				isChanged = isChanged or off[listed.id] or moved[listed.id]
			end
			if isChanged then
				t_insert(lines, "[" .. sequence.id .. "]")
				for _, listed in ipairs(sequence.steps) do
					t_insert(lines, (off[listed.id] and "- " or "") .. listed.id)
				end
			end
		end
		return table.concat(lines, "\n") .. "\n"
	end

	-- Steps that the text doesn't have, since they are newer, stay after the step that comes before them by default
	---@param text string
	---@return string[] unknown Steps that no longer exist, which are left out
	function editor.import(text)
		local unknown, lists, newOff, sequence = { }, { }, { }, nil
		for line in text:gmatch("[^\r\n]+") do
			local name = line:match("^%[(.+)%]%s*$")
			local dash, id = line:match("^(%-?)%s*([%w%.]+)%s*$")
			if name then
				sequence = nil
				for _, candidate in ipairs(editor.sequences) do
					sequence = candidate.id == name and candidate or sequence
				end
				if sequence then
					lists[sequence] = { }
				else
					t_insert(unknown, name)
				end
			elseif id and not line:match("^#") and sequence then
				if sequenceOf[id] == sequence and not lists[sequence][id] then
					lists[sequence][id] = true
					t_insert(lists[sequence], sequence.default[defaultIndex[id]])
					newOff[id] = dash == "-" or nil
				else
					t_insert(unknown, id)
				end
			end
		end
		edit(function()
			off = newOff
			for _, edited in ipairs(editor.sequences) do
				edited.steps = lists[edited] or copyList(edited.default)
				for index, default in ipairs(edited.default) do
					if lists[edited] and not lists[edited][default.id] then
						local position = index > 1 and getPosition(edited.default[index - 1].id) or 0
						t_insert(edited.steps, position + 1, default)
					end
				end
			end
		end)
		return unknown
	end

	return editor
end
