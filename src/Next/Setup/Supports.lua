-- Path of Building
--
-- Module: Setup Supports
-- The weapons that attacks use, and the supports of each socket group.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert

local rules = LoadModule("Next/Setup/Data")
local gems = LoadModule("Next/Setup/Gems")
local getGrantedLevel = LoadModule("Next/Setup/GrantedLevel")

local steps = { }

local function getUnarmed(env)
	return copyTable(env.data.unarmedWeaponData[env.classId])
end

local function addAsThough(weapon, name)
	weapon.asThoughUsing = weapon.asThoughUsing or { }
	weapon.asThoughUsing[name] = true
end

function steps.weapons(env, player, context)
	local modDB, first, second = env.modDB, player.itemList["Weapon 1"], player.itemList["Weapon 2"]
	local weapon = first and first.weaponData and first.weaponData[1] or getUnarmed(env)
	player.weaponData1 = weapon
	if weapon.countsAsDualWielding then
		player.weaponData2 = first.weaponData[2]
		return
	elseif second then
		player.weaponData2 = second.weaponData and second.weaponData[2] or { }
		return
	end
	if not first then
		for _, keystone in ipairs(modDB.mods.Keystone or { }) do
			if keystone.value == "Hollow Palm Technique" then
				player.weaponData2 = getUnarmed(env)
				addAsThough(weapon, "Staff")
				addAsThough(player.weaponData2, "Staff")
				-- Before skills are checked for weapons that they can't use
				modDB.conditions.HollowPalm = true
				break
			end
		end
		-- Facebreaker
		if modDB:Flag(nil, "CanAttackAsOneHandMaceUnarmed") then
			addAsThough(weapon, "One Hand Mace")
		end
		if modDB:Flag(nil, "UseFacebreakerItemDamage") then
			weapon.FacebreakerItemDamage = true
			for _, damageType in ipairs(rules.damageTypes) do
				for _, bound in ipairs({ "Min", "Max" }) do
					local name = "Facebreaker" .. damageType .. bound
					weapon[name] = modDB:Sum("BASE", nil, name)
				end
			end
		end
	end
	player.weaponData2 = player.weaponData2 or { }
end

-- Skills of items are as high as the attributes of the character allow
local function setSourceLevel(env, context, group)
	local gem = group.gemList[1]
	if not (gem and gem.fromItem and gem.sourceLevel and gem.gemData and group.usingSkillSet == env.weaponSet) then
		return
	end
	local level = getGrantedLevel(gem.gemData, gem.sourceLevel, context.build.characterLevel, env.modDB)
	if gem.level ~= level then
		gem.level = level
		gem.reqLevel = gem.gemData.grantedEffect.levels[level].levelRequirement
		for _, attribute in ipairs(rules.attributes) do
			gem["req" .. attribute] = calcLib.getGemStatRequirement(gem.reqLevel, gem.gemData["req" .. attribute], false)
		end
	end
end

-- Supports that an item adds to the skills in it
local function addItemSupports(env, context, info)
	for _, value in ipairs(env.modDB:List(info.cfg, "ExtraSupport")) do
		local effect = env.data.skills[value.skillId]
		-- Some skills have the same name as a support, such as Barrage
		if effect and not effect.support then
			effect = env.data.skills["Support" .. value.skillId]
		end
		if effect then
			-- A copy, because what is changed about the data of the game stays until PoB is started again
			local copy = context.itemSupports[effect]
			if not copy then
				copy = copyTable(effect, true)
				copy.fromItem = true
				context.itemSupports[effect] = copy
			end
			local gemIds = env.data.gemForBaseName
			t_insert(info.supports, {
				grantedEffect = copy, gemData = env.data.gems[gemIds[copy.name:lower()] or gemIds[(copy.name .. " Support"):lower()]],
				level = value.level, quality = 0, enabled = true, isSupporting = { },
			})
		end
	end
end

local function addSupport(env, context, info, gem, index, effect)
	if not effect or not effect.support then
		return
	end
	local support = { grantedEffect = effect, level = gem.level, quality = gem.quality, srcInstance = gem, gemData = gem.gemData, superseded = false, isSupporting = { } }
	if env.mode == "MAIN" then
		gem.displayEffect, gem.supportEffect = support, support
	end
	if gem.gemData then
		gems.applyMods(env, context, info, support, gem, index)
	end
	calcLib.validateGemLevel(support)
	gems.addBestSupport(support, info.supports, env.mode)
end

-- context.onlyGroup prepares the skills of one group, to see what a change of a support does to them
function steps.supports(env, player, context)
	-- Supports of one slot can also apply to another one
	env.crossLinkedSupportGroups = { }
	for _, entry in ipairs(env.modDB:Tabulate("LIST", nil, "LinkedSupport")) do
		local linked = env.crossLinkedSupportGroups
		linked[entry.mod.sourceSlot] = linked[entry.mod.sourceSlot] or { }
		t_insert(linked[entry.mod.sourceSlot], entry.value.targetSlotName)
	end
	context.groups, context.itemSupports, context.countedGems = { }, { }, { }
	for index, group in ipairs(context.build.skillsTab.socketGroupList) do
		group.usingSkillSet = context.build.skillsTab:GetSocketGroupWeaponSet(group)
		setSourceLevel(env, context, group)
		if (index == env.mainSocketGroup or group.enabled) and (not context.onlyGroup or group == context.onlyGroup) then
			local info = gems.getGroup(env, context, group)
			if not group.source then
				addItemSupports(env, context, info)
			end
			for gemIndex, gem in ipairs(group.gemList) do
				if env.mode == "MAIN" then
					gem.displayEffect, gem.supportEffect = nil, nil
				end
				if gem.enabled then
					addSupport(env, context, info, gem, gemIndex, gem.gemData and gem.gemData.grantedEffect or gem.grantedEffect)
					for _, effect in ipairs(gem.gemData and gem.gemData.additionalGrantedEffects or { }) do
						addSupport(env, context, info, gem, gemIndex, effect)
					end
				end
			end
		end
	end
end

return steps
