-- Path of Building
--
-- Module: Oracle Corrections
-- Fixes for bugs of the current engine that make its results change from one start of PoB to the next, so that they can be compared.
-- They only change the engine in memory. Remove one when the current code has the fix.
--
local ipairs = ipairs
local pairs = pairs

local protectors = LoadModule("Next/EHP/Data").protectors

-- calcs.reducePoolsByDamage goes through the allies that take damage before you with pairs. EHP then depends on the order of that table in
-- memory, while the maximum hit always assumes this one.
local function orderedPairs(values)
	if type(values) ~= "table" or type(values.frostShield) ~= "table" then
		return pairs(values)
	end
	local index = #protectors + 1
	return function()
		repeat
			index = index - 1
		until index == 0 or values[protectors[index].key]
		if index > 0 then
			return protectors[index].key, values[protectors[index].key]
		end
	end
end

-- Converting what a skill has converted replaces the amount of the type it comes from. When another conversion to that type was added before,
-- it gets lost, and which one is first depends on the order of a table in memory. With this the amount that is converted is taken off instead.
-- Lines stay where they are.
local conversionFixes = {
	{ "base = amount %* %(1 %- globalTotal / 100%),", "taken = amount * globalTotal / 100," },
	{ "activeSkill%.conversionTable%[damageType%]%[fromType%] = data%.base", "activeSkill.conversionTable[damageType][fromType] = activeSkill.conversionTable[damageType][fromType] - data.taken" },
}

local corrections = { }

-- Runs func with the fix in every copy of CalcOffence that it loads
function corrections.whileLoading(func)
	local name = "Modules.CalcOffence"
	package.preload[name] = function(...)
		local file = assert(io.open("Modules/CalcOffence.lua", "rb"))
		local source = file:read("*a")
		file:close()
		local fixed, count = source, 0
		for _, fix in ipairs(conversionFixes) do
			local found
			fixed, found = fixed:gsub(fix[1], fix[2])
			count = count + found
		end
		-- The current code may have changed
		return assert(loadstring(count == #conversionFixes and fixed or source, "@Modules/CalcOffence.lua"))(...)
	end
	local result = func()
	package.preload[name] = nil
	return result
end

---@param instance table From Engine/Instance.lua
function corrections.apply(instance)
	local calcs = instance.calcs.calcs or instance.calcs
	for index = 1, 60 do
		local name, value = debug.getupvalue(calcs.reducePoolsByDamage, index)
		if not name then
			return
		elseif name == "pairs" and value == pairs then
			debug.setupvalue(calcs.reducePoolsByDamage, index, orderedPairs)
			return
		end
	end
end

return corrections
