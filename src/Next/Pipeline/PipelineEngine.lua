-- Path of Building
--
-- Module: Pipeline Engine
-- The staged engine, with every calculation checked against Steps.lua and open to observers.
--
local engine = LoadModule("Next/Engine/IsolatedEngine")

engine.setup = LoadModule("Next/Engine/SharedSetup")(engine.calcs)
engine.steps = LoadModule("Next/Pipeline/Steps")
LoadModule("Next/Pipeline/Moved")(engine.calcs, engine.steps)
engine.runner = LoadModule("Next/Pipeline/Runner")(engine.calcs, engine.steps)
-- Installed after the runner, so that a setup only counts as run when it is not a copy
engine.setup.install(engine.calcs.initEnv)
engine.record = LoadModule("Next/Pipeline/Recorder")

function engine.share(func)
	engine.runner.reset()
	return engine.setup.share(func)
end

return engine
