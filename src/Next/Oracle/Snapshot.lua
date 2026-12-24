-- Path of Building
--
-- Module: Oracle Snapshot
-- Flattens an output table into { ["MainHand.CritChance"] = 5, ... } so two results can be compared.
--

-- Links from a requirement to the gem or item it comes from. These are build and game data, not
-- results, and parts of them are filled in lazily.
local references = { sourceGem = true, sourceItem = true }

local function flatten(source, prefix, snapshot, ancestors, describeReference)
	ancestors[source] = true
	for key, value in pairs(source) do
		local path = prefix .. tostring(key)
		local valueType = type(value)
		if valueType == "number" or valueType == "string" or valueType == "boolean" then
			snapshot[path] = value
		elseif valueType == "table" and not references[key] and not ancestors[value] then
			local description = describeReference and describeReference(value)
			if description then
				snapshot[path] = description
			else
				flatten(value, path .. ".", snapshot, ancestors, describeReference)
			end
		end
	end
	ancestors[source] = nil
	return snapshot
end

---@param output table
---@param describeReference? fun(value: table): string? Text to use instead of the content of a table
return function(output, describeReference)
	return flatten(output, "", { }, { }, describeReference)
end
