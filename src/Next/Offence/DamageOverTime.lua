-- Path of Building
--
-- Module: Offence Damage Over Time
-- Damage over time that isn't from ailments: Decay, burning ground, and what the skill deals itself.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local bor = OR64
local band = AND64
local bnot = NOT64
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Offence/Data")
local getResistance = LoadModule("Next/Offence/Resistance")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

local isElemental = { Fire = true, Cold = true, Lightning = true }

local function createCfg(skillCfg, flags, keywordFlags)
	return {
		skillName = skillCfg.skillName,
		skillPart = skillCfg.skillPart,
		skillTypes = skillCfg.skillTypes,
		summonSkillName = skillCfg.summonSkillName,
		slotName = skillCfg.slotName,
		flags = flags,
		keywordFlags = keywordFlags,
	}
end

-- What the enemy takes of the damage
---@param takenCfg table? For modifiers to damage taken
---@param name string? Of the output, which also gets a breakdown
local function getTakenMultiplier(env, actor, damageType, cfg, takenCfg, name)
	local enemyDB, breakdown = actor.enemy.modDB, actor.breakdown
	local resistance
	if damageType == "Physical" then
		resistance = m_max(0, m_min(enemyDB:Sum("BASE", nil, "PhysicalDamageReduction"), data.misc.EnemyPhysicalDamageReductionCap))
	else
		resistance = getResistance(env, actor, damageType, cfg)
	end
	local elemental = isElemental[damageType] and "ElementalDamageTaken" or nil
	local inc = enemyDB:Sum("INC", takenCfg, "DamageTaken", "DamageTakenOverTime", damageType .. "DamageTaken", damageType .. "DamageTakenOverTime", elemental)
	local more = enemyDB:More(takenCfg, "DamageTaken", "DamageTakenOverTime", damageType .. "DamageTaken", damageType .. "DamageTakenOverTime", elemental)
	local multiplier = (1 - resistance / 100) * (1 + inc / 100) * more
	if name then
		actor.output[name] = multiplier
		if breakdown and multiplier ~= 1 then
			local flag = "Enemy" .. damageType .. "ResistEqualToYours"
			local label = env.modDB:Flag(nil, flag) and "Your " .. damageType .. " Resistance" or env.partyMembers.modDB:Flag(nil, flag) and "Party Member " .. damageType .. " Resistance" or damageType
			breakdown[name] = breakdown.effMult(damageType, resistance, 0, inc, multiplier, more, label, true)
		end
	end
	return multiplier
end

---@param multiplierCfg table? For the damage over time multiplier
---@return number inc, number more, number multiplier In percent
local function getModifiers(store, damageType, cfg, multiplierCfg)
	local elemental = isElemental[damageType] and "ElementalDamage" or nil
	return store:Sum("INC", cfg, "Damage", damageType .. "Damage", elemental), store:More(cfg, "Damage", damageType .. "Damage", elemental),
		store:Override(multiplierCfg, "DotMultiplier") or store:Sum("BASE", multiplierCfg, "DotMultiplier") + store:Sum("BASE", multiplierCfg, damageType .. "DotMultiplier")
end

steps.decay = createStep(function(env, actor, skill, flags, context)
	local output, breakdown, skillData = actor.output, actor.breakdown, skill.skillData
	-- The total for the whole build is worked out before the skills
	if output.DecayUptimeRatio then
		flags.decayInteraction = true
		output.DecayInflicted = skill.decayInflicted
	end
	if not context.canDealDamageOverTime or not skillData.decay or not context.canDeal.Chaos then
		return
	end
	flags.decay = true
	local cfg = createCfg(skill.skillCfg, ModFlag.Dot, bor(band(skill.skillCfg.keywordFlags, bnot(KeywordFlag.Hit)), KeywordFlag.ChaosDot))
	skill.decayCfg = cfg
	local taken = env.mode_effective and getTakenMultiplier(env, actor, "Chaos", cfg, nil, "DecayEffMult") or 1
	-- CalcOffence looks up the multiplier without what the damage is, through a variable that doesn't exist there
	local inc, more, multiplier = getModifiers(skill.skillModList, "Chaos", cfg, nil)
	output.DecayDPS = skillData.decay * (1 + inc / 100) * more * (1 + multiplier / 100) * taken
	output.DecayDuration = 8 * context.debuffDurationMult
	if breakdown then
		breakdown.DecayDPS = { }
		breakdown.dot(breakdown.DecayDPS, skillData.decay, inc, more, multiplier, nil, nil, taken, output.DecayDPS)
		if output.DecayDuration ~= 8 then
			breakdown.DecayDuration = {
				"8.00s ^8(base duration)",
				s_format("/ %.2f ^8(debuff expires slower/faster)", 1 / context.debuffDurationMult),
				s_format("= %.2fs", output.DecayDuration),
			}
		end
	end
end)

