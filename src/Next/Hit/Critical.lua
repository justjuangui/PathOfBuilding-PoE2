-- Path of Building
--
-- Module: Hit Critical
-- Critical hits, double and triple damage, and what else multiplies the DPS.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_pow = math.pow
local s_format = string.format
local t_insert = table.insert

local createStep = LoadModule("Next/Hit/Step")

local steps = { }

local function setNoCrits(output)
	output.PreEffectiveCritChance = 0
	output.CritChance = 0
	output.CritMultiplier = 0
	output.BonusCritDotMultiplier = 0
	output.CritEffect = 1
end

-- Spells that can only have critical hits with their last repeat, which are certain
local function setFinalRepeatChance(env, output, breakdown)
	local mode, chance = env.configInput.repeatMode, 100
	if mode == "None" then
		chance = 0
	elseif mode == "AVERAGE" then
		chance = 100 / output.Repeats
		if breakdown then
			breakdown.CritChance = {
				"100%",
				s_format("/ %d ^8(number of repeats)", output.Repeats),
				s_format("= %.2f%% average critical strike chance", chance),
			}
		end
	end
	output.PreEffectiveCritChance = chance
	output.CritChance = chance
end

-- Of the weapon or the skill, or of someone else's weapon
---@return number base, string source For the breakdown, number? override
local function getBaseChance(actor, modList, cfg, pass)
	local override = modList:Override(cfg, "CritChance")
	local parent, member = actor.parent, actor.partyMembers
	-- Destructive Link
	if modList:Flag(cfg, "MainHandCritIsEqualToParent") then
		override = parent.output.MainHand and parent.output.MainHand.CritChance or parent.weaponData1.CritChance
	elseif modList:Flag(cfg, "MainHandCritIsEqualToPartyMember") then
		override = member.output.MainHand and member.output.MainHand.CritChance or member.weaponData1 and member.weaponData1.CritChance or 0
	end
	local base, source = override or pass.source.CritChance or 0, ""
	local isMainHand, isParentMainHand = modList:Flag(cfg, "BaseCritFromMainHand"), modList:Flag(cfg, "AttackCritIsEqualToParentMainHand")
	if isMainHand then
		source = " from main weapon"
	elseif isParentMainHand then
		source = " from parent main weapon"
	end
	local baseOverride = modList:Override(cfg, "CritChanceBase")
	if baseOverride then
		base = baseOverride
	elseif isMainHand then
		base = actor.weaponData1.CritChance
	elseif isParentMainHand then
		base = parent.weaponData1 and parent.weaponData1.CritChance or base
	end
	return base, source, override
end

local function rollTwice(chance)
	return (1 - (1 - chance / 100) ^ 2) * 100
end

-- Every hit is a critical hit, with a lower bonus for each roll that it took
local function setInevitable(output, modList, isBifurcated)
	local chance = output.CritChance / 100
	local bonusLeft = 0
	for rerolls = 0, 99 do
		local bonus = 1 + data.inevitableCritDamageBonusPerReroll / 100 * rerolls
		if bonus <= 0 then
			break
		end
		bonusLeft = bonusLeft + bonus * m_pow(1 - chance, rerolls) * chance
	end
	if isBifurcated then
		-- The last roll can succeed twice, so its bonus counts as many times as it does on average
		bonusLeft = bonusLeft * 2 * output.PreBifurcateCritChance / output.CritChance
		output.CritBifurcates = output.PreBifurcateCritChance ^ 2 / output.CritChance
	end
	-- Modifiers are whole percents
	modList:NewMod("CritMultiplier", "MORE", round((1 - bonusLeft) * -100.0, 0), "Tree:55135")
	output.CritChance = 100
end

-- What rolls do to the chance, in order. Every one of them only matters against an enemy.
local function applyRolls(env, output, modList, cfg, hit)
	local chances = { capped = output.CritChance }
	if env.mode_effective then
		-- The hit has to pass a second accuracy check to be critical
		-- https://www.pathofexile.com/forum/view-thread/11707/filter-account-type/staff/page/10#p748465
		output.CritChance = output.CritChance * output.AccuracyHitChance / 100
	end
	chances.confirmed = output.CritChance
	if env.mode_effective and modList:Flag(cfg, "CritChanceLucky") then
		output.CritChance = rollTwice(output.CritChance)
		chances.isLucky = true
	end
	chances.lucky = output.CritChance
	output.PreBifurcateCritChance = output.CritChance
	if env.mode_effective and modList:Flag(cfg, "BifurcateCrit") then
		output.CritChance = rollTwice(output.CritChance)
		chances.isBifurcated = true
	end
	chances.bifurcated = output.CritChance
	if env.mode_effective and modList:Flag(cfg, "InevitableCriticalHits") and output.CritChance > 0 then
		setInevitable(output, modList, chances.isBifurcated)
		hit.isInevitable = true
	end
	return chances
