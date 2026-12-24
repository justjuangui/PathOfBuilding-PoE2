-- Path of Building
--
-- Module: Offence Totals
-- Cost per second, damage to yourself, parry, and the DPS of everything together.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- How often the skill is paid for
---@return number speed, string label
local function getPaidSpeed(env, actor, skill, flags)
	local modList, output, repeats = skill.skillModList, actor.output, actor.output.Repeats or 1
	local cooldown = output.Cooldown
	-- With a cooldown but no speed, it is used as soon as it is ready
	local function getUseSpeed(speed)
		return (speed <= 0 and cooldown and cooldown > 0 and 1 / cooldown or speed) / repeats
	end
	if flags.trap or flags.mine then
		local trapCooldown = output.TrapCooldown or cooldown
		return trapCooldown and trapCooldown > 0 and 1 / trapCooldown or output.TrapThrowingSpeed or output.MineLayingSpeed, flags.trap and "trap throwing" or "mine laying"
	elseif flags.totem then
		return getUseSpeed(output.TotemPlacementSpeed), "totem placement"
	elseif modList:Flag(nil, "HasSeals") and modList:Flag(nil, "DamageSeal") and modList:Flag(nil, "UseMaxUnleash") then
		-- CalcOffence uses the time of a use as if it was a speed
		return env.player.mainSkill.skillData.hitTimeOverride / repeats, "full unleash"
	elseif output.EffectiveReloadTime then
		-- Crossbows only cost something to load
		return output.EffectiveBoltCount and 1 / (output.TotalFiringTime + output.EffectiveReloadTime) or 0, "effective reload"
	end
	return getUseSpeed(output.Speed), skill.skillData.triggered and "trigger" or flags.attack and "attack" or "cast"
end

