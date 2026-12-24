-- Path of Building
--
-- Module: UI Check
-- Uses the controls in the gallery like someone with a mouse and a keyboard, and lays them out at several window sizes.
-- Needs no window.
--
local checkLayout = LoadModule("Next/UI/LayoutCheck")

local sizes = { { 1920, 1080 }, { 1280, 720 }, { 900, 700 }, { 640, 480 }, { 400, 700 } }
local viewPort = { x = 0, y = 0, width = 1280, height = 720 }

---@return string[] problems
return function()
	local problems = { }
	local cursor, keys, clipboard, time = { 0, 0 }, { }, nil, 0
	local original = { }
	local function replace(name, func)
		original[name] = _G[name]
		_G[name] = func
	end
	replace("GetCursorPos", function() return cursor[1], cursor[2] end)
	replace("IsKeyDown", function(key) return keys[key] end)
	replace("GetTime", function() return time end)
	replace("Copy", function(text) clipboard = text end)
	replace("Paste", function() return clipboard end)
	-- There are no fonts without a window, so this uses a width that is typical for them
	replace("DrawStringWidth", function(height, _, text) return math.ceil(#StripEscapes(text) * height * 0.5) end)

	local gallery = LoadModule("Next/UI/Gallery")
	local ui, values = gallery.ui, gallery.values
	local isClosed = false
	local actions = { close = function() isClosed = true end }
	local function frame(events)
		return gallery.draw(viewPort, events or { }, actions)
	end
	local function expect(name, value, expected)
		if value ~= expected then
			table.insert(problems, string.format("%s: %s instead of %s", name, tostring(value), tostring(expected)))
		end
	end
	local function moveTo(id, fraction)
		local area = assert(ui.getArea(id), "not drawn: " .. id)
		cursor = { area.x + math.floor(area.w * (fraction or 0.5)), area.y + math.floor(area.h / 2) }
	end
	local function press() frame({ { type = "KeyDown", key = "LEFTBUTTON" } }) end
	local function release() frame({ { type = "KeyUp", key = "LEFTBUTTON" } }) end
	local function click(id, fraction)
		moveTo(id, fraction)
		press()
		release()
		frame()
	end
	local function key(name, modifier)
		keys = modifier and { [modifier] = true } or { }
		frame({ { type = "KeyDown", key = name } })
		keys = { }
		frame()
	end
	local function write(text)
		for character in text:gmatch(".") do
			frame({ { type = "Char", key = character } })
		end
		frame()
	end

	local ok, message = xpcall(function()
		frame()
		frame()
		click("off box")
		expect("checkbox", values.isOff, true)
		click("disabled box")
		click("tabs two")
		expect("tabs", values.tab, "two")
		key("LEFT")
		expect("tabs with LEFT", values.tab, "one")
		click("tabs three")
		expect("disabled tab", values.tab, "one")

		click("name")
		write("Ice Mage")
		expect("typing", values.name, "Ice Mage")
		key("LEFT")
		key("BACK")
		expect("BACK", values.name, "Ice Mae")
		key("HOME")
		key("DELETE")
		expect("DELETE", values.name, "ce Mae")
		key("END", "SHIFT")
		key("x", "CTRL")
		expect("cut", values.name, "")
		key("v", "CTRL")
		key("v", "CTRL")
		expect("paste", values.name, "ce Maece Mae")
		key("a", "CTRL")
		write("Zoë")
		expect("other letters", values.name, "Zoë")
		key("BACK")
		key("BACK")
		expect("BACK over other letters", values.name, "Z")
		click("search clear")
		expect("clear", values.search, "")

		click("skill")
		expect("open list", ui.getArea("skill option comet") ~= nil, true)
		click("skill option comet")
		expect("choose from list", values.skill, "comet")
		expect("closed list", ui.getArea("skill option comet"), nil)
		key("DOWN")
		expect("list with DOWN", values.skill, "despair")
		key("RETURN")
		key("UP")
		key("RETURN")
		expect("open list with the keyboard", values.skill, "comet")
		key("RETURN")
		expect("list uses ESCAPE", gallery.usesEscape(), true)
		key("ESCAPE")
		expect("closed with ESCAPE", ui.getArea("skill option comet"), nil)
		click("skill")
		click("normal") -- only closes the list
		expect("closed by a click next to it", ui.getArea("skill option comet"), nil)

		click("level more")
		expect("number, more", values.level, 21)
		click("level")
		key("a", "CTRL")
		write("7")
		expect("typed number", values.level, 7)
		write("00")
		expect("number over the limit", values.level, 7)
		key("UP")
		expect("number with UP", values.level, 8)
		click("quality", 0.99)
		expect("slider to the end", values.quality, 100)
		key("LEFT")
		expect("slider with LEFT", values.quality, 95)
		moveTo("quality", 0.9)
		press()
		moveTo("quality", 0)
		frame()
		release()
		expect("dragged slider", values.quality, 0)
		moveTo("splitter")
		press()
		cursor[1] = cursor[1] - 5000
		frame()
		release()
		expect("splitter limit", values.split, 0.25)

		moveTo("resizer")
		press()
		cursor[1] = cursor[1] + 30
		frame()
		release()
		expect("resizer", values.width, 230)
		moveTo("resizer")
		frame({ { type = "KeyDown", key = "LEFTBUTTON", isDouble = true } })
		release()
		expect("resizer after a double click", values.width, 160)
		moveTo("resizer")
		launch.uiCursor.shape = nil
		frame()
		expect("cursor over the resizer", launch.uiCursor.shape, "resize")
		moveTo("normal")
		launch.uiCursor.shape = nil
		frame()
		expect("cursor next to it", launch.uiCursor.shape, nil)

		local before = ui.getArea("table rows scrollbar").y
		moveTo("table rows scrollbar")
		press()
		cursor[2] = cursor[2] + 60
		frame()
		release()
		frame()
		expect("dragged scroll bar", ui.getArea("table rows scrollbar").y > before, true)

		cursor = { 0, 0 }
		time = 1000
		moveTo("normal")
		frame()
		time = 2000
		local _, popups = frame()
		expect("hint", #popups, 1)
		cursor = { 0, 0 }
		frame()

		ui.focus(nil)
		key("TAB")
		expect("TAB", ui.isFocused("close"), true)
		key("TAB")
		expect("second TAB", ui.isFocused("primary"), true)
		key("TAB", "SHIFT")
		key("TAB", "SHIFT")
		expect("SHIFT+TAB from the first", ui.isFocused("splitter"), true)
		click("primary")
		expect("dialog", values.isAsking, true)
		key("TAB")
		key("TAB")
		expect("TAB stays in the dialog", ui.isFocused("question no"), true)
		key("RETURN")
		expect("answer with ENTER", values.isAsking, false)
		expect("not closed", isClosed, false)
		click("primary")
		cursor = { 2, 2 }
		press()
		release()
		expect("dialog closed by a click next to it", values.isAsking, false)
		click("close")
		expect("closed", isClosed, true)
	end, debug.traceback)
	if not ok then
		table.insert(problems, message)
	end

	for _, scale in ipairs({ 1, 1.5 }) do
		_G.DrawStringWidth = function(height, _, text) return math.ceil(#StripEscapes(text) * height * 0.5 * scale) end
		gallery = LoadModule("Next/UI/Gallery") -- text widths are cached
		for _, size in ipairs(sizes) do
			viewPort = { x = 0, y = 0, width = size[1], height = size[2] }
			for _, state in ipairs({ "page", "dialog" }) do
				gallery.values.isAsking = state == "dialog"
				frame() -- some sizes are only known after the first one
				local root, popups = frame()
				table.insert(popups, root)
				for _, checked in ipairs(popups) do
					for _, problem in ipairs(checkLayout(checked)) do
						table.insert(problems, string.format("gallery at %d x %d, %.1f: %s", size[1], size[2], scale, problem))
					end
				end
			end
		end
	end
	for name, func in pairs(original) do
		_G[name] = func
	end
	return problems
end
