-- Path of Building
--
-- Module: Trigger Events
-- Skills that are triggered when another skill is used or hits.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_ceil = math.ceil
local m_huge = math.huge
local s_format = string.format
local t_insert = table.insert

local sources = LoadModule("Next/Triggers/Sources")

local steps = { }

-- Whether a skill is supported by a gem, such as the support that grants a triggered skill
local function isSupportedBy(skill, srcInstance)
	-- Skills granted by the same gem, including the triggered skill itself
	if skill.activeEffect.srcInstance == srcInstance then
		return false
	end
	for _, effect in ipairs(skill.effectList) do
		if effect.srcInstance == srcInstance then
			return true
		end
	end
	return false
end

-- What happens how often, for skills that are not triggered by the uses or hits of another skill themselves
---@return number rate, string[] lines
local rates = { }

-- Curses are removed when they run out, when others replace them, or when Hexblast detonates them. The configuration says which.
function rates.removedCurses(calcs, env, actor, results)
	local skill, curse = actor.mainSkill, results.ActiveSkill
	local output, castRate = results.Env.player.output, results.Speed
	local curseName = curse.activeEffect.grantedEffect.name
	local rate, lines = castRate, { s_format("%.2f ^8(%s cast rate)", castRate, curseName) }
	if curse.skillData.curseZone then
		return rate, lines
	end
	skill.skillModList:NewMod("ChoosesDoomBlastSource", "FLAG", true, "Config")
	local reason = env.configInput.doomBlastSource or "expiration"
	if reason == "expiration" then
		if 1 / output.Duration < castRate then
			rate, lines = 1 / output.Duration, { s_format("1 / %.2f ^8(%s duration)", output.Duration, curseName) }
		else
			-- It is cast again before it runs out
			reason = "replacement"
		end
	elseif reason == "hexblast" then
		local _, hexblast = sources.findBest(calcs, env, "uses", function(candidate)
			return candidate.activeEffect.grantedEffect.id == "HexblastPlayer" and sources.isUsed(env, candidate, { })
		end)
		if hexblast then
			-- Hexblast can detonate it as soon as it applies, without waiting for the bonus from half of its duration
			local wait = m_max(1 / hexblast.Speed, output.CurseDelay or 0)
			rate = 1 / (1 / castRate + wait)
			lines = { s_format("1 / (%.2f + %.2f) ^8(%s cast time, then Hexblast once the curse applies)", 1 / castRate, wait, curseName) }
		end
	end
	if reason == "replacement" then
		skill.skillModList:NewMod("UsesCurseOverlaps", "FLAG", true, "Config")
		local overlaps = m_max(env.player.modDB:Sum("BASE", nil, "Multiplier:CurseOverlaps"), 1)
		if overlaps > 1 then
			rate = rate * overlaps
			t_insert(lines, s_format("x %d ^8(curse overlaps)", overlaps))
		end
	end
	return rate, lines
end

-- Every area of Cursed Ground spawns frogs
function rates.frogs(calcs, env, actor, results)
	local skill, curse, output = actor.mainSkill, results.ActiveSkill, results.Env.player.output
	local castRate, duration = results.Speed, output.Duration or 0
	local areas = (1 + 2 * (curse.skillData.spellCascadesPerSide or 0)) * (output.Repeats or 1)
	local limit = (curse.skillData.curseZoneLimit or 1) + curse.skillModList:Sum("BASE", curse.skillCfg, "SkillLimit")
	local interval = skill.skillModList:Sum("BASE", skill.skillCfg, "ToadSpawnInterval") / 1000
	return interval > 0 and m_min(castRate * areas * duration, limit) / interval or 0, {
		s_format("min(%.2f x %d x %.2fs, %d) ^8(active Cursed Ground areas: cast rate x areas per cast x duration, limit)", castRate, areas, duration, limit),
		s_format("/ %.2fs ^8(Frog spawn interval)", interval),
	}
end

-- Which skill triggers the main skill, and how often that happens
function steps.source(env, actor, context)
	local events = context.events
	if not events then
		return
	end
	local skill, rule = actor.mainSkill, events.rule
	local isSource = rule.onUse and sources.isUsed or sources.isHitting
	events.name = skill.activeEffect.grantedEffect.name
	events.source, events.results = sources.findBest(context.calcs, env, rule.best, function(candidate)
		return candidate ~= skill and isSource(env, candidate, rule) and (not rule.isSupport or isSupportedBy(candidate, skill.activeEffect.srcInstance))
	end)
	if not events.source then
		sources.assumeSelfCast(skill, s_format("No %s Triggering Skill Found", events.name))
		context.events = nil
		return
	end
	events.sourceName = events.source.activeEffect.grantedEffect.name
	sources.addGrantedMods(skill, events.source)
	skill.skillData.triggered = true
	skill.skillData.triggerOverlapsDuration = rule.overlaps

	local results = events.results
	local lines
	if rule.rate then
		events.rate, lines = rates[rule.rate](context.calcs, env, actor, results)
	else
		-- A use counts once, also when it hits several times
		events.rate = rule.onUse and results.Speed or not rule.onUse and (results.HitSpeed or results.Speed)
		lines = { s_format("%.2f ^8(%s %s)", events.rate, events.sourceName, events.source.skillTypes[SkillType.Spell] and "cast rate" or "attack rate") }
	end
	actor.output.EffectiveSourceRate = events.rate
	if actor.breakdown then
		if rule.isOnKill then
			t_insert(lines, 1, rule.onUse and "Assuming every use kills" or "Assuming every attack kills")
		end
		t_insert(lines, s_format("= %.2f ^8(Effective source rate)", events.rate))
		actor.breakdown.EffectiveSourceRate = lines
	end
