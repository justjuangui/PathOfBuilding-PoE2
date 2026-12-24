-- Path of Building
--
-- Module: Pipeline Editor Check
-- Makes edits to the order and checks that they can be undone, saved and loaded, and that the engine follows them.
--
local t_insert = table.insert

local function describe(editor)
	local ids = { }
	for _, sequence in ipairs(editor.sequences) do
		for _, step in ipairs(sequence.steps) do
			t_insert(ids, (editor.isOff(step.id) and "-" or "") .. step.id)
		end
	end
	return table.concat(ids, " ")
end

---@param withEngine fun(calculate: function?): any Calls calculate with the globals of the engine, or loads a new pipeline engine without it.
---  An order that doesn't work can leave one unusable.
---@param build Build
---@return string[] problems
return function(withEngine, build)
	local problems = { }
	local function expect(name, value, expected)
		if value ~= expected then
			t_insert(problems, string.format("%s: %s instead of %s", name, tostring(value), tostring(expected)))
		end
	end
	local createEditor = LoadModule("Next/Pipeline/OrderEditor")
	local defaults = LoadModule("Next/Pipeline/Steps")
	local comparisons = LoadModule("Next/Pipeline/Comparison")
	local editor = createEditor(defaults)
	local original = describe(editor)

	-- The same edits every time
	local seed = 7
	local function random(count)
		seed = (seed * 1103515245 + 12345) % 2147483648
		return math.floor(seed / 65536) % count + 1
	end
	local states = { original }
	for index = 1, 60 do
		local sequence = editor.sequences[random(#editor.sequences)]
		local id, other = sequence.steps[random(#sequence.steps)].id, sequence.steps[random(#sequence.steps)].id
		local kind = random(4)
		local isEdited
		if kind == 1 then
			isEdited = editor.move(id, random(2) == 1 and -1 or 1)
		elseif kind == 2 then
			isEdited = editor.moveNextTo(id, other, random(2) == 1)
		elseif kind == 3 then
			isEdited = editor.setOff(id, not editor.isOff(id))
		else
			isEdited = editor.restore(id)
		end
		if isEdited then
			t_insert(states, describe(editor))
		end
		local loaded = createEditor(defaults)
		expect("unknown steps in an export", #loaded.import(editor.export()), 0)
		expect("loaded order after edit " .. index, describe(loaded), describe(editor))
	end
	for index = #states - 1, 1, -1 do
		editor.undo()
		expect("undo to " .. index, describe(editor), states[index])
	end
	expect("changed after undoing everything", editor.isChanged(), false)
	for index = 2, #states do
		editor.redo()
		expect("redo to " .. index, describe(editor), states[index])
	end
	for _ = 1, 200 do
		local change = editor.getChanges()[1]
		if not change then
			break
		end
		editor.restore(change.step.id)
	end
	expect("order after putting every step back", describe(editor), original)

	-- An export from before a step existed, and one with a step that is gone
	editor.import("[misc]\nmisc.rage\nmisc.gone\nmisc.minimums\n")
	expect("steps that the text doesn't have", #editor.getSequence("misc.rage").steps, #editor.getSequence("misc.rage").default)
	expect("first step", editor.getSequence("misc.rage").steps[1].id, "misc.rage")
	editor.reset()

	-- With an engine
	local engine = withEngine()
	local function compareOrder(...)
		local arguments, default = { ... }, nil
		local comparison = withEngine(function()
			local result
			result, default = comparisons(unpack(arguments))
			return result
		end)
		return comparison, default
	end
	local comparison, default = compareOrder(engine, editor, build)
	expect("differences without an edit", #comparison.differences, 0)
	expect("values compared", comparison.compared > 100, true)
	editor.setOff("setup.skills.active", true)
	comparison = compareOrder(engine, editor, build, default)
	expect("order that changes results", comparison.message == nil and #comparison.differences > 0, true)
	expect("problems with the order", #engine.runner.problems, 0)
	editor.reset()
	comparison = compareOrder(engine, editor, build, default)
	expect("differences after putting it back", #comparison.differences, 0)
	editor.moveNextTo("defence.player", "offence.player", true)
	comparison = compareOrder(engine, editor, build, default)
	expect("step that can't run", comparison.step and comparison.step.id, "ehp.notHitChance")
	expect("message for an order that can't run", comparison.message ~= nil, true)
	editor.reset()
	engine = withEngine()
	comparison = compareOrder(engine, editor, build, default)
	expect("differences after an error", #comparison.differences, 0)
	return problems
end
