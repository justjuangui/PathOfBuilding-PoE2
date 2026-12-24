-- Path of Building
--
-- Module: Shared Engine
-- The isolated engine, with one setup for all the skills in a refresh.
--
local engine = LoadModule("Next/Engine/IsolatedEngine")

engine.setup = LoadModule("Next/Engine/SharedSetup")(engine.calcs)
engine.setup.install()
engine.share = engine.setup.share

return engine
