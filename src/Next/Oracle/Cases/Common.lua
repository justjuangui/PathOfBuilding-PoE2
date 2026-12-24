-- Path of Building
--
-- Module: Oracle Case Helpers
-- Sets up builds for the cases in this folder.
--
local ipairs = ipairs
local pairs = pairs

local common = { }

function common.calculate()
	build.buildFlag = true
	build.modFlag = true
	runCallback("OnFrame")
	build.calcsTab:BuildOutput()
end

function common.paste(gems)
	build.skillsTab:PasteSocketGroup(gems)
	-- A gem that isn't recognised would leave the case without what it is for
	local list = build.skillsTab.socketGroupList
	for _, gem in ipairs(list[#list].gemList) do
		assert(gem.skillId or gem.gemId, "gem not recognised: " .. gem.nameSpec)
	end
	runCallback("OnFrame")
end

---@param slot string? For the item to go to another slot than the first one it fits in
-- An item with a line that isn't recognised would make a case that tests nothing
function common.checkLines(item)
	for _, line in ipairs(item and item.explicitModLines or { }) do
		assert(not line.extra or line.extra == "", "line not recognised: " .. line.line)
	end
end
function common.equip(raw, slot)
	-- A text that starts with its rarity has a name of its own
	build.itemsTab:CreateDisplayItemFromRaw(raw:match("^Rarity:") and raw or "New Item\n" .. raw)
	common.checkLines(build.itemsTab.displayItem)
	if slot then
		local item = build.itemsTab.displayItem
		build.itemsTab:AddDisplayItem(true)
		build.itemsTab.slots[slot]:SetSelItemId(item.id)
		build.itemsTab:PopulateSlots()
	else
		build.itemsTab:AddDisplayItem()
	end
	runCallback("OnFrame")
end

-- Selects the skill of a group by the id of its granted effect
function common.select(id)
	for groupIndex, group in ipairs(build.skillsTab.socketGroupList) do
		for skillIndex, skill in ipairs(group.displaySkillList or { }) do
			if skill.activeEffect.grantedEffect.id == id then
				build.mainSocketGroup = groupIndex
				build.calcsTab.input.skill_number = groupIndex
				group.mainActiveSkill = skillIndex
				group.mainActiveSkillCalcs = skillIndex
				common.calculate()
				return
			end
		end
	end
	error("no skill " .. id)
end

---@param values table<string, any> Configuration
---@param addMods fun(modList: ModList, enemyModList: ModList)? Adds modifiers that have no text
function common.configure(values, addMods)
	for name, value in pairs(values) do
		build.configTab.input[name] = value
	end
	build.configTab:BuildModList()
	if addMods then
		addMods(build.configTab.modList, build.configTab.enemyModList)
	end
	common.calculate()
end

-- Gives a skill flags, types and data that no skill has at the moment, for code that would not run otherwise. Lasts until common.restore.
local changes = { }
---@param change { name: string?, flags: string[]?, types: string[]?, without: string[]?, cost: table?, func: { name: string, call: function }?, mods: Mod[]?, data: table? } data: of the skill, such as buffMinions
function common.changeSkill(id, change)
	local skill = data.skills[id]
	local flags, types = skill.statSets[1].baseFlags, skill.skillTypes
	local function set(owner, key, value)
		changes[#changes + 1] = { owner = owner, key = key, value = owner[key] }
		owner[key] = value
	end
	if change.name then
		set(skill, "name", change.name)
	end
	if change.func then
		set(skill, change.func.name, change.func.call)
	end
	if change.mods or change.data then
		local mods = copyTable(skill.statSets[1].baseMods or { }, true)
		for _, mod in ipairs(change.mods or { }) do
			mod.source = mod.source or skill.modSource
			table.insert(mods, mod)
		end
		for key, value in pairs(change.data or { }) do
			table.insert(mods, modLib.createMod("SkillData", "LIST", { key = key, value = value }, skill.modSource))
		end
		set(skill.statSets[1], "baseMods", mods)
	end
	for _, name in ipairs(change.flags or { }) do
		set(flags, name, true)
	end
	for _, name in ipairs(change.types or { }) do
		set(types, SkillType[name], true)
	end
	for _, name in ipairs(change.without or { }) do
		set(types, SkillType[name], nil)
	end
	for _, level in pairs(change.cost and skill.levels or { }) do
		set(level, "cost", change.cost)
	end
end

function common.restore()
	for index = #changes, 1, -1 do
		local change = changes[index]
		change.owner[change.key] = change.value
		changes[index] = nil
	end
end

-- What party members give: by kind (Aura, Curse, Warcry or Link) and type, buffs by name as { effect in percent, modifiers, isMark }
function common.setParty(kinds)
	for kind, types in pairs(kinds) do
		for buffType, buffs in pairs(types) do
			local target = build.partyTab.actor[kind]
			for name, buff in pairsSortByKey(buffs) do
				local list = target
				for _, key in ipairs({ buffType, name:match("^Vaal") }) do
					list[key] = list[key] or { }
					list = list[key]
				end
				list[name] = { effectMult = buff[1], modList = new("ModList"):ModList(), isMark = buff.isMark }
				for _, mod in ipairs(buff[2]) do
					list[name].modList:NewMod(unpack(mod))
				end
			end
		end
	end
end

-- Calculates with each of these lists of modifiers, given as { name, type, value }
function common.tryMods(lists, config, always)
	for _, mods in ipairs(lists) do
		common.configure(config or { }, function(modList, enemyModList)
			for _, list in ipairs({ always or { }, mods }) do
				for _, mod in ipairs(list) do
					(mod.enemy and enemyModList or modList):NewMod(mod[1], mod[2], mod[3], "Case", mod[4])
				end
			end
		end)
	end
end

return common
