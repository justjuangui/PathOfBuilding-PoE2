-- Path of Building
--
-- Module: Setup Granted Level
-- The level of a skill that something grants: the highest one that the character can use.
--
local pairs = pairs
local m_max = math.max

---@param gemData table
---@param highest number
---@param characterLevel number
---@param modDB ModDB? To look at attributes as well
---@return number
return function(gemData, highest, characterLevel, modDB)
	local levels = gemData.grantedEffect.levels
	local function hasAttribute(level, attribute)
		return calcLib.getGemStatRequirement(level, gemData["req" .. attribute], false) <= m_max(round(calcLib.val(modDB, attribute)), 0)
	end
	for level = highest, 1, -1 do
		local required = levels[level] and levels[level].levelRequirement
		if required and required <= characterLevel and (not modDB or hasAttribute(required, "Str") and hasAttribute(required, "Dex") and hasAttribute(required, "Int")) then
			return level
		end
	end
	-- Some skills only have higher levels, such as Pinnacle of Power with only 20
	local lowest
	for level in pairs(levels) do
		if type(level) == "number" and (not lowest or level < lowest) then
			lowest = level
		end
	end
	return lowest or 1
end
