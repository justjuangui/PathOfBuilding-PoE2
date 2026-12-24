#@ SimpleGraphic
-- Path of Building
--
-- Module: Launch Next
-- Starts PoB as usual and adds the tools under Next. In a build, press CTRL+F8 for its calculation pipeline, or CTRL+F9 for the controls.
-- The side bar is the new one. CTRL+F6 changes to the current one and back.
-- The heat map and the power report of the tree get their numbers from the new engine. CTRL+F7 changes to the current one and back.
--
LoadModule("Launch")

local screens = { F8 = "Next/Viewer/PipelineView", F9 = "Next/UI/Gallery" }
local orderFile = "PipelineOrder.txt"

local view, viewKey -- the screen that is open
local loaded = { }
local engine, default, defaultRevision
local isRecording = false
local inputEvents = { }

local function getBuild()
	local main = launch.main
	return main and main.mode == "BUILD" and main.modes.BUILD.calcsTab and main.modes.BUILD
end

local function close()
	view, viewKey, isRecording = nil, nil, false
end

-- Runs func with an engine of its own, and without touching the results that PoB has cached
local function withEngine(func)
	local instances = LoadModule("Next/Engine/Instance")
	engine = engine or instances.load("Next/Pipeline/PipelineEngine")
	local cachedData = GlobalCache.cachedData
	GlobalCache.cachedData = { MAIN = { }, CALCS = { }, CALCULATOR = { }, CACHE = { } }
	local errMsg, result = PCall(instances.run, engine, function() return func(engine.calcs) end)
	GlobalCache.cachedData = cachedData
	if errMsg then
		engine = nil -- an error can leave it halfway through something
	end
	return errMsg, result
end

local function record(build)
	local errMsg, recording = withEngine(function(pipeline)
		view.editor.apply(pipeline.steps)
		return pipeline.record(pipeline, build, 5)
	end)
	if errMsg and view.editor.isChanged() then
		-- The results tab says what is wrong with this order
		errMsg, recording = withEngine(function(pipeline)
			return pipeline.record(pipeline, build, 5)
		end)
		view.setMessage("This order can't be calculated, so this is a recording of the one from Steps.lua", true)
	end
	if errMsg then
		close()
		launch:ShowErrMsg("While recording the pipeline: %s", errMsg)
		return
	end
	view.setRecording(recording, build.outputRevision)
end

local function compare(build)
	if defaultRevision ~= build.outputRevision then
		default, defaultRevision = nil, build.outputRevision
	end
	local errMsg, comparison = withEngine(function(pipeline)
		local comparison
		comparison, default = LoadModule("Next/Pipeline/Comparison")(pipeline, view.editor, build, default)
		return comparison
	end)
	comparison = comparison or { message = errMsg, differences = { }, compared = 0 }
	if comparison.message then
		engine = nil
	end
	view.setComparison(comparison)
end

