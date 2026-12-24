-- Path of Building
--
-- Module: Calculate Enemy Ailments
-- Chill and shock on the enemy, and exposure.
--
local ipairs = ipairs
local m_floor = math.floor
local m_max = math.max
local m_min = math.min
local t_insert = table.insert

local rules = LoadModule("Next/Calculate/Data")

local steps = { }

local function getStackLimit(modDB, name)
	return modDB:Override(nil, name .. "StacksMax") or modDB:Sum("BASE", nil, name .. "StacksMax")
end

local function getStacks(env, name)
	return m_min(env.enemyDB:Sum("BASE", nil, "Multiplier:" .. name .. "Stacks"), getStackLimit(env.modDB, name))
end

-- What an ailment does to the enemy. Each adds modifiers to a list.
local consequences = { }

function consequences.Chill(env, value, add, context)
	local modDB, output, chilled = env.modDB, env.player.output, { type = "Condition", var = "Chilled" }
	-- Reduced Slowing Potency, such as on Unique enemies, lessens the slow but not the Chill magnitude
	local slow = value * calcLib.mod(env.enemyDB, nil, "SlowEffectOnSelf")
	if not modDB:Flag(nil, "ChillCanStack") then
		add("ActionSpeed", -slow, "Chill", chilled)
	else
		output.CurrentChill = value * getStacks(env, "Chill")
		if env.player.breakdown then
			-- CalcPerform counts the stacks of shock here, and only when there is a breakdown
			add("ActionSpeed", -slow, "Chill Stacks", chilled, { type = "Multiplier", var = "ShockStacks", limit = getStackLimit(modDB, "Shock") })
		end
	end
	if output.HasBonechill and (context.isBonechillGuaranteed or env.enemyDB:Sum("BASE", nil, "ChillVal") > 0) then
		add("ColdDamageTaken", value, "Bonechill", chilled)
	end
	if modDB:Flag(nil, "ChillEffectIncDamageTaken") then
		add("DamageTaken", value, "Asphyxia's Wrath", chilled)
	end
end

function consequences.Shock(env, value, add)
	local modDB, output, shocked = env.modDB, env.player.output, { type = "Condition", var = "Shocked" }
	if not modDB:Flag(nil, "ShockCanStack") then
		add("DamageTaken", value, "Shock", shocked)
		return
	end
	local stacks = { type = "Multiplier", var = "ShockStacks", limit = getStackLimit(modDB, "Shock") }
	output.ShockStackCount = getStacks(env, "Shock")
	output.CurrentShock = value * output.ShockStackCount
	add("DamageTaken", value, "Shock", shocked, stacks)
	if env.player.breakdown then
		add("DamageTakenByShock", value, "Shock Stacks", shocked, stacks)
	end
end

-- The strongest of everything that applies the ailment
local function getStrongest(env, ailment)
	local modDB, enemyDB, main, id = env.modDB, env.enemyDB, env.player.mainSkill, ailment.id
	local strongest, minimum = 0, 0
	for _, value in ipairs(modDB:Tabulate("BASE", nil, id .. "Base", id .. "Override", id .. "Minimum")) do
		local mod = value.mod
		local effect = mod.value
		if mod.name == id .. "Override" then
			enemyDB:NewMod("Condition:" .. ailment.condition, "FLAG", true, mod.source)
		else
			effect = effect * calcLib.mod(main.skillModList, main.skillCfg, "Enemy" .. id .. "Magnitude", "AilmentMagnitude") * calcLib.mod(enemyDB, nil, "Self" .. id .. "Magnitude", "AilmentMagnitude")
			modDB:NewMod(id .. "Override", "BASE", effect, mod.source, mod.flags, mod.keywordFlags, unpack(mod))
			if mod.name == id .. "Minimum" then
				minimum = minimum + effect
			end
		end
		strongest = m_max(strongest, effect, minimum)
	end
	return m_max(strongest, enemyDB:Sum("BASE", nil, id .. "Val"))
end

