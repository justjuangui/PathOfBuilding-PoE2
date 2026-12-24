-- Path of Building
--
-- Module: UI Text Input
-- Fields for text and numbers. The screen keeps the value, and this only the position in it.
--
local m_max = math.max
local m_min = math.min

---@param ui Ui
return function(ui)
	local theme = ui.theme

	-- Positions are in front of the character with that number. A character can take several bytes.
	local function before(text, position)
		position = m_max(1, position - 1)
		while position > 1 and (text:byte(position) or 0) >= 0x80 and text:byte(position) < 0xC0 do
			position = position - 1
		end
		return position
	end
	local function after(text, position)
		position = m_min(#text + 1, position + 1)
		while position <= #text and text:byte(position) >= 0x80 and text:byte(position) < 0xC0 do
			position = position + 1
		end
		return position
	end

	local getWidth = ui.getTextWidth

	local function getPosition(style, text, x)
		local position = 1
		while position <= #text do
			local nextPosition = after(text, position)
			local left, right = getWidth(style, text:sub(1, position - 1)), getWidth(style, text:sub(1, nextPosition - 1))
			if x < (left + right) / 2 then
				break
			end
			position = nextPosition
		end
		return position
	end

	-- Moves the position with the keys. With SHIFT, what is in between gets selected.
	local function move(state, position)
		if IsKeyDown("SHIFT") then
			state.anchor = state.anchor or state.position
		else
			state.anchor = nil
		end
		state.position = position
	end

	local function getSelection(state)
		if state.anchor and state.anchor ~= state.position then
			return m_min(state.anchor, state.position), m_max(state.anchor, state.position)
		end
	end

	local function insert(state, text, new)
		local from, to = getSelection(state)
		from, to = from or state.position, to or state.position
		state.position, state.anchor = from + #new, nil
		return text:sub(1, from - 1) .. new .. text:sub(to)
	end

	local function edit(state, text)
		if ui.takeKey("LEFT") then
			move(state, before(text, state.position))
		elseif ui.takeKey("RIGHT") then
			move(state, after(text, state.position))
		elseif ui.takeKey("HOME") then
			move(state, 1)
		elseif ui.takeKey("END") then
			move(state, #text + 1)
		elseif ui.takeKey("a", true) then
			state.anchor, state.position = 1, #text + 1
		end
		local from, to = getSelection(state)
		if from and ui.takeKey("c", true) then
			Copy(text:sub(from, to - 1))
		elseif from and ui.takeKey("x", true) then
			Copy(text:sub(from, to - 1))
			text = insert(state, text, "")
		elseif ui.takeKey("v", true) then
			text = insert(state, text, (Paste() or ""):gsub("%c", " "))
		elseif ui.takeKey("BACK") then
			state.anchor = from and state.anchor or before(text, state.position)
			text = insert(state, text, "")
		elseif ui.takeKey("DELETE") then
			state.anchor = from and state.anchor or after(text, state.position)
			text = insert(state, text, "")
		end
		local typed = ui.takeText():gsub("%c", "")
		if typed ~= "" and not IsKeyDown("CTRL") then
			text = insert(state, text, typed)
		end
		return text
	end

	-- placeholder: shown while it is empty. canClear: with a button to empty it.
	---@param id string
	---@param text string
	---@param props { placeholder: string?, canClear: boolean? }?
	---@return string text
	---@return boolean isEntered With ENTER
	function ui.textInput(id, text, props)
		props = props or { }
		local style = theme.text.body
		local lineHeight = math.floor(style.size * theme.lineHeight)
		local state = ui.getState(id)
		local isFocused, area = ui.isFocused(id), ui.getArea(id .. " text")
		local isEntered = false
		state.offset = state.offset or 0
		state.position = m_min(state.position or #text + 1, #text + 1)
		state.anchor = state.anchor and m_min(state.anchor, #text + 1)
		if ui.isDoubleClicked(id) then
			state.anchor, state.position, state.isDouble = 1, #text + 1, true
		elseif ui.isPressed(id) and area and not state.isDouble then
			local position = getPosition(style, text, (ui.getCursor()) - area.x + state.offset)
			if not state.wasPressed then
				state.anchor = position
			end
			state.position = position
		elseif isFocused then
			if not state.wasFocused then
				-- With TAB. Typing replaces what is there.
				state.anchor, state.position = 1, #text + 1
			end
			text = edit(state, text)
			isEntered = ui.takeKey("RETURN")
		end
		state.wasPressed = ui.isPressed(id)
		state.isDouble = state.isDouble and state.wasPressed
		state.wasFocused = isFocused
		local caret = getWidth(style, text:sub(1, state.position - 1))
		if area then
			-- Keeps the position in view when the text is wider than the field
			local visible = m_max(1, area.w - 2)
			state.offset = m_max(0, m_min(state.offset, caret), caret - visible)
			state.offset = m_min(state.offset, m_max(0, getWidth(style, text) - visible))
		end
		props.padding, props.gap, props.background, props.border = "md", "sm", "field", isFocused and "focus" or "border"
		props.ownKeys, props.isText, props.hoverBackground = true, true, false
		ui.clickable(id, props, function()
			local node = ui.add({ id = id .. " text", grow = 1, min = 24, isClipped = true })
			node.measure = function() return 120, lineHeight end
			node.draw = function(x, y, _, height)
				if text == "" and not isFocused then
					SetDrawColor(unpack(theme.colour.quiet))
					DrawString(x, y, "LEFT", style.size, style.font, props.placeholder or "")
					return
				end
				local from, to = getSelection(state)
				if isFocused and from then
					local left = getWidth(style, text:sub(1, from - 1))
					SetDrawColor(unpack(theme.colour.primary))
					DrawImage(nil, x + left - state.offset, y, getWidth(style, text:sub(1, to - 1)) - left, height)
				end
				SetDrawColor(unpack(theme.colour[props.disabled and "disabled" or "text"]))
				DrawString(x - state.offset, y, "LEFT", style.size, style.font, text)
				if isFocused then
					SetDrawColor(unpack(theme.colour.text))
					DrawImage(nil, x + caret - state.offset, y, 1, height)
				end
			end
			if props.canClear and text ~= "" and ui.clickable(id .. " clear", { canFocus = false, centre = true, hint = "Clear" }, function()
				ui.icon("cross", { colour = "quiet" })
			end) then
				text = ""
				state.position, state.anchor = 1, nil
				ui.focus(id)
			end
		end)
		return text, isEntered
	end

	-- What is typed counts as soon as it is a number between the limits. UP and DOWN change it by a step.
	---@param id string
	---@param value number
	---@param props { min: number?, max: number?, step: number?, width: number? } Limits of the value
	---@return number value
	function ui.numberInput(id, value, props)
		local from, to, step = props.min or -math.huge, props.max or math.huge, props.step or 1
		local state = ui.getState(id .. " number")
		local function limit(number)
			return m_max(from, m_min(to, number))
		end
		ui.row({ gap = "xs", width = props.width or 132 }, function()
			if ui.button(id .. " less", nil, { icon = "minus", disabled = props.disabled or value <= from, canFocus = false, stretch = true }) then
				value = limit(value - step)
			end
			if ui.isFocused(id) then
				local change = ui.takeKey("UP") and step or ui.takeKey("DOWN") and -step or 0
				if change ~= 0 then
					value = limit(value + change)
					state.text = nil
				end
			else
				state.text = nil
			end
			local shown = state.text or tostring(value)
			local text = ui.textInput(id, shown, { grow = 1, min = 40, disabled = props.disabled })
			if text ~= shown then
				state.text = text
				local number = tonumber(text)
				if number and number == number and number >= from and number <= to then
					value = number
				end
			end
			if ui.button(id .. " more", nil, { icon = "plus", disabled = props.disabled or value >= to, canFocus = false, stretch = true }) then
				value = limit(value + step)
			end
		end)
		return value
	end
end
