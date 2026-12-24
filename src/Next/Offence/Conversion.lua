-- Path of Building
--
-- Module: Offence Conversion
-- How much of each damage type a skill converts to other types.
--
local ipairs = ipairs
local pairs = pairs
local m_min = math.min
local m_max = math.max

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

local isElemental = { Fire = true, Cold = true, Lightning = true }

-- What a type is converted to, scaled down when it would be more than all of it
---@param isFromSkill boolean Only conversion that is part of the skill, or else only from everything else
---@return table<string, number> parts, number total Of the damage, up to 1
local function getConversion(skill, from, isFromSkill)
	local parts, total = { }, 0
	for _, to in ipairs(rules.damageTypes) do
		local names
		if isFromSkill then
			names = { "SkillDamageConvertTo" .. to, "Skill" .. from .. "DamageConvertTo" .. to }
		else
			names = { "DamageConvertTo" .. to, from .. "DamageConvertTo" .. to }
			names[#names + 1] = isElemental[from] and "ElementalDamageConvertTo" .. to or nil
			names[#names + 1] = from ~= "Chaos" and "NonChaosDamageConvertTo" .. to or nil
		end
		parts[to] = m_max(skill.skillModList:Sum("BASE", skill.skillCfg, unpack(names)), 0) / 100
		total = total + parts[to]
	end
	if total > 1 then
		for to, part in pairs(parts) do
			parts[to] = part / total
		end
		total = 1
	end
	return parts, total
end

-- Conversion of the skill comes first. Then everything else converts what is left, and what the skill converted, at the same time.
-- CalcOffence means to do the same, but loses a conversion to a type that is converted itself, and not always the same one.
local function getConversions(skill, from)
	local fromSkill, skillTotal = getConversion(skill, from, true)
	local result = { }
	for to, part in pairs(fromSkill) do
		result[to] = part
	end
	local function convert(damageType, amount)
		local parts, total = getConversion(skill, damageType, false)
		if damageType ~= from then
			result[damageType] = result[damageType] - amount * total
		end
		for to, part in pairs(parts) do
			result[to] = result[to] + amount * part
		end
	end
	if skillTotal < 1 then
		convert(from, 1 - skillTotal)
	end
	for _, to in ipairs(rules.damageTypes) do
		if fromSkill[to] > 0 then
			convert(to, fromSkill[to])
		end
	end
	-- The game keeps them as whole percents
	local converted = 0
	for to, part in pairs(result) do
		local percent = round(part * 100)
		result[to] = percent / 100
		converted = converted + percent
	end
	result.mult = 1 - m_min(converted / 100, 1)
	return result
end

steps.conversion = createStep(function(env, actor, skill)
	skill.conversionTable = wipeTable(skill.conversionTable)
	skill.gainTable = wipeTable(skill.gainTable)
	for _, damageType in ipairs(rules.damageTypes) do
		skill.conversionTable[damageType] = getConversions(skill, damageType)
		skill.gainTable[damageType] = { }
	end
end)

return steps
