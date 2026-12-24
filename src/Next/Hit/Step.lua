-- Path of Building
--
-- Module: Hit Step
-- What every step of the damage calculations needs. The steps run for one weapon at a time, all of them, because the modifiers that they add
-- for the first weapon also apply to the second one. Everything that isn't an attack only runs them once.
--

---@class HitContext
---@field pass table The weapon: label, source (what the base damage is from), cfg, output and breakdown. For a skill without weapons the last two are those of the actor
---@field offence table What earlier steps of the offence left for this one
---@field hitRate number? Hits per second that land

---@param func fun(env: Env, actor: Actor, skill: ActiveSkill, flags: table<string, boolean>, hit: HitContext)
---@return fun(env: Env, actor: Actor, context: HitContext) step
return function(func)
	return function(env, actor, context)
		local effect = context.activeSkill.activeEffect
		func(env, actor, context.activeSkill, (env.mode == "CALCS" and effect.statSetCalcs or effect.statSet).skillFlags, context)
	end
end
