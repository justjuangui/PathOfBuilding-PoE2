-- Path of Building
--
-- Module: Offence Placement
-- Traps, mines, totems, brands and corpses, and how often a skill can be used.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local m_ceil = math.ceil
local m_sqrt = math.sqrt
local s_format = string.format
local t_insert = table.insert

local createStep = LoadModule("Next/Offence/Step")

local steps = { }

-- The game rounds increased and more modifiers to whole percent
local function getAreaMod(inc, more)
	local percent = roundSymmetric(inc * 100) * roundSymmetric(m_max(0, more) * 100) / 100
	return m_max(0, percent >= 0 and m_floor(percent) or m_ceil(percent)) / 100
end

local function getRadius(base, areaMod)
	return m_floor(base * m_floor(100 * m_sqrt(areaMod)) / 100)
end

-- How many percent it takes for another radius
---@param sign number 1 for a larger radius, -1 for a smaller one
local function getBreakpoint(base, radius, sign, getMod)
	local percent = 0
	repeat
		percent = percent + 1
	until (getRadius(base, getMod(sign * percent / 100)) - radius) * sign > 0
	return percent
end

-- Radius around something that is placed
local function setRadius(actor, name, base, inc, more, areaMod)
	local output = actor.output
	areaMod = areaMod or getAreaMod(inc, more)
	local radius = getRadius(base, areaMod)
	output[name] = radius
	output[name .. "Metre"] = radius / 10
	if actor.breakdown then
		local current = getRadius(base, getAreaMod(inc, more))
		local function find(sign, isMore)
			return current > 0 and getBreakpoint(base, current, sign, function(change)
				return isMore and getAreaMod(inc, more * (1 + change)) or not isMore and getAreaMod(inc + change, more)
			end) or nil
		end
		actor.breakdown[name] = actor.breakdown.area(base, areaMod, radius, find(1, false), find(1, true), find(-1, false), find(-1, true))
	end
end

-- Things that are thrown or placed at a rate of their own
---@param rate { label: string, base: number, name: string, output: string, unit: string, extra: table? } name: modifier for the speed
local function describeRate(actor, skill, rate)
	local modList, cfg = skill.skillModList, skill.skillCfg
	local lines = { }
	actor.breakdown[rate.output] = lines
	local chain = {
		label = rate.label,
		base = { "%.2f ^8(base " .. rate.unit .. ")", rate.base },
		{ "%.2f ^8(increased/reduced " .. rate.speed .. ")", 1 + modList:Sum("INC", cfg, rate.name) / 100 },
		{ "%.2f ^8(more/less " .. rate.speed .. ")", modList:More(cfg, rate.name) },
		{ "%.2f ^8(action speed modifier)", actor.output.ActionSpeedMod },
		total = s_format("= %.2f ^8per second", rate.total),
	}
	t_insert(chain, rate.extra)
	actor.breakdown.multiChain(lines, chain)
end

local function describeTime(actor, name, speed, timeMod, time)
	actor.breakdown[name] = { }
	actor.breakdown.multiChain(actor.breakdown[name], {
		label = "Throwing time:",
		base = { "%.2f ^8(base throwing time)", 1 / (speed * timeMod) },
		{ "%.2f ^8(total modifier)", timeMod },
		total = s_format("= %.2f ^8seconds per throw", time),
	})
end

local function hasCooldown(skill)
	return skill.skillData.trapCooldown or skill.skillData.cooldown
end

local function setTrapCooldown(actor, skill)
	local modList, cfg, output, skillData = skill.skillModList, skill.skillCfg, actor.output, skill.skillData
	local base = hasCooldown(skill)
	if base then
		local temporalis = modList:Sum("BASE", cfg, "CooldownRecoveryFromTemporalis")
		local cooldown = (base + temporalis) / calcLib.mod(modList, cfg, "CooldownRecovery")
		output.TrapCooldown = m_ceil((temporalis ~= 0 and m_max(cooldown, 0.1) or cooldown) * data.misc.ServerTickRate) / data.misc.ServerTickRate
	elseif modList:Sum("BASE", cfg, "CooldownRecovery") > 0 then
		output.TrapCooldown = calcSkillCooldown(modList, cfg, skillData)
	else
		return
	end
	if actor.breakdown then
		actor.breakdown.TrapCooldown = {
			s_format("%.2fs ^8(base)", base or 4),
			s_format("/ %.2f ^8(increased/reduced cooldown recovery)", 1 + modList:Sum("INC", cfg, "CooldownRecovery") / 100),
			"rounded up to nearest server tick",
			s_format("= %.3fs", output.TrapCooldown),
		}
	end
