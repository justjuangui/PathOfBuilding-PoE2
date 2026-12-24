-- Path of Building
--
-- Module: Calculate Items
-- Bonuses of equipment that apply in another way or more than once, and what depends on the equipment as a whole.
--
local ipairs = ipairs
local pairs = pairs
local type = type
local m_floor = math.floor
local t_insert = table.insert

local rules = LoadModule("Next/Calculate/Data")

local steps = { }

function steps.loot(env, actor, context)
	local modDB, output = env.modDB, env.player.output
	output.EffectiveLootRarityMod = calcLib.mod(modDB, nil, "LootRarity")
	output.Spirit = 0 -- CalcPerform looks up a modifier without a name here. Defence works out the real value.
	if context.minionLimits and context.minionLimits.count == 1 then
		modDB.conditions.OnlyMinion = true
	end
	for _, bonus in ipairs(rules.lootBonuses) do
		local inc = modDB:Sum("INC", nil, bonus.mod)
		output[bonus.mod] = inc > 0 and inc + modDB:Sum("INC", nil, bonus.base) or 0
	end
end

function steps.armourToLife(env)
	if not env.modDB:Flag(nil, "ConvertArmourESToLife") then
		return
	end
	for _, slot in ipairs(rules.armourSlots) do
		local item = env.player.itemList[slot]
		local energyShield = item and item.armourData and item:GetArmourDataValue("EnergyShield", env.player.level) or 0
		if energyShield > 0 then
			env.modDB:NewMod("Life", "BASE", energyShield, slot .. " ES to Life Conversion")
		end
	end
end

local function isSocketed(mod)
	for _, tag in ipairs(mod) do
		if tag.type == "SocketedIn" then
			return true
		end
	end
end

-- Adds part of the bonuses of an item once more
local function addBonuses(modDB, item, effect, source)
	local groups, order = { }, { }
	for _, mod in ipairs(item.modList or item.slotModList[2]) do
		if not isSocketed(mod) then
			if type(mod.value) == "number" and (mod.type == "BASE" or mod.type == "INC") then
				-- The same bonus from several lines is only rounded once
				local key = modLib.formatModParams(mod)
				if groups[key] then
					groups[key].value = groups[key].value + mod.value
				else
					groups[key] = copyTable(mod)
					groups[key].source = source
					t_insert(order, groups[key])
				end
			else
				local copy = copyTable(mod)
				copy.source = source
				modDB:ScaleAddMod(copy, effect)
			end
		end
	end
	for _, mod in ipairs(order) do
		modDB:ScaleAddMod(mod, effect)
	end
end

-- Kalandra's Touch reflects the other ring
local otherRing = { ["Ring 1"] = "Ring 2", ["Ring 2"] = "Ring 1" }

function steps.slotEffects(env)
	local items = env.player.itemList
	for slot, item in pairs(items) do
		local effect = env.modDB:Sum("INC", nil, "EffectOfBonusesFrom" .. slot) / 100
		if effect > 0 and slot ~= "Amulet" then
			if otherRing[slot] and item.name:match("Kalandra's Touch") then
				item = items[otherRing[slot]]
			end
			if item then
				addBonuses(env.modDB, item, effect, "Many Sources:" .. colorCodes.SOURCE .. tostring(effect * 100) .. "% " .. slot .. " Bonus Effect")
			end
		end
	end
end

function steps.bodyArmourToWard(env)
	local modDB, item = env.modDB, env.player.itemList["Body Armour"]
	if modDB:Flag(nil, "ConvertBodyArmourArmourEvasionToWard") and item and item.armourData then
		local total = item:GetArmourDataValue("Evasion", env.player.level) + item:GetArmourDataValue("Armour", env.player.level)
		if total > 0 then
			modDB:NewMod("Ward", "BASE", total * (modDB:Sum("BASE", nil, "BodyArmourArmourEvasionToWardPercent") / 100), "Body Armour Armour And Evasion Rating to Ward Conversion")
		end
	end
end

-- Mageblood. Having a legacy more than once makes all of them stronger, but it only counts once itself.
function steps.legacies(env)
	local modDB = env.modDB
	if not modDB:Flag(nil, "MagebloodEquipped") then
		return
	end
	local found, duplicates = { }, 0
	for _, legacy in ipairs(rules.legacies) do
		local count = modDB:Sum("BASE", nil, legacy.name)
		if count > 0 then
			t_insert(found, legacy)
			duplicates = duplicates + (count > 1 and count - 1 or 0)
		end
	end
	local effect = 1 + duplicates * (modDB:Sum("INC", nil, "MagesLegacyEffect") / 100)
	for _, legacy in ipairs(found) do
		for _, mod in ipairs(legacy.mods) do
			modDB:NewMod(mod[1], mod[2], m_floor(effect * mod[3]), "Mageblood")
		end
	end
end

return steps
