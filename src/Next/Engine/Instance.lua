-- Path of Building
--
-- Module: Engine Instance
-- Loads an independent instance of a calculation engine next to the one PoB is using.
--
local engine = { }

-- Loads the module at path with its own copy of every Modules.Calc* module.
-- Calc modules also define a few globals (e.g. calcSkillCooldown). Those are kept per instance and
-- are only installed while that instance is running, so two engines never call each other's code.
---@param path string Module returning a table with buildOutput and getMiscCalculator
function engine.load(path)
	local savedModules, savedGlobals = { }, { }
	for name, module in pairs(package.loaded) do
		if name:match("^Modules%.Calc") then
			savedModules[name] = module
		end
	end
	for name in pairs(savedModules) do
		package.loaded[name] = nil
	end
	for name, value in pairs(_G) do
		savedGlobals[name] = value
	end

	local calcs = LoadModule(path)

	local instance = { path = path, calcs = calcs, globals = { } }
	for name, value in pairs(_G) do
		if savedGlobals[name] ~= value then
			instance.globals[name] = value
		end
	end
	for name in pairs(instance.globals) do
		_G[name] = savedGlobals[name]
	end
	for name in pairs(package.loaded) do
		if name:match("^Modules%.Calc") then
			package.loaded[name] = nil
		end
	end
	for name, module in pairs(savedModules) do
		package.loaded[name] = module
	end
	return instance
end

-- Calls func with the instance's globals installed
function engine.run(instance, func)
	local previous = { }
	for name, value in pairs(instance.globals) do
		previous[name] = _G[name]
		_G[name] = value
	end
	local ok, result = xpcall(func, debug.traceback)
	for name in pairs(instance.globals) do
		_G[name] = previous[name]
	end
	if not ok then
		error(result, 0)
	end
	return result
end

return engine
