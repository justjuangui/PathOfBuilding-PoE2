-- Path of Building
--
-- Module: Staged Engine
-- The isolated engine, with the calculation in steps and one setup for all the skills in a refresh.
--
local engine = LoadModule("Next/Engine/IsolatedEngine")

engine.setup = LoadModule("Next/Engine/SharedSetup")(engine.calcs)
LoadModule("Next/Pipeline/Moved")(engine.calcs)
-- After the steps have replaced the setup
engine.setup.install(engine.calcs.initEnv)
engine.share = engine.setup.share

return engine
