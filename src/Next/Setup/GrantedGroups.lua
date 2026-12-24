-- Path of Building
--
-- Module: Setup Granted Groups
-- Keeps a socket group in the build for every skill that items, passives and weapons grant. Only the main calculation does this.
-- Groups keep their settings and supports when the item comes back, or when an older version of PoB saved them in another way.
--
local ipairs = ipairs
local pairs = pairs
local m_max = math.max
local m_min = math.min
local t_insert = table.insert
local t_remove = table.remove

local rules = LoadModule("Next/Setup/Data")
local getGrantedLevel = LoadModule("Next/Setup/GrantedLevel")

local steps = { }

local function getEffect(gem)
	return gem.grantedEffect or gem.gemData and gem.gemData.grantedEffect
end

-- The attacks of the weapons in every set, also those that aren't selected
function steps.defaultAttacks(env, player, context)
	local build = context.build
	local itemsTab = build.itemsTab
	for set = 1, itemsTab:GetWeaponSetCount(env.modDB) do
		local slots = rules.attackSlots[set]
		local mainItem, offItem = itemsTab.items[itemsTab.slots[slots[1]].selItemId], itemsTab.items[itemsTab.slots[slots[2]].selItemId]
		local mainSkills, offSkills, mainDisplay, offDisplay = itemLib.getDefaultSkills(mainItem, offItem)
		for hand, slot in ipairs(slots) do
			for _, gemData in ipairs(hand == 1 and mainSkills or offSkills) do
				if gemData then
					-- Older versions kept the item that granted it, and had one kind of Parry
					local isOffHand = offDisplay and offDisplay.gem == gemData
					local item = isOffHand and offItem or mainDisplay and mainDisplay.gem == gemData and mainItem
					t_insert(env.grantedSkills, {
						skillId = gemData.grantedEffectId, nameSpec = gemData.name, slotName = slot, source = "Default Attack",
						legacySource = item and item.modSource, legacySlot = isOffHand and slots[2] or slot,
						legacySkillId = gemData.name == "Parry" and "ParrySwordTwoHandPlayer" or nil,
						level = getGrantedLevel(gemData, gemData.naturalMaxLevel, build.characterLevel),
					})
				end
			end
		end
	end
end

local function getKey(source, slot, skillId)
	return (source or "") .. "\0" .. (slot or "") .. "\0" .. (skillId or "")
end

local function hasGem(group, gem)
	for _, other in ipairs(group.gemList) do
		if gem.gemId and other.gemId == gem.gemId or gem.skillId and other.skillId == gem.skillId or not gem.gemId and not gem.skillId and other.nameSpec == gem.nameSpec then
			return true
		end
	end
	return false
end

-- Whether the user changed anything about a group
local function isCustomized(build, group)
	local slot = (group.sourceItem or group.source == "Default Attack") and group.slot and build.itemsTab.slots[group.slot]
	local hasSets = not (slot and slot.weaponSet) and (group.set1 == false or group.set2 == false or group.set3 == false)
	return #group.gemList > 1 or group.label and group.label:match("%S") or group.enabled == false or group.includeInFullDPS or group.groupCount ~= nil or hasSets
		or group.mainActiveSkill and group.mainActiveSkill ~= 1 or group.mainActiveSkillCalcs and group.mainActiveSkillCalcs ~= 1
end

-- What to keep of a group until its skill is granted again
local function getState(build, group)
	if not isCustomized(build, group) then
		return
	end
	local state = { gemList = { } }
	for _, field in ipairs(rules.groupSettings) do
		state[field] = group[field]
	end
	for index = 2, #group.gemList do
		local support = copyTable(group.gemList[index], true)
		support.displayEffect, support.supportEffect = nil, nil
		t_insert(state.gemList, support)
	end
	return state
end

