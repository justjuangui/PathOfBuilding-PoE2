-- Path of Building
--
-- Module: EHP Damage
-- What a hit takes from each pool, and how many hits it takes to die.
--
local ipairs = ipairs
local pairs = pairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local m_huge = math.huge

local rules = LoadModule("Next/EHP/Data")
local isElemental = rules.isElemental

local damage = { }

-- How much damage life can take when part of its loss is taken later
function damage.getLifeHitPool(life, maxLife, prevented, preventedBelowHalf)
	local halfLife = maxLife * 0.5
	local aboveHalf = m_max(life - halfLife, 0)
	return aboveHalf / (1 - prevented / 100) + m_min(life, halfLife) / (1 - preventedBelowHalf / 100) / (1 - prevented / 100)
end

-- Damage reduction of a type that does not come from armour, and how much of it the enemy ignores
function damage.getReduction(actor, damageType)
	local modDB, output = actor.modDB, actor.output
	local reduction = modDB:Flag(nil, "SelfIgnoreBase" .. damageType .. "DamageReduction") and 0
		or output["Base" .. damageType .. "DamageReductionWhenHit"] or output["Base" .. damageType .. "DamageReduction"]
	local overwhelm = modDB:Flag(nil, "SelfIgnore" .. damageType .. "DamageReduction") and 0 or output[damageType .. "EnemyOverwhelm"]
	return reduction, overwhelm
end

-- What is taken from damage of one type before mitigation
---@return number total, table<string, number> taken By the type it is taken as
function damage.mitigate(calcs, actor, damageType, raw)
	local output = actor.output
	local maximum = output[damageType .. "DamageReductionMax"]
	local total, taken = 0, { }
	for takenAs, percent in pairs(actor.damageShiftTable[damageType]) do
		local flat = output[takenAs .. "takenFlat"]
		if percent > 0 or flat ~= 0 then
			local part = raw * percent / 100
			local reduction, overwhelm = damage.getReduction(actor, takenAs)
			local reduced = m_min(maximum, calcs.armourReductionF(output[takenAs .. "EffectiveAppliedArmour"], part) + reduction)
			local mult = output[takenAs .. "ResistTakenHitMulti"] * (1 - m_max(m_min(maximum, reduced - overwhelm), 0) / 100)
			local amount = round(m_max(part * mult + flat, 0) * output[takenAs .. "AfterReductionTakenHitMulti"]) * (1 - output.VaalArcticArmourMitigation)
			total = total + amount
			taken[takenAs] = (amount > 0 or percent > 0) and amount or nil
		end
	end
	return total, taken
end

-- Everything that damage is taken from, as it is before a hit
function damage.createPools(actor)
	local modDB, output = actor.modDB, actor.output
	local pools = {
		protectors = { },
		aegis = { shared = output.sharedAegis, sharedElemental = output.sharedElementalAegis },
		guard = { shared = output.sharedGuardAbsorb or 0 },
		ward = output.Ward or 0,
		energyShield = output.EnergyShieldRecoveryCap,
		mana = output.ManaUnreserved or 0,
		life = output.LifeRecoverable or 0,
		-- Damage that can be recouped, by type
		recoupable = { },
		-- Life loss that is prevented and can be lost over time
		lostLater = 0,
		lostLaterBelowHalf = 0,
		-- The same for every hit
		wardApplies = modDB:Sum("BASE", nil, "WardBypass") == 0,
		preventedBelowHalf = modDB:Sum("BASE", nil, "LifeLossBelowHalfPrevented"),
		hasEternalLife = modDB:Flag(nil, "EternalLife"),
		chaosCost = modDB:Flag(nil, "ChaosNotDoubleESDamage") and 1 or 2,
	}
	for _, protector in ipairs(rules.protectors) do
		if output[protector.life] then
			pools.protectors[protector.key] = { remaining = output[protector.life], share = output[protector.mitigation] / 100 }
		end
	end
	for _, damageType in ipairs(rules.damageTypes) do
		pools.aegis[damageType] = output[damageType .. "Aegis"]
		pools.guard[damageType] = output[damageType .. "GuardAbsorb"] or 0
	end
	return pools
end

-- Amounts under 1 are not listed
local function listed(amount)
	return amount >= 1 and amount or nil
end

-- Takes up to an amount from a pool. Returns the damage that is left.
local function drain(from, key, lost, name, remaining, amount)
	local taken = m_min(amount or remaining, from[key])
	from[key] = from[key] - taken
	lost[name] = listed(taken)
	return remaining - taken
end

