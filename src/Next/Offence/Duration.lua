-- Path of Building
--
-- Module: Offence Duration
-- How long a skill lasts, and what builds up over that time.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local m_ceil = math.ceil
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- What a duration lasts, in server ticks
---@param debuffMult number? For debuffs on enemies on which they run out faster or slower
---@param showMod boolean? Whether the modifier is listed. Default is when it changes something
local function setDuration(actor, name, base, mod, debuffMult, showMod, minimumTicks)
	local rate = data.misc.ServerTickRate
	local duration = m_max(m_ceil(base * mod * (debuffMult or 1) * rate), minimumTicks or 0) / rate
	actor.output[name] = duration
	if actor.breakdown and duration ~= base then
		local lines = { s_format("%.2fs ^8(base)", base) }
		actor.breakdown[name] = lines
		if showMod then
			t_insert(lines, s_format("x %.4f ^8(duration modifier)", mod))
		end
		if debuffMult and debuffMult ~= 1 then
			t_insert(lines, s_format("/ %.3f ^8(debuff expires slower/faster)", 1 / debuffMult))
		end
		t_insert(lines, "rounded up to nearest server tick")
		t_insert(lines, s_format("= %.3fs", duration))
	end
	return duration ~= base
end

steps.duration = createStep(function(env, actor, skill, flags, context)
	local modList, cfg, output, breakdown, skillData = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown, skill.skillData
	local debuffMult = env.mode_effective and 1 / m_max(data.misc.BuffExpirationSlowCap, calcLib.mod(actor.enemy.modDB, cfg, "BuffExpireFaster")) or 1
	context.debuffDurationMult = debuffMult
	local mineDuration = skillData.mineDurationAppliesToSkill and "MineDuration" or nil

	for _, rule in ipairs(rules.durations) do
		local base = (skillData[rule.base] or 0) + modList:Sum("BASE", cfg, "Duration", rule.mods)
		local mod = m_max(calcLib.mod(modList, cfg, "Duration", rule.mods, "DamagingAilmentDuration", mineDuration), 0)
		local isChanged
		if rule.isPrimary then
			output.DurationMod = mod
		end
		if base > 0 and not (rule.isPrimary and skill.minion and modList:Flag(cfg, skill.minion.type .. "PermanentDuration")) then
			-- Whether the modifier is listed depends on the one for the first duration, as in CalcOffence
			isChanged = setDuration(actor, rule.output, base, mod, skillData[rule.debuff] and debuffMult, output.DurationMod ~= 1)
		end
		if breakdown and (rule.isPrimary or isChanged) then
			local lines = breakdown.mod(modList, cfg, "Duration", rule.mods, "DamagingAilmentDuration", mineDuration)
			breakdown[rule.modOutput] = lines
			if lines and (not rule.isPrimary or skillData.durationSecondary) then
				t_insert(lines, 1, rule.label)
			end
		end
	end

	local otherMod = m_max(calcLib.mod(modList, cfg, "Duration", "DamagingAilmentDuration"), 0)
	if (skillData.auraDuration or 0) > 0 then
		setDuration(actor, "AuraDuration", skillData.auraDuration, otherMod, nil, true)
	end
	if (skillData.reserveDuration or 0) > 0 then
		setDuration(actor, "ReserveDuration", skillData.reserveDuration, otherMod, nil, true)
	end
	if (skillData.soulPreventionDuration or 0) > 0 then
		local mod = calcLib.mod(modList, cfg, "SoulGainPreventionDuration", skillData.skillEffectAppliesToSoulGainPrevention and "Duration" or "DamagingAilmentDuration", mineDuration)
		setDuration(actor, "SoulGainPreventionDuration", skillData.soulPreventionDuration, m_max(mod, 0), nil, true, 1)
	end

	local totemBase, rate = modList:Sum("BASE", cfg, "TotemDuration"), data.misc.ServerTickRate
	output.TotemDurationMod = m_max(calcLib.mod(modList, cfg, "TotemDuration"), 0)
	output.TotemDuration = m_ceil(totemBase * output.TotemDurationMod * rate) / rate
	if breakdown then
		breakdown.TotemDurationMod = breakdown.mod(modList, cfg, "TotemDuration")
		breakdown.TotemDuration = { s_format("%.2fs ^8(base)", totemBase) }
		if output.TotemDurationMod ~= 1 then
			t_insert(breakdown.TotemDuration, s_format("x %.4f ^8(duration modifier)", output.TotemDurationMod))
		end
		t_insert(breakdown.TotemDuration, "rounded up to nearest server tick")
		t_insert(breakdown.TotemDuration, s_format("= %.3fs", output.TotemDuration))
	end
end)

