-- Path of Building
--
-- Module: Sidebar
-- Puts the new side bar in the place of the current one, from outside: Build.lua and the tabs stay as they are.
-- The controls of the current side bar still hold every value. They are only not drawn, and don't get the mouse.
--
local ipairs = ipairs
local pairs = pairs
local m_min = math.min
local t_insert = table.insert

local createModel = LoadModule("Next/Screens/SidebarModel")
local view = LoadModule("Next/Screens/SidebarView")
local ui = view.ui

local sidebar = { isOn = true, view = view }

-- Left out of the current drawing, and of what the mouse can hit
local replaced = {
	"modeImport", "modeNotes", "modeConfig", "modeTree", "modeSkills", "modeItems", "modeCalcs", "modeParty", "modeCompare",
	"mainSkillLabel", "mainSocketGroup", "mainSkill", "statSet", "mainSkillPart", "mainSkillStageCountLabel", "mainSkillStageCount",
	"mainSkillMineCountLabel", "mainSkillMineCount", "mainSkillMinion", "mainSkillMinionLibrary", "mainSkillBeastLibrary",
	"mainSkillMinionSkill", "mainSkillMinionSkillStatSet", "statBox", "warnings",
}
local tabs = { "importTab", "notesTab", "partyTab", "configTab", "treeTab", "skillsTab", "itemsTab", "calcsTab", "compareTab" }

-- As wide as the current one is always, which the bar at the bottom of the window needs as well
local smallestWidth, largestWidth = 312, 560
local topBarHeight, mainBarHeight = 32, 58 -- as in Build.lua and Main.lua

local width = smallestWidth
local events = { }
local area = { x = 0, y = 0, width = 0, height = 0 }

local function never()
	return false
end

local function isInside(x, y)
	return x >= area.x and y >= area.y and x < area.x + area.width and y < area.y + area.height
end

-- Which events are for the side bar. The others keep their order, because some of what comes next stops at a gap.
local function takeEvents(build, inputEvents)
	local cursorX, cursorY = GetCursorPos()
	local isInBar = isInside(cursorX, cursorY)
	-- An open list of the top bar can be in front
	local isOther = build.selControl and build.selControl.dropped
	local rest = { }
	for _, event in pairsSortByKey(inputEvents) do
		local isOwn
		if event.type == "KeyDown" and event.key == "LEFTBUTTON" then
			isOwn = ui.needsMouse() or isInBar and not isOther
			if isOwn and build.selControl then
				-- As a click on the current side bar: whatever is in use gets to close itself first
				build:SelectControl(build.selControl:OnKeyDown(event.key, event.doubleClick))
			end
			if not isOwn then
				t_insert(events, { type = event.type, key = event.key }) -- so that a field here loses the focus
			end
		elseif event.key == "LEFTBUTTON" then
			isOwn = ui.needsMouse() -- something that is dragged here from elsewhere is let go by whoever holds it
		elseif event.key == "WHEELUP" or event.key == "WHEELDOWN" then
			isOwn = (isInBar or ui.needsMouse()) and not isOther
		elseif event.type == "Char" or not event.key:match("BUTTON") and not event.key:match("^MOUSE") then
			isOwn = ui.needsKeys()
		end
		if isOwn then
			t_insert(events, { type = event.type, key = event.key, isDouble = event.doubleClick })
		else
			t_insert(rest, event)
		end
	end
	wipeTable(inputEvents)
	for index, event in ipairs(rest) do
		inputEvents[index] = event
	end
end

local function draw(build)
	local window = main.viewPort
	local height = window.height - topBarHeight
	area = { x = 0, y = topBarHeight, width = width, height = height - main.mainBarHeight }
	-- The name of the build is above the side bar when the top bar has no space for it
	local _, top = build.anchorSideBar:GetPos()
	local messages = main.mainBarHeight - mainBarHeight
	local result = view.draw(createModel(build), {
		x = 0, y = topBarHeight, height = height, width = width, min = smallestWidth, max = m_min(largestWidth, window.width / 2),
		top = top - topBarHeight, footer = messages > 0 and { messages, mainBarHeight } or { mainBarHeight }, covered = smallestWidth - 4,
	}, window, events)
	events = { }
	width = result.width
	-- Build.lua shows the breakdown for this in the next frame
	local statBox, hovered = build.controls.statBox, result.hovered
	statBox.hoveredLine = hovered and { line = hovered.source, x = 0, y = hovered.area.y, width = width } or nil
	if hovered and hovered.isClicked then
		statBox.onClick(statBox.hoveredLine)
	end
end

-- The items tab can drop an item on the list of minions
local function receiveItems(control)
	control.IsMouseOver = function()
		local target = ui.getArea("mainSkillMinion")
		local cursorX, cursorY = GetCursorPos()
		return control.otherDragSource and target and cursorX >= target.x and cursorY >= target.y and cursorX < target.x + target.w and cursorY < target.y + target.h or false
	end
end

local function connect(build)
	local controls = build.controls
	for _, name in ipairs(replaced) do
		controls[name].IsShown, controls[name].IsMouseOver = never, never
	end
	receiveItems(controls.mainSkillMinion)
	for _, name in ipairs(tabs) do
		local tab = build[name]
		if not rawget(tab, "Draw") then
			tab.Draw = function(self, viewPort, inputEvents)
				local change = width - smallestWidth
				return getmetatable(tab).__index.Draw(self, { x = viewPort.x + change, y = viewPort.y, width = viewPort.width - change, height = viewPort.height }, inputEvents)
			end
		end
	end
	build.ProcessControlsInput = function(self, inputEvents, viewPort)
		takeEvents(self, inputEvents)
		getmetatable(build).__index.ProcessControlsInput(self, inputEvents, viewPort)
		if self.buildFlag then
			self.controls.statBox.hoveredLine = nil -- the next results may not have this stat, or not even the minion that it is for
		end
	end
	build.DrawControls = function(self, ...)
		draw(self)
		return getmetatable(build).__index.DrawControls(self, ...)
	end
end

local function disconnect(build)
	for _, name in ipairs(replaced) do
		build.controls[name].IsShown, build.controls[name].IsMouseOver = nil, nil
	end
	for _, name in ipairs(tabs) do
		build[name].Draw = nil
	end
	build.ProcessControlsInput, build.DrawControls = nil, nil
	build.controls.statBox.hoveredLine = nil
end

-- Once per frame, before PoB draws. Every build that is opened gets new controls.
---@param build Build
function sidebar.update(build)
	if not build.controls.statBox then
		return -- not loaded yet
	end
	local isConnected = sidebar.controls == build.controls.statBox
	if sidebar.isOn and not isConnected then
		connect(build)
		sidebar.controls = build.controls.statBox
	elseif not sidebar.isOn and isConnected then
		disconnect(build)
		sidebar.controls = nil
	end
end

---@return number
function sidebar.getWidth()
	return width
end

return sidebar
