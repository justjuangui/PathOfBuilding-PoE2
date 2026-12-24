-- Path of Building
--
-- Module: Offence Effects
-- What auras, curses, warcries, remnants and other effects of a skill do.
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

local function roundUpToTick(time)
	return m_ceil(time * data.misc.ServerTickRate) / data.misc.ServerTickRate
end

steps.auras = createStep(function(env, actor, skill)
	local modList, cfg, output, breakdown = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown
	if skill.skillTypes[SkillType.Aura] then
		local onSelf = not skill.skillData.auraCannotAffectSelf and "SkillAuraEffectOnSelf" or nil
		output.AuraEffectMod = calcLib.mod(modList, cfg, "AuraEffect", onSelf) * calcLib.mod(modList, cfg, "Magnitude")
		if breakdown then
			breakdown.AuraEffectMod = breakdown.mod(modList, cfg, "AuraEffect", "Magnitude", onSelf)
		end
	end
	if skill.skillTypes[SkillType.HasReservation] and not skill.skillTypes[SkillType.ReservationBecomesCost] then
		local reserved = calcLib.mod(modList, cfg, "SpiritReserved", "Reserved")
		local supports = calcLib.mod(modList, cfg, "ReservationMultiplier")
		local efficiency = calcLib.mod(modList, cfg, "SpiritReservationEfficiency", "ReservationEfficiency")
		output.SpiritReservedMod = supports > 0 and reserved > 0 and reserved * floor(supports, 4) / m_max(0, efficiency) or 0
		if breakdown then
			local inc = modList:Sum("INC", cfg, "SpiritReserved", "Reserved", "ReservationMultiplier")
			local more = modList:More(cfg, "SpiritReserved", "Reserved", "ReservationMultiplier")
			if inc ~= 0 and more ~= 1 then
				breakdown.SpiritReservedMod = {
					s_format("%.2f ^8(increased/reduced)", 1 + inc / 100),
					s_format("x %.2f ^8(more/less)", more),
					s_format("/ %.2f ^8(reservation efficiency)", efficiency),
					s_format("= %.2f", output.SpiritReservedMod),
				}
			end
		end
	end
end)

steps.curses = createStep(function(env, actor, skill)
	if not skill.skillTypes[SkillType.AppliesCurse] then
		return
	end
	local modList, cfg, output, breakdown = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown
	output.CurseEffectMod = calcLib.mod(modList, cfg, "CurseEffect")
	local activation, delay = calcLib.mod(modList, cfg, "CurseActivation"), calcLib.mod(modList, cfg, "CurseDelay")
	output.CurseDelayBase = (skill.skillData.curseDelay or 0) + modList:Sum("BASE", cfg, "CurseDelayBase")
	output.CurseDelay = roundUpToTick(output.CurseDelayBase / activation * delay)
	if not breakdown then
		return
	end
	breakdown.CurseEffectMod = breakdown.mod(modList, cfg, "CurseEffect")
	if output.CurseDelay ~= output.CurseDelayBase then
		local lines = { s_format("%.2fs ^8(base)", output.CurseDelayBase) }
		breakdown.CurseDelay = lines
		if delay ~= 1 then
			t_insert(lines, s_format("x %.4f ^8(delay modifier)", delay))
		end
		if activation ~= 1 then
			t_insert(lines, s_format("/ %.4f ^8(activation modifier)", activation))
		end
		t_insert(lines, "rounded up to nearest server tick")
		t_insert(lines, s_format("= %.3fs", output.CurseDelay))
	end
end)