end

steps.traps = createStep(function(env, actor, skill, flags)
	local modList, cfg, output, skillData = skill.skillModList, skill.skillCfg, actor.output, skill.skillData
	if (flags.trap or flags.mine) and not hasCooldown(skill) then
		flags.notAverage = true
		flags.showAverage = false
		skillData.showAverage = false
	end
	if not flags.trap then
		return
	end
	local timeMod = calcLib.mod(modList, cfg, "SkillTrapThrowingTime")
	local baseSpeed = 1 / modList:Sum("BASE", cfg, "TrapThrowingTime") * (timeMod > 0 and 1 / timeMod or 1)
	local count = hasCooldown(skill) and 1 or calcLib.val(modList, "TrapThrowCount", cfg)
	output.TrapThrowCount = env.modDB:Override(nil, "TrapThrowCount") or count
	output.TrapThrowingSpeed = m_min(baseSpeed * calcLib.mod(modList, cfg, "TrapThrowingSpeed") * output.ActionSpeedMod, data.misc.ServerTickRate)
	output.TrapThrowingTime = 1 / output.TrapThrowingSpeed
	skillData.timeOverride = output.TrapThrowingTime / output.TrapThrowCount
	if actor.breakdown then
		describeRate(actor, skill, { output = "TrapThrowingSpeed", label = "Throwing rate:", unit = "throwing rate", speed = "throwing speed", name = "TrapThrowingSpeed", base = baseSpeed, total = output.TrapThrowingSpeed })
		if timeMod > 0 then
			describeTime(actor, "TrapThrowingTime", output.TrapThrowingSpeed, timeMod, output.TrapThrowingTime)
		end
	end
	setTrapCooldown(actor, skill)
	setRadius(actor, "TrapTriggerRadius", data.misc.TrapTriggerRadiusBase, calcLib.mods(modList, cfg, "TrapTriggerAreaOfEffect"))
end)

steps.cooldown = createStep(function(env, actor, skill, flags)
	local modList, cfg, output, breakdown, skillData = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown, skill.skillData
	-- Traps have their own
	if not flags.trap and (skillData.cooldown or modList:Sum("BASE", cfg, "CooldownRecovery") > 0) then
		local cooldown, isRounded, _, keepChance = calcSkillCooldown(modList, cfg, skillData)
		local isAverage = env.configInput.cooldownMode == "AVERAGE" and keepChance > 0
		output.Cooldown = cooldown
		output.EffectiveCooldown = isAverage and cooldown * (1 - keepChance) or cooldown
		if breakdown then
			breakdown.Cooldown = {
				s_format("%.2fs ^8(base)", (skillData.cooldown or 0) + modList:Sum("BASE", cfg, "CooldownRecovery")),
				s_format("/ %.2f ^8(increased/reduced cooldown recovery)", 1 + modList:Sum("INC", cfg, "CooldownRecovery") / 100),
			}
			if isAverage then
				breakdown.EffectiveCooldown = {
					"Effective Cooldown:",
					breakdown.Cooldown[1],
					breakdown.Cooldown[2],
					s_format("* %.2f ^8(effect of %d%% chance to not consume cooldown)", 1 - keepChance, keepChance * 100),
					s_format("= %.3fs", output.EffectiveCooldown),
				}
			end
			if isRounded then
				t_insert(breakdown.Cooldown, "rounded up to nearest server tick")
			end
			t_insert(breakdown.Cooldown, s_format("= %.3fs", cooldown))
		end
	end
	if skillData.storedUses then
		local additional = modList:Sum("BASE", cfg, "AdditionalCooldownUses")
		output.StoredUses = skillData.storedUses + additional
		if breakdown then
			local function describe(format, uses)
				return s_format(format, uses, uses == 1 and "" or "s")
			end
			breakdown.StoredUses = { describe("%d ^8(skill use%s)", skillData.storedUses) }
			if additional ~= 0 then
				t_insert(breakdown.StoredUses, describe("+ %d ^8(additional use%s)", additional))
				t_insert(breakdown.StoredUses, describe("= %d ^8(total use%s)", output.StoredUses))
			end
		end
	end
end)

