-- Path of Building
--
-- Module: Hit Leech Rolls
-- Only the strongest leech of a resource is active. This is how strong that one is on average, when hits overlap.
--
local m_max = math.max

local rolls = { }

-- The highest of several rolls in a range
---@return number roll, number position In the range, from 0 to 1
local function getHighestRoll(min, max, count)
	if max <= 0 or count <= 0 then
		return 0, 0
	elseif count <= 1 then
		return (min + max) / 2, 0.5
	end
	local position = count / (count + 1)
	return min + position * (max - min), position
end

---@param range { hitMin: number, hitMax: number, critMin: number, critMax: number }
---@return number amount, number instances, number critPart, table? details For the breakdown
local function getStrongest(range, critChance, count)
	if count <= 0 then
		return 0, 0, 0
	end
	local crits = range.critMax > 0 and count * critChance or 0
	local instances = crits + (range.hitMax > 0 and count * (1 - critChance) or 0)
	if instances <= 0 then
		return 0, 0, 0
	end
	-- As long as there is a critical hit, it is the strongest one
	local critPart = 1 - (1 - crits / instances) ^ m_max(instances, 1)
	local critAmount, critPosition = getHighestRoll(range.critMin, range.critMax, crits)
	local hits = range.hitMax > 0 and instances or 0
	local hitAmount, hitPosition = getHighestRoll(range.hitMin, range.hitMax, hits)
	return critPart * critAmount + (1 - critPart) * hitAmount, instances, critPart, {
		critEffective = critAmount,
		nonCritEffective = hitAmount,
		critRollFactor = critPosition,
		nonCritRollFactor = hitPosition,
		critInstances = crits,
		nonCritRollInstances = hits,
	}
end

-- For the hits of one weapon, or of a skill without weapons
---@param output table? Nothing when the weapon doesn't attack
function rolls.getStrongest(output, resource)
	local name = resource .. "Leech"
	local duration = output and output[name .. "Duration"] or 0
	if duration <= 0 then
		return 0, 0, 0
	end
	return getStrongest({
		hitMin = output[name .. "AmountHitMin"], hitMax = output[name .. "AmountHitMax"], critMin = output[name .. "AmountCritMin"], critMax = output[name .. "AmountCritMax"],
	}, (output.CritChance or 0) / 100, output[name .. "Instances"])
end

-- For two weapons that hit at the same time, with the average range of both
function rolls.getStrongestOfBoth(main, off, resource, mainCount, offCount)
	local range = { }
	for key, part in pairs({ hitMin = "HitMin", hitMax = "HitMax", critMin = "CritMin", critMax = "CritMax" }) do
		local name = resource .. "LeechAmount" .. part
		range[key] = (main[name] + off[name]) / 2
	end
	return (getStrongest(range, ((main.CritChance or 0) + (off.CritChance or 0)) / 200, m_max(mainCount, 1) + m_max(offCount, 1)))
end

return rolls
