-- Path of Building
--
-- Module: Offence Step
-- What every step of the offence calculations needs.
--

---@param func fun(env: Env, actor: Actor, skill: ActiveSkill, flags: table<string, boolean>, context: table)
---@return fun(env: Env, actor: Actor, context: table) step Only runs for skills that are enabled
return function(func)
	return function(env, actor, context)
		local skill = context.activeSkill
		local effect = skill.activeEffect
		local flags = (env.mode == "CALCS" and effect.statSetCalcs or effect.statSet).skillFlags
		-- Set when the skill is disabled
		if not context.isStopped then
			func(env, actor, skill, flags, context)
		end
	end
end
