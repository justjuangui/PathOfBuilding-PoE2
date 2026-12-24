-- Path of Building
--
-- Module: Calculate Attributes
-- Conditions from what an actor holds and uses, shrines, attributes and their bonuses, and presence. Runs for the player, for the minion, and
-- for every ally whose life counts.
--
local ipairs = ipairs
local m_floor = math.floor
local m_max = math.max
local s_format = string.format

local data = data
local rules = LoadModule("Next/Calculate/Data")
local getFlags = LoadModule("Next/Calculate/Skill").getFlags

local steps = { }

-- Weapons that count as every one handed weapon remember which conditions are only there because of them
local function countAsAll(weapon, conditions)
	for _, name in ipairs(rules.oneHandedWeapons) do
		weapon["AddedUsing" .. name] = name == "Sword" and weapon.name:match("Varunastra") or not conditions["Using" .. name]
		conditions["Using" .. name] = true
	end
	-- One Varunastra is enough for wielding two different weapons, according to GGG
	conditions.WieldingDifferentWeaponTypes = true
end

local function addWeapon(env, weapon, conditions)
	local info = env.data.weaponTypeInfo[weapon.type]
	conditions["Using" .. info.flag] = true
	if weapon.countsAsAll1H then
		countAsAll(weapon, conditions)
	end
	if info.melee then
		conditions.UsingMeleeWeapon = true
	end
	conditions[info.oneHand and "UsingOneHandedWeapon" or "UsingTwoHandedWeapon"] = true
end

local function isMartial(item)
	return item and item.base and item.base.weapon
end

-- For modifiers that depend on what a weapon has, such as Watch How I Do It and Penetrate
local function addWeaponStats(actor)
	for hand = 1, 2 do
		local item, weapon = actor.itemList["Weapon " .. hand], actor["weaponData" .. hand]
		if isMartial(item) then
			for _, damageType in ipairs(rules.damageTypes) do
				for _, bound in ipairs({ "Min", "Max" }) do
					actor.output[damageType .. bound .. "OnWeapon " .. hand] = weapon[damageType .. bound] or actor.output[damageType .. bound .. "OnWeapon " .. hand]
				end
			end
			actor.output["AccuracyOnWeapon " .. hand] = item.baseModList:Sum("BASE", nil, "Accuracy")
		end
	end
end

function steps.equipment(env, actor)
	local conditions, items, first, second = actor.modDB.conditions, actor.itemList, actor.weaponData1, actor.weaponData2
	local offHand = items["Weapon 2"]
	if not offHand then
		conditions.OffHandIsEmpty = true
	elseif offHand.type == "Shield" or offHand.type == "Focus" then
		conditions["Using" .. offHand.type] = true
	end
	if first.type == "None" then
		conditions.Unarmed = true
		if not offHand and not items.Gloves then
			conditions.Unencumbered = true
		end
	else
		addWeapon(env, first, conditions)
		if isMartial(items["Weapon 1"]) or isMartial(offHand) then
			conditions.UsingMartialWeapon = true
		end
		addWeaponStats(actor)
	end
	for _, slot in ipairs(rules.wornSlots) do
		if items[slot] then
			conditions["Using" .. slot] = true
		end
	end
	if second.type and second.type ~= "None" then
		addWeapon(env, second, conditions)
	end
	if first.type and second.type then
		conditions.DualWielding = true
		for _, name in ipairs({ "Claw", "Dagger" }) do
			if (first.type == name or first.countsAsAll1H) and (second.type == name or second.countsAsAll1H) then
				conditions["DualWielding" .. name .. "s"] = true
			end
		end
		local info1, info2 = env.data.weaponTypeInfo[first.type], env.data.weaponTypeInfo[second.type]
		if (info1.label or first.type) ~= (info2.label or second.type) and info1.oneHand and info2.oneHand then
			conditions.WieldingDifferentWeaponTypes = true
		end
	end
end

