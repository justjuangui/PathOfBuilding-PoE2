-- Path of Building
--
-- Module: Oracle Mutations
-- Records every table reachable from a root and reports the fields that change afterwards.
--
local t_insert = table.insert

-- Shared game data and drawing state. Neither is part of the build that is being calculated.
local ignored = { data = true, tree = true, latestTree = true, controls = true, _parentInit = true }

---@param root table
---@param alsoIgnored? table<string, boolean>
---@return fun(): string[] getChanges Paths of the fields that were added, changed or removed since
return function(root, alsoIgnored)
	local tables = { }
	local queue, paths = { root }, { [root] = "build" }
	local position = 1
	while queue[position] do
		local source = queue[position]
		local copy = { }
		for key, value in next, source do
			copy[key] = value
			if type(value) == "table" and not ignored[key] and not (alsoIgnored and alsoIgnored[key]) and not paths[value] and value ~= data then
				paths[value] = paths[source] .. "." .. tostring(key)
				t_insert(queue, value)
			end
		end
		tables[source] = copy
		position = position + 1
	end
	return function()
		local changes = { }
		for source, copy in pairs(tables) do
			for key, value in next, source do
				if copy[key] == nil or (copy[key] ~= value and value == value) then
					t_insert(changes, paths[source] .. "." .. tostring(key))
				end
			end
			for key in pairs(copy) do
				if rawget(source, key) == nil then
					t_insert(changes, paths[source] .. "." .. tostring(key))
				end
			end
		end
		table.sort(changes)
		return changes
	end
end