steps.uptime = createStep(function(env, actor, skill)
	local output, breakdown = actor.output, actor.breakdown
	local cooldown = output.Cooldown or 0
	-- Gaining souls is not supported, so there is none for Vaal skills
	if cooldown == 0 or skill.skillTypes[SkillType.Vaal] then
		return
	end
	local startsAfter = skill.skillModList:Flag(skill.skillCfg, "NoCooldownRecoveryInDuration")
	for _, name in ipairs(rules.uptimes) do
		local duration = output[name] or 0
		if duration ~= 0 then
			output[name .. "Uptime"] = m_min(duration / (cooldown + (startsAfter and duration or 0)), 1) * 100
			if breakdown then
				breakdown[name .. "Uptime"] = {
					startsAfter and s_format("%.2fs / (%.2fs + %.2fs)", duration, cooldown, duration) or s_format("%.2fs / %.2fs", duration, cooldown),
					s_format("= %d%%", output[name .. "Uptime"]),
				}
			end
		end
	end
end)

steps.detonation = createStep(function(env, actor, skill)
	local modList, cfg, output, breakdown = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown
	if skill.skillTypes[SkillType.DetonatesAfterTime] then
		local base = modList:Sum("BASE", cfg, "DetonationTime")
		local inc, more = calcLib.mods(modList, cfg, "DetonationTime")
		output.DetonationTime = base * inc * more
		if breakdown then
			breakdown.DetonationTime = { }
			breakdown.multiChain(breakdown.DetonationTime, {
				base = { "%.2fs ^8(base)", base },
				{ "%.2f ^8(increased/reduced detonation time)", inc },
				{ "%.2f ^8(more/less detonation time)", more },
				total = s_format("= %.2fs", output.DetonationTime),
			})
		end
		-- Areas that detonate once each, such as the Jagged Ground of Earthquake
		if skill.skillData.hitRateLimitedByDetonation then
			local limit, additional = modList:Sum("BASE", cfg, "ActiveEarthquakeLimit"), modList:Sum("BASE", cfg, "SkillLimit")
			output.ActiveEarthquakeLimit = m_floor(limit + additional)
			if breakdown then
				breakdown.ActiveEarthquakeLimit = {
					s_format("%g ^8(base limit)", limit),
					s_format("+ %g ^8(additional limit)", additional),
					s_format("= %d", output.ActiveEarthquakeLimit),
				}
			end
		end
	end

	local base = modList:Sum("BASE", cfg, "CorruptedBlood")
	if base > 0 then
		local inc, more = calcLib.mods(modList, cfg, "CorruptedBlood")
		local power = modList:Flag(cfg, "CorruptedBloodMultiplyByMonsterPower") and (modList:Override(cfg, "MonsterPower") or modList:Sum("BASE", cfg, "MonsterPower")) or nil
		output.CorruptedBlood = base * inc * more * (power or 1)
		if breakdown then
			breakdown.CorruptedBlood = { }
			breakdown.multiChain(breakdown.CorruptedBlood, {
				base = { "%.2f ^8(base)", base },
				{ "%.2f ^8(increased/reduced corrupted blood)", inc },
				{ "%.2f ^8(more/less corrupted blood)", more },
				{ "%d ^8(multiplied by monster power)", power },
				total = s_format("= %.2f", output.CorruptedBlood),
			})
		end
	end
end)

return steps
