#@ SimpleGraphic
-- Path of Building
--
-- Module: Launch Next
-- Starts PoB as usual, with the new side bar. In a build, CTRL+F6 changes to the current one and back, and CTRL+F9 shows the controls.
--
LoadModule("Launch")

local gallery, isGalleryOpen
local sidebar
local inputEvents = { }

local function getBuild()
	local main = launch.main
	return main and main.mode == "BUILD" and main.modes.BUILD.calcsTab and main.modes.BUILD
end

local function close()
	isGalleryOpen = false
end

local actions = { close = close }

local onFrame, onKeyDown, onKeyUp, onChar = launch.OnFrame, launch.OnKeyDown, launch.OnKeyUp, launch.OnChar

local function drawFrame(self)
	if self.promptMsg or not getBuild() then
		close()
	end
	if not isGalleryOpen then
		wipeTable(inputEvents)
		if getBuild() then
			sidebar = sidebar or LoadModule("Next/Screens/Sidebar")
			sidebar.update(getBuild())
		end
		return onFrame(self)
	end
	local width, height = GetVirtualScreenSize()
	local errMsg = PCall(gallery.draw, { x = 0, y = 0, width = width, height = height }, inputEvents, actions)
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
	if key == "F9" and IsKeyDown("CTRL") and not self.promptMsg and getBuild() then
		gallery = gallery or LoadModule("Next/UI/Gallery")
		isGalleryOpen = not isGalleryOpen
	elseif key == "F6" and IsKeyDown("CTRL") and not isGalleryOpen and not self.promptMsg and sidebar then
		sidebar.isOn = not sidebar.isOn
	elseif not isGalleryOpen or key == "F5" or key == "PRINTSCREEN" then
		onKeyDown(self, key, doubleClick)
	elseif key == "ESCAPE" and not gallery.usesEscape() then
		close()
	else
		table.insert(inputEvents, { type = "KeyDown", key = key, isDouble = doubleClick })
	end
end

function launch:OnKeyUp(key)
	if isGalleryOpen then
		table.insert(inputEvents, { type = "KeyUp", key = key })
	else
		onKeyUp(self, key)
	end
end

function launch:OnChar(key)
	if isGalleryOpen then
		table.insert(inputEvents, { type = "Char", key = key })
	else
		onChar(self, key)
	end
end
