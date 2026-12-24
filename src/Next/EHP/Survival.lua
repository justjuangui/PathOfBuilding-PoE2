-- Path of Building
--
-- Module: EHP Survival
-- How many hits of the enemy it takes to die, and what that makes the effective hit pool.
--
local ipairs = ipairs
local m_min = math.min
local m_ceil = math.ceil
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/EHP/Data")
local settings = LoadModule("Next/EHP/Settings")
local damage = LoadModule("Next/EHP/Damage")
local addDrainedPools = LoadModule("Next/EHP/Breakdown").addDrainedPools

local steps = { }

local function describeCategory(name)
	return ((name == "Average" or name == "Untyped") and "n " or " ") .. name
end

function steps.hitsToDie(env, actor)
	local output = actor.output
	if settings.getCategory(env) == "DamageOverTime" then
		return
	end
	local hit = { damage = { }, isSlow = output.preventedLifeLossTotal > 0 }
	for _, damageType in ipairs(rules.damageTypes) do
		hit.damage[damageType] = output[damageType .. "TakenHit"]
	end
	output.NumberOfDamagingHits = damage.countHits(actor, hit)
end

-- What is recovered for each hit on average, by pool. suppressed: chance for a hit to be suppressed
local function getRecoveryWhenHit(env, output, category, blockChance, suppressed)
	if env.configInput.DisableEHPGainOnBlock then
		return
	end
	local gain = {
		life = output.LifeOnBlock * blockChance + output.LifeOnSuppress * suppressed,
		mana = output.ManaOnBlock * blockChance,
		energyShield = (output.EnergyShieldOnBlock + output.EnergyShieldOnSpellBlock * category.spell) * blockChance + output.EnergyShieldOnSuppress * suppressed,
		ward = output.WardOnBlock * blockChance,
	}
	if gain.life ~= 0 or gain.mana ~= 0 or gain.energyShield ~= 0 or gain.ward ~= 0 then
		return gain
	end
end

-- Hits to die with blocking, suppression, deflection, avoidance and what is recovered between hits.
-- Damage from blocked hits that can't bypass energy shield (BlockedDamageDoesntBypassES) has no effect here. CalcDefence works it out, but never uses it.
function steps.mitigatedHits(env, actor)
	local output, breakdown = actor.output, actor.breakdown
	local name, category = settings.getCategory(env)
	if name == "DamageOverTime" then
		return
	end
	local blockChance = output[category.block] / 100
	local blockMult = 1 - blockChance * output.BlockEffect / 100
	-- Suppression that always works is already part of the damage taken
	local suppressChance = category.spell > 0 and output.EffectiveSpellSuppressionChance / 100 or 0
	local suppressed = suppressChance * category.spell
	local suppressMult = suppressChance < 1 and 1 - suppressed * output.SpellSuppressionEffect / 100 or 1
	local deflectMult = output.DeflectChance < 100 and 1 - output.DeflectChance * output.DeflectEffect / 10000 or 1
	local mult = blockMult * suppressMult * deflectMult

	local hit = { damage = { }, gain = getRecoveryWhenHit(env, output, category, blockChance, suppressed) }
	local averageAvoidance = 0
	for _, damageType in ipairs(rules.damageTypes) do
		local avoidance = 0
		if output.specificTypeAvoidance then
			local chance = output["Avoid" .. damageType .. "DamageChance"] + output.AvoidProjectilesChance * category.projectile
			avoidance = settings.applyWorstOf(env, m_min(chance, data.misc.AvoidChanceCap))
		end
		averageAvoidance = averageAvoidance + avoidance / #rules.damageTypes
		hit.damage[damageType] = output[damageType .. "TakenHit"] * (mult * (1 - avoidance / 100))
	end
	local hasRecoup, losesLifeLater = output.anyRecoup > 0, output.preventedLifeLossTotal > 0
	hit.isSlow = hasRecoup or losesLifeLater or hit.gain ~= nil

	local damageChance = 100 * (mult * (1 - averageAvoidance / 100))
	output.ConfiguredDamageChance = damageChance
	local pools
	if damageChance ~= 100 or hit.isSlow then
		output.NumberOfMitigatedDamagingHits, pools = damage.countHits(actor, hit)
	else
		output.NumberOfMitigatedDamagingHits = output.NumberOfDamagingHits
	end
	if hasRecoup then
		for _, damageType in ipairs(rules.damageTypes) do
			output[damageType .. "RecoupableDamageTaken"] = pools and pools.recoupable[damageType] or 0
		end
	end
	if losesLifeLater then
		output.LifeLossLostOverTime = pools and pools.lostLater or 0
		output.LifeBelowHalfLossLostOverTime = pools and pools.lostLaterBelowHalf or 0
	end

	if breakdown then
		local lines = { s_format("%.2f ^8(chance for block to fail)", 1 - blockChance) }
		breakdown.ConfiguredDamageChance = lines
		if output.ShowBlockEffect then
			t_insert(lines, s_format("x %.2f ^8(block effect)", output.BlockEffect / 100))
		end
		if suppressMult ~= 1 then
			t_insert(lines, s_format("x %.3f ^8(suppression effect)", suppressMult))
		end
		if deflectMult ~= 1 then
			t_insert(lines, s_format("x %.3f ^8(deflect effect)", deflectMult))
		end
		if averageAvoidance > 0 then
			t_insert(lines, s_format("x %.2f ^8(chance for avoidance to fail)", 1 - averageAvoidance / 100))
		end
		t_insert(lines, s_format("= %.1f%% ^8(of damage taken from a%s hit)", damageChance, describeCategory(name)))
	end
