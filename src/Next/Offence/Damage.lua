-- Path of Building
--
-- Module: Offence Damage
-- Runs the damage calculations for each weapon that attacks, or once for anything else, and combines the results.
--
local ipairs = ipairs
local m_min = math.min
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

steps.hits = createStep(function(env, actor, skill, flags, context)
	for _, pass in ipairs(context.passList) do
		context.calcs.hit(env, actor, skill, { pass = pass, offence = context })
	end
end)

local function addReloadBreakdown(output, breakdown)
	if output.ChanceToNotConsumeAmmo then
		breakdown.EffectiveBoltCount = {
			s_format("%d ^8(bolt count)", output.BoltCount),
			s_format("/ (1 - %.2f) ^8(chance to not consume)", m_min(output.ChanceToNotConsumeAmmo / 100, 1)),
			"\n",
			-- Never reloads when there is none
			s_format("= %.2f ^8(effective bolt count)", output.EffectiveBoltCount or math.huge),
		}
	end
	if output.ChanceToReloadInstantly then
		breakdown.EffectiveReloadTime = {
			s_format("%.2f ^8(reload time)", output.ReloadTime),
			s_format("* (1 - %.2f) ^8(chance to reload instantly)", m_min(output.ChanceToReloadInstantly / 100, 1)),
			"\n",
			s_format("= %.2f ^8(effective reload time)", output.EffectiveReloadTime),
		}
	end
end

-- Shows how each weapon gets its critical hit chance
local function addCriticalBreakdown(flags, context, output, breakdown)
	local hand = flags.weapon1Attack and "MainHand" or "OffHand"
	for _, stat in ipairs({ "PreEffectiveCritChance", "CritChance" }) do
		if flags.bothWeaponAttack then
			local lines = { "Both weapons:" }
			for _, pass in ipairs(context.passList) do
				t_insert(lines, pass.label .. ":")
				for _, line in ipairs(pass.breakdown[stat] or { s_format("%.2f%%", pass.output[stat]) }) do
					t_insert(lines, line)
				end
			end
			t_insert(lines, s_format("= %.2f%% ^8(average)", output[stat]))
			breakdown[stat] = lines
		else
			breakdown[stat] = breakdown[hand][stat]
		end
		if breakdown[stat] then
			breakdown[stat].breakdownSource = hand .. ".CritChance"
		end
	end
end

local function addAverageBreakdown(skillData, output, breakdown, stat, canHitTwice)
	local both = s_format("%.1f + %.1f", output.MainHand[stat], output.OffHand[stat])
	local line
	if skillData.combinesHitsWhenDualWielding then
		line = both .. " ^8(skill hits with both weapons at once)"
	elseif canHitTwice and skillData.doubleHitsWhenDualWielding then
		line = "(" .. both .. ") / 2 ^8(skill hits once with each weapon)"
	else
		line = "(" .. both .. ") / 2 ^8(skill alternates weapons)"
	end
	breakdown[stat] = { "Both weapons:", line, s_format("= %.1f", output[stat]) }
end

steps.combinedDamage = createStep(function(env, actor, skill, flags, context)
	if not context.isAttack then
		return
	end
	local output, breakdown = actor.output, actor.breakdown
	for _, combined in ipairs(rules.combinedDamage) do
		context.combineStat(combined[1], combined[2])
	end
	if skill.skillTypes[SkillType.CrossbowSkill] and not skill.skillTypes[SkillType.Grenade] then
		for _, stat in ipairs(rules.combinedReload) do
			context.combineStat(stat, "AVERAGE")
		end
		if breakdown then
			addReloadBreakdown(output, breakdown)
		end
		-- The game shows the average damage of many of these skills, such as Explosive Shot, where the DPS says more
		skill.skillData.showAverage = false
		flags.showAverage = false
		flags.notAverage = true
	end
	if breakdown then
		addCriticalBreakdown(flags, context, output, breakdown)
		if flags.bothWeaponAttack then
			addAverageBreakdown(skill.skillData, output, breakdown, "AverageDamage", true)
			if flags.isPvP then
				addAverageBreakdown(skill.skillData, output, breakdown, "PvpAverageDamage")
			end
		end
	end
end)

---@param average string Label of the damage
---@param rate string What the rate is of
local function getDpsLines(output, damage, average, rate)
	return {
		s_format("%.1f ^8(" .. average .. ")", damage),
		output.HitSpeed and s_format("x %.2f ^8(hit rate)", output.HitSpeed) or s_format("x %.2f ^8(" .. rate .. " rate)", output.Speed),
	}
end

local function addDpsEnd(lines, multiplier, quantity, dps)
	if multiplier ~= 1 then
		t_insert(lines, s_format("x %g ^8(DPS multiplier for this skill)", multiplier))
	end
	if quantity > 1 then
		t_insert(lines, s_format("x %g ^8(quantity multiplier for this skill)", quantity))
	end
	t_insert(lines, s_format("= %.1f", dps))
end

steps.dps = createStep(function(env, actor, skill, flags, context)
	local output, breakdown, skillData = actor.output, actor.breakdown, skill.skillData
	if env.mode == "CALCS" then
		local isAverage = skillData.showAverage
		output.DisplayDamage = formatNumSep(s_format("%.1f", isAverage and output.AverageDamage or output.TotalDPS)) .. (isAverage and " average damage" or " DPS")
	end
	if breakdown then
		local rate = context.isAttack and "attack" or skillData.triggered and "trigger" or "cast"
		local lines = getDpsLines(output, output.AverageDamage, rate == "cast" and "average hit" or "average damage", rate)
		local multiplier = output.DpsMultiplier
		if output.AftershockEffect ~= 1 then
			t_insert(lines, s_format("x %.2f ^8(%d%% Surpassing chance to cause an Aftershock)", output.AftershockEffect, output.AftershockChance))
			multiplier = round(multiplier / output.AftershockEffect, 4)
		end
		addDpsEnd(lines, multiplier, context.quantityMultiplier, output.TotalDPS)
		breakdown.TotalDPS = lines
		if flags.isPvP then
			-- CalcOffence doesn't multiply by the quantity here, but shows it
			breakdown.PvpTotalDPS = getDpsLines(output, output.PvpAverageDamage, "average pvp hit", rate)
			addDpsEnd(breakdown.PvpTotalDPS, output.DpsMultiplier, context.quantityMultiplier, output.PvpTotalDPS)
		end
	end
	if flags.minion then
		skillData.summonSpeed = output.SummonedMinionsPerCast * (output.HitSpeed or output.Speed) * output.DpsMultiplier
	end
end)

return steps
