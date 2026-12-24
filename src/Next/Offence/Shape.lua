-- Path of Building
--
-- Module: Offence Shape
-- How many targets a skill reaches: minions, chains, projectiles, range and area.
--
local m_min = math.min
local m_max = math.max
local m_floor = math.floor

local setArea = LoadModule("Next/Offence/AreaOfEffect")
local createStep = LoadModule("Next/Offence/Step")

local steps = { }

steps.minions = createStep(function(env, actor, skill, flags, context)
	context.isAttack = flags.attack
	local prepare = skill.activeEffect.grantedEffect.preSkillTypeFunc
	if prepare then
		prepare(skill, actor.output, actor.breakdown)
	end
	if not flags.minion then
		return
	end
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local limit = skill.minion and skill.minion.minionData.limit
	if limit then
		output.ActiveMinionLimit = m_floor(env.modDB:Override(nil, limit) or calcLib.val(modList, limit, cfg) + calcLib.val(modList, "ActiveMinionLimit", cfg))
	end
	local perCast = m_floor(calcLib.val(modList, "MinionPerCastCount", cfg))
	output.SummonedMinionsPerCast = perCast == 0 and 1 or perCast
end)

-- Projectiles before "more" modifiers. Chances count as part of a projectile.
local function getBaseProjectiles(skill)
	local modList, cfg = skill.skillModList, skill.skillCfg
	return modList:Sum("BASE", cfg, "ProjectileCount") + 2 * modList:Sum("BASE", cfg, "TwoAdditionalProjectilesChance") / 100 + modList:Sum("BASE", cfg, "SurpassingProjectileChance") / 100
end

-- Projectiles besides the first one, for modifiers that turn them into something else
local function getAdditionalProjectiles(skill)
	return (getBaseProjectiles(skill) - 1) * skill.skillModList:More(skill.skillCfg, "ProjectileCount")
end

steps.chains = createStep(function(env, actor, skill, flags)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	if not flags.chaining then
		return
	elseif modList:Flag(cfg, "CannotChain") or modList:Flag(cfg, "NoAdditionalChains") then
		output.ChainMaxString = "Cannot chain"
		return
	end
	local beam = not flags.projectile and "BeamChainCountMax" or nil
	output.ChainMax = (modList:Sum("BASE", cfg, "ChainCountMax", beam) + modList:Sum("BASE", cfg, "ChainChance") / 100) * modList:More(cfg, "ChainCountMax", beam)
	output.TerrainChain = m_min(modList:Sum("BASE", cfg, "TerrainChainChance"), 100)
	if modList:Flag(cfg, "AdditionalProjectilesAddChainsInstead") then
		output.ChainMax = output.ChainMax + getAdditionalProjectiles(skill)
	end
	output.ChainMaxString = output.ChainMax
	output.Chain = m_min(output.ChainMax, modList:Sum("BASE", cfg, "ChainCount"))
	output.ChainRemaining = m_max(0, output.ChainMax - output.Chain)
end)

local function setSplits(actor, skill)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local splits = modList:Sum("BASE", cfg, "SplitCount") + actor.enemy.modDB:Sum("BASE", cfg, "SelfSplitCount")
	if modList:Flag(cfg, "CannotSplit") or skill.skillTypes[SkillType.ProjectileNumber] then
		-- CalcOffence only sets this for the Calcs tab
		if actor.breakdown and splits > 0 then
			output.SplitCountString = "Cannot split"
		end
		return
	end
	if modList:Flag(cfg, "AdditionalProjectilesAddSplitsInstead") then
		splits = splits + getAdditionalProjectiles(skill)
	end
	if modList:Flag(cfg, "AdditionalChainsAddSplitsInstead") then
		splits = splits + modList:Sum("BASE", cfg, "ChainCountMax")
	end
	output.SplitCount = splits
	output.SplitCountString = splits
end

local function setForks(actor, skill, flags)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	if modList:Flag(cfg, "CannotFork") then
		output.ForkCountString = "Cannot fork"
	elseif modList:Flag(cfg, "ForkOnce") then
		flags.forking = true
		output.ForkCountMax = m_min(modList:Sum("BASE", cfg, "ForkCountMax"), modList:Flag(cfg, "ForkTwice") and 2 or 1)
		output.ForkedCount = m_min(output.ForkCountMax, modList:Sum("BASE", cfg, "ForkedCount"))
		output.ForkCountString = output.ForkCountMax
		output.ForkRemaining = m_max(0, output.ForkCountMax - output.ForkedCount)
	else
		output.ForkCountString = "0"
	end