local function takeBeforeEnergyShield(pools, output, damageType, remaining)
	local lost, aegis, guard = pools.lost[damageType], pools.aegis, pools.guard
	-- Each one takes a share of the damage that the ones before it leave. Pools.lua undoes that for the maximum hit, so this goes the other way.
	for index = #rules.protectors, 1, -1 do
		local key = rules.protectors[index].key
		local protector = pools.protectors[key]
		if protector and protector.remaining > 0 then
			remaining = drain(protector, "remaining", lost, key, remaining, remaining * protector.share)
		end
	end
	-- What allies take does not count as damage that you take
	pools.recoupable[damageType] = (pools.recoupable[damageType] or 0) + remaining
	if aegis[damageType] > 0 then
		remaining = drain(aegis, damageType, lost, "aegis", remaining)
	end
	if isElemental[damageType] and aegis.sharedElemental > 0 then
		remaining = drain(aegis, "sharedElemental", lost, "sharedElementalAegis", remaining)
	end
	if aegis.shared > 0 then
		remaining = drain(aegis, "shared", lost, "sharedAegis", remaining)
	end
	if guard[damageType] > 0 then
		remaining = drain(guard, damageType, lost, "guard", remaining, remaining * output[damageType .. "GuardAbsorbRate"] / 100)
	end
	if guard.shared > 0 then
		remaining = drain(guard, "shared", lost, "sharedGuard", remaining, remaining * output.sharedGuardAbsorbRate / 100)
	end
	return remaining
end

-- shieldCost: energy shield lost for each point of damage. behindShield: what mana and life can take.
local function takeFromEnergyShield(pools, lost, bypass, shieldCost, behindShield, remaining)
	if pools.energyShield <= 0 then
		return remaining
	elseif pools.hasEternalLife then
		local taken = m_min(remaining, pools.energyShield / (1 - bypass) / shieldCost)
		pools.energyShield = pools.energyShield - taken * (1 - bypass) * shieldCost
		pools.shieldLeft = m_min(pools.shieldLeft or m_huge, pools.energyShield)
		lost.energyShield = taken >= 1 and taken * (1 - bypass) * shieldCost or nil
		lost.eternalLifePrevented = taken >= 1 and taken * bypass or nil
		return remaining - taken
	elseif bypass >= 1 then
		return remaining
	end
	-- Life and mana run out before the shield if enough damage bypasses it
	local usable = bypass > 0 and m_min(behindShield / bypass * shieldCost - behindShield, pools.energyShield) or pools.energyShield
	local taken = m_min(remaining * (1 - bypass), usable / shieldCost)
	pools.shieldLeft = m_min(pools.shieldLeft or m_huge, usable - taken * shieldCost)
	pools.energyShield = pools.energyShield - taken * shieldCost
	lost.energyShield = taken >= 1 and taken * shieldCost or nil
	return remaining - taken
end

local function takeFromMana(pools, lost, share, usable, remaining)
	if share <= 0 or pools.mana <= 0 then
		pools.manaLeft = 0
		return remaining
	end
	local taken = m_min(remaining * share, usable)
	pools.manaLeft = m_min(pools.manaLeft or m_huge, usable - taken)
	pools.mana = pools.mana - taken
	lost.mana = listed(taken)
	return remaining - taken
end

-- The part of life loss that is prevented, or lost over time instead
local function preventLifeLoss(pools, output, lost, remaining)
	local halfLife = output.Life * 0.5
	local prevented, preventedBelowHalf = output.preventedLifeLoss / 100, pools.preventedBelowHalf / 100
	local aboveHalf = m_max(pools.life - halfLife, 0) / (1 - prevented)
	local canTake = aboveHalf + m_max(m_min(pools.life, halfLife), 0) / (1 - preventedBelowHalf) / (1 - prevented)
	if canTake < remaining then
		pools.overkill = pools.overkill + remaining - canTake
		remaining = canTake
	end
	if output.preventedLifeLossBelowHalf == 0 then
		local later = remaining * output.preventedLifeLoss / 100
		pools.lostLater = pools.lostLater + later
		lost.lifeLossPrevented = listed(later)
		return remaining - later
	end
	local fromAbove = m_min(remaining, aboveHalf)
	local later = fromAbove * prevented
	remaining = remaining - fromAbove
	pools.life = pools.life - fromAbove * (1 - prevented)
	lost.life = fromAbove * (1 - prevented)
	if pools.life <= halfLife then
		local laterBelow = remaining * prevented
		later = later + laterBelow
		remaining = remaining - laterBelow
		local onlyBelow = remaining * preventedBelowHalf
		pools.lostLaterBelowHalf = pools.lostLaterBelowHalf + onlyBelow
		remaining = remaining - onlyBelow
		lost.lifeLossPrevented = listed(later + onlyBelow)
	else
		lost.lifeLossPrevented = listed(later)
	end
	pools.lostLater = pools.lostLater + later
	return remaining
end

-- Up to a limit
local function takeLife(pools, lost, remaining, limit)
	local taken = m_min(remaining, limit)
	pools.life = pools.life - taken
	lost.life = (lost.life or 0) + m_max(taken, 0)
	return remaining - taken
end

-- Runic Ward takes damage when there is 1 life left
local function takeFromLife(pools, lost, remaining)
	if pools.life <= 0 then
		return remaining
	end
	remaining = takeLife(pools, lost, remaining, pools.life - 1)
	if pools.ward > 0 and pools.wardApplies then
		remaining = drain(pools, "ward", lost, "runicWard", remaining)
	end
	if remaining > 0 then
		remaining = takeLife(pools, lost, remaining, pools.life)
	end
	return remaining
end

