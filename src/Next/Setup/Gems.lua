-- Path of Building
--
-- Module: Setup Gems
-- What supports and active skills have in common: modifiers for gems, and which of several supports counts.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert

local rules = LoadModule("Next/Setup/Data")

local gems = { }

-- What the setup keeps about a socket group
---@param env Env
---@param group table
---@return table info slotName, cfg for modifiers, mods (for its gems), supports and skills
function gems.getGroup(env, context, group)
	local info = context.groups[group]
	if not info then
		local slotName = group.slot and baseWeaponSlotName(group.slot)
		info = { group = group, slotName = slotName, supports = { }, skills = { } }
		info.mods = env.modDB:Tabulate("LIST", { slotName = slotName }, "GemProperty")
		info.cfg = { slotName = slotName, propertyModList = info.mods }
		context.groups[group] = info
	end
	return info
end

local function matches(effect, value)
	if value.keywordList then
		for _, keyword in ipairs(value.keywordList) do
			if not calcLib.gemIsType(effect, keyword, true) then
				return false
			end
		end
	elseif not calcLib.gemIsType(effect, value.keyword, true) then
		return false
	end
	for name, amount in pairs(value.gemRequirements or { }) do
		if not (effect.gemData[name] > amount) then
			return false
		end
	end
	return true
end

-- Adds levels and quality to a gem, and what its socket gives. The second part happens once for a gem.
---@param effect table The support or active effect of the gem
function gems.applyMods(env, context, info, effect, gem, index)
	local item = env.player.itemList[info.slotName]
	local socket = item and item.sockets and item.sockets[index]
	local mods = info.mods
	if socket then
		local cfg = copyTable(info.cfg, true)
		cfg.socketColor, cfg.socketNum = socket.color, index
		mods = env.modDB:Tabulate("LIST", cfg, "GemProperty")
	end
	for _, entry in ipairs(mods) do
		local value = entry.value
		if matches(effect, value) then
			effect[value.key] = (effect[value.key] or 0) + value.value
			effect.gemPropertyInfo = effect.gemPropertyInfo or { }
			t_insert(effect.gemPropertyInfo, entry)
		end
	end
	if context.countedGems[gem] then
		return
	end
	context.countedGems[gem] = true
	local cfg = copyTable(info.cfg, true)
	cfg.skillGem, cfg.socketNum = gem.gemData, index
	for _, value in ipairs(env.modDB:List(cfg, "SocketProperty")) do
		env.modDB:AddMod(modLib.setSource(value.value, item and item.name or info.slotName or ""))
	end
	for _, colour in ipairs(rules.supportColours) do
		local name = colour.tag .. "Gems"
		info.cfg[name] = (info.cfg[name] or 0) + (gem.gemData.tags[colour.tag] and 1 or 0)
	end
end

local function sharesFamily(first, second)
	local count = 0
	for _, family in ipairs(first.gemFamily) do
		for _, other in ipairs(second.gemFamily) do
			if family == other then
				count = count + 1
				break
			end
		end
	end
	return count > 0
end

-- Adds a support, or lets it take the place of a worse one. Of the same family, the last one counts.
---@param support table
---@param list table[]
---@param mode CalcEnvMode Only the main calculation marks gems for display
function gems.addBestSupport(support, list, mode)
	local isNew = true
	local function replace(index)
		if mode == "MAIN" then
			list[index].superseded = true
		end
		list[index] = support
	end
	for index, other in ipairs(list) do
		local effect, otherEffect = support.grantedEffect, other.grantedEffect
		if effect.id == otherEffect.id then
			isNew = false
			if support.level > other.level or support.level == other.level and support.quality > other.quality then
				replace(index)
			else
				support.superseded = true
			end
			break
		elseif effect.gemFamily and otherEffect.gemFamily and sharesFamily(effect, otherEffect) then
			isNew = false
			replace(index)
		end
	end
	if isNew then
		t_insert(list, support)
	end
end

return gems