-- Using a skill also means having used it recently
function steps.recently(env, actor)
	if not env.mode_combat then
		return
	end
	local conditions, skill = actor.modDB.conditions, actor.mainSkill
	local flags, types = getFlags(env, skill), skill.skillTypes
	local isPlaced = flags.trap or flags.mine or flags.totem
	if not skill.skillData.triggered and not isPlaced then
		if flags.attack then
			conditions.AttackedRecently = true
		elseif flags.spell then
			conditions.CastSpellRecently = true
		end
		for _, rule in ipairs(rules.usedSkills) do
			if types[SkillType[rule.type]] then
				conditions[rule.condition] = true
			end
		end
		if flags.minion and flags.duration then
			conditions.UsedMinionSkillRecently = true
		end
	end
	if flags.hit and not flags.fakeHit and not isPlaced then
		conditions.HitRecently = true
		conditions.HitSpellRecently = flags.spell and true or conditions.HitSpellRecently
	end
	if flags.totem then
		conditions.HaveTotem = true
		conditions.SummonedTotemRecently = true
		if flags.hit then
			conditions.TotemsHitRecently = true
			conditions.TotemsSpellHitRecently = flags.spell and true or conditions.TotemsSpellHitRecently
		end
	end
	if flags.mine then
		conditions.DetonatedMinesRecently = true
	end
	if flags.trap then
		conditions.TriggeredTrapsRecently = true
	end
end

-- The form that a skill turns you into
function steps.forms(env, actor)
	for _, form in ipairs(env.mode_combat and rules.forms or { }) do
		if actor.mainSkill.skillTypes[SkillType[form.type]] then
			actor.modDB.conditions.Shapeshifted = true
			actor.modDB.conditions[form.type .. "Form"] = true
			for _, mod in ipairs(form.mods) do
				actor.modDB:NewMod(mod[1], mod[2], mod[3], form.type .. " Form", mod[4])
			end
		end
	end
end

function steps.alternateAilments(env, actor)
	local modDB, cfg = actor.modDB, env.player.mainSkill.skillCfg
	for _, ailment in ipairs(env.mode_combat and rules.alternateAilments or { }) do
		if modDB:Sum("BASE", nil, "Enemy" .. ailment.name .. "Chance") > 0 or modDB:Flag(nil, "CritAlwaysAltAilments") and not modDB:Flag(cfg, "NeverCrit") or ailment.flag and modDB:Flag(nil, ailment.flag) then
			modDB.conditions["CanInflict" .. ailment.name] = true
		end
	end
end

-- Before life is worked out, because some of them give more
function steps.shrines(env, actor)
	local modDB = actor.modDB
	if not env.mode_combat then
		return
	end
	local effect = 1 + modDB:Sum("INC", nil, "BuffEffectOnSelf", "ShrineBuffEffect") / 100
	for _, shrine in ipairs(rules.shrines) do
		if modDB:Flag(nil, shrine.flag) then
			for _, mod in ipairs(shrine.mods) do
				modDB:NewMod(mod[1], mod[2], mod.scales and m_floor(mod[3] * effect) or mod[3], shrine.source)
			end
		end
	end
end

-- Whether anything can apply exposure of an element, also before the modifiers of skills are there
local function hasExposure(env, modDB, name)
	if modDB:Sum("BASE", nil, name) > 0 or modDB:HasMod("FLAG", nil, "InflictExposure") then
		return true
	end
	for _, skill in ipairs(env.player.activeSkillList) do
		for _, entry in ipairs({ { skill.skillModList, skill.skillCfg, needsCfg = true }, { skill.baseSkillModList } }) do
			local modList, cfg = entry[1], entry[2]
			if modList and (cfg or not entry.needsCfg) and (modList:HasMod("BASE", cfg, name) or modList:HasMod("FLAG", cfg, "InflictExposure")) then
				return true
			end
		end
	end
	return false
end

function steps.exposureSources(env, actor)
	for _, rule in ipairs(env.mode_effective and rules.exposures or { }) do
		if hasExposure(env, actor.modDB, rule.element .. "ExposureChance") then
			local name = "CanApply" .. rule.element .. "Exposure"
			actor.modDB.conditions[name] = true
			actor.modDB:NewMod("Condition:" .. name, "FLAG", true, "Exposure")
		end
	end
end

