-- Path of Building
--
-- Module: Screens Runner
-- Checks the controls and the screens made of them, without a window. Run it from src:
--   luajit Next/Screens/run.lua [build.xml ...]
-- Without build files it uses two of the scenarios. Exits with code 1 if anything is wrong.
--
local files = arg
arg = { }

dofile("HeadlessWrapper.lua")
assert(newBuild, "PoB failed to start")
__mainObject__.main.disableDevAutoSave = true -- developer mode saves a build by itself when another one is opened

local builds = LoadModule("Next/Oracle/Builds")
local failures = 0

local function report(name, problems, compared)
	if launch.promptMsg then
		table.insert(problems, launch.promptMsg)
		launch.promptMsg = nil
	end
	failures = failures + #problems
	for index = 1, math.min(#problems, 10) do
		print("  " .. problems[index])
	end
	print(string.format("%-5s %s%s", #problems == 0 and "OK" or "FAIL", name, compared and ": " .. compared .. " checks" or ""))
end

report("controls", LoadModule("Next/UI/Check")())
if files[1] then
	for _, path in ipairs(files) do
		builds.fromFile(path)
		report("side bar with " .. path:match("[^/\\]+$"), LoadModule("Next/Screens/Check")(build))
	end
else
	for _, number in ipairs({ 3, 8 }) do -- one with a minion, and one with two weapon sets
		local scenario = LoadModule("Next/Oracle/Scenarios")[number]
		builds.fromScenario(scenario)
		report("side bar with " .. scenario.name, LoadModule("Next/Screens/Check")(build))
	end
end
print(failures .. " problems")
io.stdout:flush()
os.exit(failures == 0 and 0 or 1)
