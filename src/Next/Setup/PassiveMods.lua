-- Path of Building
--
-- Module: Setup Passive Mods
-- The modifiers of passives, with what jewels in their radius change about them and what makes passives stronger.
--
local ipairs = ipairs
local pairs = pairs
local type = type
local t_insert = table.insert
local t_remove = table.remove

local passives = { }

-- Passives that something grants, such as an anointment. A Timeless Jewel can have changed what they do.
---@param env Env
---@param node Node
function passives.addGranted(env, node)
	env.allocNodes[node.id] = env.spec.nodes[node.id] or node
	env.grantedPassives[node.id] = true
	env.extraRadiusNodeList[node.id] = nil
end

-- The Adorned makes corrupted jewels stronger
---@param env Env
---@param item Item?
---@param socket Node?
---@return number
function passives.getCorruptedJewelEffect(env, item, socket)
	if not item or item.type ~= "Jewel" or not item.corrupted or not socket or socket.containJewelSocket or socket.sinister or item.base.subType == "Charm" then
		return 0
	end
	local rarity = item.rarity:sub(1, 1) .. item.rarity:sub(2):lower()
	return env.modDB.multipliers["Corrupted" .. rarity .. "JewelEffect"] or 0
end

-- Jewels can be stronger themselves, which counts for what they add to passives as well
local function runJewel(jewel, node, mods, jewelData)
	local scale = jewel.effectScale
	local start = #mods
	jewel.func(node, mods, jewelData)
	if not scale or scale == 1 or #mods == start then
		return
	end
	local added = new("ModList"):ModList()
	for index = start + 1, #mods do
		added:AddMod(mods[index])
		mods[index] = nil
	end
	mods:ScaleAddList(added, scale)
	for index = start + 1, #mods do
		local mod = mods[index]
		if mod.parsedLine then
			-- The text shows the scaled number
			local value = mod.value
			while type(value) == "table" and value.mod do
				value = value.mod.value
			end
			value = type(value) == "table" and value.value or value
			if type(value) == "number" then
				mod.parsedLine = mod.parsedLine:gsub("%d*%.?%d+", math.abs(value), 1)
			end
		end
	end
end

local kinds = { smallModList = { type = "Normal" }, attributeModList = { type = "Normal", isAttribute = true }, notableModList = { type = "Notable" } }

-- Time-Lost and Timeless jewels add the same to every passive of a kind
local function refreshCache(env)
	local cache = { }
	GlobalCache.cachedData[env.mode].radiusJewelData = cache
	for _, jewel in pairs(env.radiusJewelList) do
		local entry = cache[jewel.nodeId]
		if not entry then
			entry = { hash = jewel.jewelHash }
			for name in pairs(kinds) do
				entry[name] = new("ModList"):ModList()
			end
			cache[jewel.nodeId] = entry
		end
		for name, node in pairs(kinds) do
			runJewel(jewel, node, entry[name], jewel.data)
		end
	end
end

local function getKind(node)
	return node.type == "Notable" and "notableModList" or node.isAttribute and "attributeModList" or "smallModList"
end

local function isInRadius(jewel, node)
	local other = jewel.nodes[node.id]
	return other and other.type ~= "Mastery"
end

local function applyOtherJewels(env, node, mods)
	for _, jewel in pairs(env.radiusJewelList) do
		if jewel.type == "Other" and isInRadius(jewel, node) then
			if not jewel.item.baseName:find("Time%-Lost") and not jewel.item.baseName:find("Timeless Jewel") then
				runJewel(jewel, node, mods, jewel.data)
			elseif node.type == "Normal" or node.type == "Notable" then
				-- What was cached for another jewel is still used this once
				local cache = GlobalCache.cachedData[env.mode].radiusJewelData[jewel.nodeId]
				if not cache or cache.hash ~= jewel.jewelHash then
					refreshCache(env)
				end
				if cache then
					mods:CopyList(cache[getKind(node)])
				end
				break
			end
		end
	end
end

local function applyJewels(env, node, mods)
	local isAllocated, hasChanged = env.allocNodes[node.id], false
	for _, jewel in ipairs(env.radiusJewelList) do
		if isInRadius(jewel, node) and (jewel.type == "Threshold" or jewel.type == "Self" and isAllocated or jewel.type == "SelfUnalloc" and not isAllocated) then
			runJewel(jewel, node, mods, jewel.data)
			hasChanged = true
		end
	end
	return hasChanged
end

-- Looks once for modifiers that change what a passive does, since hardly any passive has one
local function findSpecial(mods)
	local found = { }
	for index = 1, #mods do
		found[mods[index].name] = true
	end
	return found
end

local function scaleAll(mods, scale)
	local scaled = new("ModList"):ModList()
	scaled:ScaleAddList(mods, scale)
	return scaled
end

-- Skills that a passive grants
local function setGrantedSkills(node, mods, special)
	node.grantedSkills = wipeTable(node.grantedSkills)
	for _, skill in ipairs(special.ExtraSkill and mods:List(nil, "ExtraSkill") or { }) do
		if skill.name ~= "Unknown" then
			t_insert(node.grantedSkills, { skillId = skill.skillId, level = skill.level, noSupports = skill.noSupports, source = "Tree:" .. node.id })
		end
	end
end

