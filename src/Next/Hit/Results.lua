-- Path of Building
--
-- Module: Hit Results
-- What a hit gives, its average damage, and the DPS.
--
local ipairs = ipairs
local m_floor = math.floor
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Hit/Data")
local createStep = LoadModule("Next/Hit/Step")

local steps = { }

steps.gainOnHit = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, cfg, output = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, hit.pass.output
	for _, resource in ipairs(rules.resources) do
		local canGain = not flags.totem and not modList:Flag(cfg, "CannotGain" .. resource) and not (resource == "Life" and modList:Flag(cfg, "CannotRecoverLifeOutsideLeech"))
		local onHit, onKill = resource .. "OnHit", resource .. "OnKill"
		output[onHit] = canGain and not flags.fakeHit and modList:Sum("BASE", cfg, onHit) + enemyDB:Sum("BASE", cfg, "Self" .. onHit) or 0
		output[onHit .. "Rate"] = output[onHit] * hit.hitRate
		output[onKill] = canGain and m_floor(modList:Sum("BASE", cfg, onKill)) or 0
		output["Enemy" .. resource .. "Regen"] = enemyDB:Sum("INC", cfg, resource .. "Regen")
	end
end)

local function addAverageBreakdown(skill, flags, hit)
	local modList, cfg, output, breakdown = skill.skillModList, skill.skillCfg, hit.pass.output, hit.pass.breakdown
	if output.CritEffect ~= 1 and not flags.fakeHit then
		local lines, critPart = { }, output.CritChance / 100
		local isLucky = modList:Flag(cfg, "LuckyHits")
		if isLucky then
			t_insert(lines, s_format("(1/3) x %d + (2/3) x %d = %.1f ^8(average from non-crits)", hit.normal.min, hit.normal.max, hit.normal.average))
		end
		if isLucky or modList:Flag(cfg, "CritLucky") then
			t_insert(lines, s_format("(1/3) x %d + (2/3) x %d = %.1f ^8(average from crits)", hit.crit.min, hit.crit.max, hit.crit.average))
			t_insert(lines, "")
		end
		t_insert(lines, s_format("%.1f x (1 - %.4f) ^8(damage from non-crits)", hit.normal.average, critPart))
		t_insert(lines, s_format("+ %.1f x %.4f ^8(damage from crits)", hit.crit.average, critPart))
		t_insert(lines, s_format("= %.1f", output.AverageHit))
		breakdown.AverageHit = lines
	end
	if output.HitChance < 100 then
		breakdown.AverageDamage = {
			hit.pass.label .. ":",
			s_format("%.1f ^8(average hit)", output.AverageHit),
			s_format("x %.2f ^8(chance to hit)", output.HitChance / 100),
			s_format("= %.1f", output.AverageDamage),
		}
	end
end

-- Hits of one use of the skill together
local function setBurst(actor, skill, hit)
	local modList, output, total = skill.skillModList, hit.pass.output, actor.output
	local hits, penalty = output.AverageBurstHits or 1, 1
	if modList:Flag(nil, "HasSeals") and modList:Flag(nil, "DamageSeal") and not modList:Flag(nil, "NoRepeatBonuses") then
		penalty = calcLib.mod(modList, skill.skillCfg, "SealRepeatPenalty")
	end
	total.AverageBurstHits = hits
	total.AverageBurstDamage = output.AverageDamage + output.AverageDamage * (hits - 1) * penalty
	total.ShowBurst = hits > 1
	if actor.breakdown and total.AverageBurstDamage > 0 then
		local lines = { }
		local function addHit(prefix, suffix)
			t_insert(lines, s_format(prefix .. "%.1f ^8(" .. suffix .. ")", output.AverageHit))
			if output.HitChance < 100 then
				t_insert(lines, s_format("x %.2f ^8(chance to hit)", output.HitChance / 100))
			end
		end
		addHit("", "average hit")
		if penalty < 1 then
			t_insert(lines, s_format("x %.2f ^8(number of repeats)", hits - 1))
			t_insert(lines, s_format("x %.2f ^8(repeat penalty)", penalty))
			t_insert(lines, s_format("= %.1f ^8(repeat damage total)", total.AverageBurstDamage - output.AverageDamage))
			t_insert(lines, "")
			addHit("+ ", "first hit")
		else
			t_insert(lines, s_format("x %.2f ^8(number of hits)", hits))
		end
		t_insert(lines, s_format("= %.1f ^8(total burst damage)", total.AverageBurstDamage))
		actor.breakdown.AverageBurstDamage = lines
	end
end

steps.average = createStep(function(env, actor, skill, flags, hit)
	local output, total = hit.pass.output, actor.output
	local critPart = output.CritChance / 100
	output.AverageHit = hit.normal.average * (1 - critPart) + hit.crit.average * output.CritChance / 100
	-- These hits are only there for their ailments
	if flags.fakeHit then
		output.AverageHit = 0
	end
	if flags.monsterExplode then
		output.AverageHitToMonsterLifePercentage = output.AverageHit / hit.offence.monsterLife * 100
		if skill.skillData.hitChanceIsExplodeChance then
			output.HitChance = output.ExplodeChance
		end
	end
	output.AverageDamage = output.AverageHit * output.HitChance / 100
	setBurst(actor, skill, hit)
	output.TotalDPS = output.AverageDamage * (total.HitSpeed or total.Speed) * output.DpsMultiplier * hit.offence.quantityMultiplier
	if hit.pass.breakdown then
		addAverageBreakdown(skill, flags, hit)
	end
end)

