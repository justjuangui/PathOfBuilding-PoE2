-- Path of Building
--
-- Module: EHP Maximum Hit
-- The largest hit of each damage type that can be survived, and what PvP makes of the damage taken.
--
local ipairs = ipairs
local pairs = pairs
local m_min = math.min
local m_max = math.max
local m_abs = math.abs
local m_floor = math.floor
local m_sqrt = math.sqrt
local m_huge = math.huge
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/EHP/Data")
local damage = LoadModule("Next/EHP/Damage")
local breakdowns = LoadModule("Next/EHP/Breakdown")

local steps = { }

-- Damage in PvP is (D / (T * M)) ^ E * T * M, separately for elemental and other damage
function steps.pvp(env, actor)
	local output, breakdown = actor.output, actor.breakdown
	if not env.configInput.PvpScaling then
		return
	end
	local taken, time = output.totalTakenHit, output.enemySkillTime
	local mult = (env.configInput.enemyMultiplierPvpDamage or 100) / 100
	local nonElemental = { label = "non-ele", name = "portionNonElemental", exponent = data.misc.PvpNonElemental1, mult = data.misc.PvpNonElemental2,
		share = (output.PhysicalTakenHit + output.ChaosTakenHit) / taken }
	local elemental = { label = "ele", name = "portionElemental", exponent = data.misc.PvpElemental1, mult = data.misc.PvpElemental2, share = 1 - nonElemental.share }
	for _, part in ipairs({ nonElemental, elemental }) do
		part.damage = (taken / time / part.mult) ^ part.exponent * time * part.mult * part.share
	end
	output.PvPTotalTakenHit = (nonElemental.damage + elemental.damage) * mult
	if not breakdown then
		return
	end

	local hasBoth = nonElemental.share > 0 and elemental.share > 0
	local lines = {
		s_format("Pvp Formula is (D/(T*M))^E*T*%s, where D is the damage, T is the time taken,", hasBoth and "M*P" or "M"),
		s_format(" M is the multiplier%s", hasBoth and ", E is the exponent and P is the percentage of that type (ele or non ele)" or " and E is the exponent"),
	}
	local function describePart(part)
		return s_format("(%.1f / (%.2f * %.1f)) ^ %.2f * %.2f * %.1f%s = %.1f", taken, time, part.mult, part.exponent, time, part.mult,
			hasBoth and s_format(" * %.2f", part.share) or "", part.damage)
	end
	local single = elemental.share <= 0 and nonElemental or nonElemental.share <= 0 and elemental
	if hasBoth then
		t_insert(lines, s_format("(M= %.1f for ele and %.1f for non-ele)(E= %.2f for ele and %.2f for non-ele)", elemental.mult, nonElemental.mult, elemental.exponent, nonElemental.exponent))
		t_insert(lines, describePart(nonElemental))
		t_insert(lines, describePart(elemental))
		t_insert(lines, "(portionNonElemental + portionElemental)" .. (mult ~= 1 and " * PvP multiplier" or " "))
		t_insert(lines, s_format(mult ~= 1 and "(%.1f + %.1f) * %g" or "%.1f + %.1f", nonElemental.damage, elemental.damage, mult))
	elseif single then
		t_insert(lines, s_format("(M= %.1f for %s)(E= %.2f for %s)", single.mult, single.label, single.exponent, single.label))
		t_insert(lines, describePart(single))
		if mult ~= 1 then
			t_insert(lines, s_format("%.1f * %g ^8(%s * PvP multiplier)", single.damage, mult, single.name))
		end
	end
	t_insert(lines, s_format("= %.1f", output.PvPTotalTakenHit))
	breakdown.PvPTotalTakenHit = lines
end

-- The largest hit for which the part that is taken as another type can be survived. Only exact when all of the hit is taken as one type.
-- Works backwards from what the pools can take:
--		armourDR = armour / (armour + ArmourRatio * RAW * converted)
--		taken = (RAW * converted * (1 - (armourDR + flatDR - overwhelm)) * resistMult + takenFlat) * takenMult
-- With taken as the pool, that is a quadratic equation for RAW. The limits of damage reduction are applied afterwards.
---@return number hit, boolean usesArmour
local function getMaximumForPart(actor, damageType, takenAs)
	local output = actor.output
	local percent = actor.damageShiftTable[damageType][takenAs]
	local converted = percent / 100
	local flat = output[takenAs .. "takenFlat"]
	local pool = output[takenAs .. "TotalHitPool"]
	local armour = output[takenAs .. "EffectiveAppliedArmour"]
	local resistMult = output[takenAs .. "ResistTakenHitMulti"]
	local takenMult = output[takenAs .. "AfterReductionTakenHitMulti"] * (1 - output.VaalArcticArmourMitigation)
	if converted <= 0 then
		-- Only flat damage, which is the same for every hit
		return m_max(flat, 0) * takenMult >= pool and 0 or m_huge, false
	elseif armour == 0 and percent == 100 then
		local mitigation = resistMult * (1 - output[takenAs .. "DamageReduction"] / 100)
		return m_max(pool / converted / mitigation - flat, 0) / takenMult, false
	end
	local reduction, overwhelm = damage.getReduction(actor, takenAs)
	local mitigation = 1 - reduction / 100 + overwhelm / 100
	local poolBeforeResist = (pool / takenMult - flat) / (converted * resistMult)
	local a = data.misc.ArmourRatio * converted * mitigation
	local b = armour * mitigation - armour - poolBeforeResist * data.misc.ArmourRatio * converted
	local c = -poolBeforeResist * armour
	local raw = a ~= 0 and (m_sqrt(m_max(b * b - 4 * a * c, 0)) - b) / (2 * a) or m_huge
	local withoutReduction = pool / converted / resistMult / takenMult * (1 - flat * takenMult / pool)
	local withMaximum = withoutReduction / (1 - (output[damageType .. "DamageReductionMax"] - overwhelm) / 100)
	return m_floor(m_max(m_min(raw, withMaximum), withoutReduction)), true