steps.mines = createStep(function(env, actor, skill, flags)
	if not flags.mine then
		return
	end
	local modList, cfg, output, skillData = skill.skillModList, skill.skillCfg, actor.output, skill.skillData
	local timeMod = calcLib.mod(modList, cfg, "SkillMineThrowingTime")
	local baseSpeed = 1 / modList:Sum("BASE", cfg, "MineLayingTime") * (timeMod > 0 and 1 / timeMod or 1)
	local count = env.modDB:Override(nil, "MineThrowCount") or hasCooldown(skill) and 1 or calcLib.val(modList, "MineThrowCount", cfg)
	-- Every additional mine takes 10% more time
	local countMod = 1 / (1 + (count - 1) * 0.1)
	output.MineThrowCount = count
	output.MineLayingSpeed = m_min(baseSpeed * calcLib.mod(modList, cfg, "MineLayingSpeed") * output.ActionSpeedMod * (count >= 1 and countMod or 1), data.misc.ServerTickRate)
	output.MineLayingTime = 1 / output.MineLayingSpeed
	-- Mines can throw traps
	skillData.timeOverride = output.MineLayingTime / count / (flags.trap and output.TrapThrowCount or 1)
	if actor.breakdown then
		describeRate(actor, skill, { output = "MineLayingTime", label = "Throwing rate:", unit = "throwing rate", speed = "throwing speed", name = "MineLayingSpeed", base = baseSpeed, total = output.MineLayingSpeed,
			extra = { "%.2f ^8(additional mine thrown)", countMod } })
		if timeMod > 0 then
			describeTime(actor, "MineThrowingTime", output.MineLayingSpeed, timeMod, output.MineLayingTime)
		end
	end
	setRadius(actor, "MineDetonationRadius", data.misc.MineDetonationRadiusBase, calcLib.mods(modList, cfg, "MineDetonationAreaOfEffect"))
	if skill.skillTypes[SkillType.Aura] then
		local inc, more = calcLib.mods(modList, cfg, "AreaOfEffect")
		setRadius(actor, "MineAuraRadius", data.misc.MineAuraRadiusBase, inc, more, output.AreaOfEffectMod)
	end
end)