-- Only the strongest one counts
---@param ground string "Burning" or "Caustic"
---@param flag string Output that tells that it comes from an ailment
local function setGround(output, ground, flag, damage)
	local name = ground .. "GroundDPS"
	if not output[name] or output[name] < damage then
		output[name] = damage
		output[flag] = false
	end
end

-- Left behind by moving
steps.burningGround = createStep(function(env, actor, skill, flags, context)
	local base = actor.modDB:Sum("BASE", nil, "DropsBurningGround")
	if base <= 0 or not context.canDealDamageOverTime or not context.canDeal.Fire then
		return
	end
	local cfg = { flags = ModFlag.Dot, keywordFlags = KeywordFlag.FireDot }
	local taken = env.mode_effective and getTakenMultiplier(env, actor, "Fire", cfg, { flags = ModFlag.Dot, keywordFlags = 0 }) or 1
	local inc, more, multiplier = getModifiers(actor.modDB, "Fire", cfg, cfg)
	setGround(actor.output, "Burning", "BurningGroundFromIgnite", base * (1 + inc / 100) * more * (1 + multiplier / 100) * taken)
end)

-- Damage of the skill in a second, and what part of it is only there while the enemy has Decay
---@return number base, number? bonus
local function getBaseDamage(skill, flags, context, output, damageType)
	local skillData = skill.skillData
	if not context.canDeal[damageType] then
		return 0
	end
	local base, bonus = skillData[damageType .. "Dot"] or 0, skillData[damageType .. "DotIfDecay"]
	if bonus then
		-- The skill removes Decay, so it lasts as long as that does
		flags.removesDecay = true
		output.DecayBonusUptime = (output.DecayUptimeRatio or 0) / 100
		base = base + bonus * output.DecayBonusUptime
	end
	return base, bonus
end

