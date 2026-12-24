-- Path of Building
--
-- Module: Hit Leech
-- What a hit leeches of each resource, and how much of that is active at once.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local t_insert = table.insert

local rules = LoadModule("Next/Hit/Data")
local rolls = LoadModule("Next/Hit/LeechRolls")
local createStep = LoadModule("Next/Hit/Step")

local steps = { }

-- Leech from physical damage that is based on another type instead: adds the modifiers for physical damage as ones for that type
local function addConvertedLeech(modList, cfg, resource, damageType)
	local flag, name
	if rules.isElemental[damageType] and modList:Flag(cfg, resource .. "LeechBasedOnElementalDamage") then
		flag, name = resource .. "LeechBasedOnElementalDamage", "ElementalDamage" .. resource .. "Leech"
	elseif modList:Flag(cfg, resource .. "LeechBasedOn" .. damageType .. "Damage") then
		flag, name = resource .. "LeechBasedOn" .. damageType .. "Damage", damageType .. "Damage" .. resource .. "Leech"
	end
	if not flag then
		return
	end
	-- Also the ones that no longer apply to physical damage
	local noPhysical = "No" .. resource .. "LeechFromPhysicalDamage"
	local physicalCfg = copyTable(cfg, true)
	physicalCfg.overrideCond = { [noPhysical] = false }
	for _, entry in ipairs(modList:Tabulate("BASE", physicalCfg, "PhysicalDamage" .. resource .. "Leech")) do
		local mod = copyTable(entry.mod)
		mod.name = name
		local hasTag, index = modLib.hasTag(mod, { type = "Condition", var = noPhysical, neg = true })
		if hasTag then
			table.remove(mod, index)
		end
		if not modList:ReplaceModInternal(mod) then
			modList:AddMod(mod)
		end
	end
end

-- Percentage of the damage of a type that is leeched
local function getPercentage(modList, enemyDB, cfg, resource, damageType)
	local typeName = damageType .. "Damage" .. resource .. "Leech"
	local none = "No" .. resource .. "LeechFrom" .. damageType .. "Damage"
	if modList:Flag(cfg, "Condition:" .. none) then
		-- The modifiers have to stay, because leech based on another type uses them
		local tag = { type = "Condition", var = none, neg = true }
		for _, entry in ipairs(modList:Tabulate("BASE", cfg, typeName)) do
			if not modLib.hasTag(entry.mod, tag) then
				t_insert(entry.mod, tag)
			end
		end
		return 0
	end
	local isElemental = rules.isElemental[damageType]
	if isElemental and modList:Flag(cfg, "No" .. resource .. "LeechFromElementalDamage") then
		return 0
	end
	addConvertedLeech(modList, cfg, resource, damageType)
	return modList:Sum("BASE", cfg, "Damage" .. resource .. "Leech", typeName, isElemental and "ElementalDamage" .. resource .. "Leech" or nil) + enemyDB:Sum("BASE", cfg, "SelfDamage" .. resource .. "Leech") / 100
end

local function setPercentages(modList, enemyDB, flags, pass, damageType, canLeech)
	local output = pass.output
	for _, resource in ipairs(rules.resources) do
		local percentage = 0
		if flags.totem then
			-- Only life, for the player
			percentage = resource == "Life" and canLeech.Life and modList:Sum("BASE", pass.cfg, "DamageLifeLeechToPlayer") or 0
		elseif canLeech[resource] then
			percentage = getPercentage(modList, enemyDB, pass.cfg, resource, damageType)
		end
		output[resource .. "LeechFrom" .. damageType] = percentage
	end
	if canLeech.Life and modList:Flag(nil, "GhostReaver") then
		output["EnergyShieldLeechFrom" .. damageType] = output["EnergyShieldLeechFrom" .. damageType] + output["LifeLeechFrom" .. damageType]
		output["LifeLeechFrom" .. damageType] = 0
	end
end

-- Leech only counts up to a limit of damage, which all types share. For the lowest and the highest damage of a type, the other types have their average.
---@return table leechable, table share By "Avg", "Min" and "Max"
local function getLeechableDamage(damage, average)
	local share, leechable = { }, { }
	for _, kind in ipairs({ "Avg", "Min", "Max" }) do
		local total = kind == "Avg" and average or kind == "Min" and average - (damage.Avg - damage.Min) or average + (damage.Max - damage.Avg)
		share[kind] = (kind ~= "Min" or total > 0) and damage[kind] / total or 0
		leechable[kind] = m_min(data.misc.LeechDmgCap, total) * share[kind]
	end
	return leechable, share
end

