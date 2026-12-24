-- Path of Building
--
-- Module: UI
-- Immediate mode controls. A screen describes itself again every frame, between begin and finish.
-- Only what must survive a frame is kept, by id: scroll positions, open lists, focus, and where things were drawn.
-- This file has the frame, input, and what everything else consists of. Controls.lua and TextInput.lua add to it.
--
local ipairs = ipairs
local pairs = pairs
local m_max = math.max
local m_min = math.min
local m_floor = math.floor
local m_abs = math.abs
local t_insert = table.insert

local theme = LoadModule("Next/UI/Theme")
local layout = LoadModule("Next/UI/Layout")

-- Each screen has its own controls, but there is one cursor
launch.uiCursor = launch.uiCursor or LoadModule("Next/UI/Cursor")
local cursor = launch.uiCursor

---@class Ui
local ui = { theme = theme }

local stack = { }
local popups, shownPopups = { }, { }
local scrolls, states = { }, { }
local areas, nextAreas = { }, { }
local nextFocusOrder = { }
local cursorX, cursorY = 0, 0
local input = { keys = { }, text = { } }
local focused, showsFocus
local pressed, released -- the control that the mouse went down on: { id, x, y, isDrag }
local hovered = { }
local layer, drawCount = 0, 0
local tooltip -- what to show next to a control: { id, fill }

local function setColour(name)
	SetDrawColor(unpack(theme.colour[name]))
end

local widths = { }
local function getTextWidth(style, text)
	local cache = widths[style]
	if not cache then
		cache = { }
		widths[style] = cache
	end
	if not cache[text] then
		cache[text] = DrawStringWidth(style.size, style.font, text)
	end
	return cache[text]
end
ui.getTextWidth = getTextWidth -- for the controls

local wrapped = { }
local function wrapText(style, text, width)
	local key = style.font .. style.size .. "|" .. width .. "|" .. text
	if wrapped[key] then
		return wrapped[key]
	end
	local lines, line = { }, ""
	for word in text:gmatch("%S+") do
		local longer = line == "" and word or line .. " " .. word
		if line ~= "" and getTextWidth(style, longer) > width then
			t_insert(lines, line)
			line = word
		else
			line = longer
		end
	end
	t_insert(lines, line)
	wrapped[key] = lines
	return lines
end

-- Shortens text to the width it has, so that it never runs into what is next to it
local function fitText(style, text, width)
	if getTextWidth(style, text) <= width then
		return text
	end
	local key = style.font .. style.size .. "<" .. width .. "|" .. text
	if not wrapped[key] then
		local short = text
		while #short > 0 and getTextWidth(style, short .. "...") > width do
			-- A colour code goes as a whole, or the rest of it would be shown
			local withoutCode = short:gsub("%^x%x%x%x%x%x%x$", ""):gsub("%^%d$", "")
			short = withoutCode ~= short and withoutCode or short:sub(1, -2)
		end
		wrapped[key] = short .. "..."
	end
	return wrapped[key]
end

local function isInside(area, x, y)
	return area and x >= area.x and y >= area.y and x < area.x + area.w and y < area.y + area.h
end

-- The popup that keeps everything below it from being used
local function getBlocking()
	for index = #shownPopups, 1, -1 do
		if shownPopups[index].isBlocking then
			return shownPopups[index]
		end
	end
end

-- What the cursor is on: 0 for the screen, or the number of a popup. Nothing when a popup is in the way.
local function getCursorLayer()
	local blocking = getBlocking()
	for index = #shownPopups, 1, -1 do
		local popup = shownPopups[index]
		if not popup.isHint and isInside(popup, cursorX, cursorY) then
			return (not blocking or popup.layer >= blocking.layer) and popup.layer or nil
		end
	end
	return not blocking and 0 or nil
end

-- The control on top at the cursor. Of controls inside each other, that is the innermost one.
local function getHit()
	local top, topId
	local cursorLayer = getCursorLayer()
	for id, area in pairs(areas) do
		if area.isControl and area.layer == cursorLayer and isInside(area, cursorX, cursorY) and (not top or area.order > top.order) then
			top, topId = area, id
		end
	end
	return topId, top
