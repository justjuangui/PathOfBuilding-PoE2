-- Path of Building
--
-- Module: Calculate Buff List
-- Buffs by name. Of the same modifier from two sources of a buff only the highest one counts.
--
local ipairs = ipairs
local type = type
local t_insert = table.insert

local buffList = { }

---@param mods Mod[]
---@param buffs table<string, ModList>
---@param name string
function buffList.merge(mods, buffs, name)
	local list = buffs[name]
	if not list then
		list = new("ModList"):ModList()
		buffs[name] = list
	end
	for _, mod in ipairs(mods) do
		local known
		for index, other in ipairs(mod.type ~= "LIST" and list or { }) do
			if modLib.compareModParams(mod, other) then
				known = index
				break
			end
		end
		if not known then
			t_insert(list, mod)
		elseif type(list[known].value) == "number" and mod.value > list[known].value then
			list[known] = mod
		end
	end
end

---@param effect number What to multiply the modifiers with
---@param ... Mod[]
---@return ModList
function buffList.scale(effect, ...)
	local result = new("ModList"):ModList()
	for index = 1, select("#", ...) do
		result:ScaleAddList((select(index, ...)), effect)
	end
	return result
end

---@return ModList
function buffList.join(...)
	return buffList.scale(1, ...)
end

return buffList
