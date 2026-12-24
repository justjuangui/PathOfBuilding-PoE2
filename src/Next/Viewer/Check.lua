-- Path of Building
--
-- Module: Viewer Check
-- Draws the pipeline editor at several window sizes and text scales and reports layout problems. Then edits the order with the mouse and
-- the keyboard. Needs no window.
--
local sizes = { { 1920, 1080 }, { 1280, 720 }, { 900, 700 }, { 899, 700 }, { 640, 480 }, { 400, 700 } }
local scales = { 1, 1.5 }

---@param engine table A pipeline engine
---@param build Build
---@return string[] problems
return function(engine, build)
	local checkLayout = LoadModule("Next/UI/LayoutCheck")
	local compareOrder = LoadModule("Next/Pipeline/Comparison")
	local actions = { record = function() end, close = function() end, save = function() end, copy = function() end }
	local problems = { }
	local cursor, keys = { 0, 0 }, { }
	local original = { DrawStringWidth = DrawStringWidth, GetCursorPos = GetCursorPos, IsKeyDown = IsKeyDown }
	GetCursorPos = function() return cursor[1], cursor[2] end
	IsKeyDown = function(key) return keys[key] end
	local recording = engine.record(engine, build, 1)
	local view, viewPort

	local function frame(events)
		local root, popups = view.draw(viewPort, events or { }, actions, build.outputRevision)
		table.insert(popups, root)
		return popups
	end
	local function key(name, modifier)
		keys = modifier and { [modifier] = true } or { }
		frame({ { type = "KeyDown", key = name } })
		keys = { }
	end
	local function create(width, height, scale)
		-- There are no fonts without a window, so this uses a width that is typical for them
		DrawStringWidth = function(size, _, text)
			return math.ceil(#StripEscapes(text) * size * 0.5 * scale)
		end
		viewPort = { x = 0, y = 0, width = width, height = height }
		view = LoadModule("Next/Viewer/PipelineView") -- text widths are cached
		view.setRecording(recording, build.outputRevision)
	end

	for _, scale in ipairs(scales) do
		for _, size in ipairs(sizes) do
			create(size[1], size[2], scale)
			local editor = view.editor
			local function check(state)
				frame() -- some sizes are only known after the first frame
				for _, root in ipairs(frame()) do
					for _, problem in ipairs(checkLayout(root)) do
						table.insert(problems, string.format("%s at %d x %d, %.1f: %s", state, size[1], size[2], scale, problem))
					end
				end
			end
			for _, row in ipairs(view.model.rows) do
				view.open[row.id] = row.contains and true or nil
			end
			for _ = 1, #view.model.rows, 7 do
				check("step " .. view.selected)
				for _ = 1, 7 do
					key("DOWN")
				end
			end
			editor.moveNextTo("charges.player", "buffs.start", false)
			editor.setOff("misc.buffs", true)
			view.setComparison((compareOrder(engine, editor, build)))
			for _, tab in ipairs({ "steps", "step", "changes", "results" }) do
				view.tab = tab
				check(tab)
			end
			view.setComparison({ message = "Next/EHP/Hits.lua:31: attempt to perform arithmetic on local 'evadeChance' (a nil value)", step = editor.getChanges()[1].step, differences = { }, compared = 0 })
			check("error")
			view.filter = "changed"
			check("changed steps")
		end
	end

	create(1280, 720, 1)
	local editor = view.editor
	local areas = view.getArea
	local function expect(name, value, expected)
		if value ~= expected then
			table.insert(problems, string.format("%s: %s instead of %s", name, tostring(value), tostring(expected)))
		end
	end
	local function getPosition(id)
		for index, step in ipairs(editor.getSequence(id).steps) do
			if step.id == id then
				return index
			end
		end
	end
	local function moveTo(id, fraction, side)
		local area = assert(areas(id), "not drawn: " .. id)
		cursor = { area.x + math.floor(area.w * (side or 0.5)), area.y + math.floor(area.h * (fraction or 0.5)) }
	end
	local function mouse(kind)
		frame({ { type = kind, key = "LEFTBUTTON" } })
	end
	local ok, message = xpcall(function()
		frame()
		frame()
		local first, second, third = "setup.base", "setup.mainGroup", "setup.passives.allocated"
		moveTo(first)
		mouse("KeyDown")
		moveTo(third, 0.8)
		frame()
		expect("step that is dragged", view.dragged and view.dragged.id, first)
		mouse("KeyUp")
		frame()
		expect("position after dragging", getPosition(first), 3)
		key("z", "CTRL")
		expect("position after undoing", getPosition(first), 1)
		moveTo(second)
		mouse("KeyDown")
		mouse("KeyUp")
		key("DOWN", "ALT")
		expect("position after ALT+DOWN", getPosition(second), 3)
		key("DELETE")
		expect("step turned off with DELETE", editor.isOff(second), true)
		moveTo("reset")
		mouse("KeyDown")
		mouse("KeyUp")
		expect("changed after the reset", editor.isChanged(), false)
		frame()
		moveTo(first .. " on")
		mouse("KeyDown")
		mouse("KeyUp")
		expect("step turned off with its box", editor.isOff(first), true)
		moveTo("search")
		mouse("KeyDown")
		mouse("KeyUp")
		for character in ("rage"):gmatch(".") do
			frame({ { type = "Char", key = character } })
		end
		key("DELETE") -- belongs to the text field
		expect("search", view.search, "rage")
		frame()
		expect("step found", areas("misc.rage") ~= nil, true)
		expect("step not found", areas("misc.blind"), nil)
	end, debug.traceback)
	if not ok then
		table.insert(problems, message)
	end
	for name, func in pairs(original) do
		_G[name] = func
	end
	return problems
end
