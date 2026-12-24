-- Path of Building
--
-- Module: Trigger Energy
-- Meta gems gain Energy, and trigger every skill socketed with them when it reaches the maximum.
--
local ipairs = ipairs
local pairs = pairs
local m_min = math.min
local m_max = math.max
local m_ceil = math.ceil
local m_floor = math.floor
local m_sqrt = math.sqrt
local m_huge = math.huge
local s_format = string.format
local t_insert = table.insert
local t_remove = table.remove

local rules = LoadModule("Next/Triggers/Data")
local sources = LoadModule("Next/Triggers/Sources")

local steps = { }

-- Energy that a socketed skill costs. Modifiers to total cast time count double.
local function getCost(skill)
	local perSecond = 1000 / skill.skillData.energyPerCastTimeMs
	local castTime = skill.activeEffect.grantedEffect.castTime or 0
	return castTime * perSecond + skill.skillModList:Sum("BASE", skill.skillCfg, "TotalCastTime") * perSecond * 2
end

-- How much Energy it takes. Most meta gems need as much as their socketed skills cost together, and discard what goes over it.
-- Invocations store up to a maximum of their own. They keep what is left, and are used as soon as everything can be triggered once.
function steps.energyNeeded(env, actor, context)
	local energy = context.energy
	if not energy then
		return
	end
	local metaSkill = energy.metaSkill
	local metaData = metaSkill.skillData
	energy.isInvocation = metaSkill.skillTypes[SkillType.Invocation]
	energy.needed = not energy.isInvocation and metaData.maxEnergy or 0
	energy.skills, energy.neededLines = { }, { }
	local isFromSkills = metaData.maxEnergyFromSocketedSkills or energy.isInvocation
	if isFromSkills then
		t_insert(energy.neededLines, "Energy cost of each socketed skill (100 per second of base cast time, 200 per second of added total cast time):")
	end
	for _, skill in ipairs(env.player.activeSkillList) do
		if skill.socketGroup == metaSkill.socketGroup and skill.skillData.energyPerCastTimeMs and not sources.getFlags(env, skill).disable then
			t_insert(energy.skills, skill)
			if isFromSkills then
				local cost = getCost(skill)
				energy.needed = energy.needed + cost
				t_insert(energy.neededLines, s_format("+ %.0f ^8(%s)", cost, skill.activeEffect.grantedEffect.name))
			end
		end
	end
	if energy.isInvocation then
		energy.capacity = round((metaData.maxEnergy or 0) * calcLib.mod(metaSkill.skillModList, metaSkill.skillCfg, "MaximumEnergy"))
	end
	if energy.needed <= 0 then
		sources.assumeSelfCast(actor.mainSkill, s_format("%s has no socketed skills that use Energy", energy.name))
		context.energy = nil
	elseif energy.isInvocation and energy.needed > energy.capacity then
		sources.assumeSelfCast(actor.mainSkill, s_format("%s cannot store enough Energy to trigger its socketed skills", energy.name))
		context.energy = nil
	end
end

local function getMonsterPower(env)
	return env.modDB:Override(nil, "MonsterPower") or env.modDB:Sum("BASE", nil, "MonsterPower")
end

-- Energy is rounded down to 0.01
local function roundEnergy(value, mult)
	return m_floor(value * mult * 100 + 1e-9) / 100
end

-- Damage of a hit before mitigation, as used for ailments
local function getUnmitigatedDamage(results, name)
	local output = results.Env.player.output
	local function getTotal(from)
		local total = 0
		for _, damageType in ipairs(rules.damageTypes) do
			total = total + (from and from[damageType .. name] or 0)
		end
		return total
	end
	if not output.MainHand and not output.OffHand then
		return getTotal(output)
	end
	local mainHand, offHand = getTotal(output.MainHand), getTotal(output.OffHand)
	if mainHand > 0 and offHand > 0 and not results.ActiveSkill.skillData.combinesHitsWhenDualWielding then
		return (mainHand + offHand) / 2
	end
	return mainHand + offHand
end

local function getHitRate(results)
	return (results.HitSpeed or results.Speed or 0) * (results.Env.player.output.DpsMultiplier or 1)
end

