-- Path of Building
--
-- Module: Offence Repeats
-- Skills that hit more than once for each use: sequential projectiles, repeats and seals.
--
local ipairs = ipairs
local m_max = math.max
local s_format = string.format

local rules = LoadModule("Next/Offence/Data")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- Barrage. Every projectile counts as another use, and takes more time.
steps.sequentialProjectiles = createStep(function(env, actor, skill)
	local modList, cfg = skill.skillModList, skill.skillCfg
	if not skill.skillTypes[SkillType.Barrageable] or not modList:Flag(nil, "SequentialProjectiles")
		or modList:Flag(nil, "OneShotProj") or modList:Flag(nil, "NoAdditionalProjectiles") or modList:Flag(nil, "TriggeredBySnipe") then
		return
	end
	local repeats = modList:Sum("BASE", cfg, "BarrageRepeats")
	if repeats > 0 then
		-- The first attack deals full damage, and is counted already
		modList:NewMod("DPS", "MORE", repeats * calcLib.mod(modList, cfg, "BarrageRepeatDamage") * 100, "Barrage Repeats")
		return
	end
	local projectiles = modList:Sum("BASE", cfg, "ProjectileCount") + 2 * modList:Sum("BASE", cfg, "TwoAdditionalProjectilesChance") / 100 + modList:Sum("BASE", cfg, "SurpassingProjectileChance") / 100
	local additional = (projectiles - 1) * modList:More(cfg, "ProjectileCount")
	if additional > 0 then
		local penalty = modList:Sum("BASE", cfg, "BarrageAttackTimePenalty")
		penalty = penalty == 0 and 100 or penalty
		modList:ReplaceMod("SkillAttackTime", "MORE", penalty * additional, skill.activeEffect.grantedEffect.name .. s_format(": %d%% attack time per add. projectile", penalty))
		-- "MORE" is a percentage, but this is a number of projectiles, as in CalcOffence. Kept.
		modList:NewMod("DPS", "MORE", projectiles, "Barrage Repeats")
	end
end)

local function canRepeat(skill)
	for _, name in ipairs(rules.neverRepeated) do
		if skill.skillTypes[SkillType[name]] then
			return false
		end
	end
	return (skill.skillTypes[SkillType.Attack] or skill.skillTypes[SkillType.Spell]) and not skill.skillModList:Flag(nil, "CannotRepeat")
end

-- Modifiers that depend on the repeat. The configuration says whether to show the average or the last use.
steps.repeats = createStep(function(env, actor, skill, flags)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local uses = 1 + (canRepeat(skill) and modList:Sum("BASE", cfg, "RepeatCount") or 0)
	output.Repeats = uses
	if uses <= 1 then
		return
	end
	output.RepeatCount = uses
	local mode = env.configInput.repeatMode
	local isAverage = mode == "AVERAGE"
	if mode == "NONE" then
		return
	end
	local function add(name, modType, value, mod)
		modList:NewMod(name, modType, value, mod.source, mod.flags, mod.keywordFlags, unpack(mod))
	end
	for _, rule in ipairs(rules.repeatMods) do
		for _, value in ipairs(modList:Tabulate(rule.type, cfg, rule.from)) do
			add(rule.to, rule.type, value.mod.value * (rule.perRepeat and uses - 1 or 1) * (isAverage and rule.average(uses) or 1), value.mod)
		end
	end

	-- More damage with the last use, all sources multiplied and added up
	local finalMultiplier, finalSum = 1, 0
	for _, value in ipairs(modList:Tabulate("MORE", cfg, "RepeatFinalDamage")) do
		local more = value.mod.value
		finalMultiplier = finalMultiplier * (1 + more / 100)
		finalSum = finalSum + more
		add("Damage", "MORE", isAverage and not modList:Flag(nil, "OnlyFinalRepeat") and more / uses or more, value.mod)
	end
	-- More damage for every repeat so far
	for _, value in ipairs(modList:Tabulate("MORE", cfg, "RepeatPerRepeatDamage")) do
		local perRepeat = value.mod.value
		local more = perRepeat * (uses - 1)
		if isAverage and finalMultiplier ~= 1 then
			-- What all uses deal together, where the last one has the bonus from above, divided by the average that was already added for it
			-- eg greater echo with 20Q div echo is (100 + 130 + 160 + 190*1.6)/1.15/4 - 100 = 50.87% more damage
			more = ((100 + perRepeat * (uses - 2) / 2) * (uses - 1) + (100 + more) * finalMultiplier) / (uses + finalSum / 100) - 100
		elseif isAverage then
			more = more / 2
		end
		add("Damage", "MORE", more, value.mod)
	end
	-- More damage with a certain use
	local total, lastMod = finalSum, nil
	for use = 2, 4 do
		local mods = use <= uses and (isAverage or use == uses) and modList:Tabulate("MORE", cfg, rules.numberedRepeats[use]) or { }
		for _, value in ipairs(mods) do
			if isAverage then
				total, lastMod = total + value.mod.value, value.mod
			else
				add("Damage", "MORE", value.mod.value, value.mod)
			end
		end
	end
	if lastMod then
		add("Damage", "MORE", (total / uses + 100) / (1 + finalSum / uses / 100) - 100, lastMod)
	end
	if modList:Flag(nil, "FinalRepeatSumsDamage") then
		for _, value in ipairs(modList:Tabulate("FLAG", cfg, "FinalRepeatSumsDamage")) do
			add("Damage", "MORE", (100 * uses + finalSum) / (1 + finalSum / 100) - 100, value.mod)
		end
	end
	if flags.trap or flags.mine then
		modList:NewMod("DPS", "MORE", (uses - 1) * 100, "Repeat Count")
	end
end)

