-- Path of Building
--
-- Module: Offence Preparation
-- What a skill gets from its data, supports, flasks and weapons before anything is calculated.
--
local ipairs = ipairs
local m_floor = math.floor
local m_max = math.max
local m_min = math.min

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

steps.start = createStep(function(env, actor, skill, flags, context)
	flags[skill.skillData.showAverage and "showAverage" or "notAverage"] = true
	if flags.disable then
		actor.output.CombinedDPS = 0
		context.isStopped = true
		return
	end
	actor.output.ArmourBreakPerHit = calcLib.val(skill.skillModList, "ArmourBreakPerHit", skill.skillCfg)
end)

steps.skillData = createStep(function(env, actor, skill, flags)
	local prepare = skill.activeEffect.grantedEffect.initialFunc
	if prepare then
		prepare(skill, actor.output, actor.breakdown)
	end
	local conditions, skillData = skill.skillCfg.skillCond, skill.skillData
	conditions.SkillIsTriggered = skillData.triggered
	conditions.SkillIsFocused = skillData.chanceToTriggerOnFocus
	flags.triggered = conditions.SkillIsTriggered and true or flags.triggered
	flags.focused = conditions.SkillIsFocused and true or flags.focused
	for _, value in ipairs(skill.skillModList:List(skill.skillCfg, "SkillData")) do
		skillData[value.key] = value.merge == "MAX" and m_max(value.value, skillData[value.key] or 0) or value.merge ~= "MAX" and value.value
	end
end)

steps.limits = createStep(function(env, actor, skill)
	local modList, output = skill.skillModList, actor.output
	for _, rule in ipairs(rules.transfigurations) do
		if modList:Flag(nil, rule.flag) then
			modList:NewMod("Damage", "INC", m_floor(modList:Sum("INC", nil, rule.pool) * data.misc.Transfiguration), rule.source, rule.damage and ModFlag[rule.damage])
		end
	end
	if actor.modDB:Flag(nil, "Elusive") and modList:Flag(nil, "SupportedByNightblade") then
		modList:NewMod("CritMultiplier", "BASE", m_floor(modList:Sum("BASE", nil, "NightbladeElusiveCritMultiplier") * (output.ElusiveEffectMod / 100)), "Nightblade")
	end
	output.ActiveTrapLimit = modList:Sum("BASE", skill.skillCfg, "ActiveTrapLimit")
	output.ActiveMineLimit = modList:Sum("BASE", skill.skillCfg, "ActiveMineLimit")
	for _, name in ipairs(rules.flaskOutputs) do
		output[name] = env.itemModDB.multipliers[name]
	end
end)

-- Weapons get other base values. No gem has it, and CalcSetup stops with an error for any weapon but a bow, but modifiers mention it.
steps.energyBlade = createStep(function(env, actor, skill)
	if not actor.modDB.conditions.AffectedByEnergyBlade then
		return
	end
	local modList, cfg = skill.skillModList, skill.skillCfg
	local damageMod = calcLib.mod(modList, cfg, "EnergyBladeDamage")
	for hand = 1, 2 do
		local item, weapon = actor.itemList["Weapon " .. hand], actor["weaponData" .. hand]
		local base = item and item.weaponData and item.weaponData[1] and weapon.name and data.getItemBase(weapon.name)
		if base then
			weapon.CritChance = base.weapon.CritChanceBase
			weapon.AttackRate = base.weapon.AttackRateBase * calcLib.mod(modList, cfg, "EnergyBladeAttackSpeed")
			weapon.Range = base.weapon.Range
			for _, damageType in ipairs(rules.damageTypes) do
				for _, bound in ipairs({ "Min", "Max" }) do
					weapon[damageType .. bound] = (base.weapon[damageType .. bound] or 0) + m_floor(modList:Sum("BASE", cfg, "EnergyBlade" .. bound .. damageType) * damageMod)
				end
			end
		end
	end
end)

-- Adds the damage of weapons to spells
---@param getDamage fun(name: string): number By name, such as "FireMin"
local function addWeaponDamage(modList, source, getDamage)
	for _, damageType in ipairs(rules.damageTypes) do
		for _, bound in ipairs({ "Min", "Max" }) do
			modList:NewMod(damageType .. bound, "BASE", m_floor(getDamage(damageType .. bound)), source, ModFlag.Spell)
		end
	end
end

steps.weaponDamage = createStep(function(env, actor, skill)
	local modList, cfg = skill.skillModList, skill.skillCfg
	-- Without a weapon, weaponData1 has the values of unarmed attacks
	local item = actor.itemList["Weapon 1"]
	local hasWeapon = item and item.weaponData and item.weaponData[1]
	if hasWeapon and modList:Flag(nil, "Battlemage") then
		local multiplier = (modList:Max(cfg, "MainHandWeaponDamageAppliesToSpells") or 100) / 100
		addWeaponDamage(modList, "Battlemage", function(name)
			return (actor.weaponData1[name] or 0) * multiplier
		end)
	end

	local spellblade = hasWeapon and modList:Max(cfg, "OneHandWeaponDamageAppliesToSpells")
	local mainHand, offHand = env.data.weaponTypeInfo[actor.weaponData1.type], env.data.weaponTypeInfo[actor.weaponData2.type]
	if spellblade and mainHand.melee and mainHand.oneHand then
		local multiplier = spellblade / 100 * (offHand and 0.6 or 1)
		for _, hand in ipairs({ { "Main Hand", actor.weaponData1 }, offHand and { "Off Hand", actor.weaponData2 } or nil }) do
			addWeaponDamage(modList, "Spellblade " .. hand[1], function(name)
				return (hand[2][name] or 0) * multiplier
			end)
		end
	end

	-- Watch How I Do It, from Tactician. Added here so that only the damage types of the weapon get modifiers.
	local parent = actor.parent
	if parent and actor.modDB:Flag(nil, "GainMainHandDmgFromParent") and parent.itemList["Weapon 1"] then
		local source
		for _, value in ipairs(actor.modDB:Tabulate("FLAG", nil, "GainMainHandDmgFromParent")) do
			source = value.mod.source
		end
		local percent = parent.modDB:Sum("BASE", { source = source }, "Multiplier:MainHandDamageToAllies")
		for _, damageType in ipairs(rules.damageTypes) do
			for _, bound in ipairs({ "Min", "Max" }) do
				local name = damageType .. bound
				if parent.weaponData1[name] then
					modList:NewMod(name, "BASE", 1, source, { type = "PercentStat", stat = name .. "OnWeapon 1", percent = percent, actor = "parent" }, { type = "SkillType", skillType = SkillType.Attack })
				end
			end
		end
	end
end)

