-- Path of Building
--
-- Module: Offence Speed
-- How often a skill is used and how often it hits.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local s_format = string.format
local t_insert = table.insert

local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- Trauma. Every hit adds a stack that makes attacks faster, so the number of stacks that lasts depends on itself.
---@return table? lines
local function setTrauma(actor, skill, flags, pass, baseTime, more)
	local modList, cfg, skillCfg, output, breakdown = skill.skillModList, pass.cfg, skill.skillCfg, pass.output, pass.breakdown
	local maximumRate = data.misc.ServerTickRate * output.Repeats
	local duration = modList:Sum("BASE", cfg, "TraumaDuration") * calcLib.mod(modList, skillCfg, "Duration", "DamagingAilmentDuration")
	local perAttack = 1 + m_min(modList:Sum("BASE", cfg, "ExtraTrauma"), 100) / 100
	local speedPerStack = modList:Sum("INC", skillCfg, "SpeedPerTrauma")
	local actionSpeed = actor.output.ActionSpeedMod
	-- Without what the stacks from the configuration add
	local inc = 1 + (modList:Sum("INC", cfg, "Speed") - speedPerStack * modList:Sum("BASE", skillCfg, "Multiplier:TraumaStacks")) / 100
	local speed = 1 / baseTime * actionSpeed * more
	local hitChance = output.HitChance / 100
	local perSecond = perAttack * hitChance * speed / output.Repeats
	local loss = 1 / duration - perSecond * speedPerStack / 100
	local stacks = perSecond * inc / loss
	-- Attacks can't be faster than once for each server tick
	local isTooFast = stacks < 0 or speedPerStack * stacks > (maximumRate - speed * inc) / speed * 100
	local limited = isTooFast and perAttack * hitChance * maximumRate / output.Repeats * duration or stacks
	if flags.bothWeaponAttack then
		-- Each weapon adds its part
		limited = limited / 2
	end
	modList:NewMod("Multiplier:SustainableTraumaStacks", "BASE", limited, "Maximum Sustainable Trauma Stacks")
	if not breakdown then
		return
	end

	local lines = { }
	local perAttackPart, hitPart, durationPart = { "%.2f ^8(trauma per attack)", perAttack }, { "%.2f ^8(chance to hit)", hitChance }, { "%.2f ^8(duration)", duration }
	local function addRepeats()
		if output.Repeats ~= 1 then
			t_insert(lines, s_format("/ %.2f ^8(repeats)", output.Repeats))
		end
	end
	if speedPerStack == 0 then
		breakdown.multiChain(lines, { label = "Trauma", base = { "%.2f ^8(attack speed)", speed * inc }, perAttackPart, hitPart, durationPart, noTotal = true })
		addRepeats()
	else
		breakdown.multiChain(lines, {
			label = "Attack Speed before increased Attack Speed",
			base = { "%.2f ^8(base)", 1 / baseTime },
			{ "%.2f ^8(more/less)", more },
			{ "%.2f ^8(action speed modifier)", actionSpeed },
			total = s_format("= %.2f ^8attacks per second", speed),
		})
		t_insert(lines, "")
		breakdown.multiChain(lines, { label = "Trauma per second before increased Attack Speed", base = { "%.2f ^8(base)", speed }, perAttackPart, hitPart, noTotal = true })
		addRepeats()
		t_insert(lines, s_format("= %.2f ^8trauma per second", perSecond))
		t_insert(lines, "")
		t_insert(lines, "Trauma")
		t_insert(lines, s_format("%.2f ^8(base)", perSecond))
		t_insert(lines, s_format("x %.2f ^8(increased/reduced)", inc))
		t_insert(lines, s_format("/ %.4f ^8(1 / duration - trauma per second * increased attack speed per trauma / 100)", loss))
	end
	t_insert(lines, s_format("= " .. (isTooFast and colorCodes.NEGATIVE or "") .. "%d ^8trauma", stacks))
	if isTooFast then
		t_insert(lines, "")
		t_insert(lines, "Attack Speed exceeds cap; Recalculating")
		breakdown.multiChain(lines, { base = { "%.2f ^8(base)", maximumRate }, perAttackPart, hitPart, durationPart, noTotal = true })
		addRepeats()
		t_insert(lines, s_format("= %d ^8trauma", limited))
	end
	return lines
