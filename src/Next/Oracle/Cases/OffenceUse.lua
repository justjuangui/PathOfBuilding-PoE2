-- Path of Building
--
-- Module: Oracle Offence Use Cases
-- How a skill is used: targets, effects, traps and totems, duration and costs. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/OffenceUse.lua. The engines are what is compared.
--
describe("Offence use", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local paste, equip, select, configure, changeSkill, tryMods = common.paste, common.equip, common.select, common.configure, common.changeSkill, common.tryMods

	before_each(function()
		newBuild()
	end)
	after_each(function()
		common.restore()
	end)

	local function skillData(key, value)
		return { "SkillData", "LIST", { key = key, value = value } }
	end

	it("chains", function()
		for _, id in ipairs({ "SparkPlayer", "ArcPlayer" }) do
			changeSkill(id, { flags = { "chaining" } })
		end
		for _, setup in ipairs({ { "Spark", "SparkPlayer" }, { "Arc", "ArcPlayer" } }) do
			newBuild()
			paste(setup[1] .. " 20/0  1")
			select(setup[2])
			tryMods({
				{ }, { { "CannotChain", "FLAG", true } }, { { "NoAdditionalChains", "FLAG", true } }, { { "ChainChance", "BASE", 40 } }, { { "BeamChainCountMax", "BASE", 3 } }, { { "ChainCountMax", "MORE", 50 }, { "BeamChainCountMax", "MORE", 20 } },
				{ { "TerrainChainChance", "BASE", 35 } }, { { "TerrainChainChance", "BASE", 135 } }, { { "AdditionalProjectilesAddChainsInstead", "FLAG", true }, { "TwoAdditionalProjectilesChance", "BASE", 30 }, { "SurpassingProjectileChance", "BASE", 45 }, { "ProjectileCount", "MORE", 30 } },
				{ { "ChainCount", "BASE", 1 } }, { { "ChainCount", "BASE", 9 } },
			}, { }, { { "ChainCountMax", "BASE", 2 }, { "ProjectileCount", "BASE", 3 } })
		end
	end)

	it("beams that chain", function()
		changeSkill("LivingBombPlayer", { flags = { "chaining" } })
		paste("Living Bomb 20/0  1")
		select("LivingBombPlayer")
		assert.is_falsy(build.calcsTab.mainEnv.player.mainSkill.activeEffect.statSet.skillFlags.projectile)
		tryMods({ { }, { { "BeamChainCountMax", "BASE", 3 } }, { { "BeamChainCountMax", "MORE", 40 } } }, { }, { { "ChainCountMax", "BASE", 2 } })
	end)

	it("projectiles", function()
		equip("Warmonger Bow")
		paste("Lightning Arrow 20/0  1")
		select("LightningArrowPlayer")
		tryMods({
			{ }, { { "PointBlank", "FLAG", true } }, { { "FarShot", "FLAG", true } }, { { "NoAdditionalProjectiles", "FLAG", true } }, { { "NoAdditionalProjectiles", "FLAG", true }, skillData("fixedProjectileCount", true), skillData("extraBaseProjectiles", 4) },
			{ { "NoAdditionalProjectiles", "FLAG", true }, skillData("extraBaseProjectiles", 4) }, { { "AdditionalProjectilesAddBouncesInstead", "FLAG", true }, { "BounceCount", "BASE", 2 } }, { { "CannotSplit", "FLAG", true }, { "SplitCount", "BASE", 2 } }, { { "CannotSplit", "FLAG", true } },
			{ { "SplitCount", "BASE", 2 }, { "SelfSplitCount", "BASE", 1, enemy = true } }, { { "AdditionalProjectilesAddSplitsInstead", "FLAG", true } }, { { "AdditionalChainsAddSplitsInstead", "FLAG", true }, { "ChainCountMax", "BASE", 5 } }, { { "CannotFork", "FLAG", true } },
			{ { "ForkOnce", "FLAG", true }, { "ForkCountMax", "BASE", 5 } }, { { "ForkOnce", "FLAG", true }, { "ForkTwice", "FLAG", true }, { "ForkCountMax", "BASE", 5 }, { "ForkedCount", "BASE", 1 } }, { { "ForkOnce", "FLAG", true }, { "ForkCountMax", "BASE", 1 }, { "ForkedCount", "BASE", 4 } },
			{ { "CannotPierce", "FLAG", true } }, { { "PierceAllTargets", "FLAG", true } }, { { "AlwaysPierceSelf", "FLAG", true, enemy = true }, { "PiercedCount", "BASE", 3 } }, { { "PierceCount", "BASE", 2 }, { "PierceChance", "BASE", 40 }, { "PiercedCount", "BASE", 1 } }, { { "PierceCount", "BASE", 1 }, { "PiercedCount", "BASE", 6 } },
			{ { "ProjectileSpeed", "INC", 40 }, { "ProjectileSpeed", "MORE", 20 } }, { { "TwoAdditionalProjectilesChance", "BASE", 140 } },
		}, { projectileDistance = 30 }, { { "ProjectileCount", "BASE", 2 }, { "ProjectileCount", "MORE", 25 }, { "TwoAdditionalProjectilesChance", "BASE", 30 }, { "SurpassingProjectileChance", "BASE", 45 } })
		changeSkill("LightningArrowPlayer", { types = { "ProjectileNumber" } })
		tryMods({ { { "SplitCount", "BASE", 2 } } })
	end)

	it("minions", function()
		paste("Companion: Lightless Abomination 15/0  1")
		tryMods({ { }, { { "MinionPerCastCount", "BASE", 3.6 } }, { { "ActiveMinionLimit", "BASE", 2 } }, { { "RevivingMinion", "FLAG", true }, { "MinionRevivalSpeed", "INC", 40 } }, { { "RevivingMinion", "FLAG", true }, { "BaseReviveTime", "OVERRIDE", 3 } } })
		newBuild()
		equip("Rattling Sceptre\nImplicits: 1\nGrants Skill: Level 10 Skeletal Warrior Minion")
		paste("Skeletal Sniper 20/0  1")
		tryMods({ { }, { { "ActiveSkeletonLimit", "BASE", 2 }, { "ActiveMinionLimit", "BASE", 1 } }, { { "ActiveSkeletonLimit", "OVERRIDE", 4.5 } }, { { "RevivingMinion", "FLAG", true }, { "MinionRevivalSpeed", "INC", 40 } } })
	end)

	it("range", function()
		equip("Wooden Club", "Weapon 1")
		equip("Smithing Hammer", "Weapon 2")
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		local mods = { { }, { { "MeleeWeaponRange", "BASE", 3 }, { "MeleeWeaponRangeMetre", "BASE", 0.4 }, { "UnarmedRange", "BASE", 5 } }, { { "MeleeWeaponRange", "BASE", 3, ModFlag.Weapon1H }, { "AdditionalStrikeTarget", "BASE", 2 } }, { { "MeleeWeaponRange", "BASE", 300 } } }
		tryMods(mods)
		newBuild()
		tryMods({ { }, { { "UnarmedRange", "BASE", 5 }, { "UnarmedRangeMetre", "BASE", 0.7 }, { "MeleeWeaponRange", "BASE", 3 } } })
		newBuild()
		equip("Wrapped Quarterstaff")
		paste("Ice Strike 20/0  1")
		select("IceStrikePlayer")
		tryMods(mods)
	end)

	local scaled = { { "INC", 40 }, { "MORE", -20 } }
	local function addScaled(lists, names)
		for _, name in ipairs(names) do
			lists[#lists + 1] = { { name, "INC", 40 } }
			lists[#lists + 1] = { { name, "INC", 40 }, { name, "MORE", -20 } }
		end
		return lists
	end

	it("auras and reservation", function()
		-- Not a Herald, because those are disabled without a weapon and then nothing is calculated
		changeSkill("SparkPlayer", { types = { "HasReservation" } })
		paste("Spark 20/0  1")
		select("SparkPlayer")
		local names = { "AuraEffect", "SkillAuraEffectOnSelf", "Magnitude", "SpiritReserved", "Reserved", "ReservationMultiplier", "SpiritReservationEfficiency", "ReservationEfficiency" }
		tryMods(addScaled({ { }, { { "Reserved", "MORE", -100 } }, { { "ReservationMultiplier", "MORE", -100 } }, { { "Reserved", "INC", 20 }, { "Reserved", "MORE", 23.4567 }, { "ReservationMultiplier", "MORE", 12.34567 } } }, names))
		changeSkill("SparkPlayer", { types = { "Aura" } })
		tryMods(addScaled({ { } }, names))
		tryMods(addScaled({ { } }, { "AuraEffect", "SkillAuraEffectOnSelf" }), { }, { skillData("auraCannotAffectSelf", true) })
		changeSkill("SparkPlayer", { types = { "ReservationBecomesCost" } })
		tryMods({ { } })
	end)

	it("curses", function()
		paste("Despair 20/0  1")
		select("DespairPlayer")
		tryMods(addScaled({ { }, { { "CurseDelayBase", "BASE", 0.7 } }, { { "CurseDelayBase", "BASE", 0.7 }, { "CurseActivation", "INC", 30 }, { "CurseDelay", "MORE", -20 } }, { skillData("curseDelay", 0) } }, { "CurseEffect", "CurseActivation", "CurseDelay" }))
	end)

	it("effects of other types of skills", function()
		changeSkill("SparkPlayer", { types = { "Mark", "Link", "PerfectTiming", "IceCrystal", "GeneratesRemnants" } })
		paste("Spark 20/0  1")
		select("SparkPlayer")
		local always = { { "PerfectTimingBase", "BASE", 0.4 }, { "IceCrystalLifeBase", "BASE", 900 }, { "CanCreateHazards", "FLAG", true }, { "HazardRearmChance", "BASE", 25 } }
		tryMods(addScaled({ { } }, { "MarkEffect", "LinkEffect", "BuffEffect", "PerfectTiming", "IceCrystalLife", "RemnantEffect" }), { }, always)
		for _, name in ipairs({ "LifeGainPerRemnant", "ManaGainPerRemnant", "BreachFlameChaosGain", "BreachFlameLifeLeech", "BreachFlameManaLeech" }) do
			tryMods({ { { name, "BASE", 13 } }, { { name, "BASE", 13 }, { "RemnantEffect", "INC", 37 } }, { { name, "BASE", 13 }, { "BreachFlameEffectDoubled", "FLAG", true } }, { { name, "BASE", 13 }, { "BreachFlameEffectDoubled", "FLAG", true }, { "RemnantsAffectAllies", "FLAG", true } } })
		end
	end)

	it("warcries", function()
		equip("Wooden Club")
		paste("Seismic Cry 20/0  1")
		select("SeismicCryPlayer")
		tryMods(addScaled({
			{ }, { { "Condition:WarcryMaxHit", "FLAG", true } }, { { "Duration", "INC", 900 } }, { { "Duration", "BASE", 3 } }, { { "InstantWarcry", "FLAG", true } }, { skillData("SupportedByAutoexertion", true) }, { { "WarcrySpeed", "INC", 90000 } }, { { "CooldownRecovery", "INC", 150 } },
		}, { "WarcryEffect", "BuffEffect", "WarcrySpeed" }))
	end)

	it("cooldown and stored uses", function()
		paste("Frost Bomb 20/0  1")
		select("FrostBombPlayer")
		for _, mode in ipairs({ "BASE", "AVERAGE" }) do
			tryMods({
				{ }, { { "CooldownRecovery", "INC", 35 } }, { { "CooldownRecovery", "BASE", 0.7 } }, { { "CooldownChanceNotConsume", "BASE", 0.25 } }, { { "AdditionalCooldownUses", "BASE", 1 } }, { { "AdditionalCooldownUses", "BASE", 2 }, { "CooldownChanceNotConsume", "BASE", 0.25 } },
				{ skillData("storedUses", 1) }, { skillData("storedUses", 3), { "AdditionalCooldownUses", "BASE", 1 } }, { { "NoCooldownRecoveryInDuration", "FLAG", true } }, { { "Duration", "INC", 900 } },
			}, { cooldownMode = mode }, { { "Duration", "BASE", 1 } })
		end
		newBuild()
		paste("Spark 20/0  1")
		select("SparkPlayer")
		tryMods({ { { "CooldownRecovery", "BASE", 0.7 } } })
		changeSkill("FrostBombPlayer", { types = { "Vaal" } })
		newBuild()
		paste("Frost Bomb 20/0  1")
		select("FrostBombPlayer")
	end)

	local placed = {
		{ "TrapThrowingTime", "BASE", 0.6 }, { "TrapThrowCount", "BASE", 2 }, { "MineLayingTime", "BASE", 0.4 }, { "MineThrowCount", "BASE", 3 }, { "ActionSpeed", "INC", 17 },
	}
	for _, setup in ipairs({ { "traps", { "trap" } }, { "mines", { "mine" } }, { "mines that throw traps", { "trap", "mine" } }, { "mines with auras", { "mine" }, { "Aura" } } }) do
		it(setup[1], function()
			changeSkill("SparkPlayer", { flags = setup[2], types = setup[3] })
			paste("Spark 20/0  1")
			select("SparkPlayer")
			local lists = { }
			for index, name in ipairs({ "TrapThrowingSpeed", "SkillTrapThrowingTime", "TrapTriggerAreaOfEffect", "MineLayingSpeed", "SkillMineThrowingTime", "MineDetonationAreaOfEffect", "AreaOfEffect", "CooldownRecovery" }) do
				lists[#lists + 1] = { { name, "INC", 30 + index }, { name, "MORE", -20 - index } }
				lists[#lists + 1] = { { name, "INC", 30 + index }, skillData("cooldown", 3) }
			end
			for _, mods in ipairs({
				{ }, { { "SkillTrapThrowingTime", "MORE", -100 }, { "SkillMineThrowingTime", "MORE", -100 } }, { skillData("trapCooldown", 4) }, { skillData("cooldown", 3), { "CooldownRecoveryFromTemporalis", "BASE", -0.5 } }, { skillData("cooldown", 3), { "CooldownRecoveryFromTemporalis", "BASE", -9 } },
				{ { "CooldownRecovery", "BASE", 1.3 } }, { { "TrapThrowCount", "OVERRIDE", 5 }, { "MineThrowCount", "OVERRIDE", 4 } }, { { "MineThrowCount", "OVERRIDE", 0.5 } }, { { "TrapThrowingSpeed", "INC", 9000 }, { "MineLayingSpeed", "INC", 9000 } }, { { "TrapTriggerAreaOfEffect", "MORE", -100 }, { "MineDetonationAreaOfEffect", "MORE", -100 } },
				{ { "MineDuration", "INC", 50 }, skillData("mineDurationAppliesToSkill", true) }, { skillData("showAverage", true) },
			}) do
				lists[#lists + 1] = mods
			end
			tryMods(lists, { }, placed)
			-- Repeats are more hits for them
			tryMods({ { { "RepeatCount", "BASE", 2 } } }, { repeatMode = "AVERAGE" }, placed)
		end)
	end

	it("totems", function()
		paste("Spell Totem 20/0  1\nSpark 20/0  1")
		select("SparkPlayer")
		local lists = addScaled({ { }, { { "ActiveTotemLimit", "BASE", 2 } }, { { "ActiveTotemLimit", "OVERRIDE", 3 } }, { { "TotemsSummoned", "OVERRIDE", 2 } }, { { "TotemLife", "INC", 137.3 }, { "ActionSpeed", "INC", 17 } }, { { "TotemDuration", "MORE", -300 } } }, { "TotemPlacementSpeed", "TotemLife", "TotemDuration", "TotemEnergyShield", "TotemBlockChance", "TotemArmour", "ActiveTotemLimit" })
		tryMods(lists, { }, { { "TotemEnergyShield", "BASE", 120 }, { "TotemBlockChance", "BASE", 15 }, { "TotemArmour", "BASE", 700 } })
		configure({ TotemsSummoned = 2 })
		newBuild()
		changeSkill("SparkPlayer", { flags = { "ballista" } })
		paste("Spell Totem 20/0  1\nSpark 20/0  1")
		select("SparkPlayer")
		tryMods({ { { "BallistaPlacementTime", "BASE", 0.35 }, { "ActiveBallistaLimit", "BASE", 3 } } })
	end)

	it("brands and corpses", function()
		paste("Spark 20/0  1")
		select("SparkPlayer")
		changeSkill("SparkPlayer", { flags = { "brand", "corpse" } })
		-- One with a life multiplier
		local variety
		for name, mult in pairsSortByKey(data.monsterVarietyLifeMult) do
			variety = variety or mult ~= 1 and name
		end
		tryMods({
			{ }, { { "BrandAttachmentRange", "INC", 30 }, { "ActiveBrandLimit", "BASE", 3 } }, { { "CorpseLife", "INC", 40 } }, { skillData("corpseMonsterVariety", "Beast") }, { skillData("corpseMonsterVariety", variety) },
		}, { }, { { "CorpseLevel", "BASE", 70 }, skillData("corpseMonsterVariety", "Case") })
		tryMods({ { } }, { enemyLevel = 84 }, { { "CorpseLevel", "BASE", 70 }, skillData("corpseMonsterVariety", "Case") })
	end)

	it("durations", function()
		paste("Flame Wall 20/0  1")
		select("FlameWallPlayer")
		local bases = { skillData("duration", 3), skillData("durationSecondary", 2.5), skillData("durationTertiary", 1.7), skillData("auraDuration", 6), skillData("reserveDuration", 7), skillData("soulPreventionDuration", 8), skillData("cooldown", 5) }
		local lists = addScaled({ { } }, { "Duration", "PrimaryDuration", "SecondaryDuration", "TertiaryDuration", "DamagingAilmentDuration", "MineDuration", "SoulGainPreventionDuration" })
		for _, mods in ipairs({
			{ { "Duration", "BASE", 0.35 } }, { { "Duration", "MORE", -200 } }, { { "SoulGainPreventionDuration", "MORE", -100 } }, { skillData("skillEffectAppliesToSoulGainPrevention", true), { "Duration", "INC", 30 } }, { skillData("mineDurationAppliesToSkill", true), { "MineDuration", "INC", 30 } },
			{ skillData("duration", 1.001), skillData("durationSecondary", 0), skillData("durationTertiary", 0) }, { skillData("durationSecondary", nil), { "Duration", "INC", 30 }, { "Duration", "MORE", 11 } }, { { "NoCooldownRecoveryInDuration", "FLAG", true } },
			{ { "PrimaryDuration", "INC", 10 }, { "PrimaryDuration", "MORE", 10 }, { "SecondaryDuration", "INC", 20 }, { "SecondaryDuration", "MORE", 20 }, { "TertiaryDuration", "INC", 30 }, { "TertiaryDuration", "MORE", 30 } },
		}) do
			lists[#lists + 1] = mods
		end
		tryMods(lists, { }, bases)
		tryMods({ { { "BuffExpireFaster", "MORE", 30, enemy = true } }, { { "BuffExpireFaster", "MORE", -90, enemy = true } }, { { "BuffExpireFaster", "MORE", 30, enemy = true }, { "Duration", "INC", 20 } } },
			{ }, { bases[1], bases[2], bases[3], skillData("debuff", true), skillData("debuffSecondary", true), skillData("debuffTertiary", true) })
		newBuild()
		paste("Companion: Lightless Abomination 15/0  1")
		local minion = build.calcsTab.mainEnv.player.mainSkill.minion
		tryMods({ { { "Duration", "BASE", 5 } }, { { "Duration", "BASE", 5 }, { (minion and minion.type or "Case") .. "PermanentDuration", "FLAG", true } } })
	end)

	it("detonation and Corrupted Blood", function()
		changeSkill("SparkPlayer", { types = { "DetonatesAfterTime" } })
		paste("Spark 20/0  1")
		select("SparkPlayer")
		tryMods(addScaled({ { }, { skillData("hitRateLimitedByDetonation", true), { "ActiveEarthquakeLimit", "BASE", 3 }, { "SkillLimit", "BASE", 1.5 } }, { { "CorruptedBloodMultiplyByMonsterPower", "FLAG", true }, { "MonsterPower", "BASE", 5 } }, { { "CorruptedBloodMultiplyByMonsterPower", "FLAG", true }, { "MonsterPower", "OVERRIDE", 7 } } },
			{ "DetonationTime", "CorruptedBlood" }), { }, { { "DetonationTime", "BASE", 1.5 }, { "CorruptedBlood", "BASE", 40 } })
	end)

	local costKinds = { "Mana", "Life", "ES", "Ward", "Soul", "Rage", "ManaPercent", "ESPercent", "LifePercent", "WardPercent", "ManaPerMinute", "ESPerMinute", "LifePerMinute", "WardPerMinute", "ManaPercentPerMinute", "ESPercentPerMinute", "LifePercentPerMinute" }
	local function getCosts()
		local mods = { }
		for index, name in ipairs(costKinds) do
			mods[#mods + 1] = { "Base" .. name .. "CostOverride", "OVERRIDE", (37 + index * 3) * (data.costs[name].Divisor or 1) }
		end
		return mods
	end
	local conversions = {
		{ }, { { "BaseManaCostAsLifeCost", "BASE", 30 } }, { { "ManaCostAsEnergyShieldCost", "BASE", 35 } }, { { "HybridManaAndLifeCost_Life", "BASE", 40 } }, { { "HybridManaAndLifeCost_Life", "BASE", 140 } }, { { "HybridManaAndLifeCost_Life", "BASE", 40 }, { "BaseManaCostAsLifeCost", "BASE", 30 } },
		{ { "WardCostAsPercentOfLifeCost", "BASE", 25 } }, { { "WardCostAsPercentOfManaCost", "BASE", 15 } }, { { "WardCostAsPercentOfLifeCost", "BASE", 25 }, { "WardCostAsPercentOfManaCost", "BASE", 15 } }, { { "CostLifeInsteadOfMana", "FLAG", true } }, { { "SpellCostESInsteadOfMana", "FLAG", true } }, { { "CostRageInsteadOfSouls", "FLAG", true } },
		{ { "CostLifeInsteadOfMana", "FLAG", true }, { "ManaCostAsEnergyShieldCost", "BASE", 35 } }, { { "HasNoCost", "FLAG", true } },
	}
	for _, supportMult in ipairs({ 0, 27.77777, -30 }) do
		it("costs with a multiplier of " .. supportMult .. "%", function()
			paste("Spark 20/0  1")
			select("SparkPlayer")
			for index, conversion in ipairs(conversions) do
				local always = getCosts()
				always[#always + 1] = { "SupportManaMultiplier", "MORE", supportMult }
				for _, mod in ipairs(conversion) do
					always[#always + 1] = mod
				end
				tryMods(index <= 6 and { { }, { { "ManaCost", "BASE", 13 } }, { { "ManaCost", "BASE", -8 }, { "Cost", "BASE", 4 } }, { { "ManaCostNoMult", "BASE", 9 }, { "LifeCostNoMult", "BASE", 5 }, { "SoulCostNoMult", "BASE", 5 }, { "ManaPerMinuteCostNoMult", "BASE", 5 } } }
					or { { }, { { "ManaCost", "BASE", 13 }, { "SoulCostNoMult", "BASE", 5 }, { "ManaCostNoMult", "BASE", 9 } } }, { }, always)
			end
		end)
	end

	it("modifiers to costs", function()
		equip("Wrapped Quarterstaff")
		paste("Ice Strike 20/0  1")
		select("IceStrikePlayer")
		local lists = { }
		for _, name in ipairs({ "Cost", "ManaCost", "LifeCost", "ESCost", "WardCost", "SoulCost", "RageCost" }) do
			for _, value in ipairs({ 33, -27 }) do
				lists[#lists + 1] = { { name, "INC", value } }
				lists[#lists + 1] = { { name, "MORE", value } }
			end
			lists[#lists + 1] = { { name .. "Efficiency", "INC", 21 } }
		end
		for _, mods in ipairs({ { { "SpellCostESInsteadOfMana", "FLAG", true } }, { { "RageCostBase", "BASE", 11 }, { "ManaCostBase", "BASE", 3 } }, { { "EnergyShieldProtectsMana", "FLAG", true }, { "EnergyShield", "BASE", 200 } }, { { "Condition:SacrificialZeal", "FLAG", true } }, { { "Condition:SacrificialZeal", "FLAG", true }, { "ManaCost", "BASE", 2 } }, { { "Condition:SacrificialZeal", "FLAG", true }, { "ManaCost", "BASE", 3 } }, { { "ManaCost", "BASE", -900 } } }) do
			lists[#lists + 1] = mods
		end
		local always = getCosts()
		always[#always + 1] = { "HybridManaAndLifeCost_Life", "BASE", 40 }
		tryMods(lists, { }, always)
		tryMods(lists, { })
	end)

	it("costs in place of reservation", function()
		changeSkill("SparkPlayer", { types = { "ReservationBecomesCost" }, cost = { Mana = 12 } })
		paste("Spark 20/0  1")
		select("SparkPlayer")
		tryMods({ { }, { skillData("manaReservationFlat", 25) }, { skillData("manaReservationPercent", 33) }, { skillData("manaReservationPercent", 33), skillData("manaReservationFlat", 25), { "SupportManaMultiplier", "MORE", 41 } }, { skillData("manaReservationPercent", 7), { "SupportManaMultiplier", "MORE", 77 } } })
	end)

	it("explosions and damage that can't be dealt", function()
		paste("Spark 20/0  1")
		select("SparkPlayer")
		tryMods({
			{ skillData("explodeCorpse", true), skillData("corpseExplosionLifeMultiplier", 0.1) }, { skillData("explodeCorpse", true), skillData("selfFireExplosionLifeMultiplier", 0.2), skillData("corpseExplosionDamageType", "Fire") }, { skillData("explodeCorpse", true), skillData("corpseExplosionLifeMultiplier", 0.1), skillData("corpseLife", 5000) },
			{ { "DealNoDamageOverTime", "FLAG", true } }, { { "DealNoLightning", "FLAG", true } }, { { "DealNoDamage", "FLAG", true } },
		})
		changeSkill("SparkPlayer", { flags = { "monsterExplode" } })
		tryMods({ { skillData("PhysicalEffectiveExplodePercentage", 5), skillData("FireEffectiveExplodePercentage", 3) } }, { enemyLevel = 80 })
	end)
end)
