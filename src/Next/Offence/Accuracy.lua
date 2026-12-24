-- Path of Building
--
-- Module: Offence Accuracy
-- How likely a skill is to hit, for each weapon.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local s_format = string.format
local t_insert = table.insert

local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- Distances that the breakdown always lists, in metres
local listedDistances = { 2, 5, 9 }

-- Accuracy goes down with the distance to the enemy
---@return fun(distance: number): number getPenalty By distance in metres
local function createPenalty(skill, cfg)
	local first, last = data.misc.AccuracyFalloffStart, data.misc.AccuracyFalloffEnd
	local maximum = m_floor(data.misc.MaxAccuracyRangePenalty * calcLib.mod(skill.skillModList, cfg, "AccuracyPenalty")) / 100
	return function(distance)
		return 1 - (m_max(m_min(distance * 10, last), first) - first) / (last - first) * maximum
	end
end

local function getAccuracy(skill, cfg, ...)
	local modList = skill.skillModList
	local base, inc, more = modList:Sum("BASE", cfg, ...), 1 + modList:Sum("INC", cfg, ...) / 100, modList:More(cfg, ...)
	return { base = base, inc = inc, more = more, total = m_max(0, m_floor(base * inc * more)) }
end

local function describeAccuracy(pass, accuracy, versusEnemy, penalty, effective)
	local lines = { }
	pass.breakdown.Accuracy = lines
	pass.breakdown.multiChain(lines, {
		base = { "%g ^8(base)", accuracy.base },
		{ "%.2f ^8(increased/reduced)", accuracy.inc },
		{ "%.2f ^8(more/less)", accuracy.more },
		total = s_format("= %g", accuracy.total),
	})
	if accuracy.total ~= effective then
		t_insert(lines, "")
		pass.breakdown.multiChain(lines, {
			label = "Effective Accuracy vs Enemy",
			base = { "%g ^8(base)", versusEnemy.base },
			{ "%.2f ^8(distance penalty)", penalty },
			{ "%.2f ^8(increased/reduced)", versusEnemy.inc },
			{ "%.2f ^8(more/less)", versusEnemy.more },
			total = s_format("= %g", effective),
		})
	end
end

-- Spaces that line up numbers with fewer digits
local distanceSpaces = { "     ", "   ", "  ", "" }
local chanceSpaces = { "    ", "  ", "" }

