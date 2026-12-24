-- Path of Building
--
-- Module: Offence Resistance
-- Resistance of the enemy.
--
local m_min = math.min
local m_max = math.max

local isElemental = { Fire = true, Cold = true, Lightning = true }

---@param cfg table? What the damage is, for modifiers that only count against some of it
---@return number resistance In percent
return function(env, actor, damageType, cfg)
	local enemyDB, name = actor.enemy.modDB, damageType .. "Resist"
	local elemental = isElemental[damageType] and "ElementalResist" or nil
	-- The configuration can raise the maximum
	local maximum = data.misc.EnemyMaxResist
	if not enemyDB:Flag(nil, "DoNotChangeMaxResFromConfig") then
		maximum = m_min(m_max(env.configInput["enemy" .. name] or maximum, maximum), data.misc.MaxResistCap)
	end
	local resistance = enemyDB:Override(cfg, name)
	if not resistance then
		local flag = "Enemy" .. name .. "EqualToYours"
		if env.modDB:Flag(nil, flag) then
			resistance = env.player.output[name]
		elseif env.partyMembers.modDB:Flag(nil, flag) then
			resistance = env.partyMembers.output[name]
		else
			resistance = enemyDB:Sum("BASE", cfg, name, elemental) * m_max(calcLib.mod(enemyDB, cfg, name, elemental), 0)
		end
	end
	return m_max(m_min(resistance, maximum), data.misc.ResistFloor)
end
