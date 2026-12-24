-- Path of Building
--
-- Module: UI Layout
-- Works out the size and position of a tree of nodes. It draws nothing, so it can be tested on its own.
--
-- A node has a direction ("row" or "column"), children, and optionally:
-- width: fixed width. min, max: limits of the width. grow: share of the space that is left over.
-- wrap: a row continues on a new line when its children don't fit at their smallest width.
-- height: fixed height. gap, padding: space between and around the children.
-- fill: take the remaining height of a column. scroll: the content may be taller than the node.
-- maxHeight: as tall as its content, up to this.
-- Leaves have measure(width), which returns the width and height they need.
--
local ipairs = ipairs
local m_max = math.max
local m_min = math.min
local m_floor = math.floor
local m_huge = math.huge

local layout = { }

-- The width a node takes when nothing limits it
local function naturalWidth(node)
	if node.natural then
		return node.natural
	end
	local width
	if node.width then
		width = node.width
	elseif node.measure then
		width = node.measure(m_huge)
	else
		width = 0
		for index, child in ipairs(node.children) do
			local childWidth = naturalWidth(child)
			if node.direction == "row" then
				width = width + childWidth + (index > 1 and node.gap or 0)
			else
				width = m_max(width, childWidth)
			end
		end
		width = width + node.padding * 2 + (node.scroll and node.scrollBar or 0)
	end
	node.natural = m_min(m_max(width, node.min or 0), node.max or m_huge)
	return node.natural
end

-- The smallest width a child of a row can be given
local function smallestWidth(node)
	return node.width or node.min or (node.grow and 0) or naturalWidth(node)
end

local function placeLine(line, available, gap)
	local used, grow = gap * (#line - 1), 0
	for _, child in ipairs(line) do
		child.w = child.grow and smallestWidth(child) or naturalWidth(child)
		used = used + child.w
		grow = grow + (child.grow or 0)
	end
	local left = available - used
	if left > 0 then
		-- What a child can't take because of its maximum goes to the others
		while left >= 1 and grow > 0 do
			local share, nextGrow = left / grow, 0
			for _, child in ipairs(line) do
				if child.grow and child.w < (child.max or m_huge) then
					local width = m_min(child.w + share * child.grow, child.max or m_huge)
					left = left - (width - child.w)
					child.w = width
					if width < (child.max or m_huge) then
						nextGrow = nextGrow + child.grow
					end
				end
			end
			grow = nextGrow
		end
	elseif left < 0 then
		-- Take the shortage from the children that can shrink, and from everything if that is not enough
		local shrinkable = 0
		for _, child in ipairs(line) do
			shrinkable = shrinkable + child.w - m_min(child.w, child.width or child.min or 0)
		end
		local share = shrinkable > 0 and m_min(1, -left / shrinkable) or 0
		used = gap * (#line - 1)
		for _, child in ipairs(line) do
			child.w = child.w - (child.w - m_min(child.w, child.width or child.min or 0)) * share
			used = used + child.w
		end
		if used > available then
			local scale = m_max(0, available - gap * (#line - 1)) / m_max(1, used - gap * (#line - 1))
			for _, child in ipairs(line) do
				child.w = child.w * scale
			end
		end
	end
	for _, child in ipairs(line) do
		child.w = m_floor(child.w)
	end
end

local resolve
local function resolveRow(node, inner)
	node.lines = { { } }
	local used = 0
	for _, child in ipairs(node.children) do
		local line = node.lines[#node.lines]
		local width = smallestWidth(child)
		if node.wrap and #line > 0 and used + node.gap + width > inner then
			line = { }
			node.lines[#node.lines + 1] = line
			used = 0
		end
		used = used + (#line > 0 and node.gap or 0) + width
		line[#line + 1] = child
	end
	local height = node.gap * (#node.lines - 1)
	for _, line in ipairs(node.lines) do
		placeLine(line, inner, node.gap)
		line.height = 0
		for _, child in ipairs(line) do
			resolve(child, child.w)
			line.height = m_max(line.height, child.h)
		end
		height = height + line.height
	end
	return height
end

-- Sets the width of a node and works out its height
resolve = function(node, width)
	node.w = width
	if node.measure then
		local _, height = node.measure(width)
		node.h = node.height or height
		return
	end
	local inner = m_max(0, width - node.padding * 2)
	if node.scroll then
		inner = m_max(0, inner - node.scrollBar)
	end
	local content
	if node.direction == "row" then
		content = resolveRow(node, inner)
	else
		content = node.gap * m_max(0, #node.children - 1)
		for _, child in ipairs(node.children) do
			resolve(child, m_floor(m_min(child.width or inner, child.max or m_huge, inner)))
			content = content + child.h
		end
	end
	node.contentHeight = content
	node.h = node.height or (node.scroll and node.minHeight) or m_min(content + node.padding * 2, node.maxHeight or m_huge)
end

local function place(node, x, y, height)
	node.x, node.y, node.h = x, y, height
	if not node.children then
		return
	end
	local top = y + node.padding
	if node.direction == "row" then
		-- A single line fills the height of its row, so that the children of a panel line up
		local lineHeight = #node.lines == 1 and height - node.padding * 2
		for _, line in ipairs(node.lines) do
			local left = x + node.padding
			for _, child in ipairs(line) do
				local available = lineHeight or line.height
				local childHeight = child.stretch and available or child.h
				local offset = child.centre and m_floor((available - childHeight) / 2) or 0
				place(child, left, top + offset, childHeight)
				left = left + child.w + node.gap
			end
			top = top + line.height + node.gap
		end
	else
		local left = height - node.padding * 2 - node.contentHeight
		for _, child in ipairs(node.children) do
			local childHeight = child.h
			if child.fill and not node.scroll then
				childHeight = m_max(child.minHeight or 0, childHeight + left)
			end
			place(child, x + node.padding, top, childHeight)
			top = top + childHeight + node.gap
		end
	end
end

-- The size that something wants when it isn't given one, such as a popup
---@param root table
---@param maxWidth number
---@return number width
---@return number height
function layout.fit(root, maxWidth)
	local width = m_min(naturalWidth(root), maxWidth)
	resolve(root, width)
	return width, root.h
end

---@param root table
---@param x number
---@param y number
---@param width number
---@param height number
function layout.run(root, x, y, width, height)
	resolve(root, width)
	place(root, x, y, height)
end

return layout
