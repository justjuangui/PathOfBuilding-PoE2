-- Path of Building
--
-- Module: Oracle Runner
-- Compares a candidate calculation engine with the current one. Run it from src:
--   luajit Next/Oracle/run.lua [--candidate=Modules/Calcs] [--nodes=40] [--reps=5] [build.xml ...]
--   luajit Next/Oracle/run.lua --candidate=Next/Pipeline/PipelineEngine --order=PipelineOrder.txt [build.xml ...]
--   luajit Next/Oracle/run.lua [--candidate=...] --specs=TestTriggers,TestDefence [--part=1/4] [--share=1/4]
-- Without build files it uses Scenarios.lua. With specs it uses the builds that those set up, and part splits their calculations over several runs. With share each run
-- only does some of the cases, which is faster but needs cases that don't depend on the ones before them. Exits with code 1 if any value differs.
--
local options = { candidate = "Modules/Calcs", nodes = "40", reps = "5", specs = "", part = "1/1", share = "1/1", heatmap = "", full = "", order = "" }
local files = { }
for _, argument in ipairs(arg) do
	local name, value = argument:match("^%-%-(%w+)=(.*)$")
	if name then
		assert(options[name], "unknown option: " .. argument)
		options[name] = value
	else
		table.insert(files, argument)
	end
end
arg = { }

dofile("HeadlessWrapper.lua")
assert(newBuild, "PoB failed to start")
__mainObject__.main.disableDevAutoSave = true -- developer mode saves a build by itself when another one is opened

local engine = LoadModule("Next/Engine/Instance")
local snapshot = LoadModule("Next/Oracle/Snapshot")
local compare = LoadModule("Next/Oracle/Compare")
local explain = LoadModule("Next/Oracle/Explain")
local builds = LoadModule("Next/Oracle/Builds")
local trackMutations = LoadModule("Next/Oracle/Mutations")
local edits = LoadModule("Next/Oracle/Edits")
local knownDifferences = LoadModule("Next/Oracle/KnownDifferences")

local corrections = LoadModule("Next/Oracle/Corrections")
local function loadCorrected(path)
	local instance = corrections.whileLoading(function() return engine.load(path) end)
	corrections.apply(instance)
	return instance