end

-- Crossbows fire all bolts and then reload
local function setReload(skill, output)
	local modList, cfg = skill.skillModList, skill.skillCfg
	output.FiringRate = output.Speed
	output.BoltCount = skill.skillData.boltCount
	output.ChanceToNotConsumeAmmo = modList:Sum("BASE", cfg, "ChanceToNotConsumeAmmo")
	output.ChanceToReloadInstantly = m_min(modList:Sum("BASE", cfg, "InstantReloadChance"), 100)
	local neverReloads = output.ChanceToNotConsumeAmmo >= 100
	output.EffectiveBoltCount = neverReloads and math.huge or output.BoltCount / (1 - m_max(output.ChanceToNotConsumeAmmo, 0) / 100)
	output.TotalFiringTime = neverReloads and 0 or 1 / output.FiringRate * output.EffectiveBoltCount
	output.ReloadRate = 1 / skill.skillData.reloadTime
	output.ReloadTime = skill.skillData.reloadTime
	output.EffectiveReloadTime = output.ReloadTime * (1 - output.ChanceToReloadInstantly / 100)
	local cycle = output.TotalFiringTime + output.EffectiveReloadTime
	output.Speed = neverReloads and output.FiringRate or 1 / (cycle / output.EffectiveBoltCount)
	-- Bolts loaded within a time window, for supports that count them
	for _, window in ipairs({ { "Multiplier:BoltsReloadedPastFourSeconds", 4 }, { "Multiplier:BoltsReloadedPastEightSeconds", 8 } }) do
		local bolts = modList:Override({ source = "Config" }, window[1]) or neverReloads and 0 or output.BoltCount * window[2] / cycle
		if bolts > 0 then
			modList:ReplaceMod(window[1], "BASE", bolts, skill.activeEffect.grantedEffect.name)
		end
	end
end

local function describeReload(actor, skill, pass, speedChain, inc, more)
	local modList, output, breakdown, globalBreakdown = skill.skillModList, pass.output, pass.breakdown, actor.breakdown
	local cycle = output.TotalFiringTime + output.EffectiveReloadTime
	speedChain.total = s_format("= %.2f ^8bolts per second", output.FiringRate)
	globalBreakdown.FiringRate = { }
	breakdown.multiChain(globalBreakdown.FiringRate, speedChain)
	globalBreakdown.TotalFiringTime = {
		s_format("  1.00s / %.2f ^8(firing rate)", output.FiringRate),
		s_format("= %.2fs ^8(time per bolt)", 1 / output.FiringRate),
		"\n",
		s_format("  %.2fs ^8(time per bolt)", 1 / output.FiringRate),
		s_format("x %.2f ^8(eff. bolt count)", output.EffectiveBoltCount),
		s_format("= %.2fs ^8(total firing time)", output.TotalFiringTime),
	}
	local baseReload = pass.source.ReloadTime
	globalBreakdown.ReloadTime = {
		s_format("  1.00s / %.2f ^8(base reload time)", baseReload),
		s_format("= %.2f ^8(base reload rate)", 1 / baseReload),
		"\n",
		"^8Note: modifiers to attack speed also affect reload speed",
		s_format("x %.2f ^8(increased/reduced)", 1 + modList:Sum("INC", skill.skillCfg, "ReloadSpeed") / 100 + inc / 100),
		s_format("x %.2f ^8(more/less)", modList:More(skill.skillCfg, "ReloadSpeed") * more),
		s_format("= %.2f ^8(reload rate)", output.ReloadRate),
		"\n",
		s_format("   1.00s / %.2f ^8(reload rate)", output.ReloadRate),
		s_format("= %.2fs ^8(reload time)", output.ReloadTime),
	}
	breakdown.Speed = {
		s_format("  %.2fs ^8(total firing time)", output.TotalFiringTime),
		s_format("+ %.2fs ^8(eff. reload time)", output.EffectiveReloadTime),
		s_format("= %.2fs ^8(total attack time)", cycle),
		"\n",
		s_format("  %.2fs ^8(total attack time)", cycle),
		s_format("/ %.2f ^8(eff. bolt count)", output.EffectiveBoltCount),
		s_format("= %.2fs ^8(eff. attack time)", 1 / output.Speed),
		"\n",
		s_format(" 1 / %.2fs ^8(eff. attack time)", 1 / output.Speed),
		s_format("= %.2f ^8(eff. attack rate)", output.Speed),
	}
