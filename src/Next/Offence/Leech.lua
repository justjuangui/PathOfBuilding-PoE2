-- Path of Building
--
-- Module: Offence Leech
-- What the leech of all hits recovers, over time and at once.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local s_format = string.format

local rules = LoadModule("Next/Hit/Data")
local rolls = LoadModule("Next/Hit/LeechRolls")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- Both weapons in a single hit, which has one limit for the damage that can be leeched
local function combineHits(output, name, leech)
	local main, off = output.MainHand, output.OffHand
	local limit = data.misc.LeechDmgCap
	leech.instances = m_max(leech.mhInstances, leech.ohInstances)
	if main.AverageHit + off.AverageHit <= limit or main.AverageHit <= 0 or off.AverageHit <= 0 then
		leech.amount = leech.mhAmount + leech.ohAmount
		return
	end
	local mainScale, offScale, scale = main.AverageHit / m_min(limit, main.AverageHit), off.AverageHit / m_min(limit, off.AverageHit), limit / (main.AverageHit + off.AverageHit)
	leech.amount = (leech.mhAmount * mainScale + leech.ohAmount * offScale) * scale
	output[name .. "AmountAvg"] = (main[name .. "AmountAvg"] * mainScale + off[name .. "AmountAvg"] * offScale) * scale
	leech.combinedHitCapped = true
end

-- One hit with each weapon, at the same time. The strongest one counts.
local function useBothHits(output, name, leech, resource, isAverage)
	local main, off = output.MainHand, output.OffHand
	local pooled = leech.mhAmount > 0 and leech.ohAmount > 0 and rolls.getStrongestOfBoth(main, off, resource, leech.mhInstances, leech.ohInstances) or 0
	leech.amount = m_max(leech.mhAmount, leech.ohAmount, pooled)
	leech.instances = m_max(leech.mhInstances, leech.ohInstances)
	if isAverage then
		-- What is leeched at once is from both
		output[name .. "AmountAvg"] = main[name .. "AmountAvg"] + off[name .. "AmountAvg"]
	end
end

-- Weapons that take turns
local function alternate(leech, isAverage)
	if isAverage then
		-- One use is with either of them
		leech.mhInstances = leech.mhInstances * 0.5
		leech.ohInstances = leech.ohInstances * 0.5
	end
	leech.instances = leech.mhInstances + leech.ohInstances
	if leech.instances > 0 and (leech.instances < 1 or isAverage) then
		-- They don't overlap
		leech.amount = (leech.mhAmount * leech.mhInstances + leech.ohAmount * leech.ohInstances) / leech.instances
		leech.alternatingNonOverlap = true
	else
		leech.amount = m_max(leech.mhAmount, leech.ohAmount)
	end
end

-- Leech of a hit, and how much is active, from all weapons
---@return table leech
local function getLeech(actor, skill, flags, context, resource)
	local output, skillData, name = actor.output, skill.skillData, resource .. "Leech"
	local leech = { mhAmount = 0, ohAmount = 0, mhInstances = 0, ohInstances = 0, combinedHitCapped = false, alternatingNonOverlap = false }
	if not context.isAttack then
		leech.amount, leech.instances = rolls.getStrongest(output, resource)
		return leech
	end
	context.combineStat(name .. "InstantProportion", "AVERAGE")
	context.combineStat(name .. "AmountAvg", "DPS")
	context.combineStat(name .. "Duration", "OR")
	-- Leech of the first weapon can be all at once without that of the second one being so
	if flags.bothWeaponAttack and output[name .. "InstantProportion"] < 1 and output[name .. "Duration"] <= 0 then
		output[name .. "Duration"] = output.OffHand[name .. "Duration"]
	end
	leech.mhAmount, leech.mhInstances = rolls.getStrongest(output.MainHand, resource)
	leech.ohAmount, leech.ohInstances = rolls.getStrongest(output.OffHand, resource)
	if not flags.bothWeaponAttack then
		local isMain = leech.mhAmount >= leech.ohAmount
		leech.amount, leech.instances = isMain and leech.mhAmount or leech.ohAmount, isMain and leech.mhInstances or leech.ohInstances
	elseif skillData.combinesHitsWhenDualWielding then
		combineHits(output, name, leech)
	elseif skillData.doubleHitsWhenDualWielding then
		useBothHits(output, name, leech, resource, skillData.showAverage)
	else
		alternate(leech, skillData.showAverage)
	end
	return leech
end

