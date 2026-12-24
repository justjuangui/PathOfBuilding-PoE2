-- Path of Building
--
-- Module: Screens Check
-- Uses the new side bar with the mouse, and does the same with the controls of the current one. The saved build has to be the same after both.
-- Also lays it out at several sizes. For the build that is open, and without a window.
--
local ipairs = ipairs
local t_insert = table.insert

local checkLayout = LoadModule("Next/UI/LayoutCheck")

---@param build Build
---@return string[] problems
---@return number compared
return function(build)
	local problems, compared = { }, 0
	local cursor, keys, original = { 0, 0 }, { }, { }
	local function replace(name, func)
		original[name] = _G[name]
		_G[name] = func
	end
	local scale = 1
	replace("GetCursorPos", function() return cursor[1], cursor[2] end)
	replace("IsKeyDown", function(key) return keys[key] end)
	replace("DrawStringWidth", function(height, _, text) return math.ceil(#StripEscapes(tostring(text)) * height * 0.5 * scale) end)

	local sidebar = LoadModule("Next/Screens/Sidebar")
	local createModel, ui = LoadModule("Next/Screens/SidebarModel"), sidebar.view.ui
	local function frame(events)
		for _, event in ipairs(events or { }) do
			t_insert(main.inputEvents, event)
		end
		sidebar.update(build)
		runCallback("OnFrame")
	end
	local function expect(name, value, expected)
		compared = compared + 1
		if value ~= expected then
			t_insert(problems, string.format("%s: %s instead of %s", name, tostring(value):sub(1, 200), tostring(expected):sub(1, 200)))
		end
	end
	local function press() frame({ { type = "KeyDown", key = "LEFTBUTTON" } }) end
	local function release() frame({ { type = "KeyUp", key = "LEFTBUTTON" } }) end
	local function click(id)
		local area = assert(ui.getArea(id), "not drawn: " .. id)
		cursor = { area.x + math.floor(area.w / 2), area.y + math.floor(area.h / 2) }
		press()
		release()
		frame()
	end
	local function findField(id)
		for _, field in ipairs(createModel(build).fields) do
			if field.id == id then
				return field
			end
		end
	end
	local function save()
		return assert(build:SaveDB("check")):gsub('viewMode="%u+"', "")
	end

	assert(not main.popups[1], "a popup is open, so nothing else can be used")
	local viewMode = build.viewMode
	local ok, message = xpcall(function()
		frame()
		frame()
		local names = { TREE = "modeTree", SKILLS = "modeSkills", ITEMS = "modeItems", CALCS = "modeCalcs", CONFIG = "modeConfig", NOTES = "modeNotes", PARTY = "modeParty", COMPARE = "modeCompare", IMPORT = "modeImport" }
		for mode, id in pairsSortByKey(names) do
			click("tabs " .. id)
			expect("tab " .. id, build.viewMode, mode)
		end
		click("tabs modeNotes")

		-- Every choice of every list
		for _, id in ipairs({ "mainSocketGroup", "mainSkill", "statSet", "mainSkillPart", "mainSkillMinion", "mainSkillMinionSkill", "mainSkillMinionSkillStatSet" }) do
			local field = findField(id)
			local before = field and field.selected
			for index = 1, field and not field.isDisabled and #field.options or 0 do
				if index ~= before then
					build.controls[id]:SetSel(index)
					frame()
					local expected, expectedLife = save(), build.calcsTab.mainOutput.Life
					build.controls[id]:SetSel(before)
					frame()
					frame()
					click(id)
					click(id .. " option " .. index)
					frame()
					expect(id .. " " .. field.options[index].label, build.controls[id].selIndex, index)
					expect("saved after " .. id .. " " .. field.options[index].label, save(), expected)
					expect("life after " .. id .. " " .. field.options[index].label, build.calcsTab.mainOutput.Life, expectedLife)
					build.controls[id]:SetSel(before)
					frame()
					frame()
				end
			end
		end
		for _, id in ipairs({ "mainSkillStageCount", "mainSkillMineCount" }) do
			local field = findField(id)
			if field then
				build.controls[id]:SetText(tostring(field.number + 1), true)
				frame()
				local expected = save()
				build.controls[id]:SetText(tostring(field.number), true)
				frame()
				frame()
				click(id .. " more")
				frame()
				expect("saved after " .. id, save(), expected)
			end
		end

		-- The breakdown of a stat, while the cursor is on it and after a click
		local index
		for statIndex, stat in ipairs(createModel(build).stats) do
			index = index or stat.hasBreakdown and statIndex
		end
		local breakdown = build.controls.breakdown
		click("stat " .. index)
		frame()
		expect("pinned breakdown", breakdown.pinned and breakdown:IsShown() or false, true)
		cursor = { 900, 500 }
		frame()
		expect("breakdown stays", breakdown.pinned or false, true)
		press()
		release()
		frame()
		expect("breakdown closed by a click next to it", breakdown.pinned or false, false)

		-- What is typed goes to where the cursor was put
		local notes = build.notesTab.controls.edit
		local x, y = notes:GetPos()
		cursor = { x + 20, y + 20 }
		press()
		release()
		local text = notes.buf
		frame({ { type = "Char", key = "a" } })
		expect("typing in a tab", #notes.buf, #text + 1)
		click("tabs modeNotes")
		frame({ { type = "Char", key = "b" } })
		expect("typing after a click on the side bar", ui.needsKeys(), false)
		notes:SetText(text)

		-- The edge can be dragged, and a double click undoes that
		local edge = ui.getArea("side bar edge")
		cursor = { edge.x + 2, 300 }
		press()
		cursor = { edge.x + 112, 300 }
		frame()
		release()
		frame()
		expect("dragged edge", sidebar.getWidth(), 422)
		expect("tab next to it", build.notesTab.x, 422)
		local list = ui.getArea("mainSocketGroup")
		expect("list in a wide side bar", list.x + list.w > 312, true)
		frame({ { type = "KeyDown", key = "LEFTBUTTON", doubleClick = true } })
		release()
		frame()
		expect("edge after a double click", sidebar.getWidth(), 312)

		-- And back
		sidebar.isOn = false
		frame()
		expect("current side bar", build.controls.mainSocketGroup:IsShown() and rawget(build, "DrawControls") == nil and rawget(build.notesTab, "Draw") == nil, true)
	end, debug.traceback)
	if not ok then
		t_insert(problems, message)
		sidebar.isOn = false
		sidebar.update(build)
	end
	build.viewMode = viewMode

	for _, textScale in ipairs({ 1, 1.5 }) do
		scale = textScale
		local view = LoadModule("Next/Screens/SidebarView") -- text widths are cached
		for _, width in ipairs({ 312, 420, 560 }) do
			for _, height in ipairs({ 400, 700, 1000 }) do
				local sideBar = { x = 0, y = 32, width = width, height = height, min = 312, max = 560, top = height == 700 and 24 or 0, covered = 308, footer = height == 1000 and { 170, 58 } or { 58 } }
				local window = { x = 0, y = 0, width = 900, height = height + 32 }
				view.isWarningOpen = height == 700
				local model = createModel(build)
				model.warnings = { "A warning that is long enough for more than one line, so that it has to be wrapped somewhere", "Another one" }
				view.draw(model, sideBar, window, { }) -- some sizes are only known after the first one
				local result = view.draw(model, sideBar, window, { })
				t_insert(result.popups, result.root)
				for _, checked in ipairs(result.popups) do
					for _, problem in ipairs(checkLayout(checked)) do
						t_insert(problems, string.format("side bar at %d x %d, %.1f: %s", width, height, textScale, problem))
					end
				end
				compared = compared + 1
			end
		end
	end
	for name, func in pairs(original) do
		_G[name] = func
	end
	return problems, compared
end
