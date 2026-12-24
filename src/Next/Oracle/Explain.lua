-- Path of Building
--
-- Module: Oracle Explain
-- Snapshots of what explains a result in the Calcs tab: the breakdowns, and the modifiers with their source.
--
local ipairs = ipairs
local pairs = pairs
local s_format = string.format
local t_insert = table.insert

local snapshot = LoadModule("Next/Oracle/Snapshot")

-- Text for a value, with the same result for every table with the same content
local function describe(value, depth)
	if type(value) == "number" then
		return s_format("%.10g", value)
	elseif type(value) ~= "table" then
		return type(value) == "function" and "function" or tostring(value)
	elseif value.modKey then
		return "passive " .. tostring(value.id)
	elseif value.rarity and value.baseName then
		return "item " .. tostring(value.name)
	elseif value.grantedEffectId then
		return "gem " .. value.grantedEffectId
	elseif value.statSets then
		return "skill " .. tostring(value.id)
	elseif depth == 0 then
		return "..."
	end
	local fields = { }
	for key, field in pairs(value) do
		t_insert(fields, tostring(type(key) == "table" and describe(key, 0) or key) .. "=" .. describe(field, depth - 1))
	end
	table.sort(fields)
	return "{" .. table.concat(fields, ",") .. "}"
end

local function isModifier(value)
	return value.name and value.type and value.value ~= nil
end

-- What a breakdown refers to is described, so that the comparison doesn't continue into items and passives
local function describeReference(value)
	if isModifier(value) or value.modKey or value.rarity and value.baseName then
		return describe(value, 5)
	end
end

-- CalcDefence lists the ailments of the enemy in the order that a table has in memory, which changes from one start of PoB to the next
local function withSortedRows(name, section)
	if name ~= "TotalDegen" and not name:match("EnemyDegen$") then
		return section
	end
	local result = copyTable(section, true)
	result.rowList = copyTable(section.rowList, true)
	table.sort(result.rowList, function(a, b) return describe(a, 1) < describe(b, 1) end)
	return result
end

local explain = { }

---@param actor Actor
---@return table<string, any>
function explain.breakdown(actor)
	local sections = { }
	for name, section in pairs(actor.breakdown or { }) do
		sections[name] = withSortedRows(name, section)
	end
	local values = snapshot(sections, describeReference)
	-- Rows can have a function that draws a tooltip. Only whether it is there can be compared.
	for name, section in pairs(actor.breakdown or { }) do
		for index, row in ipairs(type(section) == "table" and section.rowList or { }) do
			for key, field in pairs(row) do
				if type(field) == "function" then
					values[s_format("%s.rowList.%d.%s", name, index, key)] = "function"
				end
			end
		end
	end
	return values
end

-- Every modifier that applies, with the value it has and how often it is there. The order is left out, because
-- it follows the order of the passives in memory and the Calcs tab sorts the modifiers itself.
---@param store ModStore
---@param cfg ModCfg?
---@return table<string, number>
function explain.modifiers(store, cfg)
	local names, values = { }, { }
	local current = store
	while current do
		for key, value in pairs(current.mods or current) do
			for _, mod in ipairs(current.mods and value or type(key) == "number" and { value } or { }) do
				names[mod.name] = names[mod.name] or { }
				names[mod.name][mod.type] = true
			end
		end
		current = current.parent
	end
	for name, types in pairs(names) do
		for modType in pairs(types) do
			for _, entry in ipairs(store:Tabulate(modType, cfg, name)) do
				local key = s_format("%s %s = %s from %s", modType, name, describe(entry.value, 4), describe(entry.mod, 5))
				values[key] = (values[key] or 0) + 1
			end
		end
	end
	return values
end

-- Conditions and multipliers that are set without a modifier
---@param store ModStore
---@return table<string, any>
function explain.state(store)
	local values = { }
	for _, field in ipairs({ "conditions", "multipliers" }) do
		for name, value in pairs(store[field]) do
			-- The same as not being there
			if value and value ~= 0 then
				values[field .. "." .. name] = value
			end
		end
	end
	return values
end

