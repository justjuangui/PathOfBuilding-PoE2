-- Path of Building
--
-- Module: Oracle Compare
-- Lists every value that differs between two snapshots.
--
local m_abs = math.abs
local m_max = math.max
local t_insert = table.insert

-- Only absorbs floating point noise from adding the same terms in another order
local relativeTolerance = 1e-9

local function isSame(a, b)
	if a == b or (a ~= a and b ~= b) then
		return true
	end
	return type(a) == "number" and type(b) == "number"
		and m_abs(a - b) <= relativeTolerance * m_max(m_abs(a), m_abs(b))
end

---@param reference table<string, any>
---@param candidate table<string, any>
---@return table[] differences Sorted list of { key, reference, candidate }
---@return number compared
return function(reference, candidate)
	local differences, compared = { }, 0
	for key, value in pairs(reference) do
		compared = compared + 1
		if not isSame(value, candidate[key]) then
			t_insert(differences, { key = key, reference = value, candidate = candidate[key] })
		end
	end
	for key, value in pairs(candidate) do
		if reference[key] == nil then
			compared = compared + 1
			t_insert(differences, { key = key, candidate = value })
		end
	end
	table.sort(differences, function(a, b) return a.key < b.key end)
	return differences, compared
end