-- The support that gives a flag
local function getSourceName(env, modList, flag)
	local id = modList:Tabulate("FLAG", nil, flag)[1].mod.source:gsub("Skill:", "")
	return env.data.skills[id] and env.data.skills[id].name or "Support"
end

-- Unleash. Seals build up while the skill is not used, and each one repeats it.
steps.seals = createStep(function(env, actor, skill)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	if not modList:Flag(nil, "HasSeals") or modList:Flag(nil, "NoRepeatBonuses") then
		return
	end
	local mainSkill = env.player.mainSkill
	local castTime = skill.activeEffect.grantedEffect.castTime
	local speed = calcLib.mod(modList, cfg, "Speed")
	local castsPerSecond = 1 / castTime * speed
	local penalty = calcLib.mod(modList, cfg, "SealRepeatPenalty")
	output.SealCooldown = castTime * modList:Sum("BASE", cfg, "SealGainFrequency") / calcLib.mod(modList, cfg, "SealGainFrequency") / 100
	output.SealMax = modList:Sum("BASE", cfg, "SealCount")
	output.TimeMaxSeals = output.SealCooldown * output.SealMax
	-- Either waits for all seals every time, or uses each one as soon as it is there
	local waitsForAll = modList:Flag(nil, "UseMaxUnleash")
	local function setTime()
		mainSkill.skillData.hitTimeOverride = m_max(output.TimeMaxSeals, castsPerSecond * 1.1)
	end

	if modList:Flag(nil, "DamageSeal") then
		output.AverageBurstHits = output.SealMax
	end
	if modList:Flag(nil, "DamageSeal") and not skill.skillData.hitTimeOverride then
		local source = getSourceName(env, modList, "DamageSeal")
		if waitsForAll then
			for _, value in ipairs(modList:Tabulate("INC", { }, "MaxSealCrit")) do
				local mod = value.mod
				modList:NewMod("CritChance", "INC", mod.value, mod.source, mod.flags, mod.keywordFlags, unpack(mod))
			end
			mainSkill.skillModList:NewMod("DPS", "MORE", output.SealMax * penalty * 100, source)
			setTime()
		else
			mainSkill.skillModList:NewMod("DPS", "MORE", round(1 / output.SealCooldown / (castsPerSecond * 1.1) * penalty * 100, 2), source)
		end
	end
	if modList:Flag(nil, "AreaSeal") then
		local source, area = getSourceName(env, modList, "AreaSeal"), (penalty - 1) * 100
		if waitsForAll then
			mainSkill.skillModList:NewMod("AreaOfEffect", "INC", output.SealMax * area, source)
			setTime()
		else
			mainSkill.skillModList:NewMod("AreaOfEffect", "INC", round(1 / output.SealCooldown / castsPerSecond * area, 2), source)
		end
	end

	if actor.breakdown then
		local lines = { }
		actor.breakdown.SealGainTime = lines
		actor.breakdown.multiChain(lines, {
			label = "Gain frequency:",
			base = { "%.2fs ^8(base cast time)", castTime },
			{ "%.2f ^8(increased/reduced gain frequency)", 1 + modList:Sum("INC", cfg, "SealGainFrequency") / 100 },
			{ "%d%% ^8(of cast time)", modList:Sum("BASE", cfg, "SealGainFrequency") },
			{ "%.2f ^8(increased/reduced cast speed)", 1 / speed },
			total = s_format("= %.2fs ^8per Seal", output.SealCooldown),
		})
	end
end)

return steps