end
local reference = loadCorrected("Modules/Calcs")
local candidate = loadCorrected(options.candidate)
-- An order that was saved in the pipeline editor, to see what it changes in every build
if options.order ~= "" then
	local file = assert(io.open(options.order, "r"))
	local editor = LoadModule("Next/Pipeline/OrderEditor")(LoadModule("Next/Pipeline/Steps"))
	for _, id in ipairs(editor.import(file:read("*a"))) do
		print("  UNKNOWN step in the order: " .. id)
	end
	file:close()
	assert(candidate.calcs.steps, "only the pipeline engine runs in another order")
	editor.apply(candidate.calcs.steps)
	print("Order: " .. #editor.getChanges() .. " changed steps")
end
local isCurrentEngine = options.candidate == "Modules/Calcs"

-- Unallocated passives spread evenly over the tree, always the same ones for a given build
local function sampleNodes(count)
	local nodes, sample = { }, { }
	for _, node in pairs(build.spec.nodes) do
		if not node.alloc and node.modKey ~= "" then
			table.insert(nodes, node)
		end
	end
	table.sort(nodes, function(a, b) return a.id < b.id end)
	for i = 1, math.min(count, #nodes) do
		sample[i] = nodes[math.floor((i - 1) * #nodes / count) + 1]
	end
	return sample
end

-- The other kinds of change the UI compares: removing passives, emptying slots, toggling flasks and charms, and other trees
local function sampleOverrides()
	local overrides = { }
	local allocated = { }
	for _, node in pairs(build.spec.allocNodes) do
		if node.type == "Notable" or node.type == "Keystone" or node.type == "Socket" then
			table.insert(allocated, node)
		end
	end
	table.sort(allocated, function(a, b) return a.id < b.id end)
	for i = 1, math.min(5, #allocated) do
		table.insert(overrides, { name = "remove node " .. allocated[i].id, create = function() return { removeNodes = { [allocated[i]] = true } } end })
	end
	for _, slot in ipairs(build.itemsTab.orderedSlots) do
		local item = build.itemsTab.items[slot.selItemId]
		if item then
			table.insert(overrides, { name = "empty " .. slot.slotName, create = function() return { repSlotName = slot.slotName } end })
			table.insert(overrides, { name = "replace " .. slot.slotName, create = function() return { repSlotName = slot.slotName, repItem = item } end })
			if item.type == "Flask" or item.type == "Charm" then
				table.insert(overrides, { name = "toggle " .. slot.slotName, create = function()
					return item.type == "Flask" and { toggleFlask = item } or { toggleCharm = item }
				end })
			end
		end
	end
	-- Cases can add their own
	for _, override in ipairs(build.oracleOverrides or { }) do
		table.insert(overrides, override)
	end
	for index, spec in ipairs(build.treeTab.specList) do
		table.insert(overrides, { name = "tree " .. index, create = function() return { spec = spec } end })
	end
	return overrides
end

-- The same work as CalcsTab:BuildOutput, which is what every edit in the UI triggers
local function refresh(instance)
	return engine.run(instance, function()
		if instance.calcs.refresh then
			wipeGlobalCache()
			return instance.calcs.refresh(build)
		end
		local calcsTab = build.calcsTab
		local previousEnv = calcsTab.mainEnv
		wipeGlobalCache()
		local mainEnv = instance.calcs.buildOutput(build, "MAIN")
		calcsTab.mainEnv = mainEnv -- CALCS mode reads the MAIN results from here
		local calcsEnv = instance.calcs.buildOutput(build, "CALCS")
		local calculate = instance.calcs.getMiscCalculator(build)
		calcsTab.mainEnv = previousEnv
		return { main = mainEnv, calcs = calcsEnv, calculate = calculate }
	end)
end

-- What the gem list does to sort by damage: change a gem in place, and keep what the change can't affect
local reused = {
	{ name = "reused", options = { nodeAlloc = true, requirementsItems = true, requirementsGems = true } },
	{ name = "reused without EHP", options = { nodeAlloc = true, requirementsItems = true, requirementsGems = true, skipEHP = true } },
	{ name = "only full DPS", options = { nodeAlloc = true, requirementsItems = true, requirementsGems = true, skipEHP = true, fullDPSOnly = true } },
}
local gemChanges = {
	{ name = "same gem" }, { name = "level 1", field = "level", value = 1 }, { name = "off", field = "enabled", value = false }, { name = "same gem again" },
}
local function runGemChanges(instance, result, cases)
	-- An isolated engine has gems of its own
	local source = result.input and result.input.build or build
	local group = source.skillsTab.socketGroupList[source.mainSocketGroup]
	if not group or not group.gemList[1] then
		return
	end
	for index, plan in ipairs(reused) do
		local gem = group.gemList[index == 1 and 1 or #group.gemList]
		local displayGemList = group.displayGemList
		for _, change in ipairs(gemChanges) do
			local field = change.field or "level"
			local value, displayEffect, supportEffect = gem[field], gem.displayEffect, gem.supportEffect
			if change.field then
				gem[field] = change.value
			end
			gem.displayEffect = nil
			local output = engine.run(instance, function()
				return result.calculate(nil, true, plan.options)
			end)
			gem[field], gem.displayEffect, gem.supportEffect = value, displayEffect, supportEffect
			table.insert(cases, { name = plan.name .. ", " .. change.name, values = snapshot(output) })
		end
		group.displayGemList = displayGemList
	end
end

local function runCases(instance, nodes)
	local result = refresh(instance)
	local cases = {
		{ name = "MAIN", values = snapshot(result.main.player.output) },
		{ name = "MAIN enemy", values = snapshot(result.main.enemy.output) },
		{ name = "CALCS", values = snapshot(result.calcs.player.output) },
	}
	for mode, env in pairs({ MAIN = result.main, CALCS = result.calcs }) do
		for _, name in ipairs({ "player", "minion", "enemy" }) do
			local actor = env[name]
			if actor then
				table.insert(cases, { name = mode .. " breakdown " .. name, values = explain.breakdown(actor) })
				table.insert(cases, { name = mode .. " modifiers " .. name, values = explain.modifiers(actor.modDB) })
				if actor.mainSkill then
					table.insert(cases, { name = mode .. " skill modifiers " .. name, values = explain.modifiers(actor.mainSkill.skillModList, actor.mainSkill.skillCfg) })
				end
			end
		end
	end
	-- Every other skill is calculated as well, for its cost, its triggers and the tooltips
	for _, mode in ipairs({ "MAIN", "CALCS" }) do
		for uuid, cached in pairs(GlobalCache.cachedData[mode]) do
			if type(cached) == "table" and cached.Env then
				local values = snapshot(cached.Env.player.output)
				values["cached main skill"] = cached.Env.player.mainSkill.activeEffect.grantedEffect.id
				values["cached weapon set"] = cached.Env.weaponSet
				for key, value in pairs(snapshot(cached.Env.player.mainSkill.skillData)) do
					values["skillData." .. key] = value
				end
				table.insert(cases, { name = mode .. " skill " .. uuid, values = values })
			end
		end
	end
	table.sort(cases, function(a, b) return a.name < b.name end)
	for _, node in ipairs(nodes) do
		local output = engine.run(instance, function()
			return result.calculate({ addNodes = { [node] = true } })
		end)
		table.insert(cases, { name = "node " .. node.id, values = snapshot(output) })
	end
	for _, override in ipairs(sampleOverrides()) do
		local output = engine.run(instance, function()
			return result.calculate(override.create())
		end)
		table.insert(cases, { name = override.name, values = snapshot(output) })
	end
	runGemChanges(instance, result, cases)
	return cases, result
end

local function getCase(cases, name)
	for _, case in ipairs(cases) do
		if case.name == name then
			return case
		end
	end
end

local function getValue(values, key)
	return type(values[key]) == "number" and values[key] or 0
end

local usedKnown, failures, totalCompared = { }, 0, 0
local function findKnown(scenarioName, caseName, key)
	for index, known in ipairs(knownDifferences) do
		if known.scenario == scenarioName and known.case == caseName and known.key == key then
			usedKnown[index] = true
			return known
		end
	end
end

local function reportCases(label, scenarioName, expected, actual, allowKnown)
	local differenceCount = 0
	local actualByName = { }
	for _, case in ipairs(actual) do
		actualByName[case.name] = case
	end
	if #actual ~= #expected then
		differenceCount = 1
		print(string.format("    %s: %d results instead of %d", label, #actual, #expected))
	end
	for _, case in ipairs(expected) do
		local differences, compared = compare(case.values, actualByName[case.name] and actualByName[case.name].values or { })
		totalCompared = totalCompared + compared
		for _, difference in ipairs(differences) do
			if not (allowKnown and findKnown(scenarioName, case.name, difference.key)) then
				differenceCount = differenceCount + 1
				if differenceCount <= 10 then
					print(string.format("    %s: %s  %s  current=%s  candidate=%s", label, case.name, difference.key, tostring(difference.reference), tostring(difference.candidate)))
				end
			end
		end
	end
	return differenceCount
end

local function measure(reps)
	local times = { [reference] = 0, [candidate] = 0 }
	for i = 0, reps do
		-- Alternate which engine goes first. The first round only warms up the JIT compiler
		local first, second = reference, candidate
		if i % 2 == 1 then
			first, second = candidate, reference
		end
		for _, instance in ipairs({ first, second }) do
			local start = os.clock()
			refresh(instance)
			if i > 0 then
				times[instance] = times[instance] + os.clock() - start
			end
		end
	end
	return times[reference] * 1000 / reps, times[candidate] * 1000 / reps
end

local function check(name, load, expect)
	load()
	local nodes = sampleNodes(tonumber(options.nodes))
	local expected = runCases(reference, nodes)
	local invalid = 0
	for _, caseName in ipairs({ "MAIN breakdown player", "CALCS breakdown player", "CALCS modifiers player", "CALCS skill modifiers player" }) do
		if not next(getCase(expected, caseName).values) then
			invalid = invalid + 1
			print(string.format("  INVALID %s: %s is empty", name, caseName))
		end
	end
	for _, key in ipairs(expect or { }) do
		if getValue(getCase(expected, "MAIN").values, key) <= 0 then
			invalid = invalid + 1
			print(string.format("  INVALID %s: %s is not above zero", name, key))
		end
	end
	local getChanges = trackMutations(build)
	-- A setup that is used for several skills has to stay as it was
	local setups = { }
	if candidate.calcs.setup then
		candidate.calcs.setup.onStore = function(env)
			table.insert(setups, trackMutations(env, { build = true, spec = true, override = true, configInput = true, calcsInput = true, srcInstance = true, socketGroup = true, sourceGem = true, allocNodes = true, sourceNode = true, extraRadiusNodeList = true, grantedEffect = true, _grantedEffect = true, skillGrantedEffect = true }))
		end
	end
	local actual = runCases(candidate, nodes)
	local changes = getChanges()
	if candidate.calcs.setup then
		candidate.calcs.setup.onStore = nil
		for _, getSetupChanges in ipairs(setups) do
			for _, change in ipairs(getSetupChanges()) do
				-- The name of a companion or spectre and the totals of a radius jewel are only stored for tooltips. Explain.lua compares those totals.
				if not change:match("%.nameSpec$") and not change:match("%.jewelRadiusData%.") then
					table.insert(changes, "shared setup" .. change:sub(6))
				end
			end
		end
	end
	-- The current engine is known to change the build, so for that one this is only information
	local mutations = isCurrentEngine and 0 or #changes
	for i = 1, math.min(mutations, 10) do
		print("    MUTATION: " .. changes[i])
	end
	local differences = reportCases("DIFF", name, expected, actual, true)
	-- Recording must not change results either
	if candidate.calcs.record then
		local recording = engine.run(candidate, function()
			return candidate.calcs.record(candidate.calcs, build, 1)
		end)
		differences = differences + reportCases("RECORDED", name, { getCase(expected, "MAIN") }, { { name = "MAIN", values = snapshot(recording.env.player.output) } }, true)
	end
	-- The current engine must agree with itself after the candidate ran, or the comparison means nothing
	local unstable = reportCases("UNSTABLE", name, expected, runCases(reference, nodes), false)
	failures = failures + invalid + differences + unstable + mutations
	local referenceTime, candidateTime = measure(tonumber(options.reps))
	print(string.format("%-5s %-28s %2d cases  %d differences, %d build changes  refresh: current %.1f ms, candidate %.1f ms",
		(invalid + differences + unstable + mutations) == 0 and "OK" or "FAIL", name, #expected, differences + unstable, #changes, referenceTime, candidateTime))
end

-- Compares everything about the build as it is now
local function compareBuild(label, buildName, caseName)
	local cases = { }
	for index, instance in ipairs({ reference, candidate }) do
		-- Specs look at what the party tab has
		local party = build.partyTab
		local exports, input = party.buffExports, nil
		party.buffExports = { }
		local env = engine.run(instance, function()
			wipeGlobalCache()
			local result
			result, input = instance.calcs.buildOutput(build, "CALCS")
			return result
		end)
		cases[index] = { { name = caseName .. ", exports", values = explain.exports(input and input.buffExports or party.buffExports) } }
		party.buffExports = exports
		for _, name in ipairs({ "player", "minion", "enemy" }) do
			local actor = env[name]
			if actor then
				table.insert(cases[index], { name = caseName .. ", conditions of " .. name, values = explain.state(actor.modDB) })
			end
			if name == "enemy" then
				table.insert(cases[index], { name = caseName .. ", modifiers of enemy", values = explain.modifiers(actor.modDB) })
			elseif actor then
				local skill = actor.mainSkill
				table.insert(cases[index], { name = caseName .. ", output of " .. name, values = snapshot(actor.output) })
				table.insert(cases[index], { name = caseName .. ", breakdown of " .. name, values = explain.breakdown(actor) })
				table.insert(cases[index], { name = caseName .. ", modifiers of " .. name, values = explain.modifiers(actor.modDB) })
				table.insert(cases[index], { name = caseName .. ", skill modifiers of " .. name, values = explain.modifiers(skill.skillModList, skill.skillCfg) })
				table.insert(cases[index], { name = caseName .. ", skill of " .. name, values = explain.skill(skill) })
				table.insert(cases[index], { name = caseName .. ", weapons of " .. name, values = explain.weapons(actor) })
				for skillIndex, other in ipairs(actor.activeSkillList) do
					local kinds = { }
					for _, kind in ipairs({ "buffSkill", "minionBuffSkill", "debuffSkill", "totemBuffSkill", "infoMessage", "infoTrigger", "skillPartName" }) do
						kinds[kind] = other[kind]
					end
					table.insert(cases[index], { name = caseName .. ", skill " .. skillIndex .. " of " .. name, values = kinds })
				end
			end
		end
	end
	return reportCases(label, buildName, cases[1], cases[2], true)
end

-- Compares both engines with one rare modifier at a time
local function checkProbes(group)
	builds.fromScenario(group.scenario)
	local failed = 0
	for _, probe in ipairs(group.probes) do
		builds.applyProbe(group, probe)
		failed = failed + compareBuild("PROBE", group.scenario.name, probe.name)
	end
	failures = failures + failed
	print(string.format("%-5s %s: %d probes", failed == 0 and "OK" or "FAIL", group.scenario.name, #group.probes))
end

-- Compares both engines on every build that a spec calculates
local function checkSpec(name)
	local part, parts = options.part:match("^(%d+)/(%d+)$")
	local share, shares = options.share:match("^(%d+)/(%d+)$")
	local calculated, compared, failed = 0, 0, 0
	local count, failedCases = LoadModule("Next/Oracle/Specs")(name:match("/") and name or "../spec/System/" .. name .. "_spec.lua", function(caseName)
		calculated = calculated + 1
		if calculated % tonumber(parts) == tonumber(part) % tonumber(parts) then
			compared = compared + 1
			-- Specs look at what PoB has cached
			local cached = GlobalCache.cachedData
			GlobalCache.cachedData = { MAIN = { }, CALCS = { }, CALCULATOR = { } }
			failed = failed + compareBuild("SPEC", name, caseName)
			if options.full ~= "" then
				-- Also the main calculation, every other skill, and comparisons
				local expected, main = runCases(reference, { })
				local shown = explain.display(build, main.main)
				local getChanges = trackMutations(build)
				local actual, result = runCases(candidate, { })
				failed = failed + reportCases("FULL " .. caseName, name, expected, actual, true)
				failed = failed + reportCases("SHOWN " .. caseName, name, { { name = "display", values = shown } }, { { name = "display", values = explain.display(result.input and result.input.build or build, result.main) } }, true)
				for index, change in ipairs(isCurrentEngine and { } or getChanges()) do
					failed = failed + 1
					if index <= 5 then
						print("    MUTATION " .. caseName .. ": " .. change)
					end
				end
			end
			GlobalCache.cachedData = cached
		end
	end, function(index) return index % tonumber(shares) == tonumber(share) % tonumber(shares) end)
	for _, message in ipairs(failedCases) do
		print("    SPEC FAILS: " .. message:gsub("\n\t%[C%][^\n]*", ""):gsub("\n%s*", " < "):sub(1, 600))
	end
	failures = failures + failed + #failedCases
	print(string.format("%-5s %s: %d of %d calculations of %d cases", failed + #failedCases == 0 and "OK" or "FAIL", name, compared, calculated, count))
end

-- Calculates until the build stops changing. The current engine makes its changes while it calculates,
-- a candidate returns them as effects.
local function settle(instance)
	local env
	for pass = 1, 5 do
		local effectCount = 0
		engine.run(instance, function()
			wipeGlobalCache()
			if instance.calcs.refresh then
				local result = instance.calcs.refresh(build)
				local effects = instance.calcs.effects.collect(result.input)
				effectCount = #effects
				instance.calcs.effects.apply(build, effects)
				build.calcsTab.mainEnv = result.main
				build.calcsTab.mainOutput = result.main.player.output
				return
			end
			for _, mode in ipairs({ "MAIN", "CALCS" }) do
				local input
				env, input = instance.calcs.buildOutput(build, mode)
				if instance.calcs.effects then
					local effects = instance.calcs.effects.collect(input)
					effectCount = effectCount + #effects
					instance.calcs.effects.apply(build, effects)
				end
				if mode == "MAIN" then
					build.calcsTab.mainEnv = env
					build.calcsTab.mainOutput = env.player.output
				end
			end
		end)
		if instance.calcs.effects and effectCount == 0 then
			return pass
		end
	end
	return not instance.calcs.effects and 5 or nil
end

-- Makes the same edits with each engine and compares the saved build and the results
local function checkEdit(edit)
	local saved, outputs = { }, { }
	local failed = 0
	for index, instance in ipairs({ reference, candidate }) do
		builds.fromScenario(edit.scenario)
		for stepIndex, step in ipairs(edit.steps) do
			builds.applyStep(step)
			if instance == candidate and not isCurrentEngine then
				local getChanges = trackMutations(build)
				refresh(instance)
				for _, change in ipairs(getChanges()) do
					failed = failed + 1
					print(string.format("    MUTATION: step %d  %s", stepIndex, change))
				end
			end
			if not settle(instance) then
				failed = failed + 1
				print(string.format("    UNSETTLED: step %d still has effects after 5 passes", stepIndex))
			end
			saved[index] = (saved[index] or "") .. build:SaveDB("Oracle"):gsub("<PlayerStat[^>]*>", "")
			outputs[index] = outputs[index] or { }
			outputs[index][stepIndex] = { name = "step " .. stepIndex, values = snapshot(build.calcsTab.mainOutput) }
		end
	end
	if edit.expect and not saved[1]:match(edit.expect) then
		failed = failed + 1
		print("  INVALID " .. edit.name .. ": the saved build does not contain " .. edit.expect)
	end
	if saved[1] ~= saved[2] then
		failed = failed + 1
		local position = 1
		while saved[1]:byte(position) == saved[2]:byte(position) do
			position = position + 1
		end
		print("    SAVE current:   " .. saved[1]:sub(math.max(1, position - 80), position + 80):gsub("%s+", " "))
		print("    SAVE candidate: " .. saved[2]:sub(math.max(1, position - 80), position + 80):gsub("%s+", " "))
	end
	failed = failed + reportCases("DIFF", edit.name, outputs[1], outputs[2], true)
	failures = failures + failed
	print(string.format("%-5s edit: %s", failed == 0 and "OK" or "FAIL", edit.name))
end

print("Candidate: " .. options.candidate)
if options.specs ~= "" then
	for name in options.specs:gmatch("[^,]+") do
		checkSpec(name)
	end
elseif options.heatmap ~= "" then
	-- One by one, since each has over a thousand passives: the number of a scenario, or files
	local scenario = LoadModule("Next/Oracle/Scenarios")[tonumber(options.heatmap)]
	local share, shares = options.share:match("^(%d+)/(%d+)$")
	local checkHeatMap = LoadModule("Next/Oracle/HeatMap")
	if scenario then
		builds.fromScenario(scenario)
		failures = failures + checkHeatMap(reference, candidate, scenario.name, tonumber(share), tonumber(shares))
	end
	for _, path in ipairs(files) do
		builds.fromFile(path)
		failures = failures + checkHeatMap(reference, candidate, path:match("[^/\\]+$"), tonumber(share), tonumber(shares))
	end
elseif files[1] then
	for _, path in ipairs(files) do
		check(path:match("[^/\\]+$"), function() builds.fromFile(path) end)
	end
else
	for _, scenario in ipairs(LoadModule("Next/Oracle/Scenarios")) do
		check(scenario.name, function() builds.fromScenario(scenario) end, scenario.expect)
	end
	for _, edit in ipairs(edits) do
		checkEdit(edit)
	end
	for _, group in ipairs(LoadModule("Next/Oracle/Probes")) do
		checkProbes(group)
	end
	if candidate.calcs.record then
		builds.fromScenario(LoadModule("Next/Oracle/Scenarios")[3]) -- the one with a minion runs the most steps
		local problems = engine.run(candidate, function()
			return LoadModule("Next/Viewer/Check")(candidate.calcs, build)
		end)
		for i, problem in ipairs(problems) do
			failures = failures + 1
			if i <= 10 then
				print("  VIEWER: " .. problem)
			end
		end
		for _, problem in ipairs(LoadModule("Next/UI/Check")()) do
			failures = failures + 1
			print("  CONTROLS: " .. problem)
		end
		local instance
		for _, problem in ipairs(LoadModule("Next/Pipeline/EditorCheck")(function(calculate)
			if calculate then
				return engine.run(instance, calculate)
			end
			instance = loadCorrected(options.candidate)
			return instance.calcs
		end, build)) do
			failures = failures + 1
			print("  ORDER EDITOR: " .. problem)
		end
	end
	for _, problem in ipairs(LoadModule("Next/Oracle/TriggerRules")(reference.calcs)) do
		failures = failures + 1
		print("  TRIGGER RULE: " .. problem)
	end
	for _, problem in ipairs(LoadModule("Next/Oracle/BuffTypes")()) do
		failures = failures + 1
		print("  NOT MOVED: " .. problem)
	end
	if candidate.calcs.contract then
		for _, name in ipairs(LoadModule("Next/Oracle/ContractCheck")(candidate.calcs.contract.fields)) do
			failures = failures + 1
			print("  NOT IN CONTRACT: " .. name)
		end
	end
	for index, known in ipairs(knownDifferences) do
		if not usedKnown[index] then
			failures = failures + 1
			print(string.format("  STALE known difference: %s, %s, %s", known.scenario, known.case, known.key))
		end
	end
end
for _, problem in ipairs(candidate.calcs.runner and candidate.calcs.runner.problems or { }) do
	failures = failures + 1
	print("  STEP ORDER: " .. problem)
end
print(string.format("%d values compared, %d problems", totalCompared, failures))
io.stdout:flush()
os.exit(failures == 0 and 0 or 1)