-- A group that an older version, or an import, has for the skill
local function isLegacyMatch(build, group, gem, granted)
	return granted.legacySource and group.source == granted.legacySource and group.slot == granted.legacySlot
		and (granted.legacySkillId and gem.skillId == granted.legacySkillId or granted.source == "Default Attack" and gem.skillId == granted.skillId)
end

-- A group without a source that has the same skill, such as from an import
local function isUnmarkedMatch(build, group, gem, granted, getLevel)
	local skillsTab, isAttack, effect = build.skillsTab, granted.source == "Default Attack", getEffect(gem)
	if group.source or not effect then
		return false
	elseif isAttack then
		return skillsTab:IsSocketGroupInAllWeaponSets(group) or skillsTab:GetSocketGroupWeaponSet(group) == build.itemsTab.slots[granted.slotName].weaponSet
	end
	-- The level in a group is one that the skill has, which the level it is granted with may not be
	return (gem.level == granted.level or gem.level == getLevel()) and (granted.sourceItem and effect.fromItem or granted.sourceNode and effect.fromTree)
end

---@return table? group, table? legacyGroup
local function findGroups(build, granted, used)
	local group, legacyGroup, level
	local function getLevel()
		if not level then
			local gem = { grantedEffect = data.skills[granted.skillId], level = granted.level }
			calcLib.validateGemLevel(gem)
			level = gem.level
		end
		return level
	end
	for _, candidate in ipairs(build.skillsTab.socketGroupList) do
		local gem = candidate.gemList[1]
		if gem and isLegacyMatch(build, candidate, gem, granted) then
			legacyGroup = legacyGroup or candidate
		elseif gem and gem.skillId == granted.skillId then
			if candidate.slot == granted.slotName and candidate.source == granted.source then
				group = candidate
			elseif not legacyGroup and not used[candidate] and isUnmarkedMatch(build, candidate, gem, granted, getLevel) then
				legacyGroup = candidate
			end
		end
	end
	return group, legacyGroup
end

-- Two groups for the same skill become one, with the settings of the one that the user changed
local function mergeGroups(state, build, group, legacyGroup)
	if legacyGroup.source and isCustomized(build, group) then
		group, legacyGroup = legacyGroup, group
	end
	for index = 2, #group.gemList do
		if not hasGem(legacyGroup, group.gemList[index]) then
			t_insert(legacyGroup.gemList, copyTable(group.gemList[index], true))
		end
	end
	state.merged[group] = true
	for _, field in ipairs({ "mainGroup", "calcsGroup" }) do
		if state[field] == group then
			state[field] = legacyGroup
		end
	end
	if build.skillsTab.displayGroup == group then
		build.skillsTab.displayGroup = legacyGroup
	end
	return legacyGroup
end

-- Brings back a group that was removed along with its item
local function restoreGroup(removed, granted)
	local keys = { getKey(granted.source, granted.slotName, granted.skillId) }
	if granted.legacySource then
		t_insert(keys, getKey(granted.legacySource, granted.legacySlot, granted.skillId))
		if granted.legacySkillId then
			t_insert(keys, getKey(granted.legacySource, granted.legacySlot, granted.legacySkillId))
		end
	end
	for _, key in ipairs(keys) do
		local group = removed[key]
		if group then
			removed[key] = nil
			t_insert(group.gemList, 1, { skillId = granted.skillId, nameSpec = granted.nameSpec })
			return group
		end
	end
end

local function createGroup(granted)
	local group = { label = "", enabled = true, gemList = { }, source = granted.source, slot = granted.slotName }
	local effect = data.skills[granted.skillId]
	if effect and effect.skillTypes[SkillType.MultipleReservation] then
		-- As many minions as it asks for, but no more than don't reserve spirit
		local stats = calcLib.buildSkillInstanceStats({ level = granted.level, quality = 0 }, effect, effect.statSets[1])
		if stats.skill_desired_initial_amount and stats.first_X_minions_have_0_base_spirit_reservation then
			group.groupCount = m_min(stats.skill_desired_initial_amount, stats.first_X_minions_have_0_base_spirit_reservation)
		end
	end
	return group
