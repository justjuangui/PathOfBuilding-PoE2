-- Path of Building
--
-- Module: Offence Costs
-- What it costs to use a skill.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local m_ceil = math.ceil
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- Reservation that is a cost instead, as for auras of totems
---@return number cost, number correction What is lost by rounding down here, for the final result to be rounded to the nearest
local function getReservationCost(skill, output, mult)
	local level = skill.activeEffect.grantedEffectLevel
	local flat = skill.skillData.manaReservationFlat or level.manaReservationFlat or 0
	local fromPercent = (output.Mana or 0) * (skill.skillData.manaReservationPercent or level.manaReservationPercent or 0) / 100
	return flat + m_floor(fromPercent), round(fromPercent * mult) - m_floor(fromPercent * mult)
end

-- The cost of the skill itself, with the multipliers of its supports
local function setBaseCost(actor, skill, cost, mult)
	local modList, cfg, name = skill.skillModList, skill.skillCfg, cost.name
	local levelCost = skill.activeEffect.grantedEffectLevel.cost
	local skillCost = modList:Override(cfg, "Base" .. name .. "CostOverride") or levelCost and levelCost[name]
	local correction = 0
	cost.base = round(skillCost and skillCost / data.costs[name].Divisor or 0, 2)
	cost.withoutMult = modList:Sum("BASE", cfg, name .. "CostNoMult")
	cost.added = 0
	if cost.isPerUse then
		cost.base = cost.base + modList:Sum("BASE", cfg, name .. "CostBase")
		cost.added = modList:Sum("BASE", cfg, name .. "Cost", "Cost")
		if name == "Mana" and skill.skillTypes[SkillType.ReservationBecomesCost] then
			local reserved
			reserved, correction = getReservationCost(skill, actor.output, mult)
			cost.base = cost.base + reserved
		end
	end
	cost.exact = cost.base * mult + cost.withoutMult + correction
	cost.final = m_floor(cost.exact)
	cost.raw = cost.isExact and cost.exact or nil
end

-- Another pool pays for all of the mana cost
local function takeManaCost(skill, cost, mana)
	cost.base = cost.base + mana.base
	cost.withoutMult = cost.withoutMult + mana.withoutMult
	cost.final = cost.final + mana.final
	if cost.isPerUse then
		local added = skill.skillModList:Sum("BASE", skill.skillCfg, mana.name .. "Cost")
		cost.added = cost.added + m_max(0, added)
		mana.added = mana.added - added
	end
	mana.base, mana.raw, mana.final, mana.withoutMult = 0, 0, 0, 0
end

-- Costs that are paid with something else, or added because of another cost
---@param shares table<string, number> Parts of other costs
local function convertCost(skill, costs, cost, shares)
	local modList, cfg = skill.skillModList, skill.skillCfg
	local mana = (cost.pool == "Life" or cost.pool == "ES") and costs[(cost.name:gsub(cost.pool, "Mana"))]
	if cost.pool == "Life" then
		if modList:Flag(cfg, "CostLifeInsteadOfMana") then
			takeManaCost(skill, cost, mana)
		elseif shares.additionalLife > 0 or shares.hybridLife > 0 then
			cost.base = mana.base
			cost.final = round(cost.exact + round(mana.final * shares.hybridLife) + m_floor(mana.base * costs.mult) * shares.additionalLife)
			if cost.isPerUse and shares.hybridLife > 0 then
				-- What is added to the mana cost is rounded on its own
				cost.added = cost.added + round(m_max(0, modList:Sum("BASE", cfg, mana.name .. "Cost")) * shares.hybridLife)
			end
		end
	elseif cost.pool == "ES" then
		if modList:Flag(cfg, "SpellCostESInsteadOfMana") and skill.skillTypes[SkillType.Spell] then
			takeManaCost(skill, cost, mana)
		elseif shares.additionalEnergyShield > 0 then
			cost.base = mana.base
			cost.final = round(cost.exact + round(mana.final * shares.additionalEnergyShield))
		end
	elseif cost.name == "Ward" then
		local fromOthers = round(costs.Mana.final * shares.wardFromMana) + round(costs.Life.final * shares.wardFromLife)
		if fromOthers > 0 then
			cost.base = cost.base + fromOthers
			cost.final = cost.final + fromOthers
		end
	elseif cost.name == "Rage" and modList:Flag(cfg, "CostRageInsteadOfSouls") then
		local soul = costs.Soul
		cost.base = soul.base
		cost.withoutMult = cost.withoutMult + soul.withoutMult
		cost.final = soul.base
		soul.base, soul.withoutMult, soul.final = 0, 0, 0
		-- CalcOffence also drops the multiplier for the costs after this one, and from the breakdown of all of them. Kept.
		costs.mult = 1
	end
end

-- Less is rounded up, and more is rounded down
local function applyMult(value, mult)
	return m_max(0, mult < 1 and m_ceil(mult * value) or mult >= 1 and m_floor(mult * value))
end

