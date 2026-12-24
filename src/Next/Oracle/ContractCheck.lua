-- Path of Building
--
-- Module: Oracle Contract Check
-- Finds build fields used in the calculation source that the engine contract does not list.
-- Some are only read by rare mechanics, so running builds is not enough to find them.
--
local t_insert = table.insert

local modules = { "Calcs", "CalcSetup", "CalcPerform", "CalcActiveSkill", "CalcDefence", "CalcOffence", "CalcTriggers", "CalcTools", "CalcBreakdown" }

-- Behaviours that never run the original method on the copy
local replaced = { forward = true, recordBuffExports = true, effectOnly = true }

local function readLines(path)
	local lines = { }
	for line in io.lines(path) do
		t_insert(lines, (line:gsub("%-%-.*", "")))
	end
	return lines
end

---@param fields table The contract's fields
---@return string[] missing
return function(fields)
	local missing, seen = { }, { }
	local function check(section, key, where)
		local name = section .. "." .. key
		if fields[section] and not fields[section][key] and not seen[name] then
			seen[name] = true
			t_insert(missing, name .. " (" .. where .. ")")
		end
	end
	-- Every use of build.field and build.section.field
	local function checkLine(line, where)
		for path in line:gmatch("%f[%w_]build%.([%w_.:]+)") do
			local section, key = path:match("^([%w_]+)[.:]?([%w_]*)")
			check("build", section, where)
			if key ~= "" then
				check(section, key, where)
			end
		end
	end
	for _, name in ipairs(modules) do
		local path = "Modules/" .. name .. ".lua"
		for number, line in ipairs(readLines(path)) do
			checkLine(line, path .. ":" .. number)
		end
	end
	-- The tab methods in the contract run on the copy as well
	for section, keys in pairs(fields) do
		for key, behaviour in pairs(keys) do
			local method = section ~= "build" and build[section][key]
			if type(method) == "function" and not replaced[behaviour] then
				local info = debug.getinfo(method, "S")
				local path = info.source:gsub("^@", "")
				local lines = readLines(path)
				for number = info.linedefined, info.lastlinedefined do
					checkLine(lines[number], path .. ":" .. number)
					for field in lines[number]:gmatch("%f[%w_]self[.:]([%w_]+)") do
						check(section, field, path .. ":" .. number)
					end
				end
			end
		end
	end
	table.sort(missing)
	return missing
end
