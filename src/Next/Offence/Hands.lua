-- Path of Building
--
-- Module: Offence Hands
-- Attacks are calculated once for each weapon that attacks, and everything else once. This also combines the results of both weapons.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- The weapon for one hand, with what the skill changes about it
local function getWeapon(env, actor, skill, flags, hand)
	local skillData = skill.skillData
	-- Some skills always count as unarmed
	local source = copyTable(flags.unarmed and data.unarmedWeaponData[env.classId] or actor["weaponData" .. hand])
	local weaponTypes = skill.activeEffect.grantedEffect.weaponTypes
	if hand == 1 and source.FacebreakerItemDamage and weaponTypes and weaponTypes["One Hand Mace"] then
		for _, damageType in ipairs(rules.damageTypes) do
			source[damageType .. "Min"] = source["Facebreaker" .. damageType .. "Min"] or 0
			source[damageType .. "Max"] = source["Facebreaker" .. damageType .. "Max"] or 0
		end
	end
	local critChance = skill.skillModList:Override(skill.skillCfg, "WeaponBaseCritChance")
	if critChance and source.type and source.type ~= "None" then
		source.CritChance = critChance
	end
	source.CritChance = skillData.CritChance or source.CritChance
	if hand == 2 then
		for _, damageType in ipairs({ "Physical", "Fire", "Cold" }) do
			local minimum, maximum = skillData["setOffHand" .. damageType .. "Min"], skillData["setOffHand" .. damageType .. "Max"]
			if minimum and maximum then
				source[damageType .. "Min"], source[damageType .. "Max"] = minimum, maximum
			end
		end
		source.AttackRate = skillData.attackTime and 1000 / skillData.attackTime or source.AttackRate
	end
	return source
end

-- "OR" takes the one that there is. "CRIT" is for the chance of either one when both hit together
local modes = { }
local function either(main, off)
	return main or off
end
function modes.AVERAGE(main, off)
	return ((main or 0) + (off or 0)) / 2
end
function modes.CRIT(main, off, isTogether)
	main, off = main or 0, off or 0
	return isTogether and main + off - main * off / 100 or not isTogether and (main + off) / 2
end
function modes.HARMONICMEAN(main, off)
	return (main == 0 or off == 0) and 0 or 2 / (1 / main + 1 / off)
end
function modes.DPS(main, off, isTogether)
	return ((main or 0) + (off or 0)) / (isTogether and 1 or 2)
end

-- An average of what each hand contributes
---@param weight string Output with how likely a hit is to do this
local function combineByChance(output, breakdown, stat, weight)
	local main, off = output.MainHand, output.OffHand
	if not main[stat] or not off[stat] then
		output[stat] = main[stat] or off[stat]
		return
	end
	local mainChance, offChance = main[weight] * main.HitChance, off[weight] * off.HitChance
	local mainPart, offPart = mainChance / (mainChance + offChance), offChance / (mainChance + offChance)
	output[stat] = main[stat] * mainPart + off[stat] * offPart
	if breakdown then
		breakdown[stat] = breakdown[stat] or { }
		local lines = breakdown[stat]
		for _, hand in ipairs({ { "Main Hand", main[stat], mainPart }, { "Off Hand", off[stat], offPart } }) do
			t_insert(lines, "Contribution from " .. hand[1] .. ":")
			t_insert(lines, s_format("%.1f", hand[2]))
			t_insert(lines, s_format("x %.3f ^8(portion of instances created by " .. hand[1]:lower() .. ")", hand[3]))
			t_insert(lines, s_format("= %.1f", hand[2] * hand[3]))
		end
		t_insert(lines, "Total:")
		t_insert(lines, s_format("%.1f + %.1f", main[stat] * mainPart, off[stat] * offPart))
		t_insert(lines, s_format("= %.1f", output[stat]))
	end
end

-- For ailments of which only the strongest count: the stronger hand first, up to the limit of stacks
---@param stacks string Output with the number of stacks. The limit has "Max" after it
local function combineStacks(output, breakdown, stat, stacks)
	local main, off = output.MainHand[stat], output.OffHand[stat]
	local lines
	if breakdown then
		breakdown[stat] = breakdown[stat] or { }
		lines = breakdown[stat]
	end
	if not main or not off then
		output[stat] = main or off
		if lines then
			t_insert(lines, "All ailment stacks comes from " .. (main and "Main Hand" or "Off Hand"))
		end
		return
	end
	local part = m_min(1, (output[stacks] or 1) / (output[stacks .. "Max"] or 1))
	local strong, weak = m_max(main, off) * part, m_min(main, off) * (1 - part)
	output[stat] = strong + weak
	if lines then
		t_insert(lines, "")
		t_insert(lines, s_format("%.2f%% of ailment stacks use maximum damage", part * 100))
		t_insert(lines, "Max Damage comes from " .. (main >= off and "Main Hand" or "Off Hand"))
		t_insert(lines, s_format("= %.1f", strong))
		if part < 1 then
			t_insert(lines, s_format("%.2f%% of ailment stacks use non-maximum damage", (1 - part) * 100))
			t_insert(lines, s_format("= %.1f", weak))
		end
		t_insert(lines, "")
		t_insert(lines, "Total:")
		if part < 1 then
			t_insert(lines, s_format("%.1f + %.1f", strong, weak))
		end
		t_insert(lines, s_format("= %.1f", output[stat]))
	end
end

---@return fun(stat: string, mode: string, weight: string?) combine Sets an output from those of both hands
local function createCombine(actor, skill, flags)
	local output, breakdown = actor.output, actor.breakdown
	return function(stat, mode, weight)
		if mode == "CHANCE" and flags.bothWeaponAttack then
			combineByChance(output, breakdown, stat, weight)
		elseif mode == "CHANCE_AILMENT" and flags.bothWeaponAttack then
			combineStacks(output, breakdown, stat, weight)
		else
			local combine = flags.bothWeaponAttack and modes[mode] or either
			output[stat] = combine(output.MainHand[stat], output.OffHand[stat], skill.skillData.combinesHitsWhenDualWielding)
		end
	end
end

steps.passes = createStep(function(env, actor, skill, flags, context)
	local output, breakdown = actor.output, actor.breakdown
	context.passList = { }
	context.combineStat = createCombine(actor, skill, flags)
	if not context.isAttack then
		t_insert(context.passList, { label = "Skill", source = skill.skillData, cfg = skill.skillCfg, output = output, breakdown = breakdown })
		return
	end
	output.MainHand = { }
	output.OffHand = { }
	output.PreciseTechnique = env.keystonesAdded["Precise Technique"]
	for hand, name in ipairs({ "MainHand", "OffHand" }) do
		if flags["weapon" .. hand .. "Attack"] then
			local cfg = skill["weapon" .. hand .. "Cfg"]
			cfg.skillStats = output[name]
			if breakdown then
				breakdown[name] = LoadModule(context.calcs.breakdownModule)(skill.skillModList, output[name])
			end
			t_insert(context.passList, {
				label = hand == 1 and "Main Hand" or "Off Hand",
				source = getWeapon(env, actor, skill, flags, hand),
				cfg = cfg,
				output = output[name],
				breakdown = breakdown and breakdown[name],
			})
		end
	end
end)

return steps
