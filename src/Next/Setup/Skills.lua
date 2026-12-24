-- Path of Building
--
-- Module: Setup Skills
-- The active skills of each socket group, the main skill, and the modifiers of all of them.
--
local ipairs = ipairs
local pairs = pairs
local m_max = math.max
local m_min = math.min
local t_insert = table.insert
local t_remove = table.remove

local rules = LoadModule("Next/Setup/Data")
local gems = LoadModule("Next/Setup/Gems")

local steps = { }

local function isGranted(gem)
	return gem.fromTree or gem.fromItem
end

-- Skill gems count for motes of the attributes they need, twice when they only need one
local function countMote(context, gem)
	if not gem.gemData or context.countedMotes[gem] or isGranted(gem) then
		return
	end
	context.countedMotes[gem] = true
	local needed = { }
	for _, attribute in ipairs(rules.attributes) do
		if gem.gemData["req" .. attribute] > 0 then
			t_insert(needed, attribute)
		end
	end
	for _, attribute in ipairs(needed) do
		context.motes[attribute] = context.motes[attribute] + (#needed == 1 and 2 or 1)
	end
end

-- The supports for the skills of a group, with those from slots that are linked to its own
local function getSupports(env, context, info)
	local group = info.group
	if group.noSupports then
		return { }
	end
	local supports = copyTable(info.supports, true)
	-- The tooltip shows all of them
	group.displayGemList = copyTable(group.gemList, true)
	for from, targets in pairs(env.crossLinkedSupportGroups) do
		for _, target in ipairs(targets) do
			local others = { }
			for _, other in ipairs(target == info.slotName and context.build.skillsTab.socketGroupList or { }) do
				if context.groups[other] and context.groups[other].slotName == from then
					t_insert(others, context.groups[other])
				end
			end
			for _, other in ipairs(others[1] and context.build.skillsTab.socketGroupList or { }) do
				for _, gem in ipairs(other.slot == from and other.gemList or { }) do
					if gem.gemData and gem.gemData.grantedEffect and gem.gemData.grantedEffect.support then
						t_insert(group.displayGemList, gem)
					end
				end
			end
			for _, other in ipairs(others) do
				for _, support in ipairs(other.supports) do
					gems.addBestSupport(support, supports, env.mode)
				end
			end
		end
	end
	return supports
end

local function createEffect(env, context, info, gem, index, grantedEffect)
	local effect = {
		grantedEffect = grantedEffect, level = gem.level, quality = gem.quality, qualityId = gem.qualityId,
		corrupted = gem.corrupted, corruptLevel = gem.corruptLevel, srcInstance = gem, gemData = gem.gemData,
	}
	if effect.corruptLevel then
		effect.level = m_max(effect.level + effect.corruptLevel, 1)
	end
	local field = env.mode == "CALCS" and "statSetCalcs" or "statSet"
	effect[field] = { index = context.calcs.resolveStatSetIndex(grantedEffect, gem[field], grantedEffect.id) }
	if gem.gemData then
		gems.applyMods(env, context, info, effect, gem, index)
	end
	if env.mode == "MAIN" then
		gem.displayEffect = effect
	end
	return effect
end

-- Supports that grant an attack and a spell only grant the ones that go with the skills they support, or the first one if they support neither
local function removeOtherContexts(env, skills)
	local supported, hasSkill, removed = { }, { }, { }
	for _, skill in ipairs(skills) do
		for _, effect in ipairs(not skill.activeEffect.grantedEffect.supportContext and skill.effectList or { }) do
			if effect.srcInstance and effect.grantedEffect.support then
				local contexts = supported[effect.srcInstance] or { }
				supported[effect.srcInstance] = contexts
				contexts.attack = contexts.attack or skill.skillTypes[SkillType.Attack]
				contexts.spell = contexts.spell or skill.skillTypes[SkillType.Spell]
			end
		end
	end
	for _, skill in ipairs(skills) do
		local context, gem = skill.activeEffect.grantedEffect.supportContext, skill.activeEffect.srcInstance
		if context then
			local contexts = supported[gem]
			local isKept
			if contexts and (contexts.attack or contexts.spell) then
				isKept = contexts[context]
			else
				isKept = not hasSkill[gem]
			end
			hasSkill[gem] = true
			removed[skill] = not isKept or nil
		end
	end
	for _, list in ipairs(next(removed) and { skills, env.player.activeSkillList } or { }) do
		for index = #list, 1, -1 do
			if removed[list[index]] then
				t_remove(list, index)
			end
		end
	end
end

function steps.active(env, player, context)
	context.motes, context.countedMotes = { Str = 3, Dex = 3, Int = 3 }, { }
	for index, group in ipairs(context.build.skillsTab.socketGroupList) do
		if (index == env.mainSocketGroup or group.enabled) and (not context.onlyGroup or group == context.onlyGroup) then
			local info, hasActive = gems.getGroup(env, context, group), false
			for gemIndex, gem in ipairs(group.gemList) do
				if gem.enabled and (gem.gemData or gem.grantedEffect) then
					for effectIndex, grantedEffect in ipairs(gem.gemData and gem.gemData.grantedEffectList or { gem.grantedEffect }) do
						-- Some gems for commands have nothing to calculate
						if not grantedEffect.support and not grantedEffect.hideFromSideBar and grantedEffect.statSets[1] and (not grantedEffect.hasGlobalEffect or gem["enableGlobal" .. effectIndex]) then
							hasActive = true
							countMote(context, gem)
							local effect = createEffect(env, context, info, gem, gemIndex, grantedEffect)
							local skill = context.calcs.createActiveSkill(effect, getSupports(env, context, info), env, player, group)
							skill.slotName = gem.gemData and info.slotName or nil
							t_insert(info.skills, skill)
							t_insert(player.activeSkillList, skill)
						end
					end
					if gem.gemData and not context.accelerate.requirementsGems and not isGranted(gem) then
						t_insert(env.requirementsTableGems, { source = "Gem", sourceGem = gem, Str = gem.reqStr, Dex = gem.reqDex, Int = gem.reqInt })
					end
				end
			end
			removeOtherContexts(env, info.skills)
			if not hasActive then
				group.displayGemList = nil
			end
		end
	end
end

local function selectMain(env, group, skills)
	local field = env.mode == "CALCS" and "mainActiveSkillCalcs" or "mainActiveSkill"
	local index = m_min(#skills, group[field] or 1)
	if env.mode ~= "CALCULATOR" then
		group[field] = index
	end
	env.player.mainSkill = skills[index]
end

-- What a group is called when it has no label
local function getLabel(group)
	if group.label and group.label:match("%S") then
		return group.label
	end
	local names = { }
	for _, gem in ipairs(group.gemList) do
		local effect = gem.gemData and gem.gemData.grantedEffect or gem.grantedEffect
		if effect and not effect.support and gem.enabled then
			local isNamed = effect.name:match("^Companion:") or effect.name:match("^Spectre:")
			t_insert(names, isNamed and gem.nameSpec or gem.gemData and gem.gemData.name or effect.name)
		end
	end
	return names[1] and table.concat(names, ", ") or "<No active skills>"
end

local function isEnergyBlade(gem)
	local effect = gem.gemData and gem.gemData.grantedEffect or gem.grantedEffect
	return effect and not effect.support and gem.enabled and effect.name == "Energy Blade"
end

function steps.mainSkill(env, player, context)
	for index, group in ipairs(context.build.skillsTab.socketGroupList) do
		local info = context.groups[group]
		local skills = info and info.skills or { }
		if info then
			for _, value in ipairs(env.modDB:List(info.cfg, "GroupProperty")) do
				env.modDB:AddMod(modLib.setSource(value.value, info.slotName or ""))
			end
			if index == env.mainSocketGroup and #skills > 0 then
				selectMain(env, group, skills)
			end
		end
		-- For the list of groups and their tooltips
		if env.mode == "MAIN" then
			group.displayLabel = getLabel(group)
			if group.usingSkillSet == env.weaponSet then
				group.displaySkillList = skills
			else
				group.displaySkillList = group.displaySkillList or { }
			end
		elseif env.mode == "CALCS" and group.usingSkillSet == env.weaponSet then
			group.displaySkillListCalcs = skills
		end
		if not env.modDB.conditions.AffectedByEnergyBlade and group.enabled then
			for _, gem in ipairs(group.gemList) do
				if isEnergyBlade(gem) then
					context.override.conditions = context.override.conditions or { }
					t_insert(context.override.conditions, "AffectedByEnergyBlade")
					context.restart(context.override)
					return
				end
			end
		end
	end
	if not player.mainSkill then
		local effect = { grantedEffect = env.data.skills.MeleeUnarmedPlayer, level = 1, quality = 0, enabled = true, statSet = { index = 1 }, statSetCalcs = { index = 1 } }
		player.mainSkill = context.calcs.createActiveSkill(effect, { }, env, player)
		t_insert(player.activeSkillList, player.mainSkill)
	end
end

function steps.skillMods(env, player, context)
	local modDB, flag = env.modDB, "GrenadesUseMainHandMartialWeapon"
	-- Whether a skill can use a weapon is checked before keystones are added
	local ingenuity = env.spec.tree.keystoneMap["Trarthan Ingenuity"]
	player.grenadesUseMainHandMartialWeapon = modDB:Flag(nil, flag)
		or ingenuity and isValueInArray(modDB:List(nil, "Keystone"), ingenuity.dn) and ingenuity.modList:Flag(nil, flag)
	-- Skills of supports depend on the ones they support, so those come last
	local last = { }
	for _, skill in ipairs(player.activeSkillList) do
		local gemData = skill.activeEffect.gemData
		if gemData and gemData.grantedEffect.support then
			t_insert(last, skill)
		else
			context.calcs.buildActiveSkillModList(env, skill)
		end
	end
	for _, skill in ipairs(last) do
		context.calcs.buildActiveSkillModList(env, skill)
	end
end

-- A calculation leaves values in the data of a skill, which must not be there when the skill is used again
function steps.resetSkillData(env)
	for _, skill in pairs(env.player.activeSkillList) do
		local before = skill.skillData
		skill.skillData = { }
		for _, store in ipairs({ skill.actor.modDB, skill.skillModList }) do
			for _, value in ipairs(store:List(skill.skillCfg, "SkillData")) do
				skill.skillData[value.key] = value.value
			end
		end
		for _, key in ipairs(rules.keptSkillData) do
			skill.skillData[key] = before[key]
		end
	end
end

-- Skills for the other weapon set get modifiers with the weapons and passives of that set
local function useSkillsOf(target, source, set)
	local bySource, list, isAdded = { }, { }, { }
	for _, skill in ipairs(source.player.activeSkillList) do
		local group = skill.socketGroup
		if group and group.usingSkillSet == set then
			bySource[group] = bySource[group] or { }
			t_insert(bySource[group], skill)
		end
	end
	for _, skill in ipairs(target.player.activeSkillList) do
		local group = skill.socketGroup
		if not bySource[group] then
			t_insert(list, skill)
		elseif not isAdded[group] then
			isAdded[group] = true
			for _, other in ipairs(bySource[group]) do
				t_insert(list, other)
			end
		end
	end
	target.player.activeSkillList = list
end

function steps.otherWeaponSets(env, player, context)
	local build, override = context.build, context.override
	if override.skipWeaponSetContexts then
		return
	end
	local mainGroups, count = { }, build.itemsTab:GetWeaponSetCount(env.modDB)
	for index, group in ipairs(build.skillsTab.socketGroupList) do
		local set = group.usingSkillSet
		-- Plain attacks have no effect on other skills
		local hasEffect = group.source ~= "Default Attack" or #group.gemList > 1 or group.includeInFullDPS
		if group.enabled and set ~= env.weaponSet and set <= count and not mainGroups[set] and hasEffect then
			mainGroups[set] = index
		end
	end
	if not next(mainGroups) then
		return
	end
	local envs = { [env.weaponSet] = env }
	env.weaponSetEnvs = { }
	for set, index in pairs(mainGroups) do
		local other = copyTable(override, true)
		other.weaponSet, other.mainSocketGroup, other.skipWeaponSetContexts = set, index, true
		envs[set] = context.calcs.initEnv(build, env.mode == "CALCS" and "CALCS" or "CALCULATOR", other)
		env.weaponSetEnvs[set] = envs[set]
	end
	for _, setEnv in pairs(envs) do
		-- For the checkboxes of each set, which need the skills as they were
		setEnv.weaponSetValidationSkillList = setEnv.player.activeSkillList
	end
	for _, target in pairs(envs) do
		for set, source in pairs(envs) do
			if source ~= target then
				useSkillsOf(target, source, set)
			end
		end
	end
end

function steps.motes(env, player, context)
	local motes = context.accelerate.skills and env.virtuousMoteSkillCount or context.motes or { Str = 3, Dex = 3, Int = 3 }
	env.virtuousMoteSkillCount = motes
	for attribute, name in pairs(rules.motes) do
		env.modDB.multipliers[name] = motes[attribute]
	end
end

-- Counts the supports in every group, also in those that aren't selected, and what they need
function steps.supportCounts(env, player, context)
	local modDB, previous = env.modDB, context.build.calcsTab.mainEnv
	local counts, most = { }, 0
	for _, group in ipairs(context.build.skillsTab.socketGroupList) do
		local count = 0
		for _, gem in ipairs(group.enabled and group.gemList or { }) do
			local effect = gem.supportEffect and gem.supportEffect.grantedEffect
			if effect and not effect.hidden then
				count = count + 1
				counts[effect.color] = (counts[effect.color] or 0) + 1
			end
		end
		if count > 5 and previous then
			previous.itemWarnings.socketLimitWarning = previous.itemWarnings.socketLimitWarning or { }
			t_insert(previous.itemWarnings.socketLimitWarning, group.displayLabel)
		end
	end
	local required = { source = "Support Gems" }
	for _, colour in ipairs(rules.supportColours) do
		local count, name = counts[colour.color] or 0, colour.name .. "SupportGems"
		modDB.multipliers[name] = (modDB.multipliers[name] or 0) + count
		required[colour.attribute] = count * 5
		most = m_max(most, count)
	end
	t_insert(env.requirementsTableGems, required)
	env.requirementsTable = tableConcat(env.requirementsTableItems, env.requirementsTableGems)
	for _, colour in ipairs(rules.supportColours) do
		local count, isMajority = counts[colour.color] or 0, true
		for _, other in ipairs(rules.supportColours) do
			isMajority = isMajority and (other == colour or count > (counts[other.color] or 0))
		end
		if isMajority then
			modDB.conditions["Majority" .. colour.name .. "SocketedSupports"] = true
		end
		if most > 0 then
			modDB.conditions["MostNumerous" .. colour.name .. "SocketedSupports"] = count == most
		end
	end
end

return steps
