-- Path of Building
--
-- Module: Pipeline Comparison
-- Calculates a build in the order from Steps.lua and in an edited one, and lists what is different.
--
local ipairs = ipairs
local t_insert = table.insert

local snapshot = LoadModule("Next/Oracle/Snapshot")
local compare = LoadModule("Next/Oracle/Compare")

local actors = { { id = "player", label = "Player" }, { id = "minion", label = "Minion" }, { id = "enemy", label = "Enemy" } }

local function calculate(engine, build)
	wipeGlobalCache()
	local env = engine.buildOutput(build, "MAIN")
	local values = { }
	for _, actor in ipairs(actors) do
		values[actor.id] = env[actor.id] and snapshot(env[actor.id].output) or { }
	end
	return values
end

-- What the sidebar shows comes first, with the name it has there
local function getLabels(build)
	local labels = { }
	for index, stat in ipairs(build.displayStats or { }) do
		if stat.stat and stat.label and not labels[stat.stat] then
			labels[stat.stat] = { text = stat.label, index = index }
		end
	end
	return labels
end

---@class PipelineComparison
---@field message string? Why the edited order can't be calculated
---@field step table? The step that stopped with that message
---@field differences { actor: string, key: string, label: string?, before: any, after: any }[]
---@field compared number Values

---@param engine table A pipeline engine. After an error it can't be used any more.
---@param editor PipelineOrderEditor
---@param build Build
---@param default table? What this returned before, for the same build
---@return PipelineComparison
---@return table default
return function(engine, editor, build, default)
	if not default then
		editor.apply(engine.steps, true)
		default = calculate(engine, build)
	end
	editor.apply(engine.steps)
	local ok, values = pcall(calculate, engine, build)
	local comparison = { differences = { }, compared = 0 }
	if not ok then
		local frames = engine.runner.frames
		comparison.message = tostring(values):match("[^\n]+")
		comparison.step = #frames > 0 and frames[#frames].step or nil
		return comparison, default
	end
	local labels = getLabels(build)
	for _, actor in ipairs(actors) do
		local differences, compared = compare(default[actor.id], values[actor.id])
		comparison.compared = comparison.compared + compared
		for _, difference in ipairs(differences) do
			local label = actor.id == "player" and labels[difference.key]
			t_insert(comparison.differences, {
				actor = actor.label, key = difference.key, label = label and label.text, position = label and label.index or math.huge,
				before = difference.reference, after = difference.candidate,
			})
		end
	end
	for index, difference in ipairs(comparison.differences) do
		difference.index = index
	end
	table.sort(comparison.differences, function(a, b)
		if a.position ~= b.position then
			return a.position < b.position
		end
		return a.index < b.index
	end)
	return comparison, default
end