end

local function addRollLines(lines, title, chance, result)
	t_insert(lines, title)
	t_insert(lines, s_format("1 - (1 - %.4f) x (1 - %.4f)", chance / 100, chance / 100))
	t_insert(lines, s_format("= %.2f%%", result))
end

local function addChanceBreakdown(env, pass, hit, parts, chances)
	local output, breakdown, base, more = pass.output, pass.breakdown, parts.base, parts.more
	local lines = { }
	if parts.added ~= 0 then
		t_insert(lines, s_format("(%g + %g) ^8(base%s)", base, parts.added, parts.source))
	else
		t_insert(lines, s_format("%g ^8(base%s)", base, parts.source))
	end
	if parts.inc ~= 0 then
		t_insert(lines, s_format("x %.2f", 1 + parts.inc / 100) .. " ^8(increased/reduced)")
	end
	if more ~= 1 then
		t_insert(lines, s_format("x %.2f", more) .. " ^8(more/less)")
	end
	if parts.enemy ~= 0 then
		t_insert(lines, s_format("+ %g ^8(Critical Weakness)", parts.enemy))
	end
	t_insert(lines, s_format("= %.2f%% ^8(crit chance)", output.PreEffectiveCritChance))
	if parts.uncapped > 100 then
		local over = parts.uncapped - 100
		t_insert(lines, s_format("Crit is overcapped by %.2f%% (%d%% increased Critical Hit Chance)", over, over / more / (base + parts.added) * 100))
	end
	breakdown.CritChance = lines
	breakdown.PreEffectiveCritChance = copyTable(lines)
	if env.mode_effective and output.AccuracyHitChance < 100 then
		t_insert(lines, "")
		t_insert(lines, "Crit confirmation roll:")
		t_insert(lines, s_format("%.2f%%", chances.capped))
		t_insert(lines, s_format("x %.2f ^8(chance to hit)", output.AccuracyHitChance / 100))
		t_insert(lines, s_format("= %.2f%%", chances.confirmed))
	end
	if chances.isLucky then
		addRollLines(lines, "Crit Chance is Lucky:", chances.confirmed, chances.lucky)
	end
	if chances.isBifurcated then
		addRollLines(lines, "Critical Strike Bifurcates:", chances.lucky, chances.bifurcated)
	end
	if hit.isInevitable then
		t_insert(lines, "Inevitable Critical Hits:")
		t_insert(lines, "= 100% ^8(override)")
	end
end

steps.criticalChance = createStep(function(env, actor, skill, flags, hit)
	local modList, pass, enemyDB = skill.skillModList, hit.pass, actor.enemy.modDB
	local cfg, output = pass.cfg, pass.output
	if modList:Flag(cfg, "NeverCrit") then
		setNoCrits(output)
		return
	elseif modList:Flag(cfg, "SpellSkillsCannotDealCriticalStrikesExceptOnFinalRepeat") then
		if (output.Repeats or 1) == 1 then
			setNoCrits(output)
		elseif modList:Flag(cfg, "SpellSkillsAlwaysDealCriticalStrikesOnFinalRepeat") then
			setFinalRepeatChance(env, output, pass.breakdown)
		end
		return
	end
	local base, source, override = getBaseChance(actor, modList, cfg, pass)
	if override == 100 then
		output.PreEffectiveCritChance = 100
		output.PreBifurcateCritChance = 100
		output.CritChance = 100
		return
	end
	local parts = { base = base, source = source, added = 0, inc = 0, more = 1, enemy = 0 }
	if not override then
		parts.added = modList:Sum("BASE", cfg, "CritChance")
		parts.enemy = env.mode_effective and enemyDB:Sum("BASE", nil, "SelfCritChance") or 0
		parts.inc = modList:Sum("INC", cfg, "CritChance") + (env.mode_effective and enemyDB:Sum("INC", nil, "SelfCritChance") or 0)
		parts.more = modList:More(cfg, "CritChance")
	end
	-- The game rolls whole hundredths of a percent
	parts.uncapped = round(((base + parts.added) * (1 + parts.inc / 100) * parts.more + parts.enemy) * 100) / 100
	output.CritChance = m_min(parts.uncapped, modList:Override(nil, "CritChanceCap") or modList:Sum("BASE", cfg, "CritChanceCap"))
	if base + parts.added > 0 then
		output.CritChance = m_max(output.CritChance, 0)
	end
	output.PreEffectiveCritChance = output.CritChance
	local chances = applyRolls(env, output, modList, cfg, hit)
	if pass.breakdown and output.CritChance ~= base then
		addChanceBreakdown(env, pass, hit, parts, chances)
	end
end)

