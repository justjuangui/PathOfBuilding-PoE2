-- Path of Building
--
-- Module: UI Controls
-- The controls that screens are made of. Each one returns its new value, and the screen keeps it.
--
local ipairs = ipairs
local m_max = math.max
local m_min = math.min
local m_floor = math.floor

---@param ui Ui
return function(ui)
	local theme = ui.theme

	-- Lines of each icon, from 0 to 1: { x1, y1, x2, y2 }
	local icons = {
		check = { { 0.15, 0.55, 0.40, 0.80 }, { 0.40, 0.80, 0.85, 0.22 } },
		cross = { { 0.20, 0.20, 0.80, 0.80 }, { 0.80, 0.20, 0.20, 0.80 } },
		down = { { 0.18, 0.35, 0.50, 0.68 }, { 0.50, 0.68, 0.82, 0.35 } },
		up = { { 0.18, 0.65, 0.50, 0.32 }, { 0.50, 0.32, 0.82, 0.65 } },
		right = { { 0.35, 0.18, 0.68, 0.50 }, { 0.68, 0.50, 0.35, 0.82 } },
		plus = { { 0.15, 0.50, 0.85, 0.50 }, { 0.50, 0.15, 0.50, 0.85 } },
		minus = { { 0.15, 0.50, 0.85, 0.50 } },
		grip = { { 0.15, 0.25, 0.85, 0.25 }, { 0.15, 0.50, 0.85, 0.50 }, { 0.15, 0.75, 0.85, 0.75 } },
	}

	local function drawLine(x1, y1, x2, y2, thickness)
		local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
		local acrossX, acrossY = (y2 - y1) / length * thickness / 2, (x1 - x2) / length * thickness / 2
		DrawImageQuad(nil, x1 + acrossX, y1 + acrossY, x2 + acrossX, y2 + acrossY, x2 - acrossX, y2 - acrossY, x1 - acrossX, y1 - acrossY)
	end

	---@param name string
	---@param props { size: number?, colour: string? }?
	function ui.icon(name, props)
		local node = ui.add(props or { })
		local size = node.size or theme.icon
		node.centre = true
		node.width = size
		node.measure = function() return size, size end
		node.draw = function(x, y)
			SetDrawColor(unpack(theme.colour[node.colour or "text"]))
			for _, line in ipairs(icons[name]) do
				drawLine(x + line[1] * size, y + line[2] * size, x + line[3] * size, y + line[4] * size, m_max(1.5, size / 8))
			end
		end
	end

	-- kind: from the theme. icon: before the label. selected: it is what is shown at the moment.
	-- keepsLabel: never narrower than its label, so that a row that wraps continues on the next line instead of shortening it.
	---@param id string
	---@param label string? Without one, give it a hint
	---@return boolean clicked
	function ui.button(id, label, props)
		props = props or { }
		local look = theme.buttons[props.kind or "normal"]
		props.padding = props.padding or "md"
		props.gap = "sm"
		props.background = props.selected and "selected" or not props.disabled and look.background or look.background and "row"
		props.hoverBackground = look.hover
		if props.keepsLabel then
			props.min = ui.getTextWidth(theme.text.body, label) + 1 + theme.space[props.padding] * 2 + (props.icon and theme.icon + theme.space.sm or 0)
		end
		local colour = props.disabled and "disabled" or props.selected and "text" or look.text
		return ui.clickable(id, props, function()
			if props.icon then
				ui.icon(props.icon, { colour = colour })
			end
			if label then
				ui.text(label, { colour = colour })
			end
		end)
	end

	---@param id string
	---@param isChecked boolean
	---@param label string?
	---@return boolean isChecked
	function ui.checkbox(id, isChecked, label, props)
		props = props or { }
		props.gap = "md"
		props.padding = props.padding or "xs"
		local clicked = ui.clickable(id, props, function()
			local size = theme.checkbox
			ui.row({ width = size, height = size, centre = true, background = isChecked and (props.disabled and "track" or "primary") or "field", border = props.disabled and "track" or "border" }, function()
				if isChecked then
					ui.icon("check", { size = size, colour = props.disabled and "disabled" or "text" })
				end
			end)
			if label then
				ui.text(label, { colour = props.disabled and "disabled" or "text", centre = true })
			end
		end)
		if clicked then
			return not isChecked
		end
		return isChecked
	end

	local function getIndex(options, id)
		for index, option in ipairs(options) do
			if option.id == id then
				return index
			end
		end
	end

	-- A choice between a few options that all stay visible. LEFT and RIGHT change it when it has the focus.
	-- isEven: the options share the whole width.
	---@param id string
	---@param options { id: string, label: string, disabled: boolean?, hint: string? }[]
	---@param selected string?
	---@param props { isEven: boolean? }?
	---@return string selected
	function ui.tabs(id, options, selected, props)
		props = props or { }
		props.wrap = true
		props.gap = props.gap or "xs"
		ui.row(props, function()
			for index, option in ipairs(options) do
				local optionId = id .. " " .. option.id
				local look = { selected = option.id == selected, disabled = option.disabled, hint = option.hint }
				if props.isEven then
					look.grow, look.keepsLabel, look.padding = 1, true, "sm"
				end
				if ui.button(optionId, option.label, look) then
					selected = option.id
				elseif ui.isFocused(optionId) then
					local other = ui.takeKey("LEFT") and options[index - 1] or ui.takeKey("RIGHT") and options[index + 1] or nil
					if other and not other.disabled then
						selected = other.id
						ui.focus(id .. " " .. other.id)
					end
				end
			end
		end)
		return selected
	end

	-- A choice from a list. UP and DOWN change it when it has the focus, also while the list is closed.
	---@param id string
	---@param options { id: string, label: string, tooltip: fun(target: Tooltip)? }[] The closed list has the tooltip of what is selected
	---@param selected string?
	---@param props { placeholder: string? }?
	---@return string? selected
	function ui.dropdown(id, options, selected, props)
		props = props or { }
		local state = ui.getState(id)
		local index = getIndex(options, selected)
		props.padding = props.padding or "md"
		props.gap, props.background, props.border = "md", "field", "border"
		props.tooltip = props.tooltip or index and options[index].tooltip
		if ui.clickable(id, props, function()
			ui.text(index and options[index].label or props.placeholder or "", { min = 40, grow = 1, colour = props.disabled and "disabled" or not index and "quiet" or "text" })
			ui.icon(state.isOpen and "up" or "down", { colour = props.disabled and "disabled" or "quiet" })
		end) then
			if state.isOpen and options[state.marked] then
				selected = options[state.marked].id
			end
			state.isOpen = not state.isOpen
			state.marked = index
			state.hasMoved = true
		elseif ui.isFocused(id) then
			local step = ui.takeKey("DOWN") and 1 or ui.takeKey("UP") and -1 or 0
			if step ~= 0 and #options > 0 then
				local other = m_max(1, m_min(#options, (state.isOpen and state.marked or index or 0) + step))
				if state.isOpen then
					state.marked, state.hasMoved = other, true
				else
					selected = options[other].id
				end
			end
		end
		if state.isOpen then
			local isDismissed = ui.popup(id .. " list", { anchor = id, isBlocking = true, matchWidth = true, padding = "xs" }, function()
				for optionIndex, option in ipairs(options) do
					local optionId = id .. " option " .. option.id
					if ui.clickable(optionId, { padding = "sm", canFocus = false, tooltip = option.tooltip, background = optionIndex == state.marked and "selected" or nil }, function()
						ui.text(option.label, { grow = 1, min = 40 })
					end) then
						selected = option.id
						state.isOpen = false
						ui.focus(id)
					end
				end
			end)
			if state.hasMoved and state.marked then
				ui.reveal("popup " .. id .. " list", id .. " option " .. options[state.marked].id)
				state.hasMoved = false
			end
			if isDismissed then
				state.isOpen = false
			end
		end
		return selected
	end

	-- A value between two limits. LEFT, RIGHT, HOME and END change it when it has the focus.
	---@param id string
	---@param value number
	---@param props { min: number, max: number, step: number? } Limits of the value, not of its width
	---@return number value
	function ui.slider(id, value, props)
		local from, to, step = props.min, props.max, props.step or 1
		local size = theme.checkbox
		local function limit(number)
			return m_max(from, m_min(to, from + m_floor((number - from) / step + 0.5) * step))
		end
		local area = ui.getArea(id)
		if ui.isPressed(id) and area then
			value = limit(from + ((ui.getCursor()) - area.x - size / 2) / m_max(1, area.w - size) * (to - from))
		elseif ui.isFocused(id) then
			value = ui.takeKey("LEFT") and limit(value - step) or ui.takeKey("RIGHT") and limit(value + step)
				or ui.takeKey("HOME") and from or ui.takeKey("END") and to or value
		end
		ui.clickable(id, { min = 80, grow = props.grow or 1, centre = true, ownKeys = true, hoverBackground = false, disabled = props.disabled }, function()
			local node = ui.add({ grow = 1, height = size })
			node.measure = function() return 80, size end
			node.draw = function(x, y, width, height)
				local left = (width - size) * (to > from and (value - from) / (to - from) or 0)
				local middle = y + m_floor(height / 2) - 2
				SetDrawColor(unpack(theme.colour.track))
				DrawImage(nil, x, middle, width, 4)
				SetDrawColor(unpack(theme.colour[props.disabled and "disabled" or "bar"]))
				DrawImage(nil, x, middle, left + size / 2, 4)
				DrawImage(nil, x + left + size / 4, y, size / 2, height)
			end
		end)
		return value
	end

	-- A heading that shows and hides what belongs to it
	---@param id string
	---@param label string
	---@param isOpen boolean
	---@return boolean isOpen
	function ui.section(id, label, isOpen, props)
		props = props or { }
		props.padding, props.gap = props.padding or "sm", "sm"
		local clicked = ui.clickable(id, props, function()
			ui.icon(isOpen and "down" or "right", { colour = "quiet" })
			ui.text(label, { style = "strong", grow = 1, min = 60, colour = props.colour })
			if props.note then
				ui.text(props.note, { colour = "quiet" })
			end
		end)
		if clicked then
			return not isOpen
		end
		return isOpen
	end

	-- A message of one or more lines, with a stripe next to all of it, so that several of them can be told apart
	---@param text string
	---@param props { colour: string? }? Of the stripe
	function ui.notice(text, props)
		ui.row({ gap = "md" }, function()
			ui.fill({ width = theme.stripe, colour = props and props.colour or "accent" })
			ui.text(text, { style = "small", wrap = true, grow = 1, min = 40 })
		end)
	end

	-- An edge that can be moved: a line, with a few dots in the middle that show it
	local function addHandle(id, props)
		if ui.isPressed(id) or ui.isHovered(id) then
			launch.uiCursor.set("resize")
		end
		ui.clickable(id, { width = props.width, reach = props.reach, stretch = true, ownKeys = true, hoverBackground = false, hint = props.hint, hintAtCursor = true }, function()
			local node = ui.add({ grow = 1, stretch = true })
			node.measure = function() return 0, 0 end
			node.draw = function(x, y, width, height)
				SetDrawColor(unpack(theme.colour[(ui.isPressed(id) or ui.isHovered(id)) and "accent" or props.colour]))
				DrawImage(nil, x, y, width, height)
				SetDrawColor(unpack(theme.colour.border))
				for dot = -2, 2 do
					DrawImage(nil, x + m_floor(width / 2) - 1, y + m_floor(height / 2) + dot * 6, 2, 2)
				end
			end
		end)
	end

	-- A handle between two parts of a row, to share the space between them
	---@param id string
	---@param containerId string The row, which needs this id
	---@param fraction number Of the row that is left of the handle
	---@return number fraction
	function ui.splitter(id, containerId, fraction)
		local area = ui.getArea(containerId)
		if ui.isPressed(id) and area then
			fraction = m_max(0.25, m_min(0.75, ((ui.getCursor()) - area.x) / area.w))
		elseif ui.isFocused(id) then
			fraction = m_max(0.25, m_min(0.75, fraction + (ui.takeKey("LEFT") and -0.05 or ui.takeKey("RIGHT") and 0.05 or 0)))
		end
		addHandle(id, { width = theme.space.md, colour = "page" })
		return fraction
	end

	-- The right edge of a part of the window, to change the width of that part. A double click gives it its smallest width again.
	---@param id string
	---@param width number
	---@param props { min: number, max: number }
	---@return number width
	function ui.resizer(id, width, props)
		local state, cursorX = ui.getState(id), (ui.getCursor())
		if ui.isDoubleClicked(id) then
			state.grabbed, width = nil, props.min
		elseif ui.isPressed(id) then
			state.grabbed = state.grabbed or width - cursorX
			width = state.grabbed + cursorX
		else
			state.grabbed = nil
			if ui.isFocused(id) then
				local step = ui.takeKey("LEFT") and -1 or ui.takeKey("RIGHT") and 1 or 0
				width = width + step * theme.space.lg
			end
		end
		addHandle(id, { width = theme.frame, reach = theme.reach, colour = "frame", hint = "Drag to change the width, double-click to undo it" })
		return m_floor(m_max(props.min, m_min(width, props.max)))
	end

	-- Rows with the same columns. Columns with hideBelow are left out when the table is narrower than that.
	-- getCell returns the text, and optionally the colour.
	---@param id string
	---@param columns { id: string, label: string, width: number?, min: number?, grow: number?, align: string?, hideBelow: number? }[]
	---@param count number
	---@param getCell fun(index: number, columnId: string): string, string?
	function ui.table(id, columns, count, getCell, props)
		local area = ui.getArea(id)
		local width = area and area.w or math.huge
		local shown = { }
		for _, column in ipairs(columns) do
			if not column.hideBelow or width >= column.hideBelow then
				shown[#shown + 1] = column
			end
		end
		local rowHeight = m_floor(theme.text.body.size * theme.lineHeight) + theme.space.sm * 2
		local function drawCells(getText, colour)
			for _, column in ipairs(shown) do
				local text, cellColour = getText(column)
				ui.text(text, { width = column.width, min = column.min, grow = column.grow, align = column.align, colour = cellColour or colour, centre = true })
			end
		end
		props = props or { }
		props.id = id
		ui.column(props, function()
			-- As wide as the rows, which have a scroll bar next to them
			ui.row({ max = m_max(1, width - theme.scrollBar - theme.space.sm), gap = "md", padding = "sm" }, function()
				drawCells(function(column) return column.label end, "quiet")
			end)
			ui.list(id .. " rows", { fill = true, minHeight = rowHeight * 2 }, count, rowHeight, function(index)
				ui.row({ height = rowHeight, gap = "md", padding = "sm", background = index % 2 == 1 and "row" or nil }, function()
					drawCells(function(column) return getCell(index, column.id) end)
				end)
			end)
		end)
	end

	-- A question on top of the screen
	---@param id string
	---@param title string
	---@return boolean isDismissed With ESCAPE or a click next to it
	function ui.dialog(id, title, props, content)
		props.isBlocking = true
		props.padding, props.gap = "lg", "md"
		return ui.popup(id, props, function()
			ui.text(title, { style = "heading", wrap = true })
			content()
		end)
	end
end