steps.costPerSecond = createStep(function(env, actor, skill, flags, context)
	local output, breakdown = actor.output, actor.breakdown
	local protects = env.modDB:Flag(nil, "EnergyShieldProtectsMana")
	for _, name in ipairs(context.costs.order) do
		-- Costs that are paid all the time are shown already
		local isShown = output[name .. "PerSecondHasCost"] and not protects
		if context.costs[name].upfront and output[name .. "HasCost"] and output[name .. "Cost"] > 0 and not isShown and (output.Speed > 0 or output.Cooldown) then
			local speed, label = getPaidSpeed(env, actor, skill, flags)
			local paid = (protects and name == "Mana" and "ES" or name) .. "PerSecond"
			output[paid .. "HasCost"] = true
			output[paid .. "Cost"] = (output[paid .. "Cost"] or 0) + output[name .. "Cost"] * speed
			if breakdown then
				local lines = copyTable(breakdown[name .. "Cost"])
				lines[#lines] = s_format("x %.2f ^8(" .. label .. " speed)", speed)
				t_insert(lines, s_format("= %.2f per second", output[paid .. "Cost"]))
				breakdown[paid .. "Cost"] = lines
			end
		end
	end
end)

-- What makes using a skill damage you. Each returns the damage before it is taken, or nothing, with what the breakdown shows.
---@type (fun(skill: ActiveSkill, output: Output): table?)[]
local selfHits = {
	-- Heartbound Loop. Two rings are expected to deal the same type of damage.
	function(skill, output)
		local damage, damageType
		if skill.activeEffect.grantedEffect.name == "Summon Skeletons" then
			for _, value in ipairs(skill.skillModList:List(nil, "HeartboundLoopSelfDamage")) do
				damage = (damage or 0) + value.baseDamage
				damageType = value.damageType:gsub("^%l", string.upper)
			end
		end
		return damage and {
			damage = damage, type = damageType, times = output.SummonedMinionsPerCast,
			line = s_format("Heartbound Loop base damage: %d", damage),
			getTotal = function(taken) return s_format("Total Heartbound Loop damage taken per cast/attack: %.2f * %d ^8(minions per cast)^7 = %.2f", taken, output.SummonedMinionsPerCast, taken * output.SummonedMinionsPerCast) end,
		}
	end,
	-- Trauma
	function(skill)
		if not skill.baseSkillModList:Flag(nil, "HasTrauma") then
			return
		end
		local modList = skill.skillModList
		local stacks, perStack = m_max(modList:Sum("BASE", nil, "Multiplier:TraumaStacks"), 1), modList:Sum("BASE", nil, "TraumaSelfDamageTakenLife")
		local kind = modList:Sum("BASE", skill.skillCfg, "Multiplier:SustainableTraumaStacks") == stacks and "sustainable" or "current"
		return {
			damage = perStack * stacks, type = "Physical",
			line = s_format("%d ^8(base Physical damage)^7 * %.2f ^8(%s trauma)^7 = %.2f Physical damage", perStack, stacks, kind, perStack * stacks),
			getTotal = function(taken) return s_format("Total Trauma damage taken per cast/attack: %.2f ", taken) end,
		}
	end,
	-- Sacrificial Flame
	function(skill)
		local perFlame = skill.skillData.fireDamagePerFlame
		local flames = m_max(skill.skillModList:Sum("BASE", nil, "Multiplier:SacrificialFlame"), 1)
		return perFlame and {
			damage = perFlame * flames, type = "Fire",
			line = s_format("%d ^8(base Fire damage)^7 * %d ^8(Sacrificial Flames)^7 = %d Fire damage", perFlame, flames, perFlame * flames),
			getTotal = function(taken) return s_format("Total Sacrificial Flame damage taken per use: %.2f", taken) end,
		}
	end,
}

steps.selfDamage = createStep(function(env, actor, skill, flags, context)
	local output, breakdown = actor.output, actor.breakdown
	local all
	for _, getSelfHit in ipairs(selfHits) do
		local hit = getSelfHit(skill, output)
		if hit then
			local lines, taken = context.calcs.applyDmgTakenConversion(skill, output, breakdown, hit.type, hit.damage)
			output.SelfHitDamage = (output.SelfHitDamage or 0) + taken * (hit.times or 1)
			if breakdown then
				all = all or { }
				if all[1] then
					t_insert(all, "")
				end
				t_insert(all, hit.line)
				t_insert(all, "")
				for _, line in ipairs(lines) do
					t_insert(all, line)
				end
				t_insert(all, hit.getTotal(taken))
				breakdown.SelfHitDamage = all
			end
		end
	end
end)

-- The skill together with its ailments
steps.combinedDps = createStep(function(env, actor, skill, flags, context)
	local output, isAverage = actor.output, skill.skillData.showAverage
	local base = output[isAverage and "AverageDamage" or "TotalDPS"]
	output.CombinedDPS = base
	output.CombinedAvg = base
	if flags.dot then
		output.WithDotDPS = base + (output.TotalDot or 0)
	end
	for _, ailment in ipairs({ "Bleed", "Poison", "Ignite" }) do
		local with, canStack = "With" .. ailment .. "DPS", flags[ailment:lower() .. "CanStack"]
		if not flags[ailment:lower()] then
			output[with] = base
		elseif isAverage and canStack then
			-- CalcOffence starts from the skill alone again here, so ailments before this one don't count
			output.CombinedAvg = base + output[ailment .. "Damage"]
		elseif isAverage then
			output[with] = base + output[ailment .. "Damage"]
			output.CombinedAvg = output.CombinedAvg + output[ailment .. "Damage"]
		else
			output[with] = base + output[canStack and "Total" .. ailment .. "DPS" or ailment .. "DPS"]
		end
	end
	if flags.monsterExplode then
		output.CombinedAvgToMonsterLife = output.CombinedAvg / context.monsterLife * 100
	end
end)

local function addParryRange(actor, skill, suffix, text, isNewLine)
	local name, base = "ParryRange" .. suffix, skill.skillData["parryRange" .. suffix] or 0
	local mod = calcLib.mod(skill.skillModList, skill.skillCfg, name)
	actor.output[name] = base * mod
	if actor.breakdown and base * mod > 0 then
		actor.breakdown[name] = {
			"Max Parry distance vs. " .. text .. ":" .. (isNewLine and "\n" or ""),
			"",
			s_format("%.1f m ^8(base parry range for " .. text .. ")", base),
			s_format("x %.1f ^8(modifier)", mod),
			s_format("= %.1f m", base * mod),
		}
	end
end

-- Only what is shown for the skill. The enemy gets the debuff before the skills are calculated.
steps.parry = createStep(function(env, actor, skill)
	local modList, cfg, skillData, output, breakdown = skill.skillModList, skill.skillCfg, skill.skillData, actor.output, actor.breakdown
	local magnitude, magnitudeMod = skillData.parryDebuffBaseMagnitude, calcLib.mod(modList, cfg, "ParryDebuffMagnitude")
	if magnitude and magnitudeMod ~= 1 then
		output.ParryDebuffMagnitudeMod = magnitudeMod
		if breakdown then
			breakdown.ParryDebuffMagnitudeMod = {
				"Modifiers to Parry Debuff Magnitude:",
				"",
				s_format("x %.2f ^8(increased magnitude)", 1 + modList:Sum("INC", cfg, "ParryDebuffMagnitude") / 100),
				-- CalcOffence shows 1 too much, and debuff effect that it doesn't use
				s_format("x %.2f ^8(more magnitude)", modList:More(cfg, "ParryDebuffMagnitude") * calcLib.mod(modList, cfg, "DebuffEffect") + 1),
				s_format("= %.2f", magnitudeMod),
				"",
				"Resulting Parry Debuff Magnitude:",
				s_format("%.2f%% more damage taken ^8(base magnitude)", magnitude),
				s_format("x %.2f", magnitudeMod),
				s_format("= %.2f%% more damage taken", magnitude * magnitudeMod),
				"^8Note: Only the highest Parry Debuff magnitude will be counted",
			}
		end
	end
	local duration = skillData.parryDebuffDuration or 0
	if duration > 0 then
		local expiration = 1 / m_max(data.misc.BuffExpirationSlowCap, calcLib.mod(actor.enemy.modDB, cfg, "BuffExpireFaster"))
		local mod = calcLib.mod(modList, cfg, "ParryDebuffDuration")
		output.ParryDebuffDuration = duration * mod * expiration
		if breakdown then
			local lines = { "Duration of parry debuff on enemy:\n", "", s_format("%.2fs ^8(base duration)", duration), s_format("x %.2f ^8(modifier)", mod) }
			if expiration ~= 1 then
				t_insert(lines, s_format("x %.2f ^8(buff expiration multiplier)", expiration))
			end
			t_insert(lines, s_format("= %.2fs", output.ParryDebuffDuration))
			breakdown.ParryDebuffDuration = lines
		end
	end
	if skillData.parryRangeNonProj or skillData.parryRangeProj then
		addParryRange(actor, skill, "NonProj", "non-projectiles")
		addParryRange(actor, skill, "Proj", "projectiles", true)
	end
end)

steps.totalDps = createStep(function(env, actor, skill)
	local output, total = actor.output, 0
	for _, names in ipairs(rules.damageOverTime) do
		total = total + (output[names[1]] or names[2] and output[names[2]] or 0)
	end
	output.TotalDotDPS = m_min(total, data.misc.DotDpsCap)
	if output.TotalDotDPS ~= total then
		output.showTotalDotDPS = true
	end
	local dps = output.CombinedDPS + (skill.skillData.showAverage and 0 or output.TotalDotDPS)
	-- What an enemy doesn't have to lose counts as damage as well
	local cull = m_max(1, output.CullMultiplier)
	output.CullingDPS = dps * (cull - 1)
	output.ReservationDPS = dps * (output.ReservationDpsMultiplier - 1)
	output.CombinedDPS = dps * cull * output.ReservationDpsMultiplier
end)

return steps