-- Outputs of a resource, and its part of the breakdown
---@param left number Part of the leech that the enemy doesn't resist
local function setLeech(actor, skill, flags, context, resource, left, hitRate)
	local output, skillData, name = actor.output, skill.skillData, resource .. "Leech"
	local amountMod = m_max(calcLib.mod(skill.skillModList, skill.skillCfg, name .. "Amount"), 0)
	local recoveryRate = output[resource .. "RecoveryRateMod"] or 1
	local leech = getLeech(actor, skill, flags, context, resource)
	local instances, duration, instantPart, average = leech.instances, output[name .. "Duration"] or 0, output[name .. "InstantProportion"], output[name .. "AmountAvg"]
	output[name .. "Instances"] = instances

	local perHit = average * amountMod * left
	local instant = perHit * instantPart
	local instantRate = skillData.showAverage and 0 or instant * hitRate
	local scaled = leech.amount * amountMod * left
	local overTime = scaled * (1 - instantPart)
	local overTimeRate = duration > 0 and overTime / duration * recoveryRate * m_min(instances, 1) or 0
	output[name .. "AmountInstant"] = instant
	output[name .. "RateInstant"] = instantRate
	output[name .. "RateOverTime"] = overTimeRate
	output[name .. "AmountTotal"] = overTime + instant
	output[name .. "RateTotal"] = instantRate + overTimeRate
	output[name .. "AmountPerHit"] = instant + (skillData.showAverage and overTime * m_min(instances, 1) or perHit * (1 - instantPart)) * recoveryRate
	return {
		amountMod = amountMod,
		hitRawAmount = leech.amount,
		avgBasePerHit = average,
		hitOverTimeScaled = scaled,
		hitOverTimeAmount = overTime,
		hitInstantPerHit = instant,
		overTimeInstances = instances,
		isDualWield = context.isAttack and flags.bothWeaponAttack,
		combinesHits = skillData.combinesHitsWhenDualWielding,
		doubleHits = skillData.doubleHitsWhenDualWielding,
		combinedHitCapped = leech.combinedHitCapped,
		alternatingNonOverlap = leech.alternatingNonOverlap,
		mhAmount = leech.mhAmount,
		ohAmount = leech.ohAmount,
		mhAvg = context.isAttack and output.MainHand[name .. "AmountAvg"] or 0,
		ohAvg = context.isAttack and output.OffHand[name .. "AmountAvg"] or 0,
		mhInstances = leech.mhInstances,
		ohInstances = leech.ohInstances,
	}
end

-- Life leech that does nothing over time, or that is for energy shield instead
local function applySpecialRules(modList, output)
	if modList:Flag(nil, "UnaffectedByNonInstantLifeLeech") then
		output.LifeLeechRateOverTime = 0
		output.LifeLeechInstances = 0
		output.LifeLeechAmountTotal = output.LifeLeechAmountInstant
		output.LifeLeechRateTotal = output.LifeLeechRateInstant
		output.LifeLeechAmountPerHit = output.LifeLeechAmountInstant
	end
	if modList:Flag(nil, "ImmortalAmbition") then
		for _, name in ipairs({ "RateTotal", "AmountTotal", "AmountPerHit" }) do
			output["EnergyShieldLeech" .. name] = output["EnergyShieldLeech" .. name] + output["LifeLeech" .. name]
			output["LifeLeech" .. name] = 0
		end
	end
end

local function addBreakdown(env, actor, skill, resource, leech, resisted, hitRate, isLeeching)
	local output, breakdown, name = actor.output, actor.breakdown, resource .. "Leech"
	local onHit, onHitRate = output[resource .. "OnHit"] or 0, output[resource .. "OnHitRate"] or 0
	if isLeeching then
		breakdown[name .. "Duration"] = breakdown.leechDuration(resource, calcLib.mod(skill.skillModList, skill.skillCfg, name .. "Rate"))
		breakdown[name .. "Amount"] = breakdown.leechAmount(resource, leech, resisted, env.enemyLevel)
		breakdown[name] = breakdown.leechRate(resource, hitRate, leech)
	end
	if onHitRate > 0 then
		breakdown[resource .. "OnHitRate"] = {
			s_format("%.1f ^8(gain per hit)", onHit),
			s_format("x %.2f ^8(hits per second)", hitRate),
			s_format("= %.1f ^8per second", onHitRate),
		}
	end
	if isLeeching or onHitRate > 0 or onHit > 0 then
		breakdown[name .. "Gain"] = breakdown.leechGain(resource, hitRate, breakdown[name])
	end
end

steps.leech = createStep(function(env, actor, skill, flags, context)
	local output, isAverage = actor.output, skill.skillData.showAverage
	local hitRate = output.HitChance / 100 * (output.HitSpeed or output.Speed) * (output.DpsMultiplier or 1)
	local resisted = data.monsterLeechResistanceTable[env.enemyLevel] / 100
	local left = m_max((100 - resisted) / 100, 0)
	local leeches = { }
	for _, resource in ipairs(rules.resources) do
		leeches[resource] = setLeech(actor, skill, flags, context, resource, left, hitRate)
	end
	applySpecialRules(skill.skillModList, output)
	for _, resource in ipairs(rules.resources) do
		local name = resource .. "Leech"
		local isLeeching = output[name .. "RateTotal"] > 0 or output[name .. "AmountPerHit"] > 0
		flags["leech" .. (resource == "EnergyShield" and "ES" or resource)] = isLeeching
		if isAverage then
			output[name .. "GainPerHit"] = output[name .. "AmountPerHit"] + output[resource .. "OnHit"]
		else
			output[name .. "GainRate"] = output[name .. "RateTotal"] + output[resource .. "OnHitRate"]
		end
		if actor.breakdown then
			addBreakdown(env, actor, skill, resource, leeches[resource], resisted, hitRate, isLeeching)
		end
	end
end)

return steps