local function getMaximum(env, id)
	local maximum = env.modDB:Override(nil, id .. "Max")
	if maximum then
		return maximum
	end
	maximum = 0
	for _, skill in ipairs(env.player.activeSkillList) do
		maximum = m_max(maximum, data.nonDamagingAilment[id].max + skill.baseSkillModList:Sum("BASE", nil, id .. "Max"))
	end
	return maximum
end

function steps.enemyAilments(env, actor, context)
	local enemyDB, output = env.enemyDB, env.player.output
	for _, ailment in ipairs(rules.enemyAilments) do
		local id, already = ailment.id, "Condition:Already" .. ailment.condition
		if not enemyDB:Flag(nil, already) then
			local strongest = getStrongest(env, ailment)
			local power = 10 ^ data.nonDamagingAilment[id].precision
			output["Maximum" .. id] = getMaximum(env, id)
			output["Current" .. id] = m_floor(m_min(strongest, output["Maximum" .. id]) * power) / power
			local mods = { }
			consequences[id](env, output["Current" .. id], function(name, value, source, ...)
				t_insert(mods, modLib.createMod(name, "INC", value, source, ...))
			end, context)
			for _, mod in ipairs(mods) do
				enemyDB:AddMod(mod)
			end
			enemyDB:NewMod(already, "FLAG", true, { type = "Condition", var = ailment.condition }) -- so that it doesn't apply again for minions
		end
	end
	for _, ailment in ipairs(rules.enemyAilments) do
		local name = "Multiplier:" .. ailment.id .. "Effect"
		local known, current = enemyDB:Sum("BASE", nil, name), output["Current" .. ailment.id]
		if known < current then
			enemyDB:NewMod(name, "BASE", current - known, "")
		end
	end
end

-- Exposure effect of the skill that an exposure comes from
local function getSkillEffect(env, source, element)
	local most = 0
	for _, skill in ipairs(env.player.activeSkillList) do
		local modList, applies = skill.skillModList, false
		if source == "Config" then
			-- For exposure from the configuration it can be any skill that is able to apply it
			applies = modList:HasMod("BASE", skill.skillCfg, element .. "ExposureChance") or modList:HasMod("FLAG", skill.skillCfg, "InflictExposure")
		else
			for _, effect in ipairs(skill.effectList or { }) do
				applies = applies or effect.grantedEffect.modSource == source
			end
		end
		if applies then
			most = m_max(most, modList:Sum("INC", { source = "Skill" }, element .. "ExposureEffect"))
		end
	end
	return most
end

function steps.exposure(env)
	local modDB, enemyDB = env.modDB, env.enemyDB
	for _, rule in ipairs(rules.exposures) do
		local element = rule.element
		if not modDB:Flag(nil, "ElementalEquilibrium") or not enemyDB:Flag(nil, rule.hit) then
			local extra, inc = modDB:Sum("BASE", nil, "ExtraExposure", "Extra" .. element .. "Exposure"), modDB:Sum("INC", nil, element .. "ExposureEffect")
			local more = enemyDB:More(nil, "ExposureEffectOnSelf")
			local magnitude, source = 0, ""
			for _, entry in ipairs(enemyDB:Tabulate("BASE", nil, element .. "Exposure")) do
				-- Each on its own, so that the effect of a skill only counts for what comes from it
				local value = m_floor((entry.value + extra) * ((inc + getSkillEffect(env, entry.mod.source, element)) / 100 + 1) * more)
				if value > magnitude then
					magnitude, source = value, entry.mod.source
				end
			end
			if magnitude > 0 then
				magnitude = m_max(magnitude, modDB:Override(nil, "ExposureMin") or 0)
				enemyDB:NewMod("Condition:Has" .. element .. "Exposure", "FLAG", true, "")
				enemyDB:NewMod("Condition:HasExposure", "FLAG", true, "")
				enemyDB:NewMod(element .. "Resist", "BASE", -magnitude, source)
				modDB:NewMod("Condition:AppliedExposureRecently", "FLAG", true, "")
			end
		end
	end
end

return steps
