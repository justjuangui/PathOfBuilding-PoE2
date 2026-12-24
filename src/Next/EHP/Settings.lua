-- Path of Building
--
-- Module: EHP Settings
-- What the configuration says about the enemy.
--
local rules = LoadModule("Next/EHP/Data")

local settings = { }

---@return string name, table category What hits of this kind are like
function settings.getCategory(env)
	local name = env.configInput.enemyDamageType or "Average"
	return name, rules.hitCategories[name] or rules.otherCategory
end

-- The value from the configuration, or the default shown there
---@return number value, string source
function settings.getEnemySetting(env, name)
	local value = tonumber(env.configInput[name])
	if value ~= nil then
		return value, "Config"
	end
	return tonumber(env.configPlaceholder[name]) or 0, "Default"
end

-- The configuration can count only the worst of two or four rolls
function settings.applyWorstOf(env, chance)
	local worstOf = env.configInput.EHPUnluckyWorstOf or 1
	for _ = 1, worstOf == 4 and 2 or worstOf > 1 and 1 or 0 do
		chance = chance / 100 * chance
	end
	return chance
end

return settings