-- Hit chance at several distances
---@param getChance fun(distance: number): number, number? The chance up to 100%, and without that limit when it can be higher
local function describeHitChance(env, pass, evasion, distance, getChance, canExceed)
	local lines = {
		"Enemy level: " .. env.enemyLevel .. (env.configInput.enemyLevel and " ^8(overridden from the Configuration tab" or " ^8(can be overridden in the Configuration tab)"),
		"Enemy evasion: " .. evasion,
		"",
		"Approximate hit chance at:",
	}
	pass.breakdown.AccuracyHitChance = lines
	local distances = { distance }
	for _, listed in ipairs(listedDistances) do
		if listed ~= distance then
			t_insert(distances, listed)
		end
	end
	table.sort(distances)
	for _, at in ipairs(distances) do
		local chance, uncapped = getChance(at)
		local excess = uncapped and uncapped > 100 and uncapped - chance
		t_insert(lines, (distanceSpaces[#tostring(at)] or "") .. at .. "m: " .. (chanceSpaces[#tostring(chance)] or "") .. chance .. "%"
			.. (excess and " ^8(+" .. (chanceSpaces[#tostring(excess) + 1] or "") .. excess .. "%)" or "") .. (at == distance and " ^8(current config)" or ""))
	end
	if canExceed then
		t_insert(lines, "")
		t_insert(lines, "^8Note: Your hit chance can exceed 100%.\nExcess values are shown as (+x%)")
		t_insert(lines, "")
	end
end

local function setHitChance(env, actor, skill, flags, context, pass, versusEnemy, effective, getPenalty)
	local modList, cfg, output = skill.skillModList, pass.cfg, pass.output
	local enemyDB, calcs = actor.enemy.modDB, context.calcs
	if not context.isAttack or flags.fakeHit then
		output.AccuracyHitChance = 100
		return
	end
	local evasion = m_max(round(calcLib.val(enemyDB, "Evasion")), 0)
	local chanceMod = calcLib.mod(modList, cfg, "HitChance")
	local cannotMiss = modList:Flag(cfg, "CannotBeEvaded") or skill.skillData.cannotBeEvaded or env.mode_effective and enemyDB:Flag(nil, "CannotEvade")
	local canExceed = modList:Flag(cfg, "Condition:HitChanceCanExceed100")
	local function getChance(accuracy)
		local chance = cannotMiss and 100 or calcs.hitChance(evasion, accuracy) * chanceMod
		return chance, canExceed and m_max(calcs.hitChance(evasion, accuracy, true) * chanceMod, chance)
	end
	output.AccuracyHitChance, output.AccuracyHitChanceUncapped = getChance(effective)
	if canExceed and output.AccuracyHitChanceUncapped > 100 then
		modList:NewMod("Multiplier:ExcessHitChance", "BASE", round(output.AccuracyHitChanceUncapped - 100, 2), "HitChanceCanExceed100", { type = "Condition", var = pass.label == "Off Hand" and "OffHandAttack" or "MainHandAttack" })
	end
	if pass.breakdown then
		local distance = env.modDB:Sum("BASE", nil, "Multiplier:enemyDistance") / 10
		describeHitChance(env, pass, evasion, distance, function(at)
			return getChance(at == distance and effective or m_floor(versusEnemy.total * getPenalty(at)))
		end, canExceed)
	end
end

local function setBlock(actor, skill, flags, isAttack, pass)
	local output, enemyDB = pass.output, actor.enemy.modDB
	local block = m_max(m_min(enemyDB:Sum("BASE", pass.cfg, "BlockChance"), 100) - skill.skillModList:Sum("BASE", pass.cfg, "reduceEnemyBlock"), 0)
	if isAttack and enemyDB:Flag(nil, "CannotBlockAttacks") or flags.fakeHit then
		block = 0
	end
	output.enemyBlockChance = block
	output.HitChance = output.AccuracyHitChance * (1 - block / 100)
	if block <= 0 then
		return
	end
	if not isAttack then
		actor.output.enemyHasSpellBlock = true
	end
	if pass.breakdown then
		pass.breakdown.HitChance = {
			"Enemy Block Chance: " .. block .. "%",
			"Approximate hit chance: " .. output.HitChance .. "%",
		}
		if output.AccuracyHitChance < 100 then
			t_insert(pass.breakdown.HitChance, 1, "Accuracy Hit Chance: " .. output.AccuracyHitChance .. "%")
		end
	end
end

steps.accuracy = createStep(function(env, actor, skill, flags, context)
	local modList = skill.skillModList
	local mainHand
	for _, pass in ipairs(context.passList) do
		local cfg, output = pass.cfg, pass.output
		if skill.skillData.averageBurstHits then
			output.AverageBurstHits = skill.skillData.averageBurstHits
		elseif output.Repeats and output.Repeats > 1 then
			output.AverageBurstHits = output.Repeats
		end
		local accuracy, versusEnemy = getAccuracy(skill, cfg, "Accuracy"), getAccuracy(skill, cfg, "Accuracy", "AccuracyVsEnemy")
		local getPenalty = createPenalty(skill, cfg)
		if actor.modDB:Flag(cfg, "NoAccuracyDistancePenalty") then
			getPenalty = function() return 1 end
		end
		local penalty = getPenalty(env.modDB:Sum("BASE", nil, "Multiplier:enemyDistance") / 10)
		local effective = m_floor(versusEnemy.total * penalty)
		output.Accuracy = accuracy.total
		if pass.breakdown then
			describeAccuracy(pass, accuracy, versusEnemy, penalty, effective)
		end
		if modList:Flag(nil, "Condition:OffHandAccuracyIsMainHandAccuracy") then
			if pass.label == "Main Hand" then
				mainHand = { accuracy = output.Accuracy, effective = effective }
			elseif mainHand then
				output.Accuracy, effective = mainHand.accuracy, mainHand.effective
				if pass.breakdown then
					pass.breakdown.Accuracy = { "Using Main Hand Accuracy due to Mastery: " .. output.Accuracy }
				end
			end
		end
		setHitChance(env, actor, skill, flags, context, pass, versusEnemy, effective, getPenalty)
		setBlock(actor, skill, flags, context.isAttack, pass)
		-- For Precise Technique
		modList.conditions[pass.label:gsub(" ", "") .. "AccRatingHigherThanMaxLife"] = output.Accuracy > env.player.output.Life
	end
end)

return steps