steps.totems = createStep(function(env, actor, skill, flags)
	if not flags.totem then
		return
	end
	local modList, cfg, output, breakdown = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown
	local baseSpeed = 1 / modList:Sum("BASE", cfg, flags.ballista and "BallistaPlacementTime" or "TotemPlacementTime")
	output.TotemPlacementSpeed = baseSpeed * calcLib.mod(modList, cfg, "TotemPlacementSpeed") * output.ActionSpeedMod
	output.TotemPlacementTime = 1 / output.TotemPlacementSpeed
	output.ActiveTotemLimit = modList:Override(cfg, "ActiveTotemLimit", "ActiveBallistaLimit") or modList:Sum("BASE", cfg, "ActiveTotemLimit", "ActiveBallistaLimit") * calcLib.mod(modList, cfg, "ActiveTotemLimit")
	output.TotemsSummoned = env.modDB:Override(nil, "TotemsSummoned") or output.ActiveTotemLimit
	local level = skill.skillData.totemLevel
	local baseLife, lifeMult = env.data.monsterAllyLifeTable[level], env.data.totemLifeMult[skill.skillTotemId]
	output.TotemLifeMod = calcLib.mod(modList, cfg, "TotemLife")
	output.TotemLife = round(m_floor(baseLife * lifeMult) * output.TotemLifeMod)
	for _, name in ipairs({ "TotemEnergyShield", "TotemBlockChance", "TotemArmour" }) do
		output[name] = modList:Sum("BASE", cfg, name)
		if breakdown then
			breakdown[name] = breakdown.mod(modList, cfg, name)
		end
	end
	if breakdown then
		describeRate(actor, skill, { output = "TotemPlacementTime", label = "Placement speed:", unit = "placement speed", speed = "placement speed", name = "TotemPlacementSpeed", base = baseSpeed, total = output.TotemPlacementSpeed })
		breakdown.ActiveTotemLimit = {
			"Totems Summoned: " .. output.TotemsSummoned .. (env.configInput.TotemsSummoned and " ^8(overridden from the Configuration tab)" or " ^8(can be overridden in the Configuration tab)"),
		}
		breakdown.TotemLifeMod = breakdown.mod(modList, cfg, "TotemLife")
		breakdown.TotemLife = {
			"Totem level: " .. level,
			baseLife .. " ^8(base life for a level " .. level .. " monster)",
			"x " .. lifeMult .. " ^8(life multiplier for this totem type)",
			"x " .. output.TotemLifeMod .. " ^8(totem life modifier)",
			"= " .. output.TotemLife,
		}
	end
end)

steps.brandsAndCorpses = createStep(function(env, actor, skill, flags)
	local modList, cfg, output, breakdown, skillData = skill.skillModList, skill.skillCfg, actor.output, actor.breakdown, skill.skillData
	if flags.brand then
		output.BrandAttachmentRange = data.misc.BrandAttachmentRangeBase * calcLib.mod(modList, cfg, "BrandAttachmentRange")
		output.BrandAttachmentRangeMetre = output.BrandAttachmentRange / 10
		output.ActiveBrandLimit = modList:Sum("BASE", cfg, "ActiveBrandLimit")
		if breakdown then
			breakdown.BrandAttachmentRange = { radius = output.BrandAttachmentRange }
		end
	end
	if flags.corpse then
		local level = modList:Sum("BASE", cfg, "CorpseLevel")
		local levelLife = env.data.monsterLifeTable[level]
		local varietyMult, mapMult = env.data.monsterVarietyLifeMult[skillData.corpseMonsterVariety] or 1, env.data.mapLevelLifeMult[env.enemyLevel] or 1
		output.CorpseLevel = level
		output.BaseCorpseLife = levelLife * varietyMult * mapMult
		output.CorpseLifeInc = 1 + modList:Sum("INC", cfg, "CorpseLife") / 100
		output.CorpseLife = output.BaseCorpseLife * output.CorpseLifeInc
		if breakdown then
			breakdown.CorpseLife = {
				s_format("%d ^8(base life of a level %d monster)", levelLife, level),
				s_format("x %.2f ^8(%s variety multiplier)", varietyMult, skillData.corpseMonsterVariety),
				s_format("x %.2f ^8(map level %d monster life multiplier from config)", mapMult, env.enemyLevel),
				s_format(" = %d ^8(base corpse life)", output.BaseCorpseLife),
				"",
				s_format("x %.2f ^8(corpse maximum life increases)", output.CorpseLifeInc),
				s_format(" = %d", output.CorpseLife),
			}
		end
	end
end)

steps.warcryTime = createStep(function(env, actor, skill, flags, context)
	if not flags.warcry then
		return
	end
	local modList, cfg = skill.skillModList, skill.skillCfg
	local speed = 1 / modList:Sum("BASE", cfg, "WarcryCastTime") * calcLib.mod(modList, cfg, "WarcrySpeed") * context.calcs.actionSpeedMod(actor)
	local isInstant = modList:Flag(cfg, "InstantWarcry") or skill.skillData.SupportedByAutoexertion
	actor.output.WarcryCastTime = isInstant and 0 or 1 / m_min(speed, data.misc.ServerTickRate)
end)

return steps