end

local function updateGroup(group, granted)
	group.source, group.slot = granted.source, granted.slotName
	group.sourceItem, group.sourceNode, group.noSupports = granted.sourceItem, granted.sourceNode, granted.noSupports
	local gem = group.gemList[1] or { nameSpec = granted.nameSpec }
	group.gemList[1] = gem
	gem.skillId, gem.gemId = granted.skillId, nil
	gem.fromItem, gem.fromTree = granted.sourceItem ~= nil or granted.source == "Default Attack", granted.sourceNode ~= nil
	gem.level, gem.sourceLevel = granted.level, granted.sourceItem and granted.level or nil
	gem.quality, gem.count, gem.corrupted, gem.corruptLevel = 0, 1, false, 0
	gem.enabled, gem.enableGlobal1, gem.enableGlobal2 = true, true, true
	gem.noSupports, gem.noReservation = granted.noSupports, granted.noReservation
	gem.triggered, gem.triggerChance = granted.triggered, granted.triggerChance
end

-- Supports used to be in a group of their own for the slot
local function moveLegacySupports(state, group, granted)
	local slot = granted.sourceItem and granted.slotName or granted.legacySource and granted.legacySlot
	for _, legacy in ipairs(slot and state.supportGroups[slot] or { }) do
		for _, gem in ipairs(legacy.gemList) do
			local effect = getEffect(gem)
			if effect and effect.support then
				state.migrated[legacy] = true
				if not hasGem(group, gem) then
					t_insert(group.gemList, copyTable(gem, true))
				end
			end
		end
	end
end

function steps.startGroups(env, player, context)
	local build, groups = context.build, context.build.skillsTab.socketGroupList
	local state = {
		used = { }, merged = { }, migrated = { }, supportGroups = { },
		mainGroup = groups[build.mainSocketGroup], calcsGroup = groups[build.calcsTab.input.skill_number],
		removed = build.skillsTab.skillSets[build.skillsTab.activeSkillSetId].removedSocketGroupList,
	}
	context.groupState = state
	for _, group in ipairs(groups) do
		if not group.source and group.slot then
			state.supportGroups[group.slot] = state.supportGroups[group.slot] or { }
			t_insert(state.supportGroups[group.slot], group)
		end
	end
end

function steps.grantedGroups(env, player, context)
	local build, state = context.build, context.groupState
	local groups = build.skillsTab.socketGroupList
	for _, granted in ipairs(env.grantedSkills) do
		if granted.sourceNode then
			local gemData = data.gems[data.gemForSkill[data.skills[granted.skillId]]]
			granted.level = getGrantedLevel(gemData, gemData.naturalMaxLevel, build.characterLevel)
		end
		local group, legacyGroup = findGroups(build, granted, state.used)
		if group and legacyGroup then
			group = mergeGroups(state, build, group, legacyGroup)
		else
			group = group or legacyGroup
		end
		if not group then
			group = restoreGroup(state.removed, granted) or createGroup(granted)
			t_insert(groups, group)
		end
		state.used[group] = true
		updateGroup(group, granted)
		moveLegacySupports(state, group, granted)
		build.skillsTab:ProcessSocketGroup(group)
	end
	for group in pairs(state.migrated) do
		group.slot = nil
	end
end

local function findBySource(groups, source)
	for _, group in ipairs(groups) do
		if group.source == source then
			return group
		end
	end
end

