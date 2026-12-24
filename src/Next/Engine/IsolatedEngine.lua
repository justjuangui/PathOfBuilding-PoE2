-- Path of Building
--
-- Module: Isolated Engine
-- Runs the current calculation code without letting it read or change anything outside the engine contract.
-- It has the same buildOutput and getMiscCalculator as Modules/Calcs, and does a whole refresh at once with refresh.
--
local calcs = LoadModule("Modules/Calcs")
local isolate = LoadModule("Next/Engine/Isolate")
local effects = LoadModule("Next/Engine/Effects")

local engine = { calcs = calcs, effects = effects, contract = LoadModule("Next/Engine/Contract") }

-- Replaced by engines that share work between calculations
function engine.share(func)
	return func()
end

-- Puts shared data back in any case, since PoB itself uses it as well
local function protect(input, func)
	local ok, message = xpcall(func, debug.traceback)
	isolate.restoreSharedData(input)
	if not ok then
		error(message, 0)
	end
end

---@param build Build
---@param mode CalcEnvMode
---@return Env env
---@return EngineInput input Pass it to effects.collect to see what the calculation wants to change
function engine.buildOutput(build, mode)
	local input = isolate.createInput(build)
	local env
	protect(input, function()
		env = engine.share(function()
			return calcs.buildOutput(input.build, mode)
		end)
	end)
	return env, input
end

local function createCalculator(input)
	local calculate, baseOutput = calcs.getMiscCalculator(input.build)
	return function(override, ...)
		local output = calculate(isolate.isolateOverride(input, override), ...)
		isolate.restoreSharedData(input)
		return output
	end, baseOutput
end

-- The calculator keeps comparing against the build as it was when this was called.
-- Changes have to be passed as an override. Editing the build's gems between calls has no effect.
---@param build Build
function engine.getMiscCalculator(build)
	local input = isolate.createInput(build)
	local calculate, baseOutput
	engine.share(function()
		calculate, baseOutput = createCalculator(input)
	end)
	isolate.restoreSharedData(input)
	return calculate, baseOutput, input
end

---@class EngineRefresh
---@field main Env
---@field calcs Env
---@field calculate function The same as the calculator from getMiscCalculator
---@field baseOutput Output
---@field input EngineInput

-- Everything that has to be calculated after an edit
---@param build Build
---@return EngineRefresh
function engine.refresh(build)
	local input = isolate.createInput(build)
	local result = { input = input }
	protect(input, function() engine.share(function()
		result.main = calcs.buildOutput(input.build, "MAIN")
		input.build.calcsTab.mainEnv = result.main -- the Calcs tab reads some of the main results
		result.calcs = calcs.buildOutput(input.build, "CALCS")
		result.calculate, result.baseOutput = createCalculator(input)
	end) end)
	return result
end

return engine