end

local function describeCooldown(actor, events, cooldown)
	local skill = actor.mainSkill
	local modList, cfg = skill.skillModList, skill.skillCfg
	local base, override = skill.skillData.cooldown, modList:Override(cfg, "CooldownRecovery")
	local recovery = calcLib.mod(modList, cfg, "CooldownRecovery")
	local added = modList:Sum("BASE", cfg, "CooldownRecovery")
	local temporalis = base and modList:Sum("BASE", cfg, "CooldownRecoveryFromTemporalis") or 0
	local withoutBase = events.name .. " has no base cooldown or cooldown override"
	local lines = { }
	if override then
		t_insert(lines, s_format("%.2f ^8(hard override of cooldown of %s)", override, events.name))
	elseif cooldown.exact == 0 then
		t_insert(lines, withoutBase)
	else
		t_insert(lines, base and s_format("%.2f ^8(base cooldown of triggered skill)", base) or withoutBase)
		if added ~= 0 then
			t_insert(lines, s_format("+ %.2f ^8(flat added cooldown)", added))
		end
		if temporalis ~= 0 then
			t_insert(lines, s_format("+ %.2f ^8(seconds to cooldown, minimum 0.1s)", temporalis))
		end
		t_insert(lines, s_format("/ %.2f ^8(increased/reduced cooldown recovery)", recovery))
		t_insert(lines, s_format("= %.4f ^8(final cooldown of triggered skill)", cooldown.exact))
	end
	t_insert(lines, "")
	if cooldown.isRounded and cooldown.exact ~= 0 then
		t_insert(lines, s_format("%.3f ^8(adjusted for server tick rate)", cooldown.value))
		if not override then
			-- How much more recovery makes it one server tick shorter
			local unmodified = (base or 0) + added + temporalis
			local excess = cooldown.exact - (cooldown.value - data.misc.ServerTickTime)
			if excess < unmodified then
				local needed = unmodified / (unmodified - excess - (unmodified - cooldown.exact))
				t_insert(lines, s_format("^8(extra ICDR of %d%% would reach next breakpoint)", m_ceil((needed - 1) * 100) - (recovery - 1) * 100))
			end
		end
		t_insert(lines, "")
	end
	if not base and not override then
		t_insert(lines, "Assuming cast on every kill/attack/hit")
		return lines
	end
	t_insert(lines, "Trigger rate:")
	if cooldown.keepChance > 0 then
		t_insert(lines, s_format("1 / (%.3f * %.2f) ^8(%d%% chance to not consume cooldown)", cooldown.value, 1 - cooldown.keepChance, cooldown.keepChance * 100))
	else
		t_insert(lines, s_format("1 / %.3f", cooldown.value))
	end
	t_insert(lines, s_format("= %.2f ^8per second", actor.output.TriggerRateCap))
	return lines
end

-- The cooldown of the triggered skill limits how often it can be triggered
function steps.cooldown(env, actor, context)
	local events = context.events
	if not events then
		return
	end
	local skill, output = actor.mainSkill, actor.output
	local rounded, isRounded, _, keepChance, exact = calcSkillCooldown(skill.skillModList, skill.skillCfg, skill.skillData)
	-- Skills that can store more than one use are not rounded to server ticks
	skill.skillData.ignoresTickRate = skill.skillData.ignoresTickRate or not isRounded
	isRounded = not skill.skillData.ignoresTickRate
	events.cooldown = {
		value = isRounded and rounded or exact,
		exact = exact,
		isRounded = isRounded,
		-- Chance to not start the cooldown, which only counts when cooldowns are averaged
		keepChance = env.configInput.cooldownMode == "AVERAGE" and keepChance or 0,
	}
	output.TriggerRateCap = events.cooldown.value ~= 0 and 1 / (events.cooldown.value * (1 - events.cooldown.keepChance)) or m_huge
	if actor.breakdown then
		actor.breakdown.TriggerRateCap = describeCooldown(actor, events, events.cooldown)
	end
end