-- Takes a hit from the pools
---@param pools table From createPools. Also gets what this hit took from each pool, what is left and the overkill damage.
---@param hit table<string, number> Damage by type
function damage.take(pools, actor, hit)
	local output = actor.output
	pools.lost = { }
	pools.overkill = 0
	-- What mana and energy shield can still take at the point where they had the least left
	pools.manaLeft, pools.shieldLeft = nil, nil
	local remaining = { }
	for _, damageType in ipairs(rules.damageTypes) do
		pools.lost[damageType] = { }
		if hit[damageType] then
			remaining[damageType] = takeBeforeEnergyShield(pools, output, damageType, hit[damageType])
		end
	end
	for index = #rules.damageTypes, 1, -1 do
		local damageType = rules.damageTypes[index]
		local left = remaining[damageType] or 0
		if left > 0 then
			local lost = pools.lost[damageType]
			local lifePool = damage.getLifeHitPool(pools.life, output.Life, output.preventedLifeLoss, pools.preventedBelowHalf)
			local manaShare = m_min(output.sharedMindOverMatter + output[damageType .. "MindOverMatter"], 100) / 100
			local manaPool = manaShare < 1 and m_min(lifePool / (1 - manaShare) - lifePool, pools.mana) or pools.mana
			local shieldCost = damageType == "Chaos" and pools.chaosCost or 1
			left = takeFromEnergyShield(pools, lost, output[damageType .. "EnergyShieldBypass"] / 100, shieldCost, manaPool + lifePool, left)
			left = takeFromMana(pools, lost, manaShare, manaPool, left)
			if output.preventedLifeLossTotal > 0 then
				left = preventLifeLoss(pools, output, lost, left)
			end
			left = takeFromLife(pools, lost, left)
			pools.overkill = pools.overkill + left
			lost.overkill = listed(left)
		end
	end
	pools.left = m_floor(damage.getLifeHitPool(pools.life, output.Life, output.preventedLifeLoss, pools.preventedBelowHalf)
		+ (pools.manaLeft or 0) + (pools.shieldLeft or 0) + (pools.wardApplies and pools.ward or 0))
	return pools
end

-- Takes hits until life runs out. To need fewer steps, it first finds out how many hits of several times the damage it takes,
-- and then takes most of the hits at once.
---@param hit table damage: by type, gain: what is recovered for each hit, by pool, isSlow: whether to take fewer hits at once
---@return number hits, table? pools What is left of the pools, unless there is no end to it
function damage.countHits(actor, hit, size, counter)
	local output = actor.output
	size, counter = size or 1, counter or { steps = 0 }
	local total = 0
	for _, damageType in ipairs(rules.damageTypes) do
		total = total + hit.damage[damageType] * size
	end
	if total == 0 then
		return m_huge
	end
	local pools = damage.createPools(actor)
	-- These only help against the first hits, so they don't count when taking several at once
	local arcticArmourHits = size == 1 and output.VaalArcticArmourLife or 0
	if size > 1 then
		pools.ward = 0
	end
	local maximums = { life = output.LifeRecoverable or 0, mana = output.ManaUnreserved or 0, energyShield = output.EnergyShieldRecoveryCap, ward = output.Ward or 0 }
	local function recover(times, limit)
		for pool, amount in pairs(hit.gain) do
			pools[pool] = m_min(pools[pool] + amount * times, limit * maximums[pool])
		end
	end

	local hits, atOnce, isEstimated = 0, 1, false
	while pools.life > 0 and counter.steps < data.misc.ehpCalcMaxIterationsToCalc do
		counter.steps = counter.steps + 1
		local mult = arcticArmourHits > 0 and 1 - output.VaalArcticArmourMitigation * m_min(arcticArmourHits / atOnce, 1) or 1
		arcticArmourHits = arcticArmourHits - atOnce
		local taken = { }
		for _, damageType in ipairs(rules.damageTypes) do
			local amount = hit.damage[damageType] * size
			taken[damageType] = amount > 0 and amount * atOnce * mult or nil
		end
		if hit.gain and atOnce * size > 1 then
			recover(atOnce * size - 1, atOnce * size)
		end
		damage.take(pools, actor, taken)
		if pools.life > 0 and total >= data.misc.ehpCalcMaxDamage then
			return m_huge
		end
		if hit.gain and pools.life > 0 then
			recover(1, 1)
		end
		atOnce = 1
		if not isEstimated and pools.life > 0 and counter.steps < data.misc.ehpCalcMaxIterationsToCalc then
			local speedUp = hit.isSlow and 4 or data.misc.ehpCalcSpeedUp
			atOnce = m_max((damage.countHits(actor, hit, size * speedUp, counter) - 1) * speedUp - 1, 1)
			if atOnce == m_huge then
				return m_huge
			end
			isEstimated = true
		end
		hits = hits + atOnce
	end

	if pools.life == 0 and size == 1 then
		hits = hits - pools.overkill / total
	end
	if pools.life >= 0 and total * hits >= data.misc.ehpCalcMaxDamage then
		return m_huge, pools
	end
	return hits == hits and m_max(hits, 0) or 0, pools
end

return damage
