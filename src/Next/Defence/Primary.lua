-- Path of Building
--
-- Module: Defence Primary
-- Armour, evasion, energy shield and ward.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Defence/Data")

local steps = { }

local function hasAllFlags(modDB, flags)
	for _, flag in ipairs(flags) do
		if not modDB:Flag(nil, flag) then
			return false
		end
	end
	return true
end

-- What an item gives of a defence, including what doubles the body armour
local function getGearBase(actor, slot, item, defence)
	local base = item:GetArmourDataValue(defence.name, actor.level)
	if base > 0 and slot == "Body Armour" then
		for _, flags in ipairs(defence.doubledBy) do
			if hasAllFlags(actor.modDB, flags) then
				base = base * 2
			end
		end
	end
	return base
end

local function forEachArmour(actor, func)
	for _, slot in ipairs(rules.armourSlots) do
		local item = actor.itemList[slot]
		if item and item.armourData then
			func(slot, item)
		end
	end
end

-- For modifiers that depend on what an item has
function steps.armourItems(env, actor)
	local output = actor.output
	forEachArmour(actor, function(slot, item)
		local onSlot = { }
		for _, defence in ipairs(rules.gearDefences) do
			local itemBase = item:GetArmourDataValue(defence.name, actor.level)
			onSlot[defence.name] = itemBase
			if itemBase > 0 then
				local total = defence.name .. "OnAllArmourItems"
				output[total] = (output[total] or 0) + itemBase
				onSlot[defence.name] = getGearBase(actor, slot, item, defence)
				output[defence.name .. "On" .. slot] = onSlot[defence.name]
			end
		end
		output["LowestOfArmourAndEvasionOn" .. slot] = m_min(onSlot.Armour, onSlot.Evasion)
	end)
end

-- Modifiers that also apply to something else
function steps.sharedIncreases(env, actor)
	local modDB, output = actor.modDB, actor.output
	for _, rule in ipairs(rules.increasesAlsoApply) do
		if modDB:Flag(nil, rule.flag) then
			local multiplier = rule.multiplier and (modDB:Max(nil, rule.multiplier) or 100) / 100
			for _, entry in ipairs(modDB:Tabulate("INC", not multiplier and { } or nil, unpack(rule.from))) do
				local mod = entry.mod
				if multiplier then
					modDB:NewMod(rule.to, "INC", m_floor(mod.value * multiplier), mod.source, mod.flags, mod.keywordFlags, unpack(calcLib.getConvertedModTags(mod, multiplier)))
				else
					modDB:NewMod(rule.to, "INC", mod.value, mod.source, mod.flags, mod.keywordFlags, unpack(mod))
				end
			end
		end
	end
	for _, rule in ipairs(rules.increasedByResistance) do
		if modDB:Flag(nil, rule.flag) then
			local entry = modDB:Tabulate("FLAG", nil, rule.flag)[1]
			if entry then
				modDB:NewMod(rule.to, "INC", output[rule.output], entry.mod.source)
			end
		end
	end
end

-- A row of the breakdown for a value that isn't scaled by the usual modifiers. inc is nil when increases never apply.
local function addSlotRow(slots, source, item, base, inc, more)
	t_insert(slots, {
		base = base,
		inc = inc and (inc ~= 0 and s_format(" x %.2f", 1 + inc / 100)),
		more = (more ~= 1) and s_format(" x %.2f", more),
		total = s_format("%.2f", base * (1 + (inc or 0) / 100) * more),
		source = source,
		item = item,
	})
end