end

local function add(node)
	node.gap = theme.space[node.gap or "none"]
	node.padding = theme.space[node.padding or "none"]
	t_insert(stack[#stack].children, node)
	return node
end
ui.add = add

local function container(direction, props, content)
	local node = add(props)
	node.direction = direction
	node.children = { }
	stack[#stack + 1] = node
	content()
	stack[#stack] = nil
	local last = node.children[#node.children]
	if last and last.isSeparator and last.kind ~= "frame" then
		node.children[#node.children] = nil -- nothing comes after it
	end
	return node
end

-- Whatever a control has to remember
---@param id string
---@return table
function ui.getState(id)
	states[id] = states[id] or { }
	return states[id]
end

---@param id string
---@return { x: number, y: number, w: number, h: number }? area Where it was in the previous frame. Also for containers with a name.
function ui.getArea(id)
	return areas[id]
end

---@param id string
function ui.isHovered(id)
	local area = areas[id]
	return area ~= nil and area.layer == getCursorLayer() and isInside(area, cursorX, cursorY)
end

function ui.getCursor()
	return cursorX, cursorY
end

---@param id string
---@return boolean isPressed The mouse went down on this control and is still down
function ui.isPressed(id)
	return pressed ~= nil and pressed.id == id
end

---@param id string
function ui.isFocused(id)
	return focused == id
end

---@param id string?
function ui.focus(id)
	focused = id
end

-- Uses up a key, so that nothing after it reacts to the same one
---@param key string
---@param needsControl boolean? With CTRL
---@return boolean wasPressed
function ui.takeKey(key, needsControl)
	for index, event in ipairs(input.keys) do
		if event.key == key and event.isControl == (needsControl or false) then
			table.remove(input.keys, index)
			return true
		end
	end
	return false
end

---@return string text What was typed in this frame. Only a control with the focus should ask.
function ui.takeText()
	local text = table.concat(input.text)
	input.text = { }
	return text
end

-- Whether ESCAPE has something to close here, before it closes the screen
function ui.usesEscape()
	return getBlocking() ~= nil or pressed ~= nil and pressed.isDrag or focused ~= nil and areas[focused] ~= nil and areas[focused].isText or false
end

-- Two arrows, in white over a slightly larger black, so that they can be seen on everything
local function drawCursor()
	SetDrawLayer(nil, 100)
	for _, look in ipairs({ { colour = "outline", size = 2 }, { colour = "text", size = 0 } }) do
		local size = look.size
		setColour(look.colour)
		for _, side in ipairs({ -1, 1 }) do
			local tip, back = cursorX + side * (12 + size * 1.5), cursorX + side * (5 - size / 2)
			DrawImageQuad(nil, tip, cursorY, back, cursorY - 6 - size, back, cursorY + 6 + size, tip, cursorY)
		end
		DrawImage(nil, cursorX - 6, cursorY - 1 - size / 2, 12, 2 + size)
	end
	SetDrawLayer(nil, 0)
end

-- For a screen that shares the window with something else

---@return boolean needsKeys Something here is used with the keyboard. A control that was only clicked doesn't count.
function ui.needsKeys()
	return getBlocking() ~= nil or focused ~= nil and areas[focused] ~= nil and (areas[focused].isText or showsFocus) or false
end

---@return boolean needsMouse The mouse belongs to this screen wherever it is, because it holds something or has a list open
function ui.needsMouse()
	return getBlocking() ~= nil or pressed ~= nil
end

-- Works out what was clicked, dragged and typed since the previous frame
local function readEvents(inputEvents)
	input = { keys = { }, text = { }, wheel = 0 }
	released = nil
	for _, event in ipairs(inputEvents) do
		if event.type == "Char" then
			t_insert(input.text, event.key)
		elseif event.key == "LEFTBUTTON" then
			if event.type == "KeyDown" then
				local id, area = getHit()
				local blocking = getBlocking()
				if blocking and not getCursorLayer() then
					blocking.isDismissed = true
				end
				showsFocus = false
				pressed, focused = nil, nil
				if id and not area.isDisabled then
					pressed = { id = id, x = cursorX, y = cursorY }
					input.clicked = id
					input.isDouble = event.isDouble
					focused = area.canFocus and id or nil
				end
			else
				released, pressed = pressed, nil
			end
		elseif event.key == "WHEELUP" or event.key == "WHEELDOWN" then
			if event.type == "KeyUp" then
				input.wheel = input.wheel + (event.key == "WHEELUP" and -1 or 1)
			end
		elseif event.type == "KeyDown" then
			t_insert(input.keys, { key = event.key, isControl = IsKeyDown("CTRL") and true or false })
		end
	end
	if pressed and m_max(m_abs(cursorX - pressed.x), m_abs(cursorY - pressed.y)) > theme.dragDistance then
		pressed.isDrag = true
	end
end

---@param inputEvents table[] Events since the previous frame: { type: "KeyDown"|"KeyUp"|"Char", key: string, isDouble: boolean? }
---  The ones the screen uses are its own, so it should be given all of them.
function ui.begin(inputEvents)
	cursorX, cursorY = GetCursorPos()
	readEvents(inputEvents)
	if ui.takeKey("ESCAPE") then
		local blocking = getBlocking()
		if blocking then
			blocking.isDismissed = true
		elseif pressed then
			pressed = nil
		else
			focused = nil
		end
	end
	popups, tooltip = { }, nil
	stack = { { direction = "column", children = { }, gap = 0, padding = 0 } }
end

-- id: name for getArea
function ui.row(props, content)
	container("row", props, content)
end

function ui.column(props, content)
	container("column", props, content)
end

---@param id string
function ui.scroll(id, props, content)
	props.scroll = id
	props.scrollBar = theme.scrollBar + theme.space.sm
	container("column", props, content)
end

-- A list with rows of the same height, of which only the visible ones are described. For lists that can get long.
---@param id string
---@param count number
---@param rowHeight number
---@param drawRow fun(index: number) Has to add one node with this height
function ui.list(id, props, count, rowHeight, drawRow)
	local scroll = scrolls[id] or { offset = 0, height = rowHeight }
	local first = m_max(1, m_floor(scroll.offset / rowHeight))
	local last = m_min(count, first + math.ceil(scroll.height / rowHeight) + 2)
	ui.scroll(id, props, function()
		ui.space({ height = (first - 1) * rowHeight })
		for index = first, last do
			drawRow(index)
		end
		ui.space({ height = (count - last) * rowHeight })
	end)
end

-- wrap: continue on more lines instead of shortening the text. align: "right" for numbers.
-- hasDetails: marks it with a dotted line below, because there is more to see when the cursor is on it.
---@param text string
function ui.text(text, props)
	local node = add(props or { })
	local style = theme.text[node.style or "body"]
	local lineHeight = m_floor(style.size * theme.lineHeight)
	node.measure = function(width)
		if node.wrap and width < math.huge then
			return width, #wrapText(style, text, width) * lineHeight
		end
		return getTextWidth(style, text) + 1, lineHeight
	end
	node.draw = function(x, y, width)
		setColour(node.colour or "text")
		local lines = node.wrap and wrapText(style, text, width) or { fitText(style, text, width) }
		for index, line in ipairs(lines) do
			local left = node.align == "right" and x + width - getTextWidth(style, line) or x
			local top = y + (index - 1) * lineHeight
			DrawString(left, top, "LEFT", style.size, style.font, line)
			if node.hasDetails then
				setColour("details")
				for dot = 0, getTextWidth(style, line) - 1, theme.dot * 2 do
					DrawImage(nil, left + dot, top + style.size, theme.dot, 1)
				end
			end
		end
	end
end

-- A filled rectangle that takes the height of its row
function ui.fill(props)
	local node = add(props)
	node.stretch = true
	node.measure = function() return node.width or 0, 0 end
	node.draw = function(x, y, width, height)
		setColour(node.colour)
		DrawImage(nil, x, y, width, height)
	end
end

-- Nothing, of a given size. With grow it pushes what is after it to the other side of a row.
function ui.space(props)
	local node = add(props)
	node.measure = function() return node.width or 0, node.height or 0 end
	node.draw = function() end
end

-- A line between two parts of a column, or of a row, with some space around it.
-- Two of them in a row are one, and there is none before the first thing or after the last. Only the frame can also be there, as the edge of a part.
---@param kind "line"|"group"|"frame"? From the theme
function ui.separator(kind)
	local parent = stack[#stack]
	local previous = parent.children[#parent.children]
	if previous and previous.isSeparator or not previous and kind ~= "frame" then
		return
	end
	local look = theme.separators[kind or "line"]
	local space, isUpright = theme.space[look.space], parent.direction == "row"
	local size = look.size + space * 2
	local node = add({ isSeparator = true, kind = kind, width = isUpright and size or nil, stretch = isUpright })
	node.measure = function() return isUpright and size or 0, isUpright and 0 or size end
	node.draw = function(x, y, width, height)
		setColour(look.colour)
		if isUpright then
			DrawImage(nil, x + space, y, look.size, height)
		else
			DrawImage(nil, x, y + space, width, look.size)
		end
	end
end

-- A horizontal bar for comparing values
---@param fraction number From 0 to 1
function ui.bar(fraction, props)
	local node = add(props)
	node.centre = true
	node.measure = function() return node.width or 0, theme.space.md end
	node.draw = function(x, y, width, height)
		setColour("track")
		DrawImage(nil, x, y, width, height)
		setColour("bar")
		DrawImage(nil, x, y, m_floor(width * m_min(1, fraction)), height)
	end
end

-- An area that can be clicked, with any content
-- reach: pixels to the left of it that belong to it as well, for something too narrow to hit.
-- hintAtCursor: for something so large that a hint next to it would be far away.
-- disabled: can't be used. mark: "before" or "after", to show where a dragged control goes. hint: explains it when the cursor stays on it. canFocus: false when the keyboard has another way to it.
-- tooltip: fills a Tooltip of PoB, for what needs more than a hint. It is shown at once, also when the control is disabled.
---@param id string
---@return boolean clicked By the mouse, or with ENTER or SPACE when it has the focus
---@return { x: number, y: number, w: number, h: number }? hoveredArea Where it is, while the cursor is on it
function ui.clickable(id, props, content)
	props.control = id
	props.canFocus = props.canFocus ~= false and not props.disabled
	props.hovered = not props.disabled and ui.isHovered(id) and not (pressed and pressed.isDrag)
	container(props.direction or "row", props, content)
	local hoveredArea = ui.isHovered(id) and areas[id] or nil
	if props.tooltip and hoveredArea then
		tooltip = { id = id, fill = props.tooltip }
	end
	if props.hint and hoveredArea and not pressed then
		if hovered.id ~= id then
			hovered = { id = id, since = GetTime() }
		elseif GetTime() - hovered.since > theme.hintDelay then
			ui.popup("hint", { anchor = id, atCursor = props.hintAtCursor, isHint = true, max = 360, padding = "md" }, function()
				ui.text(props.hint, { style = "small", wrap = true })
			end)
		end
		hovered.isCurrent = true
	end
	if props.disabled then
		return false, hoveredArea
	end
	if focused == id and props.canFocus and not props.ownKeys and (ui.takeKey("RETURN") or input.text[1] == " ") then
		input.text = { }
		return true, hoveredArea
	end
	return input.clicked == id, hoveredArea
end

---@param id string
---@return boolean isDouble The click of this frame was the second one
function ui.isDoubleClicked(id)
	return input.clicked == id and input.isDouble or false
end

---@return string? id The control that is being dragged
function ui.getDragged()
	return pressed and pressed.isDrag and pressed.id or nil
end

---@return string? id The control that was dragged and let go in this frame
function ui.getDropped()
	return released and released.isDrag and released.id or nil
end

-- Something on top of the screen, such as a list or a question.
-- anchor: the control it belongs to, or nothing for the middle of the screen. isBlocking: nothing else can be used meanwhile, and a click
-- next to it closes it. isHint: the mouse ignores it. matchWidth: at least as wide as its anchor.
-- atCursor: next to the mouse instead.
---@param id string
---@return boolean isDismissed Close it now
function ui.popup(id, props, content)
	local previous = stack
	local root = props
	root.direction = "column"
	root.children = { }
	root.gap = theme.space[props.gap or "none"]
	root.padding = theme.space[props.padding or "none"]
	if not props.isHint then
		-- For a window that is too small for all of it
		root.scroll, root.scrollBar = "popup " .. id, theme.scrollBar + theme.space.sm
	end
	stack = { root }
	content()
	stack = previous
	t_insert(popups, { id = id, root = root, anchor = props.anchor, isBlocking = props.isBlocking, isHint = props.isHint, matchWidth = props.matchWidth, atCursor = props.atCursor })
	for _, shown in ipairs(shownPopups) do
		if shown.id == id and shown.isDismissed then
			return true
		end
	end
	return false
end

-- Scrolls so that an area that was drawn before becomes visible
function ui.reveal(scrollId, id)
	local scroll, area = scrolls[scrollId], areas[id]
	if scroll and area and area.contentY then
		if area.contentY < scroll.offset then
			scroll.offset = area.contentY
		elseif area.contentY + area.fullHeight > scroll.offset + scroll.height then
			scroll.offset = area.contentY + area.fullHeight - scroll.height
		end
	end
end

local function drawOutline(x, y, width, height, size)
	DrawImage(nil, x, y, width, size)
	DrawImage(nil, x, y + height - size, width, size)
	DrawImage(nil, x, y, size, height)
	DrawImage(nil, x + width - size, y, size, height)
end

local function remember(id, node, x, top, height, scrollNode)
	drawCount = drawCount + 1
	nextAreas[id] = {
		x = x - (node.reach or 0), y = top, w = node.w + (node.reach or 0), h = height, layer = layer, order = drawCount,
		isControl = node.control ~= nil, isDisabled = node.disabled, canFocus = node.canFocus, isText = node.isText,
		-- Also kept for controls that are scrolled out of view, so that reveal can find them
		contentY = scrollNode and node.y - scrollNode.y, fullHeight = node.h, scroll = scrollNode and scrollNode.scroll,
	}
	if node.canFocus then
		t_insert(nextFocusOrder, id)
	end
end

-- Moves the content with the wheel, by dragging the bar, or when something is dragged to an edge
local function updateScroll(node, area)
	local scroll = scrolls[node.scroll] or { offset = 0 }
	scrolls[node.scroll] = scroll
	local contentHeight = node.contentHeight + node.padding * 2
	local range = contentHeight - node.h
	local barId = node.scroll .. " scrollbar"
	local size = m_max(theme.scrollStep / 2, node.h * node.h / contentHeight)
	if range > 0 and layer == getCursorLayer() and isInside(area, cursorX, cursorY) then
		scroll.offset = scroll.offset + input.wheel * theme.scrollStep
		input.wheel = 0
		if pressed and pressed.isDrag and areas[pressed.id] and areas[pressed.id].scroll == node.scroll then
			local edge = theme.scrollStep / 2
			local step = cursorY < area.y + edge and -1 or cursorY > area.y + area.h - edge and 1 or 0
			scroll.offset = scroll.offset + step * theme.space.md
		end
	end
	if ui.isPressed(barId) and range > 0 then
		scroll.grabbed = scroll.grabbed or { y = pressed.y, offset = scroll.offset }
		scroll.offset = scroll.grabbed.offset + (cursorY - scroll.grabbed.y) * range / m_max(1, node.h - size)
	else
		scroll.grabbed = nil
	end
	scroll.height = node.h
	scroll.offset = m_max(0, m_min(scroll.offset, range))
	return scroll, range > 0 and { id = barId, size = size, y = (node.h - size) * scroll.offset / range } or nil
end

-- above: over what the rest of PoB draws in the same place later.
-- clip is the visible part of the screen, and shift is how far the content has been scrolled
local function draw(node, clip, shift, scrollNode)
	local x, y = node.x, node.y - shift
	local top, bottom = m_max(y, clip.y), m_min(y + node.h, clip.y + clip.h)
	local id = node.control or node.id
	if id then
		remember(id, node, x, top, bottom - top, scrollNode)
	end
	if bottom <= top then
		return
	end
	if node.above then
		SetDrawLayer(nil, layer * 10 + 1)
	end
	local background = node.background
	if node.hovered and not node.selected and node.hoverBackground ~= false then
		background = node.hoverBackground or "hover"
	end
	if background then
		setColour(background)
		DrawImage(nil, x - clip.x, y - clip.y, node.w, node.h)
	end
	if node.border then
		setColour(node.border)
		drawOutline(x - clip.x, y - clip.y, node.w, node.h, 1)
	end
	if node.draw then
		if node.isClipped then
			-- For content that can be wider than its node
			local left, right = m_max(x, clip.x), m_min(x + node.w, clip.x + clip.w)
			SetViewport(left, top, m_max(0, right - left), bottom - top)
			node.draw(x - left, y - top, node.w, node.h)
			SetViewport(clip.x, clip.y, clip.w, clip.h)
		else
			node.draw(x - clip.x, y - clip.y, node.w, node.h)
		end
	elseif not node.scroll then
		for _, child in ipairs(node.children) do
			draw(child, clip, shift, scrollNode)
		end
	else
		local scroll, bar = updateScroll(node, { x = x, y = top, w = node.w, h = bottom - top })
		if bar then
			local left = x + node.w - theme.scrollBar
			drawCount = drawCount + 1
			nextAreas[bar.id] = { x = left, y = y + bar.y, w = theme.scrollBar, h = bar.size, layer = layer, order = drawCount, isControl = true }
			setColour((ui.isPressed(bar.id) or ui.isHovered(bar.id)) and "border" or "track")
			DrawImage(nil, left - clip.x, y - clip.y + bar.y, theme.scrollBar, bar.size)
		end
		local inner = { x = x, y = top, w = node.w - theme.scrollBar, h = bottom - top }
		SetViewport(inner.x, inner.y, inner.w, inner.h)
		for _, child in ipairs(node.children) do
			draw(child, inner, shift + scroll.offset, node)
		end
		SetViewport(clip.x, clip.y, clip.w, clip.h)
	end
	if node.mark then
		-- Where something that is dragged would go: a line at the edge, that doesn't take space
		setColour("accent")
		DrawImage(nil, x - clip.x, y - clip.y + (node.mark == "after" and node.h - 2 or 0), node.w, 2)
	end
	if node.control and node.control == focused and showsFocus then
		setColour("focus")
		drawOutline(x - clip.x, y - clip.y, node.w, node.h, 2)
	end
	if node.above then
		SetDrawLayer(nil, layer * 10)
	end
end

-- Below its anchor, or above it when there is more space. Never outside of the screen.
local function placePopup(popup, viewPort)
	local margin = theme.space.md
	local anchor = popup.atCursor and { x = cursorX + margin, y = cursorY, w = 0, h = margin } or popup.anchor and areas[popup.anchor]
	local root = popup.root
	if popup.matchWidth and anchor then
		root.min = m_max(root.min or 0, anchor.w)
	end
	local width, height = layout.fit(root, viewPort.width - margin * 2)
	local x, y
	if anchor then
		local below = viewPort.y + viewPort.height - margin - (anchor.y + anchor.h)
		local above = anchor.y - viewPort.y - margin
		local isAbove = height > below and above > below
		height = m_min(height, isAbove and above or below)
		x, y = anchor.x, isAbove and anchor.y - height or anchor.y + anchor.h
	else
		height = m_min(height, viewPort.height - margin * 2)
		x, y = viewPort.x + m_floor((viewPort.width - width) / 2), viewPort.y + m_floor((viewPort.height - height) / 2)
	end
	x = m_max(viewPort.x + margin, m_min(x, viewPort.x + viewPort.width - margin - width))
	layout.run(root, x, y, width, height)
	popup.x, popup.y, popup.w, popup.h = x, y, width, height
end

local tooltipBox, tooltipOwner
local function drawTooltip(viewPort)
	local area = tooltip and nextAreas[tooltip.id]
	if not area then
		return
	end
	tooltipBox = tooltipBox or new("Tooltip"):Tooltip()
	if tooltipOwner ~= tooltip.id then
		tooltipOwner = tooltip.id
		tooltipBox:Clear(true)
	end
	tooltip.fill(tooltipBox)
	SetDrawLayer(nil, 100)
	tooltipBox:Draw(area.x, area.y, area.w, area.h, viewPort)
	SetDrawLayer(nil, 0)
end

-- TAB goes through the controls in the order they are drawn
local function moveFocus()
	local isBack = IsKeyDown("SHIFT")
	local blocking = getBlocking()
	local list, current = { }, nil
	for _, id in ipairs(nextFocusOrder) do
		if not blocking or nextAreas[id].layer >= blocking.layer then
			t_insert(list, id)
			current = id == focused and #list or current
		end
	end
	if #list > 0 then
		local index = current and current + (isBack and -1 or 1) or isBack and #list or 1
		focused, showsFocus = list[(index - 1) % #list + 1], true
		local area = nextAreas[focused]
		areas = nextAreas
		if area.scroll then
			ui.reveal(area.scroll, focused)
		end
	end
end

---@param viewPort { x: number, y: number, width: number, height: number }
---@param popupViewPort { x: number, y: number, width: number, height: number }? Where popups can go, for a screen that is only a part of the window
---@return table root The finished layout
---@return table[] popups The same for each popup
function ui.finish(viewPort, popupViewPort)
	popupViewPort = popupViewPort or viewPort
	local root = stack[1]
	root.children[1].fill = true
	layout.run(root, viewPort.x, viewPort.y, viewPort.width, viewPort.height)
	nextAreas, nextFocusOrder, drawCount, layer = { }, { }, 0, 0
	local clip = { x = viewPort.x, y = viewPort.y, w = viewPort.width, h = viewPort.height }
	SetViewport(clip.x, clip.y, clip.w, clip.h)
	draw(root, clip, 0)
	clip = { x = popupViewPort.x, y = popupViewPort.y, w = popupViewPort.width, h = popupViewPort.height }
	SetViewport(clip.x, clip.y, clip.w, clip.h)
	local roots = { }
	for index, popup in ipairs(popups) do
		popup.layer = index
		layer = index
		SetDrawLayer(nil, index * 10)
		if popup.isBlocking and not popup.anchor then
			setColour("shade")
			DrawImage(nil, 0, 0, clip.w, clip.h)
		end
		placePopup(popup, popupViewPort)
		popup.root.background = popup.root.background or "popup"
		popup.root.border = popup.root.border or "border"
		draw(popup.root, clip, 0)
		roots[index] = popup.root
	end
	SetDrawLayer(nil, 0)
	SetViewport()
	drawTooltip(popupViewPort)
	if cursor.shape then
		drawCursor()
	end
	shownPopups = popups
	if ui.takeKey("TAB") then
		moveFocus()
	end
	if not hovered.isCurrent then
		hovered = { }
	end
	hovered.isCurrent = nil
	areas = nextAreas
	return root, roots
end

LoadModule("Next/UI/Controls")(ui)
LoadModule("Next/UI/TextInput")(ui)

return ui
