-- Path of Building
--
-- Module: Ailment Chances
-- How likely a hit is to inflict each ailment, and how much it builds up those that take several hits.
--
local ipairs = ipairs
local m_floor = math.floor
local m_min = math.min
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Ailments/Data")
local source = LoadModule("Next/Ailments/Source")
local createStep = LoadModule("Next/Ailments/Step")

local steps = { }

local function setChance(output, ailment, onHit, onCrit)
	output[ailment .. "ChanceOnHit"] = onHit
	output[ailment .. "ChanceOnCrit"] = onCrit
end

-- Whether hits of the skill can inflict it at all
local function isPossible(skill, flags, hit, ailment)
	return flags.hit and source.isAllowed(skill, flags, ailment) and not skill.skillModList:Flag(hit.pass.cfg, "Cannot" .. ailment)
end

steps.flatChances = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, cfg, output = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, hit.pass.output
	for _, name in ipairs(rules.unused) do
		output[name] = 0
	end
	for _, ailment in ipairs(rules.flatChance) do
		local name = ailment .. "Chance"
		local canInflict = isPossible(skill, flags, hit, ailment)
		if canInflict then
			local chances = { }
			for index, isCrit in ipairs({ false, true }) do
				cfg.skillCond.CriticalStrike = isCrit
				local base = modList:Sum("BASE", cfg, name, "AilmentChance") + enemyDB:Sum("BASE", nil, "Self" .. name)
				local inc, more = modList:Sum("INC", cfg, name, "AilmentChance"), modList:More(cfg, name, "AilmentChance")
				chances[index] = m_min(100, modList:Override(cfg, name) or base * (1 + inc / 100) * more)
			end
			-- The condition for critical hits stays on, so everything after this counts as one, as in CalcOffence
			setChance(output, ailment, chances[1], chances[2])
		else
			setChance(output, ailment, 0, 0)
		end
		flags["inflict" .. ailment] = canInflict and true or false
	end
end)

steps.chill = createStep(function(env, actor, skill, flags, hit)
	local output, minimum = hit.pass.output, hit.offence.enemyThreshold / data.gameConstants.ChillEffectMultiplier
	output.chillMinimumThreshold = minimum
	-- Critical hits don't count here
	local isInflicted = source.getAverage(skill, flags, hit, "Chill", data.defaultAilmentDamageTypes.Chill.ScalesFrom) > minimum
	setChance(output, "Chill", isInflicted and 100 or 0, isInflicted and 100 or 0)
	flags.inflictChill = isInflicted
	-- These build up instead
	setChance(output, "Freeze", 0, 0)
	flags.inflictFreeze = false
	flags.inflictElectrocute = false
end)

steps.buildup = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, cfg = skill.skillModList, actor.enemy.modDB, hit.pass.cfg
	for _, rule in ipairs(rules.buildup) do
		local name = rule.name .. "Buildup"
		local threshold = m_floor(data.monsterPoiseThresholdTable[env.enemyLevel] * calcLib.mod(enemyDB, nil, unpack(rule.thresholds)))
		local range = source.getBuildupRange(skill, flags, hit, rule.name, data.buildupTypes[rule.name].ScalesFrom)
		local isOther = rule.insteadFlag and modList:Flag(cfg, rule.insteadFlag)
		local inc = isOther and modList:Sum("INC", cfg, "EnemyImmobilisationBuildup") or modList:Sum("INC", cfg, "Enemy" .. name, "EnemyImmobilisationBuildup")
		local more = modList:More(cfg, "Enemy" .. name, "EnemyImmobilisationBuildup") * calcLib.mod(enemyDB, nil, unpack(rule.taken))
		local perDamage = data.gameConstants[rule.name .. "DamageScale"] / threshold * (1 + inc / 100) * more * 100
		local canInflict = flags.hit and not flags.fakeHit and not modList:Flag(cfg, "Cannot" .. rule.name)
		actor.output[name .. "Avg"] = canInflict and range.average * perDamage or 0
		if actor.breakdown then
			actor.breakdown[name] = {
				"Enemy level: " .. env.enemyLevel .. (env.configInput.enemyLevel and " ^8(overridden from the Configuration tab" or " ^8(can be overridden in the Configuration tab)"),
				"Enemy poise: " .. threshold,
				"",
				"Regular Hit " .. rule.name .. " buildup",
				s_format("Min: %.1f%%", range.hitMin * perDamage),
				s_format("Max: %.1f%%", range.hitMax * perDamage),
				s_format("Avg: %.1f%%", range.hitAverage * perDamage),
				"",
				"Crit " .. rule.name .. " buildup",
				s_format("Crit Min: %.1f%%", range.critMin * perDamage),
				s_format("Crit Max: %.1f%%", range.critMax * perDamage),
				s_format("Crit Avg: %.1f%%", range.critAverage * perDamage),
				"",
				"Average " .. rule.name .. " buildup",
				s_format("= %.1f%%", range.average * perDamage),
			}
		end
	end