function steps.gearDefences(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local energyShieldToWard = modDB:Flag(nil, "EnergyShieldToWard")
	local gear = { }
	for _, defence in ipairs(rules.gearDefences) do
		gear[defence.name] = 0
	end
	forEachArmour(actor, function(slot, item)
		local cfg = { slotName = slot }
		for _, defence in ipairs(rules.gearDefences) do
			local name = defence.name
			local base = getGearBase(actor, slot, item, defence)
			local hasBase = base > 0
			if hasBase and defence.partlyToWard and slot == "Body Armour" and modDB:Flag(nil, "ConvertBodyArmourArmourEvasionToWard") then
				base = base * (1 - ((modDB:Sum("BASE", nil, "BodyArmourArmourEvasionToWardPercent") or 0) / 100))
			end
			local isUsed = name ~= "EnergyShield" or energyShieldToWard or not modDB:Flag(nil, "ConvertArmourESToLife")
			if hasBase and isUsed then
				gear[name] = gear[name] + base
				if breakdown and energyShieldToWard and name == "Ward" then
					addSlotRow(breakdown.Ward.slots, slot, item, base, modDB:Sum("INC", cfg, "Ward", "Defences", "EnergyShield"), modDB:More(cfg, "Ward", "Defences"))
				elseif breakdown and energyShieldToWard and name == "EnergyShield" then
					addSlotRow(breakdown.EnergyShield.slots, slot, item, base, nil, modDB:More(cfg, "EnergyShield", "Defences"))
				elseif breakdown then
					local mods = copyTable(defence.mods)
					t_insert(mods, defence.slotMod and slot .. defence.slotMod)
					breakdown.slot(slot, nil, cfg, base, nil, unpack(mods))
				end
			end
		end
	end)
	for name, value in pairs(gear) do
		output["Gear:" .. name] = value
	end
	if not breakdown then
		return
	end

	-- What doesn't come from an item
	local ward = modDB:Sum("BASE", nil, "Ward")
	if ward > 0 and energyShieldToWard then
		addSlotRow(breakdown.Ward.slots, "Global", actor.itemList["Global"], ward, modDB:Sum("INC", nil, "Ward", "Defences", "EnergyShield"), modDB:More(nil, "Ward", "Defences"))
	elseif ward > 0 then
		breakdown.slot("Global", nil, nil, ward, nil, "Ward", "Defences")
	end
	local energyShield = modDB:Sum("BASE", nil, "EnergyShield")
	if energyShield > 0 then
		local inc = energyShieldToWard and 0 or modDB:Sum("INC", nil, "Defences", "EnergyShield")
		addSlotRow(breakdown.EnergyShield.slots, "Global", actor.itemList["Global"], energyShield, inc, modDB:More(nil, "EnergyShield", "Defences"))
	end
	for _, name in ipairs({ "Armour", "Evasion" }) do
		local base = modDB:Sum("BASE", nil, name, "ArmourAndEvasion")
		if base > 0 then
			breakdown.slot("Global", nil, nil, base, nil, name, "ArmourAndEvasion", "Defences")
		end
	end
end

-- Prepares what can be converted: the base per item, the rest of the base, and the rates
local function getConvertedResources(actor)
	local modDB = actor.modDB
	local resources = { }
	for _, rule in ipairs(rules.convertedResources) do
		local resource = {
			name = rule.name, mods = rule.mods, isDefence = rule.isDefence,
			modsInc = rule.increasedByEnergyShield and modDB:Flag(nil, rule.increasedByEnergyShield) and "EnergyShield",
			basePerSlot = { }, globalBase = 0, conversionRate = { }, totalConversion = 0,
		}
		t_insert(resources, resource)
		for _, target in ipairs(rules.convertedResources) do
			local rate = modDB:Flag(nil, rule.name .. "CannotBeConverted") and 0 or modDB:Sum("BASE", nil, rule.name .. "ConvertTo" .. target.name)
			resource.conversionRate[target.name] = m_min(rate, 100)
			resource.totalConversion = resource.totalConversion + resource.conversionRate[target.name]
		end
		-- The rates themselves are not scaled down when they add up to more than 100%. CalcDefence has code for it
		-- that never runs, because it uses ipairs on a table with names as keys. Kept until the game's behaviour is known.
		resource.totalConversion = m_min(resource.totalConversion, 100)
		for _, slot in ipairs(rules.armourSlots) do
			local item = actor.itemList[slot]
			local base = item and item.armourData and item:GetArmourDataValue(rule.name, actor.level) or 0
			if rule.name == "Ward" and slot == "Body Armour" and modDB:Flag(nil, "DoubleBodyArmourDefence") then
				base = base * 2
			end
			resource.basePerSlot[slot] = base
		end
		resource.totalBase = modDB:Sum("BASE", nil, rule.name .. "Total")
	end
	return resources
end

local function convertDefence(source, target, rate, globalBase, breakdown)
	for _, slot in ipairs(rules.armourSlots) do
		if source.basePerSlot[slot] > 0 then
			local targetBase = source.basePerSlot[slot] * rate / 100
			if target.isDefence then
				target.basePerSlot[slot] = target.basePerSlot[slot] + targetBase
			else
				target.globalBase = target.globalBase + targetBase
			end
			if breakdown then
				breakdown.slot(slot, source.name .. " to " .. target.name .. " conversion", { slotName = slot }, targetBase, nil, unpack(target.mods))
			end
			source.basePerSlot[slot] = source.basePerSlot[slot] * (100 - source.totalConversion) / 100
		end
	end
	local targetBase = globalBase * rate / 100
	target.globalBase = target.globalBase + targetBase
	target.totalBase = target.totalBase + source.convertedTotal * rate / 100
	if breakdown then
		breakdown.slot("Global", source.name .. " to " .. target.name .. " conversion", nil, targetBase, nil, unpack(target.mods))
	end
end

local function convertPool(source, target, rate, globalBase, breakdown)
	local targetBase = round(globalBase * rate / 100)
	target.globalBase = target.globalBase + targetBase
	target.totalBase = target.totalBase + round(source.convertedTotal * rate / 100)
	if breakdown then
		breakdown.slot("Conversion", source.name .. " to " .. target.name, nil, targetBase, nil, unpack(target.mods))
	end
end

function steps.convertDefences(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local resources = getConvertedResources(actor)
	for _, source in ipairs(resources) do
		local globalBase = modDB:Override(nil, unpack(source.mods)) or modDB:Sum("BASE", nil, unpack(source.mods)) + source.globalBase
		source.convertedTotal = source.totalBase
		for _, target in ipairs(resources) do
			if source ~= target then
				local rate = source.conversionRate[target.name] + modDB:Sum("BASE", nil, source.name .. "GainAs" .. target.name)
				if rate > 0 then
					(source.isDefence and convertDefence or convertPool)(source, target, rate, globalBase, breakdown)
				end
			end
		end
		if source.isDefence then
			source.globalBase = globalBase * (100 - source.totalConversion) / 100
			source.totalBase = source.convertedTotal * (100 - source.totalConversion) / 100
		end
	end

	for _, resource in ipairs(resources) do
		local name = resource.name
		output[name] = output[name] or 0
		if resource.isDefence then
			local function getScale(cfg)
				local inc, more = calcLib.mods(modDB, cfg, unpack(resource.mods))
				return inc + (resource.modsInc and modDB:Sum("INC", cfg, resource.modsInc) / 100 or 0), more
			end
			for _, slot in ipairs(rules.armourSlots) do
				local inc, more = getScale({ slotName = slot })
				output[name] = output[name] + resource.basePerSlot[slot] * inc * more
			end
			local inc, more = getScale(nil)
			output[name] = output[name] + resource.globalBase * inc * more + resource.totalBase
		else
			-- Life and mana are calculated later, from these
			modDB:NewMod("Extra" .. name, "BASE", resource.globalBase, "Conversion")
			modDB:NewMod(name .. "Total", "BASE", resource.totalBase, "Conversion")
		end
	end
end

function steps.defenceTotals(env, actor)
	local modDB, output = actor.modDB, actor.output
	output.MaximumEnergyShield = modDB:Override(nil, "EnergyShield") or m_max(round(output.EnergyShield), 0)
	output.EnergyShield = modDB:Flag(nil, "CannotHaveES") and 0 or output.MaximumEnergyShield
	output.Armour = m_max(round(output.Armour), 0)
	output.ArmourDefense = (modDB:Max(nil, "ArmourDefense") or 0) / 100
	output.RawArmourDefense = output.ArmourDefense > 0 and ((1 + output.ArmourDefense) * 100) or nil
	output.Evasion = m_max(round(output.Evasion), 0)
	for _, evade in ipairs(rules.evadeTypes) do
		local name = evade.name .. "Evasion"
		output[name] = m_max(round(output.Evasion * calcLib.mod(modDB, nil, name)), 0)
	end
	output.LowestOfArmourAndEvasion = m_min(output.Armour, output.Evasion)
	output.Ward = m_max(round(output.Ward), 0)

	-- Energy shield that can't be recovered above another defence, or above the low threshold
	local cappedByArmour, cappedByEvasion = modDB:Flag(nil, "ArmourESRecoveryCap"), modDB:Flag(nil, "EvasionESRecoveryCap")
	local isLow = env.configInput["conditionLowEnergyShield"]
	output.CappingES = cappedByArmour and output.Armour < output.EnergyShield or cappedByEvasion and output.Evasion < output.EnergyShield or isLow
	local cap = output.EnergyShield or 0
	if output.CappingES then
		cap = cappedByArmour and cappedByEvasion and m_min(output.Armour, output.Evasion) or cappedByArmour and output.Armour or cappedByEvasion and output.Evasion or cap
		cap = isLow and m_min(output.EnergyShield * data.misc.LowPoolThreshold, cap) or cap
	end
	output.EnergyShieldRecoveryCap = cap
end

return steps
