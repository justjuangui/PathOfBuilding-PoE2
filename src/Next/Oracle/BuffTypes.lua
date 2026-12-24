-- Path of Building
--
-- Module: Oracle Buff Types
-- Looks for skills in the game data that have a kind of buff that Calculate/ leaves out, because nothing had it when that was written.
-- See the README for what was left out.
--
local ipairs = ipairs
local pairs = pairs
local type = type
local t_insert = table.insert

-- Kinds of effects that are applied to something. The others only label a modifier.
local handled = { Buff = true, Warcry = true, Aura = true, Debuff = true, AuraDebuff = true, Curse = true, Global = true }
-- The same for the skills of minions
local handledForMinions = { Buff = true, Debuff = true, AuraDebuff = true, Curse = true, Global = true }
local flags = { "brand", "hex" }
local spectreMods = { AllyModifier = true, PlayerModifier = true, MinionModifier = true }

---@return string[] problems
return function()
	local problems, minionSkills = { }, { }
	for id, minion in pairs(data.minions) do
		for _, skillId in ipairs(minion.skillList or { }) do
			minionSkills[skillId] = true
		end
		for _, mod in ipairs(minion.modList or { }) do
			if spectreMods[mod.name] then
				t_insert(problems, id .. " has " .. mod.name)
			end
		end
	end
	for id, skill in pairs(data.skills) do
		local found = { }
		local function visit(value, visited)
			if visited[value] then
				return
			end
			visited[value] = true
			if value.type == "GlobalEffect" and value.effectType then
				found[value.effectType] = true
			end
			for _, field in pairs(value) do
				if type(field) == "table" then
					visit(field, visited)
				end
			end
		end
		for _, statSet in ipairs(skill.statSets or { }) do
			for _, list in ipairs({ statSet.statMap or { }, statSet.baseMods or { } }) do
				for _, entry in pairs(list) do
					visit(entry, { })
				end
			end
			for _, flag in ipairs(flags) do
				if statSet.baseFlags and statSet.baseFlags[flag] then
					t_insert(problems, id .. " is a " .. flag)
				end
			end
		end
		for effectType in pairs(found) do
			if not (minionSkills[id] and handledForMinions or handled)[effectType] then
				t_insert(problems, id .. " has a buff of type " .. effectType)
			end
		end
	end
	table.sort(problems)
	return problems
end