-- A value that modifiers scale, with an empty line before the result in the breakdown
local function setScaled(actor, name, value, lines)
	actor.output[name] = value
	if actor.breakdown then
		t_insert(lines, #lines, "\n")
		actor.breakdown[name] = lines
	end
end

steps.otherEffects = createStep(function(env, actor, skill)
	local modList, cfg, output, breakdown = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown
	for _, effect in ipairs(rules.effects) do
		if skill.skillTypes[SkillType[effect.type]] then
			output[effect.output] = calcLib.mod(modList, cfg, unpack(effect.mods))
			if breakdown then
				breakdown[effect.output] = breakdown.mod(modList, cfg, unpack(effect.mods))
			end
		end
	end
	if skill.skillTypes[SkillType.PerfectTiming] then
		local base, mod = modList:Sum("BASE", cfg, "PerfectTimingBase"), calcLib.mod(modList, cfg, "PerfectTiming")
		setScaled(actor, "PerfectTiming", base * mod, {
			s_format("%.3fs ^8(Base Timing)", base),
			s_format("x %.2f ^8(effect modifiers)", mod),
			s_format("= %.3fs ^8(Perfect Timing Window)", base * mod),
		})
	end
	if modList:Flag(cfg, "RevivingMinion") then
		local base = modList:Override(cfg, "BaseReviveTime") or (skill.skillTypes[SkillType.CreatesCompanion] and data.misc.CompanionRevivalTimeBase or data.misc.MinionRevivalTimeBase)
		local mod = calcLib.mod(modList, cfg, "MinionRevivalSpeed")
		setScaled(actor, "MinionRevivalSpeed", base * (1 / mod), {
			s_format("%.3fs ^8(Base Revival Time)", base),
			s_format("x 1 / %.2f ^8(effect modifiers)", mod),
			s_format("= %.3fs ^8(Total Revival Time)", base * (1 / mod)),
		})
	end
	if skill.skillTypes[SkillType.IceCrystal] then
		local base, mod = modList:Sum("BASE", cfg, "IceCrystalLifeBase"), calcLib.mod(modList, cfg, "IceCrystalLife")
		setScaled(actor, "IceCrystalLife", base * mod, {
			s_format("%.f ^8(Base Crystal Life)", base),
			s_format("x %.2f ^8(effect modifiers)", mod),
			s_format("= %.f ^8(Ice Crystal Life)", base * mod),
		})
	end
	if modList:Flag(cfg, "CanCreateHazards") then
		output.HazardRearmChance = modList:Sum("BASE", cfg, "HazardRearmChance")
		modList:NewMod("DPS", "MORE", output.HazardRearmChance, "Chance To Rearm")
	end
end)

-- Warcries count as much as they are active
steps.warcries = createStep(function(env, actor, skill)
	if not skill.skillTypes[SkillType.Warcry] then
		return
	end
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local isAlwaysActive = env.modDB:Flag(nil, "Condition:WarcryMaxHit")
	local duration = calcSkillDuration(modList, cfg, skill.skillData, env, actor.enemy.modDB)
	local uptime = isAlwaysActive and 1 or m_min(duration / calcSkillCooldown(modList, cfg, skill.skillData), 1)
	local effect = calcLib.mod(modList, cfg, "WarcryEffect", "BuffEffect")
	output.WarcryEffectMod = effect * uptime
	if actor.breakdown then
		local lines = { s_format("%.2f ^8(effect modifiers)", effect) }
		actor.breakdown.WarcryEffectMod = lines
		if isAlwaysActive or uptime ~= 1 then
			t_insert(lines, isAlwaysActive and "* 100% uptime (WarcryMaxHit Override)" or s_format("* %.2f%% ^8(uptime)", uptime * 100))
			t_insert(lines, s_format("= %.1f%%", output.WarcryEffectMod * 100))
		end
	end
end)

steps.remnants = createStep(function(env, actor, skill, flags, context)
	if not skill.skillTypes[SkillType.GeneratesRemnants] then
		return
	end
	local modList, cfg, output, breakdown = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown
	local effect = calcLib.mod(modList, cfg, "RemnantEffect")
	local effectLine = s_format("x %.2f ^8(remnant effect modifier)", effect)
	output.RemnantsAffectAllies = modList:Flag(cfg, "RemnantsAffectAllies") or nil
	output.RemnantEffectMod = effect
	if breakdown then
		breakdown.RemnantEffectMod = breakdown.mod(modList, cfg, "RemnantEffect")
	end
	for _, remnant in ipairs(rules.remnants) do
		local base = modList:Sum("BASE", cfg, remnant.mod)
		if base > 0 then
			output[remnant.mod] = m_floor(base * effect)
			if breakdown then
				breakdown[remnant.mod] = {
					s_format(remnant.format .. " ^8(base " .. remnant.label .. ")", base),
					effectLine,
					s_format("= " .. remnant.format .. " ^8(" .. remnant.label .. ")", output[remnant.mod]),
				}
			end
		end
	end
	local base = modList:Sum("BASE", cfg, "BreachFlameChaosGain")
	if base > 0 then
		local gain, multiplier = context.calcs.purpleFlameChaosGainPerFlame(modList, cfg, base, effect, output.RemnantsAffectAllies)
		output.ChaosGainPerFlame = gain
		if breakdown then
			local lines = { s_format("%d%% ^8(base chaos gain per flame)", base), effectLine }
			breakdown.ChaosGainPerFlame = lines
			if multiplier == 2 then
				t_insert(lines, "x 2 ^8(doubled effect of Flames of Chayula on you)")
			end
			t_insert(lines, s_format("= %d%% ^8(damage gained as chaos per flame)", gain))
		end
	end
end)

return steps
