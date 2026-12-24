-- Path of Building
--
-- Module: Next Heat Map
-- Gets the numbers for the heat map and the power report of the tree from the recalculation of the new engine, in place of the current one.
-- Everything else about them stays as it is: which passives are tried, their score and how they are drawn.
--
local instances = LoadModule("Next/Engine/Instance")
local createRecalculation = LoadModule("Next/Engine/Recalculate")

local clock = LoadModule("Next/Engine/Clock")

local heatMap = { isOn = true }

local engine

-- The heat map measures itself, also with the current engine, so that both can be compared
---@class HeatMapStatus
---@field isNext boolean
---@field time number Seconds, without what PoB does in between
---@field isDone boolean
---@field tried number How many changes have been calculated

-- A calculator like the one from getMiscCalculator, for the stat that the heat map shows
---@param calcsTab CalcsTab
---@return function? calculate Nothing when the current engine has to do it
---@return Output? baseOutput
local function createCalculator(calcsTab)
	local stat = calcsTab.powerStat
	local options = { skipEHP = not (stat and stat.requiresEHP) }
	if stat and stat.stat == "FullDPS" then
		if not calcsTab.mainOutput.SkillDPS or not calcsTab.mainOutput.SkillDPS[1] then
			return
		end
		options.fullDPS = "only"
	end
	engine = engine or instances.load("Next/Engine/StagedEngine")
	local ownCache = { MAIN = { }, CALCS = { }, CALCULATOR = { }, CACHE = { } }
	local recalculate
	-- Without touching the results that PoB has cached
	local function run(func)
		local cachedData = GlobalCache.cachedData
		GlobalCache.cachedData = ownCache
		local ok, result = pcall(instances.run, engine, func)
		GlobalCache.cachedData = cachedData
		if not ok then
			engine = nil -- an error can leave it halfway through something
			heatMap.isOn = false
			calcsTab.powerBuildFlag = true -- again with the current engine
			error("In the recalculation of the heat map, which is off from now on: " .. tostring(result), 0)
		end
		return result
	end
	local baseOutput = run(function()
		recalculate = createRecalculation(engine.calcs, calcsTab.build, options)
		-- From the same engine, because adding the same numbers in another order can give a tiny difference, and the power report lists everything above zero
		return (recalculate())
	end)
	return function(override)
		return run(function() return (recalculate(override)) end)
	end, baseOutput
end

-- Adds the time that func takes to the status
local function measure(status, func)
	return function(...)
		local start = clock()
		local result = func(...)
		status.time, status.tried = status.time + clock() - start, status.tried + 1
		return result
	end
end

---@param class table The class of the Calcs tab
function heatMap.install(class)
	local builder, getCalculator = class.PowerBuilder, class.GetMiscCalculator
	function class:PowerBuilder()
		local status = { isNext = heatMap.isOn, time = 0, isDone = false, tried = 0 }
		heatMap.status = status
		-- The first thing that it does is to ask for the calculator
		self.GetMiscCalculator = function()
			self.GetMiscCalculator = nil
			local start = clock()
			local calculate, baseOutput
			if status.isNext then
				local ok, message
				ok, calculate, baseOutput = pcall(createCalculator, self)
				if not ok then
					message, calculate, baseOutput = calculate, nil, nil
					launch:ShowErrMsg("%s", message)
				end
				status.isNext = calculate ~= nil
			end
			if not calculate then
				calculate, baseOutput = getCalculator(self)
			end
			status.time = clock() - start
			return measure(status, calculate), baseOutput
		end
		builder(self)
		status.isDone = true
	end
end

return heatMap
