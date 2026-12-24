-- Path of Building
--
-- Module: Ailment Step
-- What every step of the ailment calculations needs. Like the steps for the damage of a hit, they run for one weapon at a time, all of them.
--

---@class AilmentContext
---@field pass table The weapon: label, cfg, output and breakdown. For a skill without weapons the last two are those of the actor
---@field offence table What earlier steps of the offence left for this one

---@param func fun(env: Env, actor: Actor, skill: ActiveSkill, flags: table<string, boolean>, hit: AilmentContext)
---@return fun(env: Env, actor: Actor, context: AilmentContext) step
return LoadModule("Next/Hit/Step")
