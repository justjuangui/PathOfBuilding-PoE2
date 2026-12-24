-- Path of Building
--
-- Module: Sidebar View
-- Draws the side bar from a model. It only knows what is in there, and calls its functions when something is used.
--
local ipairs = ipairs
local t_insert = table.insert

local ui = LoadModule("Next/UI/Ui")

local view = { ui = ui, isSkillOpen = true, isWarningOpen = false }

local function drawTabs(tabs)
	local selected
	for _, tab in ipairs(tabs) do
		selected = tab.isSelected and tab.id or selected
	end
	local chosen = ui.tabs("tabs", tabs, selected, { isEven = true })
	for _, tab in ipairs(tabs) do
		if tab.id == chosen and chosen ~= selected then
			tab.select()
		end
	end
end

local function drawList(field)
	local before = tostring(field.selected)
	local selected = ui.dropdown(field.id, field.options, before, { grow = 1, min = 80, padding = "sm", disabled = field.isDisabled })
	if selected ~= before then
		field.set(tonumber(selected))
	end
end

local function drawField(field)
	ui.row({ gap = "sm", wrap = true }, function()
		ui.text(field.label, { width = 56, colour = "quiet", centre = true })
		ui.row({ gap = "sm", grow = 1, min = 130, wrap = true }, function()
			if field.options then
				drawList(field)
			else
				local value = ui.numberInput(field.id, field.number, { min = 0, disabled = field.isDisabled })
				if value ~= field.number then
					field.set(value)
				end
			end
			for _, button in ipairs(field.buttons) do
				if ui.button(button.id, button.label, { padding = "sm" }) then
					button.click()
				end
			end
		end)
	end)
end

local function drawStats(stats)
	local hovered
	for index, stat in ipairs(stats) do
		if stat.kind == "space" then
			ui.separator("group")
		elseif stat.kind ~= "stat" then
			ui.text(stat.label, { style = stat.kind == "note" and "small" or "strong", wrap = true })
		else
			local isClicked, area = ui.clickable("stat " .. index, { gap = "md", canFocus = false, hoverBackground = stat.hasBreakdown and "hover" or "row" }, function()
				ui.text(stat.label, { grow = 1, min = 40 })
				ui.text(stat.value, { align = "right", hasDetails = stat.hasBreakdown })
			end)
			if area then
				hovered = { source = stat.source, area = area, isClicked = isClicked }
			end
		end
	end
	return hovered
end

local function drawWarnings(warnings)
	if #warnings == 0 then
		return
	end
	local label = #warnings == 1 and "1 warning" or #warnings .. " warnings"
	view.isWarningOpen = ui.section("warnings", label, view.isWarningOpen, {
		background = "row", colour = "warning", tooltip = not view.isWarningOpen and function(target)
			target:Clear()
			for _, line in ipairs(warnings) do
				target:AddLine(16, line)
			end
		end or nil,
	})
	if view.isWarningOpen then
		ui.scroll("warning list", { maxHeight = 160, gap = "md", padding = "sm" }, function()
			for _, line in ipairs(warnings) do
				ui.notice(line, { colour = "warning" })
			end
		end)
	end
end

-- What continues the bars at the bottom of the window, which are as wide as the smallest side bar
local function drawFooter(frame)
	for _, height in ipairs(frame.footer) do
		ui.row({ height = height }, function()
			ui.space({ width = frame.covered })
			ui.column({ grow = 1, stretch = true, above = true }, function()
				ui.separator("frame")
				ui.row({ fill = true, background = "page" }, function() end)
			end)
		end)
	end
end

---@class SidebarFrame
---@field x number
---@field y number
---@field height number Down to the bottom of the window
---@field width number
---@field min number Smallest width
---@field max number
---@field top number Space for what the top bar puts here when it is too narrow
---@field footer number[] Heights of the bars at the bottom, from the top
---@field covered number Width of the space that they already fill

---@class SidebarResult
---@field width number
---@field hovered { source: table, area: table, isClicked: boolean }? The stat that the cursor is on
---@field root table The finished layout
---@field popups table[]

---@param model SidebarModel
---@param frame SidebarFrame
---@param window table Where lists can go
---@param inputEvents table[]
---@return SidebarResult
function view.draw(model, frame, window, inputEvents)
	local result = { }
	ui.begin(inputEvents)
	ui.row({ stretch = true }, function()
		ui.column({ grow = 1, stretch = true, background = "page" }, function()
			ui.space({ height = frame.top })
			ui.column({ padding = "sm", gap = "sm", fill = true }, function()
				drawTabs(model.tabs)
				view.isSkillOpen = ui.section("main skill", model.skillLabel, view.isSkillOpen)
				if view.isSkillOpen then
					for _, field in ipairs(model.fields) do
						drawField(field)
					end
				end
				ui.separator()
				ui.scroll("stats", { fill = true, minHeight = 60 }, function()
					result.hovered = drawStats(model.stats)
				end)
				drawWarnings(model.warnings)
			end)
			if frame.width > frame.min then
				drawFooter(frame)
			else
				local height = 0
				for _, bar in ipairs(frame.footer) do
					height = height + bar
				end
				ui.space({ height = height })
			end
		end)
		result.width = ui.resizer("side bar edge", frame.width, frame)
	end)
	result.root, result.popups = ui.finish({ x = frame.x, y = frame.y, width = frame.width, height = frame.height }, window)
	return result
end

return view