-- Time between hits for PvP, which changes how much of the damage is left
local function getPvpTime(env, actor, skill, flags, hit)
	local override, output, total = env.configInput.multiplierPvpTvalueOverride, hit.pass.output, actor.output
	if override then
		return override / 1000
	end
	local time
	if skill.skillData.cooldown then
		time = skill.skillData.cooldown
	elseif flags.mine then
		time = (output.MineLayingTime or 1) / total.ActionSpeedMod
	elseif flags.trap then
		time = (output.TrapThrowingTime or 1) / total.ActionSpeedMod
	else
		time = 1 / ((total.HitSpeed or total.Speed) / total.ActionSpeedMod) * skill.skillModList:More(hit.pass.cfg, "PvpTvalueMultiplier")
	end
	return time > 2147483647 and 1 or time
end

local function addPvpBreakdown(hit, time, multiplier, parts)
	local breakdown, output = hit.pass.breakdown, hit.pass.output
	local normal, elemental = parts[1], parts[2]
	local isBoth = normal.share > 0 and elemental.share > 0
	local function getFormula(part)
		local text = s_format("(%.1f / (%.2f * %.1f)) ^ %.2f * %.2f * %.1f", output.AverageHit, time, part.multiplier, part.exponent, time, part.multiplier)
		return text .. (isBoth and s_format(" * %.2f", part.share) or "") .. s_format(" = %.1f", part.damage)
	end
	local lines = {
		s_format("Pvp Formula is (D/(T*M))^E*T*%s, where D is the damage, T is the time taken,", isBoth and "M*P" or "M"),
		s_format(" M is the multiplier%s", isBoth and ", E is the exponent and P is the percentage of that type (ele or non ele)" or " and E is the exponent"),
	}
	if isBoth then
		t_insert(lines, s_format("(M= %.1f for ele and %.1f for non-ele)(E= %.2f for ele and %.2f for non-ele)", elemental.multiplier, normal.multiplier, elemental.exponent, normal.exponent))
		t_insert(lines, getFormula(normal))
		t_insert(lines, getFormula(elemental))
		t_insert(lines, "(portionNonElemental + portionElemental)" .. (multiplier ~= 1 and " * PvP multiplier" or " "))
		t_insert(lines, multiplier ~= 1 and s_format("(%.1f + %.1f) * %g", normal.damage, elemental.damage, multiplier) or s_format("%.1f + %.1f", normal.damage, elemental.damage))
	else
		-- Without any damage there is no share of either
		local part = elemental.share <= 0 and normal or normal.share <= 0 and elemental
		if part then
			t_insert(lines, s_format("(M= %.1f for " .. part.text .. ")(E= %.2f for " .. part.text .. ")", part.multiplier, part.exponent))
			t_insert(lines, getFormula(part))
			if multiplier ~= 1 then
				t_insert(lines, s_format("%.1f * %g ^8(" .. part.name .. " * PvP multiplier)", part.damage, multiplier))
			end
		end
	end
	t_insert(lines, s_format("= %.1f", output.PvpAverageHit))
	breakdown.PvpAverageHit = lines
	if hit.offence.isAttack then
		breakdown.PvpAverageDamage = {
			hit.pass.label .. ":",
			s_format("%.1f ^8(average pvp hit)", output.PvpAverageHit),
			s_format("x %.2f ^8(chance to hit)", output.HitChance / 100),
			s_format("= %.1f", output.PvpAverageDamage),
		}
	end
end

-- Zero for what can't be worked out
local function getNumber(value)
	return value == value and value or 0
end

steps.pvp = createStep(function(env, actor, skill, flags, hit)
	local output, total = hit.pass.output, actor.output
	local isPvp = env.configInput.PvpScaling or false
	flags.isPvP = isPvp and true
	flags.attackPvP = isPvp and flags.attack
	flags.notAttackPvP = isPvp and not flags.attack
	flags.weapon1AttackPvP = isPvp and flags.weapon1Attack
	flags.weapon2AttackPvP = isPvp and flags.weapon2Attack
	flags.notAveragePvP = isPvp and flags.notAverage
	if not isPvp then
		return
	end
	local time = getPvpTime(env, actor, skill, flags, hit)
	local multiplier = skill.skillModList:More(hit.pass.cfg, "PvpDamageMultiplier")
	local normalShare = (output.PhysicalHitAverage + output.ChaosHitAverage) / (hit.normal.min + hit.normal.max) * 2
	local parts = {
		{ name = "portionNonElemental", text = "non-ele", share = normalShare, exponent = data.misc.PvpNonElemental1, multiplier = data.misc.PvpNonElemental2 },
		{ name = "portionElemental", text = "ele", share = 1 - normalShare, exponent = data.misc.PvpElemental1, multiplier = data.misc.PvpElemental2 },
	}
	for _, part in ipairs(parts) do
		part.damage = (output.AverageHit / time / part.multiplier) ^ part.exponent * time * part.multiplier * part.share
	end
	local average = (parts[1].damage + parts[2].damage) * multiplier
	local damage = average * output.HitChance / 100
	output.PvpAverageHit = getNumber(average)
	output.PvpAverageDamage = getNumber(damage)
	output.PvpTotalDPS = getNumber(damage * (total.HitSpeed or total.Speed) * output.DpsMultiplier)
	if hit.pass.breakdown then
		addPvpBreakdown(hit, time, multiplier, parts)
	end
end)

return steps