-- With two rolls a hit can be critical twice, which adds the bonus twice
---@return number bonus
local function addBifurcation(output, breakdown, modList, bonus)
	local chance, atLeastOnce = output.PreBifurcateCritChance, output.CritChance
	local twice = chance ^ 2 / 100
	local part = atLeastOnce > 0 and twice / atLeastOnce or 0
	output.CritBifurcates = 1 + part
	if breakdown then
		breakdown.CritBifurcates = {
			s_format("%.2f%% ^8(pre-bifurcate crit chance)", chance),
			s_format("x %.2f%%", chance),
			s_format("= %.2f%% ^8(chance both crit rolls succeed)", twice),
			s_format("/ %.2f%% ^8(chance at least one crit roll succeeds)", atLeastOnce),
			s_format("= %.2f ^8(crit Bifurcates effect)", 1 + part),
		}
	end
	modList:NewMod("CritMultiplier", "MORE", floor(part * 100, 2), "Bifurcated Crit Damage Bonus")
	return bonus + part * bonus
end

local function getMultiplier(env, skill, enemyDB, hit)
	local modList, cfg, output, breakdown = skill.skillModList, hit.pass.cfg, hit.pass.output, hit.pass.breakdown
	if modList:Flag(cfg, "NoCritMultiplier") then
		return 1
	end
	local bonus = modList:Sum("BASE", cfg, "CritMultiplier") / 100 * (1 + modList:Sum("INC", cfg, "CritMultiplier") / 100) * modList:More(cfg, "CritMultiplier")
	local override = modList:Override(skill.skillCfg, "CritMultiplier")
	if override then
		bonus = override / 100
	end
	output.PreEffectiveCritMultiplier = 1 + bonus
	if env.mode_effective then
		if modList:Flag(cfg, "BifurcateCrit") and not hit.isInevitable then
			bonus = addBifurcation(output, breakdown, modList, bonus)
		end
		local enemyInc = 1 + enemyDB:Sum("INC", nil, "SelfCritMultiplier") / 100
		local enemyBonus = enemyDB:Sum("BASE", nil, "SelfCritMultiplier")
		bonus = round((bonus + enemyBonus / 100) * enemyInc, 2)
		if breakdown and enemyInc ~= 1 then
			breakdown.CritMultiplier = {
				s_format("%d%% ^8(additional extra damage)", (enemyBonus + modList:Sum("BASE", cfg, "CritMultiplier")) / 100),
				s_format("x %.2f ^8(increased/reduced extra crit damage taken by enemy)", enemyInc),
				s_format("= %d%% ^8(extra crit damage)", bonus * 100),
			}
		end
	end
	return 1 + m_max(0, bonus)
end

steps.criticalMultiplier = createStep(function(env, actor, skill, flags, hit)
	local modList, cfg, output, breakdown = skill.skillModList, hit.pass.cfg, hit.pass.output, hit.pass.breakdown
	-- Set when there can't be any critical hits
	if output.CritEffect then
		return
	end
	output.CritMultiplier = getMultiplier(env, skill, actor.enemy.modDB, hit)
	local chance = output.CritChance / 100
	output.CritEffect = 1 - chance + chance * output.CritMultiplier
	output.BonusCritDotMultiplier = (modList:Sum("BASE", cfg, "CritMultiplier") - 50) * modList:Sum("BASE", cfg, "CritMultiplierAppliesToDegen") / 10000
	if breakdown and output.CritEffect ~= 1 then
		breakdown.CritEffect = {
			s_format("(1 - %.4f) ^8(portion of damage from non-crits)", chance),
			s_format("+ [ (%.4f x %g) ^8(portion of damage from crits)", chance, output.CritMultiplier),
			s_format("= %.3f", output.CritEffect),
		}
	end
end)

