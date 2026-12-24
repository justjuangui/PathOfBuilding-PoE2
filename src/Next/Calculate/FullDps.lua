-- Path of Building
--
-- Module: Calculate Full DPS
-- Adds up the damage of several skills. Each of them has been calculated on its own first.
-- The same as the end of calcs.calcFullDPS in the current code, apart from the calculations themselves.
--
local ipairs = ipairs
local m_min = math.min
local t_insert = table.insert

local fullDps = { }

-- What counts of every skill. best: only the strongest one counts. The others are added up, perSkill times the number of skills.
-- isHit: not part of the damage over time, and so not under its limit.
local parts = {
	{ stat = "BleedDPS", label = "Best Bleed DPS", best = true },
	{ stat = "IgniteDPS", label = "Best Ignite DPS", best = true },
	{ stat = "BurningGroundDPS", label = "Best Burning Ground DPS", best = true },
	{ stat = "PoisonDPS", label = "Best Poison DPS", best = true },
	{ stat = "GasCloudPoisonDPS", label = "Best Gas Cloud DPS", best = true },
	{ stat = "NecroticPoisonDPS", label = "Necrotic Poison DPS", perSkill = true },
	{ stat = "CausticGroundDPS", label = "Best Caustic Ground DPS", best = true },
	{ stat = "ImpaleDPS", label = "Full Impale DPS", perSkill = true, isHit = true },
	{ stat = "DecayDPS", label = "Full Decay DPS" },
}

-- Poison that doesn't stack with other poison counts apart
local poisonKinds = { { flag = "GasCloudPoison", stat = "GasCloudPoisonDPS" }, { flag = "NecroticPoison", stat = "NecroticPoisonDPS" } }

local function readActor(output, values)
	values.hit, values.dot, values.cull = output.TotalDPS, output.TotalDot, output.CullMultiplier
	for _, part in ipairs(parts) do
		values[part.stat] = output[part.stat]
	end
	for _, kind in ipairs(poisonKinds) do
		if output[kind.flag] then
			values[kind.stat], values.PoisonDPS = output.PoisonDPS, nil
			break
		end
	end
	return values
end

---@param calcs Calcs
---@param env Env After the calculation of its main skill
---@param count number
---@return table[] results One for the minion and one for you
function fullDps.read(calcs, env, count)
	local skill, minion = env.player.mainSkill, env.minion
	local name, results = calcs.getActiveSkillDisplayName(skill), { }
	local hasMinionHit = false
	if skill.minion or minion then
		local minionName = (skill.minion or minion).minionData.name
		results[1] = readActor(minion.output, { name = name, count = count, trigger = skill.infoTrigger, skillPart = minionName .. ": " .. skill.skillPartName, dotCount = 1 })
		hasMinionHit = (results[1].hit or 0) > 0
		if skill.activeEffect.grantedEffect.name == "Absolution" and env.modDB:Flag(false, "Condition:AbsolutionSkillDamageCountedOnce") then
			-- More minions don't mean more hits of the spell itself
			count, skill.infoMessage2 = 1, "Skill Damage"
		end
	end
	t_insert(results, readActor(env.player.output, {
		name = name, count = count, trigger = skill.infoTrigger, skillPart = hasMinionHit and skill.infoMessage2 or skill.skillPartName,
		dotCount = skill.activeEffect.statSet.skillFlags.DotCanStack and count or 1,
	}))
	return results
end

---@param results table[] What read returned, of all skills
---@return { SkillDPS: table[], FullDPS: number, FullDotDPS: number }
function fullDps.total(results)
	local skills, hits, overTime, dots, cull = { }, 0, 0, 0, 0
	local totals, sources = { }, { }
	for _, result in ipairs(results) do
		if (result.hit or 0) > 0 then
			t_insert(skills, { name = result.name, dps = result.hit, count = result.count, trigger = result.trigger, skillPart = result.skillPart })
			hits = hits + result.hit * result.count
		end
		for _, part in ipairs(parts) do
			local value, before = result[part.stat] or 0, totals[part.stat] or 0
			if part.best and value > before then
				totals[part.stat], sources[part.stat] = value, result.name
			elseif not part.best and value > 0 then
				totals[part.stat] = before + value * (part.perSkill and result.count or 1)
			end
		end
		if (result.dot or 0) > 0 then
			dots = dots + result.dot * result.dotCount
		end
		if (result.cull or 0) > 1 and result.cull > cull then
			cull = result.cull
		end
	end
	for _, part in ipairs(parts) do
		local value = totals[part.stat]
		if value then
			t_insert(skills, { name = part.label, dps = value, count = 1, source = sources[part.stat] })
			if part.isHit then
				hits = hits + value
			else
				overTime = overTime + value
			end
		end
	end
	if dots > 0 then
		t_insert(skills, { name = "Full DoT DPS", dps = dots, count = 1 })
		overTime = overTime + dots
	end
	overTime = m_min(overTime, data.misc.DotDpsCap)
	local all = hits + overTime
	if cull > 0 then
		local culled = all * (cull - 1)
		t_insert(skills, { name = "Full Culling DPS", dps = culled, count = 1 })
		all = all + culled
	end
	return { SkillDPS = skills, FullDPS = all, FullDotDPS = overTime }
end

return fullDps
