-- Path of Building
--
-- Module: Oracle Specs
-- Runs the project's own specs without busted, for the builds that they set up. Covers what those specs use of busted and luassert.
-- This is not a replacement for the real test run, which can treat unusual cases differently.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert

local function isSame(a, b, visited)
	if rawequal(a, b) or type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	visited = type(visited) == "table" and visited or { }
	if visited[a] == b then
		return true
	end
	visited[a] = b
	for key, value in pairs(a) do
		if not isSame(value, b[key], visited) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function hasType(name)
	return function(value) return type(value) == name end
end
local checks = {
	equal = function(expected, actual) return expected == actual end,
	same = function(expected, actual) return isSame(expected, actual) end,
	near = function(expected, actual, tolerance) return actual >= expected - tolerance and actual <= expected + tolerance end,
	matches = function(pattern, text, start, isPlain) return tostring(text):find(pattern, start, isPlain) ~= nil end,
	["true"] = function(value) return value == true end,
	["false"] = function(value) return value == false end,
	["nil"] = function(value) return value == nil end,
	truthy = function(value) return value and true or false end,
	falsy = function(value) return not value end,
	error = function(func) return not pcall(func) end,
	["function"] = hasType("function"),
	table = hasType("table"),
	string = hasType("string"),
	fail = function() return false end,
}
checks.equals, checks.errors, checks["True"], checks["False"] = checks.equal, checks.error, checks["true"], checks["false"]

local ignored = { are = true, is = true, has = true, was = true }
local realAssert = assert

-- assert.are_not.equals(a, b) and so on: the words after "assert" pick the check, and "not" or "no" reverses it
local function createAssert(words)
	return setmetatable({ }, {
		__index = function(_, word)
			return createAssert(words .. "_" .. word)
		end,
		__call = function(_, ...)
			if words == "" then
				return realAssert(...)
			end
			local check, expected = nil, true
			for word in words:gmatch("[^_]+") do
				if word == "not" or word == "no" then
					expected = not expected
				elseif not ignored[word] then
					check = checks[word]
					if not check then
						error("assert." .. words:sub(2) .. " is not supported", 2)
					end
				end
			end
			if check(...) ~= expected then
				local first, second = ...
				error("assert" .. words:gsub("_", "."):gsub("^%.*", ".") .. " failed: " .. tostring(first) .. ", " .. tostring(second), 2)
			end
		end,
	})
end

-- Counts the calls of a function in a table, and replaces it when there is another one
local function replace(owner, name, replacement)
	local original, isOwn = owner[name], rawget(owner, name) ~= nil
	local spied = { calls = 0 }
	function spied:revert()
		owner[name] = isOwn and original or nil
	end
	owner[name] = function(...)
		spied.calls = spied.calls + 1
		return replacement(...)
	end
	return spied
end

---@param path string
---@param onCalculated fun(name: string) Called every time that a case has calculated the build
---@param shouldRun fun(index: number): boolean? Leaves out some cases, for a file that is split over several runs
---@return number cases, string[] failures
return function(path, onCalculated, shouldRun)
	local root = { hooks = { }, items = { } }
	local current = root
	local finally
	-- Globals that a spec sets stay in the spec
	local environment = setmetatable({
		assert = setmetatable({ spy = function(spied) return { was_not_called = function() realAssert(spied.calls == 0, "was called") end, was_called = function() realAssert(spied.calls > 0, "was not called") end } end },
			getmetatable(createAssert(""))),
		spy = { on = function(owner, name) return replace(owner, name, owner[name]) end },
		stub = function(owner, name, replacement) return replace(owner, name, replacement or function() end) end,
		finally = function(func) finally = func end,
	}, { __index = _G })
	local function addHook(name)
		return function(func)
			current.hooks[name] = current.hooks[name] or { }
			t_insert(current.hooks[name], func)
		end
	end
	for _, name in ipairs({ "setup", "teardown", "before_each", "after_each" }) do
		rawset(environment, name, addHook(name))
	end
	rawset(environment, "describe", function(name, func)
		local group = { name = name, parent = current, hooks = { }, items = { } }
		t_insert(current.items, group)
		current = group
		func()
		current = group.parent
	end)
	rawset(environment, "it", function(name, func)
		-- Without a function it is only a note
		if func then
			t_insert(current.items, { name = name, func = func })
		end
	end)
	rawset(environment, "pending", function() end)

	setfenv(realAssert(loadfile(path)), environment)()

	local count, index, failures = 0, 0, { }
	local function runHooks(group, name)
		for _, func in ipairs(group.hooks[name] or { }) do
			func()
		end
	end
	local function runEach(group, name)
		if group.parent and name == "before_each" then
			runEach(group.parent, name)
		end
		runHooks(group, name)
		if group.parent and name == "after_each" then
			runEach(group.parent, name)
		end
	end
	local running
	-- Specs can make PoB write files, such as its cache of API responses. They get back what was in them.
	local open, written = io.open, { }
	io.open = function(filePath, mode, ...)
		if mode and mode:match("[wa+]") and written[filePath] == nil then
			local file = open(filePath, "rb")
			written[filePath] = file and file:read("*a") or false
			if file then
				file:close()
			end
		end
		return open(filePath, mode, ...)
	end

	-- Each case can calculate the build more than once, with other settings
	local buildOutput = common.classes.CalcsTab.BuildOutput
	common.classes.CalcsTab.BuildOutput = function(self, ...)
		buildOutput(self, ...)
		if running and self == build.calcsTab then
			local case = running
			case.calculations = case.calculations + 1
			-- The comparison calculates as well
			running = nil
			-- PoB shows errors in a window of its own, so they would not reach the case
			local name = case.name .. " #" .. case.calculations
			local ok, err = xpcall(function() onCalculated(name) end, debug.traceback)
			if not ok then
				t_insert(failures, name .. ": " .. tostring(err))
			end
			running = case
		end
	end
	local function runGroup(group, prefix)
		runHooks(group, "setup")
		for _, item in ipairs(group.items) do
			local name = prefix .. item.name
			if item.func then
				index = index + 1
			end
			if item.func and shouldRun and not shouldRun(index) then
				-- Another run does this one
			elseif item.func then
				count = count + 1
				running = { name = name, calculations = 0 }
				local ok, err = xpcall(function()
					runEach(group, "before_each")
					item.func()
				end, function(message) return debug.traceback(message, 2) end)
				running = nil
				if finally then
					local func = finally
					finally = nil
					func()
				end
				if not ok then
					t_insert(failures, name .. ": " .. tostring(err))
				end
				runEach(group, "after_each")
			else
				runGroup(item, name .. " > ")
			end
		end
		runHooks(group, "teardown")
	end
	runGroup(root, "")
	common.classes.CalcsTab.BuildOutput = buildOutput
	io.open = open
	for filePath, content in pairs(written) do
		if content then
			local file = realAssert(open(filePath, "wb"))
			file:write(content)
			file:close()
		else
			os.remove(filePath)
		end
	end
	return count, failures
end