function steps.attributes(env, actor)
	local modDB, output, breakdown, conditions = actor.modDB, actor.output, actor.breakdown, actor.modDB.conditions
	-- Twice, because attributes can depend on which one is higher
	for _ = 1, 2 do
		for _, attribute in ipairs(rules.attributes) do
			local id = attribute.id
			output[id] = m_max(round(calcLib.val(modDB, id)), 0)
			if breakdown then
				breakdown[id] = breakdown.simple(nil, nil, output[id], id)
			end
		end
		local sorted = { output.Str, output.Dex, output.Int }
		table.sort(sorted)
		output.LowestAttribute = sorted[1]
		conditions.TwoHighestAttributesEqual = sorted[2] == sorted[3]
		for _, attribute in ipairs(rules.attributes) do
			local id = attribute.id
			local isHighest, isOnlyHighest = true, true
			for _, other in ipairs(rules.attributes) do
				if other ~= attribute then
					conditions[id .. "HigherThan" .. other.id] = output[id] > output[other.id]
					isHighest = isHighest and output[id] >= output[other.id]
					isOnlyHighest = isOnlyHighest and output[id] > output[other.id]
				end
			end
			conditions[id .. "HighestAttribute"] = isHighest
			if attribute.hasSingle then
				conditions[id .. "SingleHighestAttribute"] = isOnlyHighest
			end
		end
	end
	output.TotalAttr = output.Str + output.Dex + output.Int
	output.Devotion = modDB:Sum("BASE", nil, "Devotion")
	output.Tribute = modDB:Sum("BASE", nil, "Tribute")
end

function steps.attributeBonuses(env, actor)
	local modDB, output = actor.modDB, actor.output
	if modDB:Flag(nil, "NoAttributeBonuses") then
		return
	end
	local multiplier = modDB:Flag(nil, "DoubledInherentAttributeBonuses") and 2 or 1
	for _, attribute in ipairs(rules.attributes) do
		local bonus = attribute.bonus
		if not modDB:Flag(nil, "No" .. attribute.support .. "AttributeBonuses") and not modDB:Flag(nil, bonus.unless) then
			local perPoint = bonus.override and modDB:Override(nil, bonus.override) or bonus.halvedBy and modDB:Flag(nil, bonus.halvedBy) and bonus.amount / 2 or bonus.amount or data.misc[bonus.constant]
			modDB:NewMod(bonus.to, "BASE", output[attribute.id] * perPoint * multiplier, attribute.support)
		end
	end
end

-- The radius around an actor, scaled as a radius and then as an area
local function setRadius(actor, name)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local radiusName, areaName = name .. "Radius", name .. "Area"
	local base, inc, more = modDB:Sum("BASE", nil, radiusName), modDB:Sum("INC", nil, radiusName), modDB:More(nil, radiusName)
	local scaled = modDB:Override(nil, radiusName) or base * (1 + inc / 100) * more
	local areaMod = (1 + modDB:Sum("INC", nil, areaName) / 100) * modDB:More(nil, areaName)
	local area = modDB:Override(nil, areaName) or math.pi * (scaled * scaled) * areaMod
	local radius = m_floor(math.sqrt(area / math.pi))
	output[radiusName], output[radiusName .. "Metres"] = radius, radius / 10
	if scaled / base ~= 1 then
		output[name .. "Mod"] = scaled / base
	end
	if breakdown then
		breakdown[radiusName] = breakdown.area(scaled, areaMod, radius)
		if base ~= scaled then
			breakdown[name .. "Mod"] = {
				s_format("%.1fm ^8(base radius)", base / 10),
				s_format(" x %.2f  ^8(inc)", 1 + inc / 100),
				s_format(" x %.2f  ^8(more)", more),
				s_format(" = %.1fm", scaled / 10),
			}
		end
	end
end

function steps.presence(env, actor)
	local modDB, output = actor.modDB, actor.output
	setRadius(actor, "Presence")
	setRadius(actor, "Surrounded")
	local distance = m_max(modDB:Sum("BASE", nil, "Multiplier:enemyDistance"), 0)
	modDB.conditions.EnemyInPresence = output.PresenceRadius >= distance
	-- A single enemy only surrounds you if that is enough
	modDB.conditions.Surrounded = m_max(modDB:Sum("BASE", nil, "SurroundedMinimum"), 1) == 1 and output.SurroundedRadius >= distance
end

return steps