-- Integrated Efficiency, from Gemling
steps.supportColours = createStep(function(env, actor, skill)
	local modList = skill.skillModList
	for _, rule in ipairs(rules.supportColours) do
		if modList:Flag(nil, rule.flag) then
			local count = 0
			for _, support in ipairs(skill.supportList) do
				count = count + (support.gemData.grantedEffect.color == rule.color and 1 or 0)
			end
			local mod = actor.modDB:Tabulate("FLAG", nil, rule.flag)[1].mod
			for _, name in ipairs(rule.mods) do
				modList:NewMod(name, "INC", count * mod.value, mod.source)
			end
		end
	end
end)

steps.weaponSpells = createStep(function(env, actor, skill)
	for _, rule in ipairs(rules.weaponSpells) do
		local percent = skill.skillData[rule.key]
		if percent then
			local weapons = { }
			for _, weapon in ipairs({ actor.weaponData1, actor.weaponData2 }) do
				if weapon.type == rule.weapon then
					weapons[#weapons + 1] = weapon
				end
			end
			if weapons[1] then
				addWeaponDamage(skill.skillModList, rule.source, function(name)
					local total = 0
					for _, weapon in ipairs(weapons) do
						total = total + (weapon[name] or 0)
					end
					return total / #weapons * (percent / 100)
				end)
			end
		end
	end
end)

-- Bolts get their number, reload time and cost from the skill that loads them
local function setAmmunition(actor, skill)
	local modList, skillData = skill.skillModList, skill.skillData
	local cost = skill.activeEffect.grantedEffectLevel.cost
	local isLoaded = false
	for _, ammunition in ipairs(actor.activeSkillList) do
		if ammunition.skillTypes[SkillType.CrossbowAmmoSkill] and ammunition.skillCfg.skillGem == skill.skillCfg.skillGem then
			for _, mod in ipairs(ammunition.baseSkillModList) do
				if mod.name == "CrossbowBoltCount" or mod.name == "ReloadSpeed" then
					modList:ReplaceMod(mod.name, mod.type, mod.value, mod.source)
				end
			end
			cost = ammunition.activeEffect.grantedEffectLevel.cost
			isLoaded = true
			break
		end
	end
	if not isLoaded then
		modList:ReplaceMod("CrossbowBoltCount", "BASE", 1, skill.activeEffect.grantedEffect.name)
	end
	skill.activeEffect.grantedEffectLevel.cost = cost
	skillData.boltCount = m_max(modList:Sum("BASE", skill.skillCfg, "CrossbowBoltCount"), isLoaded and 0 or 1)
	local reloadTime = actor.weaponData1.ReloadTime
	skillData.reloadTime = reloadTime and reloadTime / calcLib.mod(modList, skill.skillCfg, "ReloadSpeed", "Speed")
end

steps.ammunition = createStep(function(env, actor, skill, flags)
	local types, modList = skill.skillTypes, skill.skillModList
	if types[SkillType.CrossbowSkill] and not types[SkillType.Grenade] and not types[SkillType.CrossbowAmmoSkill] then
		setAmmunition(actor, skill)
	end
	if types[SkillType.Grenade] then
		actor.modDB:NewMod("DPS", "MORE", m_min(modList:Sum("BASE", skill.skillCfg, "GrenadeActivateTwice"), 100), "Grenade Activate Twice")
	end
	if flags.bothWeaponAttack and skill.skillData.doubleHitsWhenDualWielding then
		modList:NewMod("DPS", "MORE", 100, "Hits with both weapons")
	end
end)

steps.momentum = createStep(function(env, actor, skill)
	local modList, modDB = skill.skillModList, actor.modDB
	if not modList:Flag(nil, "SupportedByMomentum") then
		return
	end
	local name = "Multiplier:MomentumStacks"
	local maximum = modList:Sum("BASE", skill.skillCfg, "MomentumStacksMax")
	local isSet = modDB:HasMod("BASE", nil, name)
	if maximum <= 0 then
		if isSet then
			modDB:ReplaceMod(name, "BASE", 0, "Config")
		end
	elseif not isSet then
		-- Half of what is possible on average
		local extra = modList:Sum("BASE", skill.skillCfg, "MomentumStacksExtra")
		modDB:NewMod(name, "BASE", m_min((maximum + extra) / 2, maximum), "Config", { type = "Condition", var = "Combat" })
	elseif modDB:Sum("BASE", nil, name) > maximum then
		modDB:ReplaceMod(name, "BASE", maximum, "Config", { type = "Condition", var = "Combat" })
	end
end)

return steps