local function describeCost(skill, costs, cost, shares, mods, total)
	local percent = cost.isPercent and "%%" or ""
	local lines = { s_format("%.2f" .. percent .. " ^8(base " .. cost.text .. " cost)", cost.base) }
	local function add(isShown, format, ...)
		if isShown then
			t_insert(lines, s_format(format, ...))
		end
	end
	local lifePays = skill.skillModList:Flag(skill.skillCfg, "CostLifeInsteadOfMana")
	local fromMana = cost.pool == "Life" and shares.hybridLife + shares.additionalLife or cost.pool == "ES" and shares.additionalEnergyShield or 0
	add(costs.mult ~= 1, "x %.4f ^8(cost multiplier)", costs.mult)
	add(cost.withoutMult ~= 0, "+ %d ^8(additional %s cost)", cost.withoutMult, cost.text)
	add(fromMana ~= 0 and not lifePays, "x %.2f ^8(mana cost conversion)", fromMana)
	add(mods.inc ~= 0, "x %.2f ^8(increased/reduced %s cost)", 1 + mods.inc / 100, cost.text)
	add(mods.more ~= 1, "x %.2f ^8(more/less cost)", mods.more)
	add(mods.morePool ~= 1, "x %.2f ^8(more/less %s cost)", mods.morePool, cost.text)
	add(mods.efficiency ~= 1, "/ %.2f ^8(%s cost efficiency)", mods.efficiency, cost.text)
	add(cost.added ~= 0, "%+d ^8(total %s cost)", cost.added, cost.text)
	add(cost.pool == "Mana" and shares.hybridLife > 0, "x %.2f ^8(%d%% paid for with life)", 1 - shares.hybridLife, shares.hybridLife * 100)
	add(true, "= %" .. (cost.isPerUse and "d" or ".2f") .. percent, total)
	return lines
end

-- Applies modifiers to the cost
local function setCost(actor, skill, costs, cost, shares)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local name = cost.isPerUse and cost.name or cost.name:gsub("Minute", "Second")
	local hasCost = cost.base > 0 or cost.added > 0 or cost.withoutMult > 0 or cost.final > 0
	local typeCost = cost.pool .. "Cost"
	local mods = {
		inc = modList:Sum("INC", cfg, typeCost, not cost.isFixed and "Cost" or nil),
		morePool = modList:More(cfg, typeCost),
		more = cost.isFixed and 1 or modList:More(cfg, "Cost"),
		efficiency = calcLib.mod(modList, cfg, cost.pool .. "CostEfficiency", "CostEfficiency"),
	}
	local total
	if cost.isFixed then
		total = m_max(0, m_max(0, m_floor(cost.base + cost.withoutMult) * (1 + mods.inc / 100)) * mods.morePool)
	else
		total = applyMult(applyMult(applyMult(cost.final, 1 + mods.inc / 100), mods.morePool), mods.more)
	end
	total = m_max(0, total / mods.efficiency)
	if cost.isPerUse and not cost.isPercent then
		-- The game keeps these costs as whole numbers
		total = round(total)
	end
	total = m_max(0, total + cost.added)
	local raw = cost.raw and m_max(0, m_max(0, (1 + mods.inc / 100) * cost.raw * mods.morePool * mods.more / mods.efficiency) + cost.added)
	if cost.pool == "Mana" and shares.hybridLife > 0 then
		total = m_max(0, m_floor((1 - shares.hybridLife) * total))
		raw = raw and m_max(0, (1 - shares.hybridLife) * raw)
	end
	output[name .. "HasCost"] = hasCost
	output[name .. "Cost"] = total
	output[name .. "CostRaw"] = raw
	if actor.breakdown and hasCost then
		actor.breakdown[name .. "Cost"] = describeCost(skill, costs, cost, shares, mods, total)
	end
end

steps.costs = createStep(function(env, actor, skill, flags, context)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local costs = { order = { } }
	context.costs = costs
	for _, rule in ipairs(rules.costs) do
		local cost = setmetatable({ }, { __index = rule })
		-- For the cost per second
		cost.upfront = rule.isPerUse or false
		costs[rule.name] = cost
		t_insert(costs.order, rule.name)
	end
	if not modList:Flag(cfg, "HasNoCost") then
		-- Multipliers of supports come first, rounded down to 4 digits
		costs.mult = floor(modList:More(cfg, "SupportManaMultiplier"), 4)
		local function getShare(name)
			return modList:Sum("BASE", cfg, name) / 100
		end
		local shares = {
			additionalLife = getShare("BaseManaCostAsLifeCost"),
			additionalEnergyShield = getShare("ManaCostAsEnergyShieldCost"),
			hybridLife = m_min(getShare("HybridManaAndLifeCost_Life"), 1),
			wardFromLife = getShare("WardCostAsPercentOfLifeCost"),
			wardFromMana = getShare("WardCostAsPercentOfManaCost"),
		}
		for _, name in ipairs(costs.order) do
			setBaseCost(actor, skill, costs[name], costs.mult)
			convertCost(skill, costs, costs[name], shares)
		end
		for _, name in ipairs(costs.order) do
			setCost(actor, skill, costs, costs[name], shares)
		end
	end
	-- Energy shield that protects mana can pay for damage from costs as well
	output.ManaCostPayablePool = (output.ManaUnreserved or 0) + (actor.modDB:Flag(nil, "EnergyShieldProtectsMana") and output.EnergyShield or 0)

	-- Sacrificial Zeal adds a quarter of the mana cost as physical damage to spells
	if modList:Flag(nil, "Condition:SacrificialZeal") and output.ManaHasCost then
		modList:NewMod("PhysicalMin", "BASE", m_floor(output.ManaCost * 0.25), "Sacrificial Zeal", ModFlag.Spell)
		modList:NewMod("PhysicalMax", "BASE", m_floor(output.ManaCost * 0.25), "Sacrificial Zeal", ModFlag.Spell)
	end
end)

return steps