-- What the hits of a skill give. The larger the part of the enemy's Ailment Threshold that a hit deals, the more, up to its Monster Power.
---@param maximum number Energy that one event can give at most, before modifiers
---@return number? value, number? rate, string[]? lines
local measures = { }
function measures.hits(env, energy, results, maximum)
	local metaGem, output = energy.metaGem, results.Env.player.output
	-- The chance to crit already includes the chance to hit
	local chance = output.HitChance or 100
	if metaGem.onlyCrits then
		chance = output.CritChance or 0
	end
	local damage = getUnmitigatedDamage(results, metaGem.onlyCrits and "StoredCritAvg" or "StoredCombinedAvg")
	local power = getMonsterPower(env)
	return m_min(energy.metaSkill.skillData[metaGem.amount] * power * damage / output.EnemyAilmentThreshold, power, maximum), getHitRate(results) * chance / 100
end

-- Freezes per second from evenly spaced hits, once their penalties have built up. A Frozen target gains no buildup. Every Freeze resets
-- the buildup and divides later buildup by 1 + the penalties that have not run out yet.
---@param buildup number For each hit, in percent of the unmodified threshold
local function getFreezeRate(hitRate, buildup, frozenTime)
	local penalty = data.gameConstants.FreezeThresholdModifier / 100
	local penaltyDuration = data.gameConstants.FreezeModifierDuration
	-- The first Freezes have fewer penalties, so they are not measured
	local skipped, measured = 32, 32
	local penaltyEnds = { }
	local hit, start = 0, 0
	for freeze = 1, skipped + measured do
		if freeze == skipped + 1 then
			start = hit
		end
		t_insert(penaltyEnds, hit / hitRate + penaltyDuration)
		hit = hit + m_max(m_ceil(frozenTime * hitRate - 1e-9), 1)
		local total = 0
		while true do
			while penaltyEnds[1] and penaltyEnds[1] * hitRate <= hit + 1e-9 do
				t_remove(penaltyEnds, 1)
			end
			local perHit = buildup / (1 + penalty * #penaltyEnds)
			local needed = m_ceil((100 - total) / perHit - 1e-9)
			-- Every hit until the next penalty runs out counts the same
			local available = penaltyEnds[1] and m_ceil(penaltyEnds[1] * hitRate - hit - 1e-9) or m_huge
			if needed <= available then
				hit = hit + needed - 1
				break
			end
			total = total + available * perHit
			hit = hit + available
		end
	end
	return measured * hitRate / (hit - start)
end

-- The average over the Elemental Ailments that a skill inflicts with hits
function measures.ailments(env, energy, results, maximum)
	-- TODO: fake hit Ignites only apply once Flammability reaches 50%: https://www.poe2wiki.net/wiki/Fake_hit
	local metaData, output = energy.metaSkill.skillData, results.Env.player.output
	local hitRate = getHitRate(results) * (output.HitChance or 100) / 100
	if hitRate <= 0 then
		return
	end
	local power = getMonsterPower(env)
	local freezeRate, frozenTime = 0, 0
	if (output.FreezeBuildupAvg or 0) > 0 then
		frozenTime = data.gameConstants.FreezeDuration * (output.FreezeDurationMod or 1)
		freezeRate = getFreezeRate(hitRate, output.FreezeBuildupAvg, frozenTime)
	end
	local ailments = {
		{ rate = hitRate * (output.ShockChance or 0) / 100, value = metaData.energyPerPowerOnShock * power,
			line = "^8%.2f Shocks per second, %.2f base Energy each (Monster Power)" },
		{ rate = hitRate * (output.IgniteChancePerHit or 0) / 100,
			value = m_min(metaData.energyPerPowerOnIgnite * power * (output.IgniteUnmitigatedDamage or 0) / output.EnemyAilmentThreshold, power),
			line = "^8%.2f Ignites per second, %.2f base Energy each (Monster Power x unmitigated Ignite damage / enemy Ailment Threshold, up to Monster Power)" },
		{ rate = freezeRate, value = metaData.energyPerPowerOnFreeze * power,
			line = "^8%.2f Freezes per second, %.2f base Energy each (Monster Power x " .. s_format("%d", metaData.energyPerPowerOnFreeze) .. ")",
			note = s_format("^8(frozen for %.2fs, each Freeze adds %d%% to the Freeze threshold for %ds, stacking)", frozenTime, data.gameConstants.FreezeThresholdModifier, data.gameConstants.FreezeModifierDuration) },
	}
	local rate, total, isLimited, lines = 0, 0, false, { }
	for _, ailment in ipairs(ailments) do
		isLimited = isLimited or ailment.value > maximum
		local value = m_min(ailment.value, maximum)
		rate = rate + ailment.rate
		total = total + ailment.rate * value
		if ailment.rate > 0 then
			t_insert(lines, s_format(ailment.line, ailment.rate, value))
			t_insert(lines, ailment.note)
		end
	end
	if isLimited then
		t_insert(lines, s_format("^8(each capped at %.2f base Energy, as no more can be stored)", maximum))
	end
	if rate > 0 then
		return total / rate, rate, lines
	end
end

-- The skill that makes the meta gem trigger most often. Energy over the maximum is discarded, so more Energy per second is not always better.
local function getFromSkills(calcs, env, energy)
	local best
	for _, skill in ipairs(env.player.activeSkillList) do
		local results = sources.isHitting(env, skill, energy.metaGem) and sources.getResults(calcs, env, skill)
		if results then
			local used = results.ActiveSkill
			local sourceMult = used.skillModList:More(used.skillCfg, "EnergyGeneratedFromSkill")
			local mult = sourceMult * energy.mult
			-- An Invocation can't gain more from one event than it can store
			local maximum = energy.capacity and mult > 0 and energy.capacity / mult or m_huge
			local value, rate, lines = measures[energy.metaGem.gain](env, energy, results, maximum)
			if value then
				local rounded = roundEnergy(value, mult)
				local triggerRate = rounded > 0 and rate / m_ceil(energy.needed / rounded - 1e-9) or 0
				-- A skill that never triggers, such as one that can't Critically Hit, is still better than none
				if not best or triggerRate > best.triggerRate then
					best = { value = value, rate = rate, triggerRate = triggerRate, lines = lines, source = skill, sourceMult = sourceMult }
				end
			end
		end
	end
	return best
end

---@return { value: number, rate: number, lines: string[]?, source: ActiveSkill?, sourceMult: number? }? gain Energy for each event, and events per second
local gains = { hits = getFromSkills, ailments = getFromSkills }

function gains.blocks(calcs, env, energy, actor)
	local output = actor.output
	local time = output.enemySkillTime or 0
	local category = env.configInput.enemyDamageType or "Average"
	local chance, kinds = 0, 0
	for _, hit in ipairs(rules.enemyHits) do
		if hit.name == category or category == "Average" and hit.isInAverage then
			-- Hits that are evaded or dodged can't be blocked
			local hitChance = (1 - (output[hit.evade] or 0) / 100) * (1 - (output[hit.dodge] or 0) / 100)
			chance = chance + hitChance * (output[hit.block] or 0) / 100
			kinds = kinds + 1
		end
	end
	return { rate = time > 0 and kinds > 0 and chance / kinds / time or 0 }
end

-- Assumes that you roll all the time. Every whole metre gives Energy, and the rest of a roll after a trigger counts for the next one.
-- Distance grows with the square root of movement speed, and time shrinks with the one of movement and roll speed.
function gains.dodgeRolls(calcs, env, energy, actor)
	local cfg = { skillCond = { DodgeRolledRecently = true } }
	local movementSpeed = actor.output.MovementSpeedMod or 1
	local rollSpeed = calcLib.mod(env.modDB, cfg, "DodgeRollSpeed") * movementSpeed
	if env.modDB:Flag(nil, "Condition:CannotDodgeRoll") or rollSpeed <= 0 then
		return { rate = 0 }
	end
	-- Distance is rounded down to 0.1 metres
	local distance = m_floor(calcLib.val(env.modDB, "DodgeRollDistance", cfg) * m_sqrt(movementSpeed) * 10 + 1e-9) / 10
	local metres = m_floor(distance + 1e-9)
	local actionSpeed = actor.output.ActionSpeedMod or 1
	local time = calcLib.val(env.modDB, "DodgeRollTime", cfg) / m_sqrt(rollSpeed) / actionSpeed
	return {
		rate = metres * (1 / time),
		lines = {
			s_format("^8(%d whole metres of a %.2fm roll, %.2f rolls per second)", metres, distance, 1 / time),
			s_format("^8(%.3fs roll time, 1s / sqrt(%.2f roll speed x movement speed) / %.2f action speed)", time, rollSpeed, actionSpeed),
		},
	}
end

function gains.charms(calcs, env)
	return { rate = env.modDB:Sum("BASE", nil, "Multiplier:CharmChargesUsedPerSecond") }
end

-- What the skill needs to know about its trigger
local function setTriggered(env, actor, energy)
	local skill, source = actor.mainSkill, energy.gain.source
	skill.skillData.triggered = true
	skill.skillData.triggerRate = actor.output.SkillTriggerRate
	if source then
		skill.skillData.triggerSourceUUID = cacheSkillUUID(source, env)
		skill.infoMessage = energy.name .. "'s Trigger: " .. source.activeEffect.grantedEffect.name
	else
		skill.infoMessage = energy.name .. " Trigger"
	end
	skill.infoTrigger = energy.name
	sources.addGrantedMods(skill, energy.metaSkill)
end

function steps.energyGained(env, actor, context)
	local energy = context.energy
	if not energy then
		return
	end
	local skill, metaSkill = actor.mainSkill, energy.metaSkill
	energy.mult = calcLib.mod(metaSkill.skillModList, metaSkill.skillCfg, "EnergyGenerated")
	local event = energy.metaGem.event
	local gain = gains[energy.metaGem.gain](context.calcs, env, energy, actor)
	if not gain then
		sources.assumeSelfCast(skill, s_format("No %s Triggering Skill Found", energy.name))
		context.energy = nil
		return
	end
	gain.value = gain.value or metaSkill.skillData[energy.metaGem.amount]
	gain.sourceMult = gain.sourceMult or 1
	gain.perEvent = roundEnergy(gain.value, gain.sourceMult * energy.mult)
	energy.gain = gain
	if gain.perEvent * gain.rate > 0 then
		return
	elseif not gain.source then
		sources.assumeSelfCast(skill, s_format("%s gains no Energy from %ss", energy.name, event))
	else
		actor.output.SkillTriggerRate = 0
		setTriggered(env, actor, energy)
		if actor.breakdown then
			actor.breakdown.SkillTriggerRate = { s_format("%s gains no Energy from %ss with %s", energy.name, event, gain.source.activeEffect.grantedEffect.name) }
		end
	end
	context.energy = nil
end

-- How likely each amount of Energy is saved. Every triggered skill separately can refund half of what it spent, and use only half of its
-- cost for Invocations.
---@return table<number, number> chances By amount
local function getSavedEnergy(skills, refundChance, halfChance)
	local chances = { [0] = 1 }
	if refundChance <= 0 and halfChance <= 0 then
		return chances
	end
	for _, skill in ipairs(skills) do
		local cost = getCost(skill)
		local outcomes = {
			{ saved = 0, chance = (1 - halfChance) * (1 - refundChance) },
			{ saved = cost / 2, chance = halfChance * (1 - refundChance) + (1 - halfChance) * refundChance },
			{ saved = cost * 3 / 4, chance = halfChance * refundChance },
		}
		local combined = { }
		for amount, chance in pairs(chances) do
			for _, outcome in ipairs(outcomes) do
				if outcome.chance > 0 then
					combined[amount + outcome.saved] = (combined[amount + outcome.saved] or 0) + chance * outcome.chance
				end
			end
		end
		chances = combined
	end
	return chances
end

local function formatRounding(isRounded)
	return isRounded and ", rounded up to nearest server tick" or ""
end

-- Cooldowns that limit how often a skill is triggered: its own, and that of an Invocation
---@param averageCost number Energy that an Invocation spends each time
---@return number maximum, string[]? lines
local function getMaximumRate(skill, energy, averageCost)
	local maximum, lines = m_huge, nil
	local cooldown, isRounded = calcSkillCooldown(skill.skillModList, skill.skillCfg, skill.skillData)
	if cooldown > 0 then
		maximum = 1 / cooldown
		lines = {
			s_format("1 / %.3fs ^8(cooldown%s)", cooldown, formatRounding(isRounded)),
			s_format("= %.2f ^8per second", maximum),
		}
	end
	if energy.isInvocation then
		local metaSkill = energy.metaSkill
		cooldown, isRounded = calcSkillCooldown(metaSkill.skillModList, metaSkill.skillCfg, metaSkill.skillData)
		-- Each use triggers as often as the stored Energy pays for
		local triggers = m_floor(energy.capacity / averageCost + 1e-9)
		if cooldown > 0 and triggers / cooldown < maximum then
			maximum = triggers / cooldown
			lines = {
				s_format("%d ^8(triggers per use, %.0f stored Energy / %.2f average Energy per trigger)", triggers, energy.capacity, averageCost),
				s_format("/ %.3fs ^8(%s cooldown%s)", cooldown, energy.name, formatRounding(isRounded)),
				s_format("= %.2f ^8per second", maximum),
			}
		end
	end
	return maximum, lines
end

local function describeGain(energy, perSecond)
	local gain, event = energy.gain, energy.metaGem.event
	local lines = { }
	if gain.source then
		local sourceName = gain.source.activeEffect.grantedEffect.name
		t_insert(lines, s_format("%.2f ^8(base Energy per %s from %s)", gain.value, event, sourceName))
		if gain.lines then
			t_insert(lines, s_format("^8(average over %ss inflicted)", event))
		else
			t_insert(lines, s_format("^8(Monster Power x unmitigated %s damage / enemy Ailment Threshold, up to Monster Power)", event))
		end
	else
		t_insert(lines, s_format("%.2f ^8(base Energy per %s)", gain.value, event))
	end
	for _, line in ipairs(gain.lines or { }) do
		t_insert(lines, line)
	end
	if gain.sourceMult ~= 1 then
		t_insert(lines, s_format("x %.2f ^8(Energy generated by %s)", gain.sourceMult, gain.source.activeEffect.grantedEffect.name))
	end
	if energy.mult ~= 1 then
		t_insert(lines, s_format("x %.2f ^8(increased Energy gained)", energy.mult))
	end
	if gain.sourceMult ~= 1 or energy.mult ~= 1 then
		t_insert(lines, s_format("= %.2f ^8(Energy per %s, rounded down to 0.01)", gain.perEvent, event))
	end
	t_insert(lines, s_format("x %.2f ^8(%ss per second)", gain.rate, event))
	t_insert(lines, s_format("= %.2f ^8(Energy per second)", perSecond))
	-- These modifiers are on the meta gem, and the Calcs tab shows those of the triggered skill
	lines.modList = energy.metaSkill.skillModList:Tabulate(nil, energy.metaSkill.skillCfg, "EnergyGenerated")
	return lines
end

function steps.energyRate(env, actor, context)
	local energy = context.energy
	if not energy then
		return
	end
	local output, breakdown = actor.output, actor.breakdown
	local skill, metaSkill, gain = actor.mainSkill, energy.metaSkill, energy.gain
	local function getChance(name)
		return m_min(metaSkill.skillModList:Sum("BASE", metaSkill.skillCfg, name), 100) / 100
	end
	local refundChance, halfChance = getChance("EnergyRefundChance"), getChance("EnergyConsumeHalfChance")
	-- Without keeping what is left, it takes a whole number of events each time
	local events, averageCost = 0, 0
	for saved, chance in pairs(getSavedEnergy(energy.skills, refundChance, halfChance)) do
		local needed = (energy.needed - saved) / gain.perEvent
		events = events + chance * (energy.isInvocation and needed or m_ceil(needed - 1e-9))
		averageCost = averageCost + chance * (energy.needed - saved)
	end
	local maximumRate, maximumLines = getMaximumRate(skill, energy, averageCost)
	output.EnergyPerSecond = gain.perEvent * gain.rate
	output.MaxEnergy = energy.needed
	output.TriggerRateCap = maximumLines and maximumRate
	output.SkillTriggerRate = m_min(gain.rate / events, maximumRate)
	setTriggered(env, actor, energy)
	if not breakdown then
		return
	end

	local event, neededLabel = energy.metaGem.event, energy.isInvocation and "Energy per trigger" or "maximum Energy"
	t_insert(energy.neededLines, s_format("= %.0f ^8(%s)", energy.needed, neededLabel))
	if energy.isInvocation then
		t_insert(energy.neededLines, s_format("^8(%s can store up to %.0f Energy)", energy.name, energy.capacity))
	end
	breakdown.MaxEnergy = energy.neededLines
	breakdown.TriggerRateCap = maximumLines
	breakdown.EnergyPerSecond = describeGain(energy, output.EnergyPerSecond)

	local lines = { s_format("%.2f ^8(%ss per second)", gain.rate, event) }
	breakdown.SkillTriggerRate = lines
	if refundChance > 0 or halfChance > 0 then
		local chances = { }
		if halfChance > 0 then
			t_insert(chances, s_format("%d%% chance per skill to consume half its cost", halfChance * 100))
		end
		if refundChance > 0 then
			t_insert(chances, s_format("%d%% chance per skill to refund half of the Energy spent", refundChance * 100))
		end
		t_insert(lines, s_format("/ %.2f ^8(average %ss to reach %.0f %s, %s)", events, event, energy.needed, neededLabel, table.concat(chances, ", ")))
	elseif energy.isInvocation then
		t_insert(lines, s_format("/ %.2f ^8(%ss to reach %.0f %s, keeping unspent Energy)", events, event, energy.needed, neededLabel))
	else
		t_insert(lines, s_format("/ %d ^8(%ss to reach %.0f %s)", events, event, energy.needed, neededLabel))
	end
	t_insert(lines, s_format("= %.2f ^8per second", gain.rate / events))
	if output.SkillTriggerRate < gain.rate / events then
		t_insert(lines, s_format("capped at %.2f ^8(trigger rate cap)", maximumRate))
	end
end

return steps