end

-- Time of one use before modifiers to speed
local function getBaseTime(skill, isAttack, pass)
	local modList, cfg, skillData, source = skill.skillModList, pass.cfg, skill.skillData, pass.source
	local castTime = skillData.castTimeOverride or skill.activeEffect.grantedEffect.castTime
	local added = modList:Sum("BASE", cfg, "Speed")
	if not isAttack then
		return (castTime or 1) + added
	end
	-- Attack speed of the gem adds up with that of the skill
	local speedMult = 1 + ((skillData.attackSpeedMultiplier or 0) + (skillData.attackSpeedFinal or 0)) / 100
	source.AttackRate = source.AttackRate and source.AttackRate * speedMult
	if skillData.castTimeOverridesAttackTime then
		return skillData.castTimeOverride or castTime / (1 + (source.AttackSpeedInc or 0) / 100)
	end
	local timeMod = calcLib.mod(modList, skill.skillCfg, "SkillAttackTime")
	-- What a skill adds to the time of the weapon is sped up by the multiplier as well
	return (1 / (source.AttackRate or 1) + (skillData.additionalAttackTime or 0) / speedMult + added) * (timeMod > 0 and timeMod or 1)
end

local function setChannelTime(skillData, output)
	if skillData.channelTimeMultiplier then
		local speed = skillData.channelTimeOverride and 1 / skillData.channelTimeOverride or output.Speed
		output.ChannelTime = m_max(skillData.channelTimeMultiplier / speed, skillData.minChannelTime or 0)
		output.ChannelSpeed = output.Speed
	end
end

local function describeSpeed(actor, skill, flags, pass, baseTime, inc, more)
	local modList, output, breakdown = skill.skillModList, pass.output, pass.breakdown
	local chain = {
		base = { "%.2f ^8(base)", 1 / baseTime },
		{ "%.2f ^8(increased/reduced)", 1 + inc / 100 },
		{ "%.2f ^8(more/less)", more },
		{ "%.2f ^8(action speed modifier)", flags.totem and output.TotemActionSpeed or flags.selfCast and actor.output.ActionSpeedMod or 1 },
		total = s_format("= %.2f ^8casts per second", output.CastRate),
	}
	breakdown.Speed = { }
	breakdown.multiChain(breakdown.Speed, chain)
	if output.ReloadTime and pass.source.ReloadTime then
		describeReload(actor, skill, pass, chain, inc, more)
	end
	if output.Cooldown and 1 / output.Cooldown < output.CastRate and not modList:Flag(skill.skillCfg, "CooldownDoesNotLimitSkillSpeed") then
		t_insert(breakdown.Speed, "\n")
		t_insert(breakdown.Speed, s_format("1 / %.2f ^8(skill cooldown)", output.Cooldown))
		if output.Repeats > 1 then
			t_insert(breakdown.Speed, s_format("x %d ^8(repeat count)", output.Repeats))
		end
		t_insert(breakdown.Speed, s_format("= %.2f ^8(casts per second)", output.Repeats / output.Cooldown))
		t_insert(breakdown.Speed, "\n")
		t_insert(breakdown.Speed, s_format("= %.2f ^8(lower of cast rates)", output.Speed))
	end
	local timeMod = calcLib.mod(modList, skill.skillCfg, "SkillAttackTime")
	if timeMod > 0 then
		breakdown.Time = { }
		breakdown.multiChain(breakdown.Time, {
			base = { "%.2f ^8(base)", 1 / (output.Speed * timeMod) },
			{ "%.2f ^8(total modifier)", timeMod },
			total = s_format("= %.2f ^8seconds per attack", output.Time),
		})
	end
end

