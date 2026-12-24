-- Path of Building
--
-- Module: Calculate Requirements
-- The attributes that items and gems need.
--
local ipairs = ipairs
local m_floor = math.floor
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Calculate/Data")

local steps = { }

local function getTooltip(env, item, slot)
	return function(tooltip)
		env.build.itemsTab:AddItemTooltip(tooltip, item, slot)
	end
end

local function getRow(env, attribute, entry, required, isMissing)
	local row = { req = isMissing and colorCodes.NEGATIVE .. required or required, reqNum = required, source = entry.source }
	if entry.source == "Item" then
		row.sourceName = colorCodes[entry.sourceItem.rarity] .. entry.sourceItem.name
		row.sourceNameTooltip = getTooltip(env, entry.sourceItem, entry.sourceSlot)
	elseif entry.source == "Gem" then
		local gem = entry.sourceGem
		row.sourceName = s_format("%s%s ^7%d/%d", gem.color, gem.nameSpec, gem.level, gem.quality)
	elseif entry.source == "Support Gems" then
		row.sourceName = (entry[attribute.id] / 5) .. " " .. colorCodes[attribute.colour] .. attribute.support .. " Support Gems"
	end
	return row
end

function steps.requirements(env)
	local modDB, output, breakdown = env.modDB, env.player.output, env.player.breakdown
	local multipliers = { }
	for _, rule in ipairs(rules.requirements) do
		multipliers[rule.of] = calcLib.mod(modDB, nil, unpack(rule.mods))
		output["Global" .. rule.of .. "AttributeRequirements"] = multipliers[rule.of]
	end
	-- Your highest attribute counts as all of them, for gems
	local highest = modDB:Flag(nil, "GemAttributeRequirementsSatisfiedByHighestAttribute") and m_max(0, output.Str or 0, output.Dex or 0, output.Int or 0)
	-- Jarngreipr: strength also counts as the other two for melee weapons and skills
	local usesStrength = modDB:Flag(nil, "StrengthSatisfiesMeleeWeaponsAndSkills")
	local ignored = modDB:Flag(nil, "IgnoreAttributeRequirements")

	local function getRequired(entry, amount)
		local isWeapon = entry.source == "Item" and entry.sourceItem.base.weapon
		return m_floor(amount * (multipliers[isWeapon and "Weapon" or entry.source] or 1))
	end
	local function isMelee(entry)
		if entry.source == "Item" then
			return entry.sourceItem.base.weapon and env.data.weaponTypeInfo[entry.sourceItem.base.type].melee
		end
		return entry.source == "Gem" and entry.sourceGem.gemData.tags.melee
	end

	for _, attribute in ipairs(rules.attributes) do
		local id = attribute.id
		local rows, name, most, source = { }, "Req" .. id, 0, nil
		-- What you have for it, given what you have of the attribute
		local function getAvailable(entry, value)
			value = highest and entry.source == "Gem" and highest or value
			return usesStrength and id ~= "Str" and isMelee(entry) and m_max(value, output.Str) or value
		end
		for _, entry in ipairs(env.requirementsTable) do
			if entry[id] and entry[id] > 0 then
				local required = getRequired(entry, entry[id])
				if entry.source == "Item" then
					output[id .. "RequirementsOn" .. entry.sourceSlot] = required
				end
				if required > getAvailable(entry, most) then
					most, source = required, entry
				end
				if breakdown then
					t_insert(rows, getRow(env, attribute, entry, required, required > getAvailable(entry, output[id])))
				end
			end
		end
		if breakdown then
			breakdown[name] = {
				source = "",
				rowList = rows,
				colList = { { label = id, key = "req" }, { label = "Source", key = "source" }, { label = "Source Name", key = "sourceName" } },
			}
		end
		output[name .. "String"] = 0
		if most > 0 and not ignored then
			-- CalcPerform means to use the highest attribute for gems here too, but compares the wrong thing
			output[name .. "String"] = breakdown and most > (output[id] or 0) and colorCodes.NEGATIVE .. most or most
			output[name], output[name .. "Item"] = most, source
		end
	end
end

return steps
