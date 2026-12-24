-- Path of Building
--
-- Module: UI Layout Check
-- Finds nodes that overlap or stick out of their container in a finished layout.
--
local s_format = string.format

local function describe(node)
	return s_format("%s (%d, %d, %d x %d)", node.control or node.scroll or node.direction or "leaf", node.x, node.y, node.w, node.h)
end

---@param root table
---@return string[] problems
return function(root)
	local problems = { }
	local function check(node)
		for index, child in ipairs(node.children or { }) do
			if child.x < node.x or child.x + child.w > node.x + node.w then
				table.insert(problems, describe(child) .. " is wider than " .. describe(node))
			end
			if not node.scroll and (child.y < node.y or child.y + child.h > node.y + node.h) then
				table.insert(problems, describe(child) .. " is taller than " .. describe(node))
			end
			for other = index + 1, #node.children do
				local sibling = node.children[other]
				if child.x < sibling.x + sibling.w and sibling.x < child.x + child.w and child.y < sibling.y + sibling.h and sibling.y < child.y + child.h then
					table.insert(problems, describe(child) .. " overlaps " .. describe(sibling))
				end
			end
			check(child)
		end
	end
	check(root)
	return problems
end