-- Leech of one kind of hit
---@param kind { name: string, suffix: string } "Crit" or "Hit", and what the outputs of its damage have after their name
---@param parts table? For the breakdown
local function setAmounts(actor, skill, flags, hit, kind, average, parts)
	local modList, enemyDB, pass = skill.skillModList, actor.enemy.modDB, hit.pass
	local output, cfg = pass.output, pass.cfg
	local canLeech, amounts = { }, { }
	for _, resource in ipairs(rules.resources) do
		canLeech[resource] = not (flags.fakeHit or modList:Flag(cfg, "CannotLeech" .. resource) or enemyDB:Flag(nil, "CannotLeech" .. resource .. "FromSelf") or modList:Flag(cfg, "CannotGain" .. resource))
		amounts[resource] = { Avg = 0, Min = 0, Max = 0 }
	end
	for _, damageType in ipairs(rules.damageTypes) do
		if flags.hit and hit.offence.canDeal[damageType] then
			setPercentages(modList, enemyDB, flags, pass, damageType, canLeech)
			local damage = { Avg = output[damageType .. kind.name .. "Average"], Min = output[damageType .. kind.suffix .. "Min"], Max = output[damageType .. kind.suffix .. "Max"] }
			if damage.Max > 0 then
				local leechable, share = getLeechableDamage(damage, average)
				local percentages = { }
				for _, resource in ipairs(rules.resources) do
					local percentage = output[resource .. "LeechFrom" .. damageType]
					percentages[resource] = percentage
					if percentage > 0 then
						for part, amount in pairs(amounts[resource]) do
							amounts[resource][part] = amount + leechable[part] * (percentage / 100)
						end
					end
				end
				if parts then
					parts[damageType] = { leechableMin = leechable.Min, leechableMax = leechable.Max, shareMin = share.Min, shareMax = share.Max, leechPct = percentages }
				end
			end
		end
	end
	for resource, amount in pairs(amounts) do
		for part, value in pairs(amount) do
			output[resource .. "LeechAmount" .. kind.name .. part] = value
		end
	end
end

-- The range of what one hit leeches, over critical hits and other ones
local function getRange(output, resource, critChance)
	local name = resource .. "LeechAmount"
	local hitMin, hitMax, critMin, critMax = output[name .. "HitMin"], output[name .. "HitMax"], output[name .. "CritMin"], output[name .. "CritMax"]
	if critChance >= 1 or hitMax <= 0 and critMax > 0 then
		return critMin, critMax
	elseif critChance <= 0 then
		return hitMin, hitMax
	end
	return m_min(hitMin, critMin), m_max(hitMax, critMax)
end

steps.leech = createStep(function(env, actor, skill, flags, hit)
	local modList, cfg, output, breakdown = skill.skillModList, hit.pass.cfg, hit.pass.output, hit.pass.breakdown
	local parts = breakdown and { Hit = { }, Crit = { } }
	-- Critical hits first, so that the condition is off again afterwards
	for _, kind in ipairs({ { name = "Crit", suffix = "Crit" }, { name = "Hit", suffix = "" } }) do
		local isCrit = kind.name == "Crit"
		cfg.skillCond["CriticalStrike"] = isCrit
		setAmounts(actor, skill, flags, hit, kind, hit[isCrit and "crit" or "normal"].average, parts and parts[kind.name])
	end

	local critChance = (output.CritChance or 0) / 100
	-- Weapons that take turns have half of the hits each
	local hitRate = flags.bothWeaponAttack and not skill.skillData.combinesHitsWhenDualWielding and hit.hitRate / 2 or hit.hitRate
	for _, resource in ipairs(rules.resources) do
		local name = resource .. "Leech"
		output[name .. "InstantProportion"] = m_max(m_min(modList:Sum("BASE", cfg, "Instant" .. name), 100), 0) / 100
		-- At most 99% slower
		output[name .. "Duration"] = data.misc.LeechBaseDuration * (1 / m_max(calcLib.mod(modList, cfg, name .. "Rate"), 0.01))
		output[name .. "Instances"] = skill.skillData.showAverage and 1 or output[name .. "Duration"] * hitRate
		output[name .. "AmountAvg"] = critChance * output[name .. "AmountCritAvg"] + (1 - critChance) * output[name .. "AmountHitAvg"]
	end
	if modList:Flag(cfg, "ManaLeechRecoversEnergyShield") then
		output.EnergyShieldLeechInstantProportion = m_min(output.EnergyShieldLeechInstantProportion + output.ManaLeechInstantProportion, 1)
	end
	for _, resource in ipairs(rules.resources) do
		local name = resource .. "Leech"
		local isInstant = output[name .. "InstantProportion"] >= 1
		if isInstant then
			output[name .. "Duration"] = 0
			output[name .. "Instances"] = 0
		end
		local amount, instances, critPart, details = rolls.getStrongest(output, resource)
		output[name .. "ActiveInstances"] = instances
		output[name .. "CritActiveChance"] = critPart
		output[name .. "BaseEffective"] = isInstant and output[name .. "AmountAvg"] or amount
		output[name .. "BaseMin"], output[name .. "BaseMax"] = getRange(output, resource, critChance)
		if breakdown and output[name .. "BaseMax"] > 0 then
			breakdown[name .. "Base"], breakdown[name .. "BaseCrit"] = breakdown.leechBase(output, resource, rules.damageTypes, hitRate, parts, hit.crit.max, details, skill.skillData.showAverage)
		end
	end
end)

return steps
