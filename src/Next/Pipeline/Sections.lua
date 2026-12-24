-- Path of Building
--
-- Module: Pipeline Sections
-- Turns the sections of a long function into functions of their own, without copying them. Each section starts at a line that is given, usually a comment.
-- This is for parts that have not been moved yet: they can run as steps, and still follow every change to the current code.
--
local ipairs = ipairs
local s_format = string.format
local t_insert = table.insert

local function readLines(path)
	local lines = { }
	for line in io.lines(path) do
		t_insert(lines, line)
	end
	return lines
end

---@param func function
---@param starts string[] The line that each section starts with, in order. What comes before the first one runs before every section, so it
---  can only declare variables.
---@return table<string, fun(env: Env, actor: Actor, context: table)> sections By the line they start with
return function(func, starts)
	local info = debug.getinfo(func, "S")
	local path = info.source:gsub("^@", "")
	local lines = readLines(path)

	-- Locals of the file that the function uses keep their name, and are shared so that setting one works
	local names, positionsByName = { }, { }
	for index = 1, 200 do
		local name = debug.getupvalue(func, index)
		if not name then
			break
		end
		names[index] = name
		positionsByName[name] = index
	end

	-- In order, since a line can be there more than once
	local positions, number = { }, info.linedefined
	for index, start in ipairs(starts) do
		repeat
			number = number + 1
			assert(number < info.lastlinedefined, s_format("section '%s' is no longer where it was in %s", start, path))
		until lines[number] == "\t" .. start
		positions[index] = number
	end
	local first = positions[1]

	local function join(from, to)
		return table.concat(lines, "\n", from, to)
	end
	local prelude = { }
	for line = info.linedefined + 1, first - 1 do
		t_insert(prelude, (lines[line]:gsub("%-%-.*", "")))
	end

	-- Arguments after the actor
	local extra = { }
	for name in lines[info.linedefined]:match("%((.-)%)"):gmatch("[%w_]+") do
		t_insert(extra, name)
	end
	for _, name in ipairs(table.remove(extra, 1) and table.remove(extra, 1) and extra) do
		t_insert(prelude, 1, s_format("local %s = context.%s", name, name))
	end

	-- Local variables of one section that others use. They are the ones declared right in the function.
	local shared = { }
	local function getUsedNames(from, to)
		local used = { }
		for line = from, to do
			for name in lines[line]:gsub("%-%-.*", ""):gmatch("[%a_][%w_]*") do
				used[name] = true
			end
		end
		return used
	end
	for index = 1, #starts do
		local to = positions[index + 1] and positions[index + 1] - 1 or info.lastlinedefined - 1
		for line = positions[index], to do
			local declared = lines[line]:match("^\tlocal function ([%w_]+)") or not lines[line]:match("^\tlocal function") and lines[line]:match("^\tlocal ([%w_, ]+)")
			for name in (declared or ""):gmatch("[%w_]+") do
				t_insert(shared, { name = name, line = line })
			end
		end
	end

	local sections = { }
	for index, start in ipairs(starts) do
		local from = positions[index]
		local to = positions[index + 1] and positions[index + 1] - 1 or info.lastlinedefined - 1
		local before, after, used = { }, { }, getUsedNames(from, to)
		for _, variable in ipairs(shared) do
			local name = variable.name
			if used[name] and variable.line <= to then
				if variable.line < from then
					t_insert(before, s_format("local %s = context.%s", name, name))
				end
				t_insert(after, s_format("context.%s = %s", name, name))
			end
		end
		-- Everything that is added goes on the line before the section, so that errors show the right line of the file
		local code = string.rep("\n", from - 2)
			.. (#names > 0 and s_format("local %s ", table.concat(names, ", ")) or "")
			.. "return function(env, actor, context) " .. table.concat(prelude, " ") .. " " .. table.concat(before, " ") .. "\n"
			.. join(from, to) .. "\n" .. table.concat(after, " ") .. " return true end"
		local chunk, err = loadstring(code, info.source)
		assert(chunk, err)
		local section = chunk()
		for upvalue = 1, 200 do
			local name = debug.getupvalue(section, upvalue)
			if not name then
				break
			end
			debug.upvaluejoin(section, upvalue, func, positionsByName[name])
		end
		-- A section that returns early ends the whole function
		sections[start] = function(env, actor, context)
			if not context.isStopped then
				context.isStopped = not section(env, actor, context)
			end
		end
	end
	return sections
end