end

local function describeNotHitChance(env, output)
	local name, category = settings.getCategory(env)
	local lines = { }
	local function add(format, chance, label)
		if chance > 0 then
			t_insert(lines, s_format(format .. " ^8(chance for %s to fail)", 1 - chance / 100, label))
		end
	end
	add("%.2f", output[name .. "EvadeChance"] or 0, "evasion")
	add(category.dodgeLabel, output.AttackDodgeChance * category.attack + output.SpellDodgeChance * category.spell, "dodge")
	if not output.specificTypeAvoidance then
		add("x %.2f", output.AvoidProjectilesChance * category.projectile, "avoidance")
	end
	add("x %.2f", output.AvoidAllDamageFromHitsChance, "damage avoidance")
	local worstOf = env.configInput.EHPUnluckyWorstOf or 1
	if worstOf > 1 then
		t_insert(lines, s_format("unlucky worst of %d", worstOf))
	end
	t_insert(lines, s_format("= %d%% ^8(chance to be hit by a%s hit)", 100 - output.ConfiguredNotHitChance, describeCategory(name)))
	return lines
end

function steps.effectiveHitPool(env, actor)
	local output, breakdown = actor.output, actor.breakdown
	if settings.getCategory(env) == "DamageOverTime" then
		return
	end
	local hitChance = 1 - output.ConfiguredNotHitChance / 100
	output.TotalNumberOfHits = output.NumberOfMitigatedDamagingHits / hitChance
	output.TotalEHP = output.TotalNumberOfHits * output.totalEnemyDamageIn
	output.EHPSurvivalTime = output.TotalNumberOfHits * output.enemySkillTime
	if breakdown then
		local hits = s_format("%.2f ^8(total average number of hits you can take)", output.TotalNumberOfHits)
		breakdown.ConfiguredNotHitChance = describeNotHitChance(env, output)
		breakdown.TotalNumberOfHits = {
			s_format("%.2f ^8(Number of mitigated hits)", output.NumberOfMitigatedDamagingHits),
			s_format("/ %.2f ^8(Chance to even be hit)", hitChance),
			"= " .. hits,
		}
		breakdown.TotalEHP = {
			hits,
			s_format("x %d ^8(total incoming damage)", output.totalEnemyDamageIn),
			s_format("= %d ^8(total damage you can take)", output.TotalEHP),
		}
		breakdown.EHPSurvivalTime = {
			hits,
			s_format("x %.2f ^8enemy attack/cast time", output.enemySkillTime),
			s_format("= %.2f seconds ^8(total time it would take to die)", output.EHPSurvivalTime),
		}
	end
end

-- What the damage of one type is taken from
local function describeType(actor, damageType, lost)
	local output = actor.output
	local lines = {
		s_format("Final %s Damage taken:", damageType),
		s_format("%.1f incoming damage", output[damageType .. "TakenDamage"]),
		s_format("x %.3f damage mult", output[damageType .. "TakenHitMult"]),
		s_format("= %.1f", output[damageType .. "TakenHit"]),
		"This part of the hit drains the following resources:",
	}
	local total = 0
	for _, protector in ipairs(rules.protectors) do
		local taken = lost[protector.key]
		if taken and not protector.isHiddenByType then
			total = total + taken
			t_insert(lines, s_format("\t%d " .. colorCodes.GEM .. protector.label, taken))
		end
	end
	for _, pool in ipairs(rules.drained) do
		local taken = lost[pool.key]
		if taken and not (pool.isPositive and taken <= 0) then
			total = total + (pool.isUncounted and 0 or taken)
			-- CalcDefence shows "true" here, in place of its note that chaos damage counts double
			local note = pool.key == "energyShield" and damageType == "Chaos" and not actor.modDB:Flag(nil, "ChaosNotDoubleESDamage") and "true" or ""
			t_insert(lines, s_format((pool.isSeparate and "\n" or "") .. "\t%d " .. colorCodes[pool.color] .. s_format(pool.label, damageType) .. note, taken))
		end
	end
	t_insert(lines, s_format("\t^8(%d total)", total))
	return lines
end

function steps.enemyBreakdown(env, actor)
	local output, breakdown = actor.output, actor.breakdown
	if not breakdown then
		return
	end
	local hit = { }
	for _, damageType in ipairs(rules.damageTypes) do
		local taken = output[damageType .. "TakenHit"]
		hit[damageType] = taken > 0 and taken or nil
		t_insert(breakdown.totalTakenHit.rowList, {
			type = damageType,
			incoming = s_format("%.1f incoming damage", output[damageType .. "TakenDamage"]),
			mult = s_format("x %.3f damage mult", output[damageType .. "TakenHitMult"]),
			value = s_format("%d", m_ceil(taken)),
		})
	end
	local pools = damage.take(damage.createPools(actor), actor, hit)
	t_insert(breakdown.totalTakenHit, "Such a hit would drain the following resources:")
	addDrainedPools(breakdown.totalTakenHit, pools, output)
	for _, damageType in ipairs(rules.damageTypes) do
		breakdown[damageType .. "TakenHit"] = describeType(actor, damageType, pools.lost[damageType])
	end
end

return steps