-- How likely a use or hit of the other skill is to trigger this one, in percent
---@return number chance, string[] lines
local function getTriggerChance(env, skill, events)
	local rule, source, results = events.rule, events.source, events.results
	local total, lines = 100, { }
	local function apply(chance, label)
		if chance ~= 100 then
			total = total * chance / 100
			t_insert(lines, s_format("x %.2f%% ^8(%s)", chance, label))
		end
	end
	local srcInstance = skill.activeEffect.srcInstance
	local chance = srcInstance and srcInstance.triggerChance
	if rule.hasChance then
		chance = skill.skillModList:Sum("BASE", skill.skillCfg, "TriggerChance")
	end
	local onCrit = skill.skillData.triggerOnCrit or skill.skillModList:Flag(skill.skillCfg, "TriggerOnCrit")
	local canMiss = source.skillTypes[SkillType.Melee] or source.skillTypes[SkillType.Attack]
	if (canMiss or onCrit) and not rule.onUse then
		-- The chance to crit already includes the chance to hit
		local stat, label = onCrit and "CritChance" or "HitChance", onCrit and "crit chance" or "hit chance"
		if onCrit then
			chance = chance or skill.skillData.chanceToTriggerOnCrit or results.Env.player.mainSkill.skillData.chanceToTriggerOnCrit
		end
		local hitChance = results[stat] or 0
		if hitChance ~= 100 and env.player.weaponData1.type and env.player.weaponData2.type and source.skillData.doubleHitsWhenDualWielding then
			-- Both weapons hit at the same time, and each one rolls for itself
			local output = results.Env.player.output
			hitChance = 100 - (100 - output.MainHand[stat]) * (100 - output.OffHand[stat]) / 100
			label = "effective " .. label .. " for skills that hit with both weapons"
		end
		apply(hitChance, events.sourceName .. " " .. label)
	end
	apply(chance or 100, "chance to trigger")
	return total, lines
end

-- Triggers per second when anything that happens during the cooldown is wasted. The cooldown then takes a whole number of events, and after
-- it the chance to trigger adds the average wait for the first success.
local function getRateWithCooldown(rate, cooldown, chance)
	local interval = 1 / rate
	local eventsPerCooldown = m_max(m_ceil(cooldown.value / interval - 1e-9), 1)
	return 1 / ((eventsPerCooldown - 1) * interval * (1 - cooldown.keepChance) + interval / chance * 100)
end

local function setRate(env, actor, events)
	local output, skill, cooldown = actor.output, actor.mainSkill, events.cooldown
	if events.rate == 0 then
		output.SkillTriggerRate = 0
		return { "The trigger needs to be triggered for any skill to be triggered." }
	end
	local chance, chanceLines = getTriggerChance(env, skill, events)
	local lines
	if chance <= 0 then
		output.SkillTriggerRate = 0
		lines = chanceLines
		t_insert(lines, 1, "100% ^8(Base chance)")
		t_insert(lines, "= 0% ^8(Effective chance to trigger)")
	elseif not cooldown.isRounded then
		-- Stored uses even out the cooldown
		output.SkillTriggerRate = m_min(output.TriggerRateCap, events.rate * chance / 100)
		lines = { s_format("min(%.2f, %.2f * %.2f%%)", output.TriggerRateCap, events.rate, chance) }
	else
		output.SkillTriggerRate = getRateWithCooldown(events.rate, cooldown, chance)
		lines = { }
		if chance ~= 100 then
			lines = chanceLines
			t_insert(lines, 1, "100% ^8(Base chance)")
			t_insert(lines, s_format("= %.2f%% ^8(Effective chance to trigger)", chance))
			t_insert(lines, "")
		end
		t_insert(lines, s_format("%.2f ^8(Effective source rate)", events.rate))
		t_insert(lines, s_format("/ %.2f ^8(Estimated impact of cooldown alignment and trigger chance)", m_max(events.rate / output.SkillTriggerRate, 1)))
		t_insert(lines, s_format("= %.2f ^8per second", output.SkillTriggerRate))
	end

	-- Some skills choose one of several effects each time, with a chance that depends on attributes
	local effect = skill.activeEffect
	local statSet = events.rule.shares and (env.mode == "CALCS" and effect.statSetCalcs or effect.statSet).statSet
	local attribute = statSet and events.rule.shares[statSet.label]
	if attribute then
		local total = (output.Str or 0) + (output.Dex or 0) + (output.Int or 0)
		local share = total > 0 and (output[attribute] or 0) / total or 1 / 3
		if share ~= 1 then
			output.SkillTriggerRate = output.SkillTriggerRate * share
			t_insert(lines, s_format("x %.2f%% ^8(%s chance, %s / total attributes)", share * 100, statSet.label, attribute))
			t_insert(lines, s_format("= %.2f ^8per second", output.SkillTriggerRate))
		end
	end
	return lines
end

function steps.rate(env, actor, context)
	local events = context.events
	if not events then
		return
	end
	local skill, output = actor.mainSkill, actor.output
	local lines = setRate(env, actor, events)
	if actor.breakdown then
		actor.breakdown.SkillTriggerRate = lines
	end
	output.Speed = output.SkillTriggerRate
	skill.skillData.triggerRate = output.SkillTriggerRate
	skill.skillData.triggerSourceUUID = cacheSkillUUID(events.source, env)
	skill.infoMessage = events.name .. "'s Trigger: " .. events.sourceName
	skill.infoTrigger = events.name
end

return steps