local function loadOrder(editor)
	local file = io.open(launch.main.userPath .. orderFile, "r")
	if not file then
		return
	end
	local unknown = editor.import(file:read("*a"))
	file:close()
	if editor.isChanged() then
		view.setMessage(#unknown == 0 and "This is the order that was saved" or "This is the order that was saved, without steps that no longer exist: " .. table.concat(unknown, ", "), #unknown > 0)
	end
end

local actions = {
	record = function() isRecording = true end,
	close = close,
	copy = function()
		Copy(view.editor.export())
		view.setMessage("Copied")
	end,
	save = function()
		local path = launch.main.userPath .. orderFile
		local file, message = io.open(path, "w")
		if not file then
			view.setMessage("Could not save: " .. tostring(message), true)
			return
		end
		file:write(view.editor.export())
		file:close()
		view.setMessage("Saved in " .. path)
	end,
}

local function open(key)
	local isNew = not loaded[key]
	loaded[key] = loaded[key] or LoadModule(screens[key])
	view, viewKey = loaded[key], key
	if view.editor then
		if isNew then
			loadOrder(view.editor)
		end
		isRecording = not view.model
	end
end

local sidebar
local heatMap
local function getHeatMap()
	local class = common and common.classes and common.classes.CalcsTab
	if not heatMap and class then
		heatMap = LoadModule("Next/HeatMap")
		heatMap.install(class)
	end
	return heatMap
end

-- Which engine made the heat map that is shown, and how long it took
local function drawHeatMapStatus(build)
	local status = heatMap and heatMap.status
	if not status or build.viewMode ~= "TREE" or not build.treeTab.viewer.showHeatMap then
		return
	end
	local text = string.format("^7Heat map: %s engine, %d calculations in %.1f s%s  ^8CTRL+F7: use the %s engine", status.isNext and "new" or "current",
		status.tried, status.time, status.isDone and "" or " so far", heatMap.isOn and "current" or "new")
	local width, height = GetVirtualScreenSize()
	local textWidth = DrawStringWidth(16, "VAR", text)
	SetViewport()
	SetDrawLayer(10)
	SetDrawColor(0, 0, 0, 0.75)
	DrawImage(nil, width - textWidth - 16, 40, textWidth + 16, 24)
	DrawString(width - textWidth - 8, 44, "LEFT", 16, "VAR", text)
	SetDrawLayer(0)
end

local onFrame, onKeyDown, onKeyUp, onChar = launch.OnFrame, launch.OnKeyDown, launch.OnKeyUp, launch.OnChar

local function drawFrame(self)
	local build = view and not self.promptMsg and getBuild()
	if not build then
		close()
		wipeTable(inputEvents)
		getHeatMap()
		if getBuild() then
			sidebar = sidebar or LoadModule("Next/Screens/Sidebar")
			sidebar.update(getBuild())
		end
		onFrame(self)
		local current = not self.promptMsg and getBuild()
		if current then
			drawHeatMapStatus(current)
		end
		return
	end
	if isRecording == "ready" then
		isRecording = false
		record(build)
	elseif view.needsComparison and view.needsComparison() then
		compare(build)
	end
	if not view then
		return onFrame(self)
	end
	if isRecording then
		view.model = nil -- shows that it is recording for one frame, since that blocks the window
		isRecording = "ready"
	end
	local width, height = GetVirtualScreenSize()
	local errMsg = PCall(view.draw, { x = 0, y = 0, width = width, height = height }, inputEvents, actions, build.outputRevision)
	wipeTable(inputEvents)
	if errMsg then
		close()
		self:ShowErrMsg("In a screen of Next: %s", errMsg)
	end
end

function launch:OnFrame()
	drawFrame(self)
	if self.uiCursor then
		self.uiCursor.endFrame()
	end
end

function launch:OnKeyDown(key, doubleClick)
	if screens[key] and IsKeyDown("CTRL") and not self.promptMsg and getBuild() then
		if viewKey == key then
			close()
		else
			open(key)
		end
	elseif key == "F6" and IsKeyDown("CTRL") and not view and not self.promptMsg and sidebar then
		sidebar.isOn = not sidebar.isOn
	elseif key == "F7" and IsKeyDown("CTRL") and not view and not self.promptMsg and getBuild() and heatMap then
		heatMap.isOn = not heatMap.isOn
		getBuild().calcsTab.powerBuildFlag = true
	elseif not view or key == "F5" or key == "PRINTSCREEN" then
		onKeyDown(self, key, doubleClick)
	elseif key == "ESCAPE" and not view.usesEscape() then
		close()
	else
		table.insert(inputEvents, { type = "KeyDown", key = key, isDouble = doubleClick })
	end
end

function launch:OnKeyUp(key)
	if view then
		table.insert(inputEvents, { type = "KeyUp", key = key })
	else
		onKeyUp(self, key)
	end
end

function launch:OnChar(key)
	if view then
		table.insert(inputEvents, { type = "Char", key = key })
	else
		onChar(self, key)
	end
end
