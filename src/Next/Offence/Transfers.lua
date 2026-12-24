-- Path of Building
--
-- Module: Offence Transfers
-- Modifiers that also apply to something else, as listed in Data.lua.
--
local ipairs = ipairs
local m_floor = math.floor
local t_insert = table.insert
local bor = OR64
local band = AND64
local bnot = NOT64

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

local function combine(flags, names)
	local result = 0
	for _, name in ipairs(names or { }) do
		result = bor(result, flags[name])
	end
	return result
end

local function hasTagForType(mod, skillType)
	for _, tag in ipairs(mod) do
		if tag.type == "SkillType" then
			for _, listed in ipairs(tag.skillTypeList or { }) do
				if listed == skillType then
					return true
				end
			end
			if tag.skillType == skillType then
				return true
			end
		end
	end
	return false
end

-- Modifiers that you give to your minions, or only those for companions
local function getMinionMods(skill, isForCompanions)
	local mods = { }
	if not isForCompanions then
		for _, value in ipairs(skill.skillModList:List(skill.skillCfg, "MinionModifier")) do
			t_insert(mods, value.mod)
		end
		return mods
	end
	-- They only apply to skills that create companions, so this looks as if the skill was one. With a list of types of its own, because the
	-- one of the skill is used again.
	local cfg = copyTable(skill.skillCfg, true)
	cfg.skillTypes = copyTable(cfg.skillTypes, true)
	cfg.skillTypes[SkillType.CreatesCompanion] = true
	for _, value in ipairs(skill.skillModList:Tabulate("LIST", cfg, "MinionModifier")) do
		if value.value and value.value.mod and hasTagForType(value.mod, SkillType.CreatesCompanion) then
			t_insert(mods, value.value.mod)
		end
	end
	return mods
end

local function getSourceMods(skill, rule, modType)
	local mods = { }
	if rule.minions then
		for _, mod in ipairs(getMinionMods(skill, rule.minions == "companions")) do
			if mod.name == rule.from and mod.type == modType then
				t_insert(mods, mod)
			end
		end
	else
		local cfg = { flags = rule.flags and combine(ModFlag, rule.flags), keywordFlags = rule.keywords and combine(KeywordFlag, rule.keywords) }
		for _, value in ipairs(skill.skillModList:Tabulate(modType, cfg, rule.from)) do
			t_insert(mods, value.mod)
		end
	end
	return mods
end

local function applies(rule, mod)
	if rule.orNone and mod.flags == 0 then
		return true
	end
	for _, name in ipairs(rule.has or { }) do
		if band(mod.flags, ModFlag[name]) == 0 then
			return false
		end
	end
	return not rule.hasKeyword or band(mod.keywordFlags, KeywordFlag[rule.hasKeyword]) ~= 0
end

local function transferMod(env, skill, rule, mod, multiplier)
	if rule.isForMinion then
		env.minion.modDB:NewMod(rule.to, mod.type, mod.value, mod.source)
		return
	end
	local flags = rule.only and combine(ModFlag, rule.only) or bor(band(mod.flags, bnot(combine(ModFlag, rule.without))), combine(ModFlag, rule.with))
	local keywords = rule.withoutKeyword and band(mod.keywordFlags, bnot(KeywordFlag[rule.withoutKeyword])) or mod.keywordFlags
	local value = rule.halved and m_floor(mod.value / 2) or mod.value * multiplier
	skill.skillModList:NewMod(rule.to, mod.type, value, mod.source, flags, keywords, unpack(calcLib.getConvertedModTags(mod, multiplier, rule.minions == "all")))
	if rule.replacesStrength and mod.source == "Strength" then
		skill.skillModList:ReplaceMod("PhysicalDamage", "INC", 0, "Strength", ModFlag.Melee)
		skill.skillModList:ReplaceMod("PhysicalDamage", "INC", 0, "Strength", bor(ModFlag.Attack, ModFlag.Projectile))
	end
end

steps.transfers = createStep(function(env, actor, skill)
	local modList = skill.skillModList
	for _, rule in ipairs(rules.transfers) do
		local isOn
		if rule.flag then
			isOn = modList:Flag(nil, rule.flag) or rule.withSkill and modList:Flag(skill.skillCfg, rule.flag)
		else
			isOn = skill.skillData[rule.skillData]
		end
		if isOn and rule.output then
			local flag = actor.modDB:Tabulate("FLAG", nil, rule.flag)[1]
			if flag then
				modList:NewMod(rule.to, "INC", actor.output[rule.output], flag.mod.source)
			end
		elseif isOn then
			-- Several sources don't add up, so only the largest one counts
			local multiplier = (rule.improved and modList:Max(skill.skillCfg, rule.improved) or 100) / 100
			for _, modType in ipairs(rule.types or { "INC" }) do
				for _, mod in ipairs(getSourceMods(skill, rule, modType)) do
					if applies(rule, mod) then
						transferMod(env, skill, rule, mod, multiplier)
					end
				end
			end
		end
	end
end)

steps.randomTypes = createStep(function(env, actor, skill, flags)
	local modList, cfg = skill.skillModList, skill.skillCfg
	local mode = env.configInput.physMode or "AVERAGE"
	local total = 0
	for _, rule in ipairs(rules.randomTypes) do
		total = total + modList:Sum("BASE", cfg, rule.from)
	end
	if total <= 0 then
		return
	end
	flags.randomPhys = true
	for _, rule in ipairs(rules.randomTypes) do
		-- All types equally, unless the configuration picks one of them
		local types = rule.types
		for _, damageType in ipairs(rule.types) do
			if damageType:upper() == mode then
				types = { damageType }
			end
		end
		for _, value in ipairs(modList:Tabulate("BASE", cfg, rule.from)) do
			local mod = value.mod
			for _, damageType in ipairs(types) do
				modList:NewMod(rule.to .. damageType, "BASE", mod.value / #types, mod.source, mod.flags, mod.keywordFlags, unpack(mod))
			end
		end
	end
end)

return steps