steps.damageOverTime = createStep(function(env, actor, skill, flags, context)
	local modList, output, breakdown, skillData, skillCfg = skill.skillModList, actor.output, actor.breakdown, skill.skillData, skill.skillCfg
	local cfg = createCfg(skillCfg, bor(ModFlag.Dot, skillCfg.flags), band(skillCfg.keywordFlags, bnot(KeywordFlag.Hit)))
	for _, name in ipairs({ "Area", "Projectile", "Spell", "Attack", "Hit" }) do
		-- Only when it has the flag. OR64 and AND64 give another number each time for traps, whose flag is the highest one of 32,
		-- so this never finds it for them, and their damage over time counts as a hit. As in CalcOffence.
		if not skillData["dotIs" .. name] and bor(cfg.flags, ModFlag[name]) == cfg.flags then
			cfg.flags = band(cfg.flags, bnot(ModFlag[name]))
		end
	end
	local takenCfg = copyTable(cfg, true)
	if skillData.dotIsSpell then
		-- What makes modifiers for spells apply doesn't change what the enemy takes
		takenCfg.flags = band(takenCfg.flags, bnot(ModFlag.Spell))
	end
	skill.dotCfg = cfg
	context.dotCfg = cfg
	output.TotalDotInstance = 0
	local prepare = context.canDealDamageOverTime and skill.activeEffect.grantedEffect.preDotFunc
	if prepare then
		prepare(skill, output, breakdown)
	end

	local aura = skill.skillTypes[SkillType.Aura] and not skill.skillTypes[SkillType.RemoteMined]
	for _, damageType in ipairs(rules.damageTypes) do
		local name = damageType .. "Dot"
		local typeCfg = copyTable(cfg, true)
		typeCfg.keywordFlags = bor(typeCfg.keywordFlags, KeywordFlag[name])
		skill["dot" .. damageType .. "Cfg"] = typeCfg
		local base, bonus = getBaseDamage(skill, flags, context, output, damageType)
		if context.canDealDamageOverTime and (base > 0 or (output[name] or 0) > 0) then
			flags.dot = true
			local taken = env.mode_effective and getTakenMultiplier(env, actor, damageType, typeCfg, takenCfg, name .. "EffMult") or 1
			local inc, more, multiplier = getModifiers(modList, damageType, typeCfg, typeCfg)
			if modList:Flag(nil, "dotIsHeraldOfAsh") then
				-- They are part of the hit that it comes from
				inc = inc - modList:Sum("INC", skillCfg, "Damage", damageType .. "Damage", isElemental[damageType] and "ElementalDamage" or nil)
			end
			local auraMod = aura and calcLib.mod(modList, typeCfg, "AuraEffect") * calcLib.mod(modList, skillCfg, "Magnitude")
			local total = base * (1 + inc / 100) * more * (1 + multiplier / 100) * (auraMod or 1) * taken
			local existing = output[name] or 0
			if existing == 0 then
				output[name] = total
			end
			output.TotalDotInstance = m_min(output.TotalDotInstance + total + existing, data.misc.DotDpsCap)
			if breakdown then
				local lines = { }
				if bonus then
					lines = {
						"Base damage per second:",
						s_format("%.1f ^8(base damage)", base - bonus * output.DecayBonusUptime),
						s_format("+ %.1f ^8(extra damage while target has Decay)", bonus),
						s_format("x %.2f ^8(Decay uptime)", output.DecayBonusUptime),
						s_format("= %.1f", base),
					}
				end
				breakdown[name] = lines
				breakdown.dot(lines, base, inc, more, multiplier, nil, auraMod, taken, total)
			end
		end
	end
end)

-- For skills that can be on the enemy several times
local function setStackedDamage(actor, skill, context)
	local output, keywords = actor.output, context.dotCfg.keywordFlags
	-- Traps and mines are used at a speed of their own
	local speed = band(keywords, KeywordFlag.Mine) ~= 0 and output.MineLayingSpeed or band(keywords, KeywordFlag.Trap) ~= 0 and output.TrapThrowingSpeed or output.Speed
	local quantity = context.quantityMultiplier
	output.TotalDot = m_min(output.TotalDotInstance * speed * output.Duration * output.DpsMultiplier * quantity, data.misc.DotDpsCap)
	if actor.breakdown then
		local lines = {
			s_format("%.1f ^8(Damage per Instance)", output.TotalDotInstance),
			s_format("x %.2f ^8(hits per second)", speed),
			s_format("x %.2f ^8(skill duration)", output.Duration),
		}
		if output.DpsMultiplier ~= 1 then
			t_insert(lines, s_format("x %g ^8(DPS multiplier for this skill)", output.DpsMultiplier))
		end
		if quantity > 1 then
			t_insert(lines, s_format("x %g ^8(quantity multiplier for this skill)", quantity))
		end
		t_insert(lines, s_format("= %.1f", output.TotalDot))
		actor.breakdown.TotalDot = lines
	end
end

steps.totalDamageOverTime = createStep(function(env, actor, skill, flags, context)
	local modList, output = skill.skillModList, actor.output
	output.TotalDot = output.TotalDotInstance
	output.TotalDotCalcSection = output.TotalDotInstance
	if modList:Flag(nil, "DotCanStack") then
		flags.DotCanStack = true
		setStackedDamage(actor, skill, context)
		output.TotalDotCalcSection = output.TotalDot
	elseif modList:Flag(nil, "dotIsBurningGround") then
		output.TotalDot = 0
		setGround(output, "Burning", "BurningGroundFromIgnite", output.TotalDotInstance)
	elseif modList:Flag(nil, "dotIsCausticGround") then
		output.TotalDot = 0
		setGround(output, "Caustic", "CausticGroundFromPoison", output.TotalDotInstance)
	elseif flags.totem and modList:Flag(nil, "DotCanStackAsTotems") then
		flags.DotCanStack = true
	end
end)

return steps