-- Speed of skills that you use yourself, or that totems use
local function setUseSpeed(actor, skill, flags, context, pass)
	local modList, cfg, skillCfg, skillData = skill.skillModList, pass.cfg, skill.skillCfg, skill.skillData
	local output, globalOutput = pass.output, actor.output
	local baseTime, more = getBaseTime(skill, context.isAttack, pass), modList:More(cfg, "Speed")
	output.Repeats = globalOutput.Repeats or 1
	if modList:Flag(nil, "HasTrauma") then
		context.traumaLines = setTrauma(actor, skill, flags, pass, baseTime, more)
	end
	if modList:Sum("BASE", skillCfg, "Multiplier:TraumaStacks") == 0 then
		modList:NewMod("Multiplier:TraumaStacks", "BASE", modList:Sum("BASE", skillCfg, "Multiplier:SustainableTraumaStacks"), "Maximum Sustainable Trauma Stacks")
	end
	local inc = modList:Sum("INC", cfg, "Speed")
	local speed
	if flags.warcry then
		speed = 1 / output.WarcryCastTime
	else
		speed = 1 / (baseTime / round((1 + inc / 100) * more, 2) + modList:Sum("BASE", cfg, "TotalAttackTime") + modList:Sum("BASE", cfg, "TotalCastTime"))
	end
	if flags.selfCast then
		speed = speed * globalOutput.ActionSpeedMod
	end
	output.Speed = speed
	setChannelTime(skillData, output)
	if flags.totem then
		output.TotemActionSpeed = 1 + actor.modDB:Sum("INC", nil, "TotemActionSpeed") / 100
		speed = speed * output.TotemActionSpeed
	end
	output.CastRate = speed

	if globalOutput.Cooldown then
		output.Cooldown = globalOutput.Cooldown
		if not modList:Flag(skillCfg, "CooldownDoesNotLimitSkillSpeed") then
			speed = m_min(speed, 1 / output.Cooldown * output.Repeats)
		end
	end
	if output.Cooldown and flags.selfCast or skillData.maxHitRatePerEnemy or skillData.hitTimeOverride or skillData.hitRateLimitedByDetonation then
		flags.notAverage = true
		flags.showAverage = false
		skillData.showAverage = false
	end
	if not skill.skillTypes[SkillType.Channel] then
		speed = m_min(speed, data.misc.ServerTickRate * output.Repeats)
	end
	output.Speed = speed
	if skillData.reloadTime and skillData.reloadTime > 0 then
		setReload(skill, output)
	end
	output.Time = output.Speed == 0 and 0 or 1 / output.Speed
	if pass.breakdown then
		describeSpeed(actor, skill, flags, pass, baseTime, inc, more)
	end
end

steps.speed = createStep(function(env, actor, skill, flags, context)
	local modList, skillData = skill.skillModList, skill.skillData
	local castTime = skill.activeEffect.grantedEffect.castTime
	for _, pass in ipairs(context.passList) do
		local output = pass.output
		if castTime == 0 and not skillData.castTimeOverride and not skillData.triggered then
			output.Time = 0
			output.Speed = 0
		elseif skillData.timeOverride or skillData.fixedCastTime then
			output.Time = skillData.timeOverride or castTime
			output.Speed = 1 / output.Time
		elseif skillData.triggered and skillData.triggerTime then
			local skills = modList:Sum("BASE", pass.cfg, "ActiveSkillsLinkedToTrigger")
			output.Time = skillData.triggerTime / (1 + modList:Sum("INC", pass.cfg, "CooldownRecovery") / 100) * (skills > 0 and skills or 1)
			output.TriggerTime = output.Time
			output.Speed = 1 / output.Time
		elseif skillData.triggered and skillData.triggerRate then
			output.Time = 1 / skillData.triggerRate
			output.TriggerTime = output.Time
			output.Speed = skillData.triggerRate
			skillData.showAverage = false
		else
			setUseSpeed(actor, skill, flags, context, pass)
		end
		-- Plague Bearer is used when it is full
		if output.PlagueBearerStored then
			local useRate, chargeRate = output.Speed, output.PlagueBearerChargeTime and 1 / output.PlagueBearerChargeTime or 0
			output.Speed = m_min(useRate, chargeRate)
			output.Time = output.Speed > 0 and 1 / output.Speed or 0
			if pass.breakdown then
				pass.breakdown.Speed = {
					s_format("%.3f ^8(maximum uses per second)", useRate),
					s_format("%.3f ^8(full charges per second)", chargeRate),
					s_format("= %.3f ^8(full releases per second, limited by the lower rate)", output.Speed),
				}
			end
		end
	end
end)