steps.multipleDamage = createStep(function(env, actor, skill, flags, hit)
	local modList, cfg, output = skill.skillModList, hit.pass.cfg, hit.pass.output
	output.TripleDamageChanceOnCrit = m_min(modList:Sum("BASE", cfg, "TripleDamageChanceOnCrit"), 100)
	-- CalcOffence means to add the chance on critical hits and what the enemy adds, but the order of its operators leaves them out
	output.TripleDamageChance = m_min(modList:Sum("BASE", cfg, "TripleDamageChance"), 100)
	output.TripleDamageEffect = 2 * output.TripleDamageChance / 100

	output.DoubleDamageChanceOnCrit = m_min(modList:Sum("BASE", cfg, "DoubleDamageChanceOnCrit"), 100)
	local fromEnemy = env.mode_effective and actor.enemy.modDB:Sum("BASE", cfg, "SelfDoubleDamageChance") or 0
	local chance = m_min(modList:Sum("BASE", cfg, "DoubleDamageChance") + fromEnemy + output.DoubleDamageChanceOnCrit * output.CritChance / 100, 100)
	local uptime = actor.output.IntimidatingUpTimeRatio
	if uptime then
		chance = modList:Flag(nil, "Condition:WarcryMaxHit") and 100 or m_min(chance + uptime, 100)
	end
	-- Hits that would deal both only deal triple damage
	if output.TripleDamageChance > 0 then
		chance = m_max(chance - output.TripleDamageChance * chance / 100, 0)
	end
	output.DoubleDamageChance = chance
	output.DoubleDamageEffect = chance / 100
	output.ScaledDamageEffect = 1 + output.DoubleDamageEffect + output.TripleDamageEffect
end)

steps.dpsMultiplier = createStep(function(env, actor, skill, flags, hit)
	local modList, cfg, output, skillData, total = skill.skillModList, hit.pass.cfg, hit.pass.output, skill.skillData, actor.output
	-- Every 100% is another aftershock, and the rest a chance for one more. Some slams have their aftershock as a part of its own, and only that one gets more.
	output.AftershockEffect = 1
	if skill.skillTypes[SkillType.Slam] and not skillData.cannotCauseAftershock then
		output.AftershockChance = modList:Sum("BASE", cfg, "AftershockChance")
		output.AftershockEffect = 1 + output.AftershockChance / 100
	end
	output.DpsMultiplier = (skillData.dpsMultiplier or 1) * calcLib.mod(modList, skill.skillCfg, "DPS") * output.AftershockEffect
	-- Triggered skills that keep hitting while they last are active several times at once
	if skillData.triggerOverlapsDuration and skillData.triggerRate and total.Duration then
		total.TriggerOverlaps = skillData.triggerRate * total.Duration
		output.DpsMultiplier = output.DpsMultiplier * total.TriggerOverlaps
		if actor.breakdown then
			actor.breakdown.TriggerOverlaps = {
				s_format("%.2f ^8(trigger rate)", skillData.triggerRate),
				s_format("x %.2fs ^8(duration)", total.Duration),
				s_format("= %.2f ^8(average active at once)", total.TriggerOverlaps),
			}
		end
	end
	hit.hitRate = output.HitChance / 100 * (total.HitSpeed or total.Speed) * output.DpsMultiplier
end)

steps.culling = createStep(function(env, actor, skill, flags, hit)
	local modList, cfg, enemyDB, total = skill.skillModList, hit.pass.cfg, actor.enemy.modDB, actor.output
	local rarity = enemyDB:Flag(nil, "Condition:Unique") and "Unique" or enemyDB:Flag(nil, "Condition:RareOrUnique") and "Rare" or "Normal"
	local threshold = data.gameConstants["CullingStrike" .. rarity .. "Threshold"]
	local criticalOverride, override = modList:Override(cfg, "CriticalCullPercent"), modList:Override(cfg, "CullPercent")
	local critical = criticalOverride or modList:Flag(cfg, "CritCanCull") and threshold or 0
	if critical > 0 then
		-- As far as there is a critical hit in a second
		critical = m_min(critical, critical * (1 - (1 - hit.pass.output.CritChance / 100) ^ hit.hitRate))
	end
	local regular = override or modList:Flag(cfg, "CanCull") and threshold or 0
	local inc = 1 + modList:Sum("INC", cfg, "CullPercent") / 100
	total.CullPercent = flags.fakeHit and 0 or m_max(critical, regular) * inc
	total.CullMultiplier = 100 / (100 - total.CullPercent)
	if actor.breakdown and total.CullPercent > 0 then
		local lines = { (override or 0) > 0 and s_format("%d%% ^8(cull override)", regular) or s_format("%d%% ^8(cull against %s enemy)", regular, rarity:lower()) }
		if critical > 0 then
			t_insert(lines, (criticalOverride or 0) > 0 and s_format("%d%% ^8(critical cull override)", critical) or s_format("%d ^8(critical cull against %s enemy)", critical, rarity))
		end
		t_insert(lines, s_format("x %.2f ^8(increased cull threshold)", inc))
		t_insert(lines, s_format("= %.2f%%", total.CullPercent))
		actor.breakdown.CullingStrike = lines
	end
	total.ReservationDpsMultiplier = 100 / (100 - enemyDB:Sum("BASE", nil, "LifeReservationPercent"))
end)

return steps