-- What a calculation knows about the weapons of an actor
---@param actor Actor
---@return table<string, any>
function explain.weapons(actor)
	return snapshot({ first = actor.weaponData1 or { }, second = actor.weaponData2 or { } })
end

-- What the party tab passes on to party members
---@param exports table?
---@return table<string, any>
function explain.exports(exports)
	return snapshot(exports or { }, describeReference)
end

-- What the setup leaves for display: the groups of the skills tab, passives in the tree, and jewels
-- Leaves out what an earlier calculation left there, for groups and jewels that are not used any more.
---@param source table A build, or the copy that a calculation got
---@param env Env The main calculation
---@return table<string, any>
function explain.display(source, env)
	local values = { }
	for index, group in ipairs(source.skillsTab.socketGroupList) do
		local prefix = "group " .. index .. " "
		values[prefix .. "label"], values[prefix .. "set"] = group.displayLabel, group.usingSkillSet
		if (group.enabled or index == env.mainSocketGroup) and not group.noSupports then
			values[prefix .. "gems"] = group.displayGemList and #group.displayGemList or 0
		end
		for _, list in ipairs({ "displaySkillList", "displaySkillListCalcs" }) do
			for skillIndex, skill in ipairs(group[list] or { }) do
				values[prefix .. list .. " " .. skillIndex] = skill.activeEffect.grantedEffect.id .. " with " .. #skill.supportList
			end
		end
		for gemIndex, gem in ipairs(group.gemList) do
			local effect = gem.displayEffect
			values[prefix .. "gem " .. gemIndex] = effect and describe({ effect.grantedEffect.id, effect.level, effect.quality, effect.superseded or false, gem.level or 0, gem.reqStr or 0, gem.reqDex or 0, gem.reqInt or 0 }, 1) or "none"
		end
	end
	for id, node in pairs(source.spec.allocNodes) do
		for _, mod in ipairs(node.finalModList or { }) do
			local key = "passive " .. id .. " " .. describe(mod, 5)
			values[key] = (values[key] or 0) + 1
		end
	end
	for id, item in pairs(source.itemsTab.items) do
		if item.type == "Jewel" then
			for _, jewel in ipairs(env.radiusJewelList) do
				if source.itemsTab.items[id].jewelRadiusData and jewel.item.id == id then
					values["jewel " .. id .. " in " .. jewel.nodeId] = describe(item.jewelRadiusData[jewel.nodeId] or false, 3)
				end
			end
			values["jewel " .. id .. " is over the limit"] = item.jewelData and item.jewelData.limitDisabled or false
		end
	end
	return values
end

-- What a calculation leaves on a skill, such as what triggers it
---@param skill ActiveSkill
---@return table<string, string>
function explain.skill(skill)
	local values = { infoMessage = skill.infoMessage, infoMessage2 = skill.infoMessage2, infoTrigger = skill.infoTrigger }
	for name, value in pairs(skill.skillData) do
		values["skillData." .. name] = describe(value, 2)
	end
	for name, effect in pairs({ flags = skill.activeEffect.statSet, calcsFlags = skill.activeEffect.statSetCalcs }) do
		for flag, value in pairs(effect.skillFlags or { }) do
			values[name .. "." .. flag] = describe(value, 1)
		end
	end
	for name, value in pairs(skill.skillCfg.skillCond or { }) do
		values["condition." .. name] = describe(value, 1)
	end
	-- What modifiers can depend on for each weapon and ailment. The Calcs tab uses these to list modifiers.
	for name, cfg in pairs(skill) do
		if type(name) == "string" and name:match("Cfg$") and type(cfg) == "table" then
			values[name .. ".flags"], values[name .. ".keywordFlags"] = cfg.flags, cfg.keywordFlags
			values[name .. ".isCritical"] = cfg.skillCond and cfg.skillCond.CriticalStrike or false
		end
	end
	for _, name in ipairs({ "buffSkill", "minionBuffSkill", "debuffSkill", "totemBuffSkill" }) do
		values[name] = skill[name] or false
	end
	-- Modifiers that the calculation added to the skill, also when they don't apply to it
	for _, mod in ipairs(skill.skillModList) do
		local key = "added " .. describe(mod, 5)
		values[key] = (values[key] or 0) + 1
	end
	return values
end

return explain