-- Each use leaves something that hits once when it detonates, and only so many of them at a time
local function isLimitedByDetonation(actor, skill, output)
	return skill.skillData.hitRateLimitedByDetonation and output.Time and not skill.skillData.triggeredOnDeath
		and (actor.output.DetonationTime or 0) > 0 and (actor.output.ActiveEarthquakeLimit or 0) > 0
end

-- Time between hits, for skills where it is not the time of one use
---@param isCombined boolean For both weapons together
local function setHitTime(actor, skill, flags, output, isCombined)
	local skillData = skill.skillData
	local canHit = not skillData.triggeredOnDeath
	if skillData.hitTimeOverride and canHit then
		output.HitTime = skillData.hitTimeOverride
		output.HitSpeed = 1 / output.HitTime
	elseif isLimitedByDetonation(actor, skill, output) then
		output.HitTime = m_max(output.Time, actor.output.DetonationTime / actor.output.ActiveEarthquakeLimit)
		output.HitSpeed = 1 / output.HitTime
	elseif isCombined and skillData.timeOverride and canHit then
		output.Time = skillData.timeOverride
	elseif skillData.hitTimeMultiplier and output.Time and canHit then
		output.HitTime = output.Time * skillData.hitTimeMultiplier
		if flags.channelRelease and skillData.minChannelTime then
			output.HitTime = m_max(output.HitTime, skillData.minChannelTime)
		end
		if output.Cooldown and skillData.triggered then
			output.HitSpeed = 1 / m_max(output.HitTime, output.Cooldown)
		elseif output.Cooldown and (isCombined or not flags.channelRelease) then
			output.HitSpeed = 1 / (output.HitTime + output.Cooldown)
		else
			-- Only limited for both weapons together, as in CalcOffence
			output.HitSpeed = m_min(1 / output.HitTime, isCombined and data.misc.ServerTickRate or math.huge)
		end
	end
end

steps.hitTime = createStep(function(env, actor, skill, flags, context)
	local skillData = skill.skillData
	for _, pass in ipairs(context.passList) do
		local output = pass.output
		if skillData.maxHitRatePerEnemy then
			skillData.hitTimeOverride = m_max(skillData.hitTimeOverride or 0, skillData.maxHitRatePerEnemy)
			output.HitTime = skillData.hitTimeOverride
			output.HitSpeed = 1 / output.HitTime
		else
			setHitTime(actor, skill, flags, output, false)
		end
		if flags.brand and skillData.hitTimeOverride and output.HitSpeed and not skill.skillModList:Flag(nil, "UnlimitedBrandDuration") then
			output.BrandTicks = m_floor(output.Duration * output.HitSpeed)
		end
	end
end)

local function describeBothSpeeds(skillData, output)
	local main, off, speed = output.MainHand.Speed, output.OffHand.Speed, s_format("= %.2f", output.Speed)
	if skillData.combinesHitsWhenDualWielding then
		-- CalcOffence shows another formula than the one it uses. Kept.
		return { "Combined hit from both weapons:", s_format("1 / (1 / %.2f + 1 / %.2f)", main, off), speed }
	elseif skillData.doubleHitsWhenDualWielding then
		return { "Simultaneous hits from each weapon:", s_format("2 / (1 / %.2f + 1 / %.2f)", main, off), s_format("%.2f ^8(hits twice per attack)", output.Speed), speed }
	end
	return { "Alternating both weapons:", s_format("2 / (1 / %.2f + 1 / %.2f)", main, off), speed }
end