end

local function setPierces(actor, skill, flags)
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	if modList:Flag(cfg, "CannotPierce") then
		output.PierceCount = 0
		output.PierceCountString = "Cannot pierce"
		return
	end
	if modList:Flag(cfg, "PierceAllTargets") or actor.enemy.modDB:Flag(nil, "AlwaysPierceSelf") then
		output.PierceCount = 100
		output.PierceCountString = "All targets"
	else
		output.PierceCount = modList:Sum("BASE", cfg, "PierceCount") + modList:Sum("BASE", cfg, "PierceChance") / 100
		output.PierceCountString = output.PierceCount
	end
	if output.PierceCount > 0 then
		flags.piercing = true
	end
	output.PiercedCount = m_min(output.PierceCount, modList:Sum("BASE", cfg, "PiercedCount"))
end

steps.projectiles = createStep(function(env, actor, skill, flags)
	if not flags.projectile then
		return
	end
	local modList, cfg, output, skillData = skill.skillModList, skill.skillCfg, actor.output, skill.skillData
	local projectileAttack = OR64(ModFlag.Attack, ModFlag.Projectile)
	if modList:Flag(nil, "PointBlank") then
		modList:NewMod("Damage", "MORE", 30, "Point Blank", projectileAttack, { type = "DistanceRamp", ramp = { { 10, 1 }, { 35, 0 }, { 120, -1 } } })
	end
	if modList:Flag(nil, "FarShot") then
		modList:NewMod("Damage", "MORE", 100, "Far Shot", projectileAttack, { type = "DistanceRamp", ramp = { { 10, -0.2 }, { 25, 0 }, { 70, 0.6 } } })
	end
	local more = modList:More(cfg, "ProjectileCount")
	if modList:Flag(cfg, "NoAdditionalProjectiles") then
		-- The skill data has how many more there are than with other skills
		output.ProjectileCount = 1 + (skillData.fixedProjectileCount and skillData.extraBaseProjectiles or 0)
	else
		output.ProjectileCount = getBaseProjectiles(skill) * more
	end
	if modList:Flag(cfg, "AdditionalProjectilesAddBouncesInstead") then
		output.BounceCount = (getBaseProjectiles(skill) + modList:Sum("BASE", cfg, "BounceCount") - 1) * more
	end
	setSplits(actor, skill)
	setForks(actor, skill, flags)
	setPierces(actor, skill, flags)
	output.ProjectileSpeedMod = calcLib.mod(modList, cfg, "ProjectileSpeed")
	if actor.breakdown then
		actor.breakdown.ProjectileSpeedMod = actor.breakdown.mod(modList, cfg, "ProjectileSpeed")
	end
	output.TwoAdditionalProjectiles = m_min(modList:Sum("BASE", cfg, "TwoAdditionalProjectilesChance"), 100)
end)

steps.weaponRange = createStep(function(env, actor, skill, flags)
	if not flags.melee then
		return
	end
	local modList, cfg, output = skill.skillModList, skill.skillCfg, actor.output
	local shortest = 100
	for hand = 1, 2 do
		if flags["weapon" .. hand .. "Attack"] then
			local base, handCfg, name = actor["weaponData" .. hand].range, skill["weapon" .. hand .. "Cfg"], "MeleeWeaponRange"
			if not base then
				base, handCfg, name = 6, cfg, "UnarmedRange"
			end
			local range = base + modList:Sum("BASE", handCfg, name) + 10 * modList:Sum("BASE", handCfg, name .. "Metre")
			actor["weaponRange" .. hand] = range
			shortest = m_min(shortest, range)
		end
	end
	if skill.skillTypes[SkillType.MeleeSingleTarget] then
		output.WeaponRange = shortest + 2
		output.WeaponRangeMetre = output.WeaponRange / 10
		output.StrikeTargets = 1 + modList:Sum("BASE", cfg, "AdditionalStrikeTarget")
		if actor.breakdown then
			actor.breakdown.WeaponRange = { radius = output.WeaponRange }
		end
	end
end)

steps.area = createStep(function(env, actor, skill, flags)
	if flags.area or skill.skillData.radius or flags.mine and skill.skillTypes[SkillType.Aura] then
		setArea(actor, skill, flags)
	end
end)

return steps
