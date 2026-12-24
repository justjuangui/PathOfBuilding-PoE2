-- Path of Building
--
-- Module: Defence Resistances
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_modf = math.modf

local rules = LoadModule("Next/Defence/Data")
local isElemental = rules.isElemental

local steps = { }

-- Base values belong to the resistance they were given for, so only what was added to them is converted
local function sumWithoutBase(modDB, name)
	local sum = 0
	for _, mod in ipairs(modDB:Tabulate("BASE", nil, name)) do
		if mod.mod.source ~= "Base" then
			sum = sum + mod.value
		end
	end
	return sum
end

---@param suffix string Ending of the modifier that is converted, such as "ResistMax"
---@param conversion string Ending of the modifier with the rate, before the target
local function convertResistances(modDB, suffix, conversion, label, convertScaling)
	for _, from in ipairs(rules.resistances) do
		local base
		for _, to in ipairs(rules.resistances) do
			local rate = modDB:Sum("BASE", nil, from .. conversion .. to) / 100
			if rate ~= 0 then
				base = base or sumWithoutBase(modDB, from .. suffix)
				if base ~= 0 then
					modDB:NewMod(to .. suffix, "BASE", base * rate, from .. " To " .. to .. " " .. label)
				end
				for _, modType in ipairs(convertScaling and { "INC", "MORE" } or { }) do
					for _, mod in ipairs(modDB:Tabulate(modType, nil, from .. suffix)) do
						modDB:NewMod(to .. suffix, modType, mod.value * rate, mod.mod.source)
					end
				end
			end
		end
	end
end

local function getMaximum(modDB, elem, bonus)
	return modDB:Override(nil, elem .. "ResistMax")
		or m_min(data.misc.MaxResistCap, modDB:Sum("BASE", nil, elem .. "ResistMax", isElemental[elem] and "ElementalResistMax") + (bonus or 0))
end

function steps.convertResistances(env, actor)
	local modDB = actor.modDB
	actor.output.PhysicalResist = 0
	convertResistances(modDB, "ResistMax", "MaxResConvertTo", "Max Resistance Conversion", false)
	convertResistances(modDB, "Resist", "ResConvertTo", "Resistance Conversion", true)

	-- Melding of the Flesh
	if modDB:Flag(nil, "ElementalResistMaxIsHighestResistMax") then
		local highest, highestType = 0, ""
		for _, elem in ipairs(rules.resistances) do
			local maximum = getMaximum(modDB, elem)
			if maximum > highest and isElemental[elem] then
				highest, highestType = maximum, elem
			end
		end
		for _, elem in ipairs(rules.resistances) do
			if isElemental[elem] then
				modDB:NewMod(elem .. "ResistMax", "OVERRIDE", highest, highestType .. " Melding of the Flesh")
			end
		end
	end
end

local function getTotal(modDB, prefix, elem)
	local name, elementalName = prefix .. elem .. "Resist", isElemental[elem] and prefix .. "ElementalResist"
	local total = modDB:Override(nil, name)
	if total then
		return total
	end
	local scale = m_max(calcLib.mod(modDB, nil, name, elementalName), 0)
	local dotTotal
	if prefix == "" then
		dotTotal = modDB:Sum("BASE", { flags = ModFlag.Dot, keywordFlags = 0 }, name, elementalName) * scale
	end
	return modDB:Sum("BASE", nil, name, elementalName) * scale, dotTotal
end

local function describeResistance(min, max, total)
	return {
		"Min: " .. min .. "%",
		"Max: " .. max .. "%",
		"Total: " .. total .. "%",
	}
end

function steps.resistances(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	for _, elem in ipairs(rules.resistances) do
		local total, dotTotal = getTotal(modDB, "", elem)
		-- Fractional resistances are truncated
		total = m_modf(total)
		-- Unnatural Resilience needs FireResistTotal before FireResistMax is calculated
		output[elem .. "ResistTotal"] = total

		local bonus
		if modDB:Flag(nil, "MaxBlockChanceModsApplyMaxResist") then
			bonus = modDB:Override(nil, "BlockChanceMax") and 0 or modDB:Sum("BASE", nil, "BlockChanceMax")
		end
		local min = m_modf(data.misc.ResistFloor)
		local max = m_modf(getMaximum(modDB, elem, bonus))
		dotTotal = dotTotal and m_modf(dotTotal) or total
		local final = m_max(m_min(total, max), min)

		output[elem .. "Resist"] = final
		output[elem .. "ResistOverCap"] = m_max(0, total - max)
		output[elem .. "ResistOver75"] = m_max(0, final - 75)
		output["Missing" .. elem .. "Resist"] = m_max(0, max - final)
		output[elem .. "ResistOverTime"] = m_max(m_min(dotTotal, max), min)

		local totemMax = m_modf(modDB:Override(nil, "Totem" .. elem .. "ResistMax")
			or m_min(data.misc.MaxResistCap, modDB:Sum("BASE", nil, "Totem" .. elem .. "ResistMax", isElemental[elem] and "TotemElementalResistMax")))
		local totemTotal = m_modf((getTotal(modDB, "Totem", elem)))
		local totemFinal = m_max(m_min(totemTotal, totemMax), min)

		output["Totem" .. elem .. "Resist"] = totemFinal
		output["Totem" .. elem .. "ResistTotal"] = totemTotal
		output["Totem" .. elem .. "ResistOverCap"] = m_max(0, totemTotal - totemMax)
		output["MissingTotem" .. elem .. "Resist"] = m_max(0, totemMax - totemFinal)
		if breakdown then
			breakdown[elem .. "Resist"] = describeResistance(min, max, total)
			breakdown["Totem" .. elem .. "Resist"] = describeResistance(min, totemMax, totemTotal)
		end
	end
end

return steps