-- One group for everything that makes enemies explode
function steps.explosionGroup(env, player, context)
	local skillsTab = context.build.skillsTab
	if #env.explodeSources == 0 then
		return
	end
	local group = findBySource(skillsTab.socketGroupList, "Explode")
	if not group then
		group = { label = "On Kill Monster Explosion", enabled = true, gemList = { }, source = "Explode", noSupports = true }
		t_insert(skillsTab.socketGroupList, group)
	end
	local sources, gems = { }, { }
	for _, source in ipairs(env.explodeSources) do
		sources[source.modSource or source.id] = source
	end
	for _, gem in ipairs(group.gemList) do
		if gem.explodeSource then
			gems[gem.explodeSource.modSource or gem.explodeSource.id] = gem
		end
	end
	group.explodeSources = sources
	wipeTable(group.gemList)
	for key, source in pairs(sources) do
		t_insert(group.gemList, gems[key] or { skillId = "EnemyExplode", quality = 0, enabled = true, level = 1, triggered = true, explodeSource = source })
	end
	context.groupState.used[group] = true
	skillsTab:ProcessSocketGroup(group)
end

local function hasThornsDamage(modDB)
	for _, damageType in ipairs(rules.damageTypes) do
		for _, bound in ipairs({ "Min", "Max" }) do
			for _, mod in ipairs(modDB.mods[damageType .. bound] or { }) do
				if mod.type == "BASE" and AND64(mod.flags or 0, ModFlag.Thorns) ~= 0 then
					return true
				end
			end
		end
	end
	return modDB.parent and hasThornsDamage(modDB.parent)
end

local function hasThornsSkill(env, groups)
	for _, group in ipairs(groups) do
		for _, gem in ipairs(group.source ~= "Thorns" and group.enabled ~= false and group.gemList or { }) do
			local effect = gem.enabled ~= false and env.data.skills[gem.skillId]
			if effect and effect.grantsThornsDamage then
				return true
			end
		end
	end
	return false
end

function steps.thornsGroup(env, player, context)
	local skillsTab = context.build.skillsTab
	local groups = skillsTab.socketGroupList
	local group = findBySource(groups, "Thorns")
	local hasThorns = hasThornsDamage(env.modDB) or hasThornsSkill(env, groups)
	if group then
		wipeTable(group.gemList)
	elseif hasThorns then
		group = { label = "Thorns", enabled = true, gemList = { }, source = "Thorns", noSupports = true }
		t_insert(groups, group)
	end
	if hasThorns then
		t_insert(group.gemList, { skillId = "ThornsPlayer", quality = 0, enabled = true, level = 1, triggered = true })
		context.groupState.used[group] = true
		skillsTab:ProcessSocketGroup(group)
	end
end

-- Removes the groups of skills that nothing grants any more
function steps.removeGroups(env, player, context)
	local build, state = context.build, context.groupState
	local skillsTab = build.skillsTab
	local groups, index = skillsTab.socketGroupList, 1
	while groups[index] do
		local group = groups[index]
		if state.merged[group] or group.source and not state.used[group] then
			t_remove(groups, index)
			local gem = group.gemList[1]
			if not state.merged[group] and gem and group.source ~= "Explode" and group.source ~= "Thorns" then
				local kept = getState(build, group)
				if kept then
					state.removed[getKey(group.source, group.slot, gem.skillId)] = kept
				end
			end
			if skillsTab.displayGroup == group then
				skillsTab.displayGroup = nil
			end
		else
			if group == state.mainGroup then
				build.mainSocketGroup = index
			end
			if group == state.calcsGroup then
				build.calcsTab.input.skill_number = index
			end
			index = index + 1
		end
	end
end

-- A group that was just added can be the main one, and can use another weapon set. Everything has to start again for that one.
function steps.checkMainGroup(env, player, context)
	local build, override = context.build, context.override
	if override.weaponSet then
		return
	end
	local groups = build.skillsTab.socketGroupList
	local index = m_min(m_max(#groups, 1), override.mainSocketGroup or build.mainSocketGroup)
	local weaponSet = build.skillsTab:GetSocketGroupWeaponSet(groups[index])
	if index ~= env.mainSocketGroup or weaponSet ~= env.weaponSet then
		build.mainSocketGroup = index
		local resolved = copyTable(override, true)
		resolved.mainSocketGroup, resolved.weaponSet = index, weaponSet
		context.restart(resolved)
	end
end

return steps
