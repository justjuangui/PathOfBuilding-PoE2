-- Path of Building
--
-- Module: Calculate Charges
-- The charges that an actor has and can have.
--
local ipairs = ipairs
local m_floor = math.floor
local m_max = math.max
local m_min = math.min

local rules = LoadModule("Next/Calculate/Data").charges

local steps = { }

-- The maximum of a charge can be that of another one
local function copyMaximum(modDB, output, charge)
	local flag = "Maximum" .. charge.name .. "ChargesIsMaximum" .. charge.maximumFrom .. "Charges"
	if not modDB:Flag(nil, flag) then
		return
	end
	local source = modDB.mods[flag][1].source
	local maximum = output[charge.maximumFrom .. "ChargesMax"]
	if not modDB:HasMod("OVERRIDE", { source = source:match("[^:]+") }, charge.name .. "ChargesMax") then
		modDB:NewMod(charge.name .. "ChargesMax", "OVERRIDE", maximum, source)
	end
	return maximum
end

local function setLimits(env, modDB, output)
	for _, charge in ipairs(rules.main) do
		local name = charge.name .. "Charges"
		output[name .. "Min"] = m_max(modDB:Sum("BASE", nil, name .. "Min"), 0)
		local copied = charge.maximumFrom and copyMaximum(modDB, output, charge)
		local override = modDB:Override(nil, name .. "Max")
		local shared = charge.party and env.partyMembers.modDB:Flag(nil, charge.party) and env.partyMembers.output[name .. "Max"]
		output[name .. "Max"] = override or m_max(shared or copied or modDB:Sum("BASE", nil, name .. "Max"), 0)
		output[name .. "Duration"] = m_floor(modDB:Sum("BASE", nil, "ChargeDuration") * calcLib.mod(modDB, nil, name .. "Duration", "ChargeDuration"))
		if charge.isNeverNegative then
			output[name .. "Max"] = m_max(output[name .. "Max"], 0)
		end
	end
	for _, name in ipairs(rules.simpleLimits) do
		output[name .. "Max"] = m_max(modDB:Sum("BASE", nil, name .. "Max"), 0)
	end
	for _, charge in ipairs(rules.main) do
		local name, other = charge.name .. "Charges", charge.replacedBy .. "Charges"
		local isAlwaysMaximum = modDB:Flag(nil, "Minimum" .. name .. "IsMaximum" .. name)
		if isAlwaysMaximum then
			output[name .. "Min"] = output[name .. "Max"]
		end
		output[other .. "Min"] = modDB:Flag(nil, "Minimum" .. name .. "EqualsMinimum" .. other) and m_max(output[name .. "Min"], 0) or 0
		output[other .. "Max"] = modDB:Flag(nil, "Maximum" .. name .. "EqualsMaximum" .. other) and m_max(output[name .. "Max"], 0) or 0
	end
end

local function setMainCharges(actor, modDB, output)
	for _, charge in ipairs(rules.main) do
		local name, other = charge.name .. "Charges", charge.replacedBy .. "Charges"
		local function atLeastMinimum(count, kind)
			return m_max(count, m_min(output[kind .. "Max"], output[kind .. "Min"]))
		end
		local count = modDB:Flag(nil, "Condition:Use" .. name) and (modDB:Override(nil, name) or output[name .. "Max"]) or 0
		if modDB:Flag(nil, name .. "ConvertTo" .. other) then
			-- The configuration only has the charge that it replaces
			output[other], output[name] = atLeastMinimum(count, other), 0
		else
			output[other], output[name] = 0, atLeastMinimum(count, name)
		end
		local removable = m_max(output[name] - output[name .. "Min"], 0)
		if charge.extraConsumable and removable > 0 then
			removable = removable + modDB:Sum("BASE", actor.mainSkill and actor.mainSkill.skillCfg, charge.extraConsumable)
		end
		output["Removable" .. name] = removable
	end
end

local function setOtherCharges(env, actor, modDB, output)
	for _, charge in ipairs(rules.optional) do
		local isUsed = charge.flag and modDB:Flag(nil, charge.flag) or charge.isForPlayer and actor == env.player
		output[charge.name] = isUsed and (modDB:Override(nil, charge.name) or charge.amount or output[charge.name .. "Max"]) or 0
	end
	for _, charge in ipairs(rules.limited) do
		local maximum = output[charge.name .. "Max"]
		output[charge.name] = m_min(modDB:Override(nil, charge.name) or charge.default or maximum, maximum)
	end
end

function steps.charges(env, actor)
	local modDB, output = actor.modDB, actor.output
	setLimits(env, modDB, output)
	setMainCharges(actor, modDB, output)
	setOtherCharges(env, actor, modDB, output)
	output.TotalCharges, output.RemovableTotalCharges = 0, 0
	for _, charge in ipairs(rules.main) do
		local name = charge.name .. "Charges"
		if modDB:Flag(nil, "HaveMaximum" .. name) then
			output[name] = output[name .. "Max"]
		end
		output.TotalCharges = output.TotalCharges + output[name]
		output.RemovableTotalCharges = output.RemovableTotalCharges + output["Removable" .. name]
	end
	for stat, multiplier in pairs(rules.multipliers) do
		modDB.multipliers[multiplier] = output[stat]
	end
end

return steps
