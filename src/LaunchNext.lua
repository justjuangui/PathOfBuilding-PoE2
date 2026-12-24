#@ SimpleGraphic
-- Path of Building
--
-- Module: Launch Next
-- Starts PoB as usual. The heat map and the power report of the tree get their numbers from the new engine. CTRL+F7 changes to the current one and back.
--
LoadModule("Launch")

local function getBuild()
	local main = launch.main
	return main and main.mode == "BUILD" and main.modes.BUILD.calcsTab and main.modes.BUILD
end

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

local onFrame, onKeyDown = launch.OnFrame, launch.OnKeyDown

function launch:OnFrame()
	getHeatMap()
	onFrame(self)
	local build = not self.promptMsg and getBuild()
	if build then
		drawHeatMapStatus(build)
	end
end

function launch:OnKeyDown(key, doubleClick)
	if key == "F7" and IsKeyDown("CTRL") and not self.promptMsg and getBuild() and heatMap then
		heatMap.isOn = not heatMap.isOn
		getBuild().calcsTab.powerBuildFlag = true
	else
		onKeyDown(self, key, doubleClick)
	end
end