end

-- Parts of a hit that are taken as different types share the same pools, so this looks for the hit that leaves nothing, starting from an estimate
local function refineMaximum(calcs, actor, damageType, estimate)
	local output = actor.output
	local hit, previous = estimate, nil
	for pass = 1, data.misc.maxHitSmoothingPasses do
		local _, taken = damage.mitigate(calcs, actor, damageType, hit)
		local pools = damage.take(damage.createPools(actor), actor, taken)
		local excess = pools.overkill - pools.left
		local ratio = 0
		for takenAs in pairs(taken) do
			local pool = output[takenAs .. "TotalHitPool"] or 0
			if pool > 0 then
				ratio = m_max(ratio, (excess + pool) / pool)
			end
		end
		if ratio <= 0 then
			ratio = 1
		end
		local change = 0
		if pass > 1 then
			local step = 1
			if previous ~= 0 and previous == previous then
				step = m_min(m_abs((excess - previous) / previous), 2)
			end
			change = step > 1 and -excess / step or -excess * step
		end
		previous = excess
		hit = (hit + change) / m_sqrt(ratio)
		if excess < 1 and excess > -1 then
			break
		end
	end
	return hit
end

local function describeMaximum(calcs, actor, damageType, maximum, isApproximate)
	local output = actor.output
	local enemyMult = output[damageType .. "EnemyDamageMult"]
	local result = breakdowns.createTable("Maximum hit damage breakdown", { { "type", "Type" }, { "pool", "Pool" }, { "incoming", "Incoming" }, { "multi", "Multi" }, { "taken", "Taken" } })
	local total, taken = damage.mitigate(calcs, actor, damageType, maximum * enemyMult)
	total = total == total and total or 0
	for takenAs, amount in pairs(taken) do
		local percent = actor.damageShiftTable[damageType][takenAs]
		local incoming = maximum * enemyMult * percent / 100
		amount = amount == amount and amount or 0
		taken[takenAs] = amount
		t_insert(result.rowList, {
			type = s_format("%d%% as %s", percent, takenAs),
			pool = s_format("%d", output[takenAs .. "TotalHitPool"]),
			incoming = s_format("%.0f", incoming),
			multi = s_format("x%.3f", amount / incoming),
			taken = s_format("%.0f", amount),
		})
	end
	local mult = total / maximum / enemyMult
	t_insert(result, "^8Maximum hit is calculated in reverse -")
	t_insert(result, "^8from health pools, via damage reductions, to the max hit:")
	t_insert(result, s_format("%d ^8(used pool)", total))
	if round(mult, 2) ~= 1 then
		t_insert(result, s_format("/ %.2f ^8(modifiers to damage taken)", mult))
	end
	if enemyMult ~= 1 then
		t_insert(result, s_format("/ %.2f ^8(modifiers to enemy damage)", enemyMult))
	end
	t_insert(result, s_format("= %.0f ^8maximum survivable enemy damage%s", maximum, isApproximate and " (approximate)" or ""))
	t_insert(result, "^8Such a hit would drain the following resources:")
	breakdowns.addDrainedPools(result, damage.take(damage.createPools(actor), actor, taken), output)
	return result
end

function steps.maximumHit(env, actor, context)
	local output, breakdown = actor.output, actor.breakdown
	-- The second lowest is used to compare passives, since the lowest and the average don't work well there
	local lowest, secondLowest = m_huge, m_huge
	for _, damageType in ipairs(rules.damageTypes) do
		local estimate, isApproximate = m_huge, false
		for _, takenAs in ipairs(rules.damageTypes) do
			local percent = actor.damageShiftTable[damageType][takenAs]
			if percent > 0 or output[takenAs .. "takenFlat"] ~= 0 then
				local part, usesArmour = getMaximumForPart(actor, damageType, takenAs)
				estimate = m_min(estimate, part)
				isApproximate = isApproximate or usesArmour and percent ~= 100
			end
		end
		local maximum = estimate
		if maximum ~= m_huge then
			maximum = round((isApproximate and refineMaximum(context.calcs, actor, damageType, estimate) or estimate) / output[damageType .. "EnemyDamageMult"])
		end
		output[damageType .. "MaximumHitTaken"] = maximum
		if maximum < lowest then
			lowest, secondLowest = maximum, lowest
		elseif maximum < secondLowest then
			secondLowest = maximum
		end
		if breakdown then
			breakdown[damageType .. "MaximumHitTaken"] = describeMaximum(context.calcs, actor, damageType, maximum, isApproximate)
		end
	end
	output.SecondMinimalMaximumHitTaken = secondLowest
end

return steps