end)

steps.scalingChances = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, cfg, output, total = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, hit.pass.output, actor.output
	for _, rule in ipairs(rules.scalingChance) do
		local ailment, name = rule.name, rule.name .. "Chance"
		local range = source.getRange(skill, flags, hit, ailment, data.defaultAilmentDamageTypes[ailment].ScalesFrom, rule.isAfterMitigation)
		local base = modList:Sum("BASE", cfg, "Enemy" .. name, "AilmentChance") + enemyDB:Sum("BASE", nil, "Self" .. name)
		local inc = modList:Sum("INC", cfg, "Enemy" .. name, "AilmentChance") + enemyDB:Sum("INC", nil, "Self" .. name)
		local more = modList:More(cfg, "Enemy" .. name, "AilmentChance") * enemyDB:More(nil, "Self" .. name)
		local function getChance(min, max)
			local fromDamage = (min + (max - min) / 2) / hit.offence.enemyThreshold * data.gameConstants[name .. "Multiplier"]
			return (fromDamage + base) * (1 + inc / 100) * more
		end
		local onHit, onCrit = getChance(range.hitMin, range.hitMax), getChance(range.critMin, range.critMax)
		if rule.addsUp then
			-- Every hit adds this much Flammability for a while, and the chance is the total of it
			local hitRate = output.HitChance / 100 * (total.HitSpeed or total.Speed) * output.DpsMultiplier
			local average = onHit * (1 - output.CritChance / 100) + onCrit * output.CritChance / 100
			local others = average * m_max(hitRate * data.gameConstants.BaseFlammabilityDuration - 1, 0)
			onHit, onCrit = onHit + others, onCrit + others
		end
		if isPossible(skill, flags, hit, ailment) then
			setChance(output, ailment, m_min(100, onHit), m_min(100, onCrit))
		else
			setChance(output, ailment, 0, 0)
		end
		if output[name .. "OnHit"] + (modList:Flag(cfg, "NeverCrit") and 0 or output[name .. "OnCrit"]) > 0 then
			flags["inflict" .. ailment] = true
		end
	end
end)

steps.exposure = createStep(function(env, actor, skill, flags, hit)
	local modList, cfg = skill.skillModList, hit.pass.cfg
	for _, element in ipairs({ "Fire", "Cold", "Lightning" }) do
		if modList:Sum("BASE", cfg, element .. "ExposureChance") > 0 or modList:Flag(cfg, "InflictExposure") then
			flags["apply" .. element .. "Exposure"] = true
		end
	end
end)

-- The configuration can leave out ailments of hits that aren't critical
steps.mode = createStep(function(env, actor, skill, flags, hit)
	if env.configInput.ailmentMode == "CRIT" then
		for _, ailment in ipairs(data.ailmentTypeList) do
			hit.pass.output[ailment .. "ChanceOnHit"] = 0
		end
	end
end)

return steps