steps.combinedSpeed = createStep(function(env, actor, skill, flags, context)
	if not context.isAttack then
		return
	end
	local output, breakdown, skillData, combine = actor.output, actor.breakdown, skill.skillData, context.combineStat
	for _, stat in ipairs({ "AccuracyHitChance", "HitChance", "AccuracyHitChanceUncapped" }) do
		combine(stat, "AVERAGE")
	end
	combine("Speed", "HARMONICMEAN")
	for _, stat in ipairs({ "HitSpeed", "HitTime", "TriggerTime" }) do
		combine(stat, "OR")
	end
	output.Time = output.Speed == 0 and 0 or 1 / output.Speed
	if output.Time > 1 then
		actor.modDB:NewMod("Condition:OneSecondAttackTime", "FLAG", true)
	end
	if skill.skillModList:Flag(nil, "UseOffhandAttackSpeed") then
		output.Speed = output.OffHand.Speed
		output.Time = output.OffHand.Time
		if breakdown then
			breakdown.Speed = { "Use Offhand Weapon Attack Speed:", s_format("= %.2f", output.Speed) }
		end
	elseif flags.bothWeaponAttack and breakdown then
		breakdown.Speed = describeBothSpeeds(skillData, output)
	end
	setChannelTime(skillData, output)
	if breakdown and flags.bothWeaponAttack then
		breakdown.HitChance = {
			"Both weapons:",
			s_format("%.2f%% ^8(main hand)", output.MainHand.HitChance),
			s_format("%.2f%% ^8(off hand)", output.OffHand.HitChance),
			s_format("= %.2f%% ^8(average)", output.HitChance),
		}
	elseif breakdown then
		local hand = flags.weapon1Attack and breakdown.MainHand or breakdown.OffHand
		breakdown.HitChance = hand.HitChance or hand.AccuracyHitChance
		breakdown.Speed = breakdown.Speed or hand.Speed
	end
	setHitTime(actor, skill, flags, output, true)
end)

steps.hitSpeedBreakdown = createStep(function(env, actor, skill, flags, context)
	local output, breakdown, skillData = actor.output, actor.breakdown, skill.skillData
	if not breakdown or skillData.triggeredOnDeath then
		return
	end
	local use = context.isAttack and "attack" or "cast"
	if skillData.channelTimeMultiplier and output.Time then
		breakdown.ChannelTime = { }
		if skillData.minChannelTime then
			breakdown.ChannelTime = { s_format("%.2fs ^8(minimum channel time)", skillData.minChannelTime), "" }
		end
		t_insert(breakdown.ChannelTime, s_format("%.2f ^8(" .. use .. " time per stage)", 1 / output.ChannelSpeed))
		t_insert(breakdown.ChannelTime, s_format("x %.2f ^8(channel time multiplier)", skillData.channelTimeMultiplier))
		t_insert(breakdown.ChannelTime, s_format("= %.2f", output.ChannelTime))
	end
	local hitLine
	if skillData.hitTimeOverride then
		hitLine = s_format("1 / %.2f ^8(hit time override)", output.HitTime)
	elseif skillData.hitRateLimitedByDetonation and output.HitSpeed then
		breakdown.HitTime = {
			s_format("max(%.3f, %.2fs / %d) ^8max(%s time, detonation time / limit)", output.Time, output.DetonationTime, output.ActiveEarthquakeLimit, use),
			s_format("= %.3f", output.HitTime),
		}
		hitLine = s_format("1 / %.2f ^8(hit time)", output.HitTime)
	elseif skillData.hitTimeMultiplier and output.Time then
		breakdown.HitTime = {
			s_format("%.2f ^8(" .. use .. " time)", output.Time),
			s_format("x %.2f ^8(channel time multiplier)", skillData.hitTimeMultiplier),
			s_format("= %.2f", output.HitTime),
		}
		local firstStage = skillData.hitTimeMultiplier - m_floor(skillData.hitTimeMultiplier)
		if firstStage ~= 0 then
			t_insert(breakdown.HitTime, 1, s_format(colorCodes.CUSTOM .. "NOTE: First stage has a %.2fx channel time multiplier", firstStage))
		end
		if output.Cooldown and skillData.triggered then
			-- Uses the higher one, although this says min
			hitLine = s_format("1 / min(%.2f, %.2f) ^8min(hit time, cooldown)", output.HitTime, output.Cooldown)
		elseif output.Cooldown then
			hitLine = s_format("1 / (%.2f + %.2f) ^8(hit time + cooldown)", output.HitTime, output.Cooldown)
		else
			hitLine = s_format("1 / %.2f ^8(hit time)", output.HitTime)
		end
	end
	if hitLine then
		breakdown.HitSpeed = { hitLine, s_format("= %.2f", output.HitSpeed) }
	end
end)

return steps
