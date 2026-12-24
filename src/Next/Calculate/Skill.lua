-- Path of Building
--
-- Module: Calculate Skill
-- What the steps before defence and offence need to know about a skill.
--
local skills = { }

---@param env Env
---@param skill ActiveSkill
---@return table<string, boolean>
function skills.getFlags(env, skill)
	local effect = skill.activeEffect
	return (env.mode == "CALCS" and effect.statSetCalcs or effect.statSet).skillFlags
end

-- "Sniper's Mark" is AffectedBySniper'sMark
---@param name string
---@return string
function skills.getAffectedBy(name)
	return "AffectedBy" .. name:gsub(" ", "")
end

return skills