-- Modifiers of a passive for one weapon set only count while that set is used
local function limitToWeaponSet(env, node, mods)
	local allocMode = node.allocMode
	for _, mod in ipairs(mods) do
		local isLimited = false
		for index = #mod, 1, -1 do
			local tag = mod[index]
			if tag.type == "Condition" and tag.var and tag.var:match("^WeaponSet") then
				isLimited = true
				if allocMode ~= 0 then
					tag.var = "WeaponSet" .. allocMode
				else
					t_remove(mod, index)
				end
			end
		end
		if not isLimited and allocMode ~= 0 then
			t_insert(mod, { type = "Condition", var = "WeaponSet" .. allocMode })
		elseif mod.parsedLine then
			-- From a jewel, which can be in a socket for one weapon set
			local socket = env.build.spec.nodes[tonumber(mod.source:match("%d+"))]
			if socket.allocMode ~= 0 then
				t_insert(mod, { type = "Condition", var = "WeaponSet" .. socket.allocMode })
			end
		end
	end
end

-- What a jewel adds to the effect of passives in its radius
local function getJewelEffect(env, mods, name)
	local effect = 0
	for _, mod in ipairs(mods) do
		if mod.name == name then
			local isLimited, isActive
			for _, tag in ipairs(mod) do
				if tag.type == "Condition" and tag.var and tag.var:match("^WeaponSet") then
					isLimited = true
					isActive = isActive or tonumber(tag.var:match("(%d)")) == env.weaponSet
				end
			end
			if isActive or not isLimited then
				effect = mod.value
			end
		end
	end
	return effect
end

---@param env Env
---@param node Node
---@param reuse ModList? One that nobody needs any more, instead of a new one
---@param smallEffect number Increased effect of small passives
---@param includeKeystoneMods boolean? What keystones do, instead of only that you have them
---@return ModList
function passives.buildModListForNode(env, node, reuse, smallEffect, includeKeystoneMods)
	local mods = reuse and passives.reset(reuse) or new("ModList"):ModList()
	local isKeystone = node.type == "Keystone"
	if not isKeystone or includeKeystoneMods then
		mods:AddList(node.modList)
	end
	if isKeystone and node.keystoneMod then
		mods:AddMod(node.keystoneMod)
	end
	if #env.radiusJewelList > 0 and not GlobalCache.cachedData[env.mode].radiusJewelData then
		refreshCache(env)
	end
	applyOtherJewels(env, node, mods)
	local special = findSpecial(mods)
	if special.PassiveSkillHasNoEffect and mods:Flag(nil, "PassiveSkillHasNoEffect")
		or env.allocNodes[node.id] and special.AllocatedPassiveSkillHasNoEffect and mods:Flag(nil, "AllocatedPassiveSkillHasNoEffect") then
		wipeTable(mods)
		special = { }
	end
	local scale = special.PassiveSkillEffect and calcLib.mod(mods, nil, "PassiveSkillEffect") or 1
	if scale ~= 1 then
		mods = scaleAll(mods, scale)
	end
	if applyJewels(env, node, mods) then
		special = findSpecial(mods)
	end
	if special.PassiveSkillHasOtherEffect and mods:Flag(nil, "PassiveSkillHasOtherEffect") then
		local others = mods:List(nil, "NodeModifier")
		if others[1] then
			wipeTable(mods)
			for _, value in ipairs(others) do
				mods:AddMod(value.mod)
			end
			special = findSpecial(mods)
		end
	end
	setGrantedSkills(node, mods, special)
	if special.CanExplode and mods:Flag(nil, "CanExplode") then
		t_insert(env.explodeSources, node)
	end
	limitToWeaponSet(env, node, mods)
	if (node.type == "Normal" or node.type == "Notable") and not node.isQuestReward and not node.isAttribute and not node.ascendancyName then
		local effect
		if node.type == "Normal" then
			effect = smallEffect + getJewelEffect(env, mods, "JewelSmallPassiveSkillEffect")
		else
			effect = getJewelEffect(env, mods, "JewelNotablePassiveSkillEffect")
		end
		if effect > 0 then
			mods = scaleAll(mods, 1 + effect / 100)
		end
	end
	return mods
end

-- Empties a list for the next passive
---@param list ModList
function passives.reset(list)
	for index = #list, 1, -1 do
		list[index] = nil
	end
	list.multipliers, list.conditions, list.actor = wipeTable(list.multipliers), wipeTable(list.conditions), wipeTable(list.actor)
	list.parent = false
	return list
end

---@param env Env
---@param nodes table<number, Node>
---@param finishJewels boolean? Also what jewels do with the passives that you didn't allocate, and what depends on all of them
---@param includeKeystoneMods boolean?
---@return ModList
function passives.buildModListForNodeList(env, nodes, finishJewels, includeKeystoneMods)
	for _, jewel in pairs(env.radiusJewelList) do
		wipeTable(jewel.data)
		jewel.data.modSource = "Tree:" .. jewel.nodeId
	end
	local smallEffect = 0
	for _, node in pairs(nodes) do
		smallEffect = smallEffect + node.modList:Sum("INC", nil, "SmallPassiveSkillEffect")
	end
	-- The tree shows the modifiers of each passive, but only those of the main calculation
	local isShown = env.mode == "MAIN"
	local all, reuse = new("ModList"):ModList(), not isShown and new("ModList"):ModList() or nil
	for _, node in pairs(nodes) do
		local mods = passives.buildModListForNode(env, node, reuse, smallEffect, includeKeystoneMods)
		all:AddList(mods)
		if isShown then
			node.finalModList = mods
		end
	end
	if finishJewels then
		for _, node in pairs(env.extraRadiusNodeList) do
			local mods = passives.buildModListForNode(env, node, reuse, smallEffect)
			if isShown then
				node.finalModList = mods
			end
		end
		for _, jewel in pairs(env.radiusJewelList) do
			runJewel(jewel, nil, all, jewel.data)
			if isShown then
				jewel.item.jewelRadiusData = jewel.item.jewelRadiusData or { }
				jewel.item.jewelRadiusData[jewel.nodeId] = jewel.data
			end
		end
	end
	return all
end

return passives
