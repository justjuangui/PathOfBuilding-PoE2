-- Path of Building
--
-- Module: Oracle Offence Totals Cases
-- Area, Energy Blade, damage over time, cost per second, damage to yourself, parry and the combined DPS. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/OffenceTotals.lua. The engines are what is compared.
--
describe("Offence totals", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local paste, equip, select, configure, changeSkill, tryMods = common.paste, common.equip, common.select, common.configure, common.changeSkill, common.tryMods
	local types = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }

	before_each(function()
		newBuild()
	end)
	after_each(function()
		common.restore()
	end)

	local function skillData(key, value)
		return { "SkillData", "LIST", { key = key, value = value } }
	end
	local function flag(name, enemy)
		return { name, "FLAG", true, enemy = enemy }
	end
	local everyType = "\nAdds 141 to 283 Physical Damage\nAdds 55 to 99 Fire Damage\nAdds 73 to 97 Cold Damage\nAdds 11 to 130 Lightning Damage\nAdds 17 to 41 Chaos Damage"
	local function useStaff()
		equip("Wrapped Quarterstaff" .. everyType)
		paste("Whirling Assault 20/0  1")
		select("WhirlingAssaultPlayer")
	end
	local function useTwoWeapons()
		equip("Wooden Club" .. everyType, "Weapon 1")
		equip("Smithing Hammer\nAdds 85 to 199 Physical Damage", "Weapon 2")
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		select("MeleeMaceMacePlayer")
	end
	local function useSpell()
		paste("Spark 20/0  1")
		select("SparkPlayer")
	end
	local function useCrossbow()
		equip("Tense Crossbow")
		paste("Armour Piercing Rounds 20/0  1")
		select("ArmourPiercingBoltsPlayer")
	end
	local function join(always, lists)
		local all = { }
		for index, mods in ipairs(lists) do
			all[index] = { }
			for _, list in ipairs({ mods, always }) do
				for _, mod in ipairs(list) do
					table.insert(all[index], mod)
				end
			end
		end
		return all
	end

	local radius, second, third = skillData("radius", 22), { skillData("radiusSecondary", 13), skillData("radiusSecondaryLabel", "Second:") }, { skillData("radiusTertiary", 31), skillData("radiusTertiaryLabel", "Third:") }
	local areaMods = { { }, { { "AreaOfEffect", "INC", 33 } }, { { "AreaOfEffect", "MORE", 21 } }, { { "AreaOfEffect", "INC", -60 }, { "AreaOfEffect", "MORE", -30 } }, { { "AreaOfEffect", "MORE", -200 } }, { { "AreaOfEffect", "BASE", 7 } }, { { "AreaOfEffectPrimary", "INC", 40 }, { "AreaOfEffectSecondary", "INC", 50 }, { "AreaOfEffectTertiary", "INC", 60 } }, { { "AreaOfEffectRadius", "INC", 30 } }, { skillData("radiusExtra", 4) }, { { "AreaOfEffect", "INC", 33, ModFlag.Attack }, { "AreaOfEffect", "INC", 12, ModFlag.Spell } } }
	for index, always in ipairs({ { radius, skillData("radiusLabel", "First:") }, { radius, second[1], second[2] }, { radius, second[1], second[2], third[1], third[2] } }) do
		it("area with " .. index .. " radii", function()
			useSpell()
			tryMods(join(always, areaMods))
		end)
	end
	it("area of Molten Strike", function()
		useStaff()
		local always = { radius, second[1], third[1], third[2], skillData("projectileSpeedAppliesToMSAreaOfEffect", true) }
		tryMods(join(always, { { }, { { "AreaOfEffect", "INC", 60 } }, { { "AreaOfEffect", "MORE", 30 }, { "ProjectileSpeed", "INC", 40 } }, { { "ProjectileSpeed", "MORE", 25 } }, { { "ProjectileSpeed", "MORE", -90 } }, { skillData("radiusTertiary", 0), skillData("radiusSecondary", 0) } }))
	end)
	it("area of explosions with a random radius", function()
		useSpell()
		tryMods(join({ radius, third[1], third[2], skillData("radiusTertiaryBaseMargin", 30) }, { { }, { { "AreaOfEffect", "INC", 60 } }, { { "AreaOfEffectRadius", "MORE", 25 } }, { skillData("radiusTertiaryBaseMargin", 10) } }))
	end)
	it("area of the weapon range", function()
		for _, use in ipairs({ useStaff, useTwoWeapons }) do
			newBuild()
			use()
			tryMods({ { skillData("radiusIsWeaponRange", true) }, { skillData("radiusIsWeaponRange", true), { "MeleeWeaponRange", "BASE", 9, ModFlag.Mace } } })
		end
	end)

	it("skills that are disabled", function()
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		equip("Warmonger Bow")
		common.calculate()
		paste("Whirling Assault 20/0  1")
		select("WhirlingAssaultPlayer")
	end)
	it("armour break", function()
		useStaff()
		tryMods({ { { "ArmourBreakPerHit", "BASE", 40 } }, { { "ArmourBreakPerHit", "BASE", 40 }, { "ArmourBreakPerHit", "INC", 40 } }, { skillData("showAverage", true) } })
	end)

	it("Energy Blade", function()
		changeSkill("SparkPlayer", { name = "Energy Blade" })
		local always = { { "EnergyBladeMinLightning", "BASE", 30 }, { "EnergyBladeMaxLightning", "BASE", 91 }, { "EnergyBladeMinPhysical", "BASE", 5 }, { "EnergyBladeMaxPhysical", "BASE", 6 } }
		local lists = { { }, { { "EnergyBladeDamage", "INC", 37 } }, { { "EnergyBladeAttackSpeed", "INC", 25 } } }
		-- Preparing the build stops with an error for other weapons
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: NORMAL\nWarmonger Bow")
		build.itemsTab:AddDisplayItem()
		runCallback("OnFrame")
		paste("Lightning Arrow 20/0  1")
		paste("skillId:SparkPlayer Spark 20/0  1")
		select("LightningArrowPlayer")
		tryMods(lists, { }, always)
		newBuild()
		paste("skillId:SparkPlayer Spark 20/0  1")
		tryMods(lists, { }, always)
	end)

	it("Decay", function()
		useSpell()
		local decay = { skillData("decay", 90) }
		tryMods(join(decay, {
			{ }, { { "Damage", "INC", 20 } }, { { "ChaosDamage", "MORE", 30 } }, { { "DotMultiplier", "BASE", 25 } }, { { "ChaosDotMultiplier", "BASE", 26 } }, { { "DotMultiplier", "OVERRIDE", 80 } }, { { "ChaosDotMultiplier", "BASE", 26, ModFlag.Dot } }, { { "ChaosDamage", "INC", 27, 0, 0 }, { "Damage", "INC", 28, ModFlag.Dot }, { "Damage", "INC", 29, ModFlag.Hit } },
			{ { "BuffExpireFaster", "MORE", 40, enemy = true } }, { { "ChaosResist", "BASE", 30, enemy = true } }, { { "ChaosDamageTaken", "INC", 12, enemy = true }, { "ChaosDamageTakenOverTime", "MORE", 13, enemy = true } }, { { "DamageTaken", "MORE", 14, enemy = true }, { "DamageTakenOverTime", "INC", 15, enemy = true } }, { flag("EnemyChaosResistEqualToYours"), { "ChaosResist", "BASE", 20 } },
			{ flag("DealNoChaos") }, { flag("DealNoDamageOverTime") }, { { "TotalDecay", "BASE", 90 } },
		}))
		for _, mode in ipairs({ "BUFFED", "UNBUFFED" }) do
			build.calcsTab.input.misc_buffMode = mode
			common.calculate()
			tryMods({ decay, { skillData("ChaosDot", 20) } })
		end
	end)
	it("Decay from skills", function()
		for _, mods in ipairs({ { { "DecayInflicted", "BASE", 50 } }, { { "ChaosDecay", "BASE", 40 } } }) do
			newBuild()
			useSpell()
			tryMods({ mods, { skillData("ChaosDotIfDecay", 60), skillData("ChaosDot", 40) } }, { decayInflictedPerSecond = 9000 })
		end
	end)

	local ground = { "DropsBurningGround", "BASE", 80 }
	it("burning ground of movement", function()
		useStaff()
		tryMods({
			{ ground }, { ground, { "FireDamage", "INC", 20 } }, { ground, { "ElementalDamage", "MORE", 30 } }, { ground, { "Damage", "INC", 21 } }, { ground, { "Damage", "INC", 21, ModFlag.Dot } }, { ground, { "Damage", "INC", 21, ModFlag.Attack } }, { ground, { "DotMultiplier", "BASE", 25 } }, { ground, { "FireDotMultiplier", "BASE", 26 } }, { ground, { "DotMultiplier", "OVERRIDE", 80 } }, { ground, { "FireResist", "BASE", 30, enemy = true } },
			{ ground, { "FireDamageTaken", "INC", 12, enemy = true }, { "ElementalDamageTaken", "MORE", 13, enemy = true } }, { ground, { "FireDamageTakenOverTime", "MORE", 13, enemy = true }, { "ElementalDamageTaken", "INC", 14, enemy = true } }, { ground, flag("DealNoFire") }, { ground, flag("DealNoDamageOverTime") },
			{ ground, { "EnemyIgniteChance", "BASE", 100 }, { "IgniteDpsAsBurningGround", "MAX", 40 }, { "FireMin", "BASE", 90000 }, { "FireMax", "BASE", 90000 } }, { ground, { "EnemyIgniteChance", "BASE", 100 }, { "IgniteDpsAsBurningGround", "MAX", 1 } },
		})
		build.calcsTab.input.misc_buffMode = "UNBUFFED"
		common.calculate()
		tryMods({ { ground } })
	end)

	local dots = { }
	for index, damageType in ipairs(types) do
		dots[index] = skillData(damageType .. "Dot", 30 + index)
	end
	local dotLists = { { }, { { "Damage", "INC", 20 } }, { { "Damage", "MORE", 21 } }, { { "ElementalDamage", "INC", 22 }, { "ElementalDamage", "MORE", 23 } }, { { "DotMultiplier", "BASE", 24 } }, { { "DotMultiplier", "OVERRIDE", 90 } }, { flag("dotIsHeraldOfAsh"), { "Damage", "INC", 25 }, { "Damage", "INC", 12, ModFlag.Dot } }, { flag("DealNoDamageOverTime") }, { { "ElementalDamageTaken", "INC", 26, enemy = true }, { "ElementalDamageTaken", "MORE", 27, enemy = true } }, { { "PhysicalDamageReduction", "BASE", 28, enemy = true } }, { { "PhysicalDamageReduction", "BASE", -28, enemy = true } }, { { "PhysicalDamageReduction", "BASE", 280, enemy = true } }, { { "Damage", "MORE", 90000000 } } }
	for _, damageType in ipairs(types) do
		for _, mods in ipairs({
			{ { damageType .. "Damage", "INC", 31 }, { damageType .. "Damage", "MORE", 32 } }, { { damageType .. "DotMultiplier", "BASE", 33 } }, { { damageType .. "DamageTaken", "INC", 34, enemy = true }, { damageType .. "DamageTakenOverTime", "MORE", 35, enemy = true } }, { { damageType .. "Resist", "BASE", 36, enemy = true } }, { flag("DealNo" .. damageType) }, { flag("Enemy" .. damageType .. "ResistEqualToYours"), { damageType .. "Resist", "BASE", 37 } }, { skillData(damageType .. "DotIfDecay", 38) },
		}) do
			dotLists[#dotLists + 1] = mods
		end
	end
	for _, use in ipairs({ useStaff, useSpell }) do
		it("damage over time, " .. (use == useStaff and "attack" or "spell"), function()
			use()
			tryMods(dotLists, { }, dots)
		end)
		it("what damage over time counts as, " .. (use == useStaff and "attack" or "spell"), function()
			use()
			for _, name in ipairs({ "Area", "Projectile", "Spell", "Attack", "Hit" }) do
				local always = { dots[4], { "Damage", "INC", 30, ModFlag[name] }, { "DamageTaken", "INC", 17, ModFlag[name], enemy = true } }
				tryMods({ { }, { skillData("dotIs" .. name, true) } }, { }, always)
			end
			tryMods({ { { "Damage", "INC", 20, ModFlag.Dot }, { "Damage", "INC", 25, ModFlag.Hit } } }, { }, dots)
		end)
	end
	it("extra damage while the enemy has Decay", function()
		useSpell()
		tryMods({ { skillData("ChaosDotIfDecay", 60), skillData("ChaosDot", 40) }, { skillData("ChaosDotIfDecay", 60) }, { skillData("FireDotIfDecay", 60), flag("DealNoFire") } }, { conditionEnemyDecayed = true, decayInflictedPerSecond = 9000 }, { flag("DecayInteraction"), { "Condition:Decayed", "FLAG", true, enemy = true } })
	end)
	it("damage over time of auras", function()
		changeSkill("SparkPlayer", { types = { "Aura" } })
		useSpell()
		tryMods({ { }, { { "AuraEffect", "INC", 30 } }, { { "Magnitude", "INC", 40 } }, { { "AuraEffect", "INC", 30, ModFlag.Dot } } }, { }, dots)
		changeSkill("SparkPlayer", { types = { "RemoteMined" } })
		common.calculate()
		tryMods({ { { "AuraEffect", "INC", 30 } } }, { }, dots)
	end)
	it("damage over time that the skill sets itself", function()
		changeSkill("SparkPlayer", { func = { name = "preDotFunc", call = function(skill, output)
			output.FireDot = 50
			output.ColdDot = 0
			output.ChaosDot = -5
		end } })
		useSpell()
		tryMods({ { }, dots, { dots[4] }, { dots[3] }, { dots[4], { "Damage", "MORE", 90000000 } }, { flag("DealNoDamageOverTime") } })
	end)
	for _, kind in ipairs({ { name = "stacks" }, { name = "traps", flags = { "trap" }, types = { "ThrowsTrap" } }, { name = "mines", flags = { "mine" } } }) do
		it("damage over time that stacks, " .. kind.name, function()
			changeSkill("SparkPlayer", kind)
			useSpell()
			tryMods({ { }, { { "DPS", "MORE", 40 } }, { { "QuantityMultiplier", "BASE", 3 } }, { { "Damage", "MORE", 90000000 } }, { { "Speed", "INC", 50 }, { "Duration", "INC", 30 } } }, { }, { dots[4], flag("DotCanStack"), { "Duration", "BASE", 4 }, { "TrapThrowingTime", "BASE", 0.6 }, { "MineLayingTime", "BASE", 0.4 }, { "TrapThrowingSpeed", "INC", 31 }, { "MineLayingSpeed", "INC", 32 } })
		end)
	end
	it("damage over time of the ground and of totems", function()
		local ignite, poison = { { "EnemyIgniteChance", "BASE", 100 }, { "IgniteDpsAsBurningGround", "MAX", 40 }, { "FireMin", "BASE", 900000 }, { "FireMax", "BASE", 900000 } }, { { "PoisonChance", "BASE", 100 }, { "PoisonDpsAsCausticGround", "MAX", 40 }, { "ChaosMin", "BASE", 900000 }, { "ChaosMax", "BASE", 900000 } }
		useSpell()
		tryMods({ { flag("dotIsBurningGround") }, { flag("dotIsCausticGround") }, { flag("dotIsBurningGround"), ground } }, { }, dots)
		for _, always in ipairs({ ignite, poison }) do
			tryMods({ { flag("dotIsBurningGround"), dots[4] }, { flag("dotIsCausticGround"), dots[5] }, { flag("dotIsBurningGround"), dots[4], { "Damage", "MORE", 9000, ModFlag.Dot } }, { flag("dotIsCausticGround"), dots[5], { "Damage", "MORE", 9000, ModFlag.Dot } } }, { }, always)
		end
		changeSkill("SparkPlayer", { flags = { "totem" } })
		common.calculate()
		tryMods({ { flag("DotCanStackAsTotems") }, { } }, { }, dots)
	end)

	it("resistances of a party member", function()
		useSpell()
		local party = build.partyTab.actor
		party.modDB:NewMod("EnemyFireResistEqualToYours", "FLAG", true, "Case")
		party.output.FireResist = 61
		tryMods({ dots, { dots[4], { "FireResist", "OVERRIDE", 12, enemy = true } } })
		party.output.FireResist = nil
		party.modDB.mods.EnemyFireResistEqualToYours = nil
		tryMods({ { flag("DoNotChangeMaxResFromConfig", true), { "FireResist", "BASE", 900, enemy = true } }, { { "FireResist", "BASE", 900, enemy = true } }, { { "FireResist", "BASE", -900, enemy = true } }, { { "FireResist", "MORE", -300, enemy = true }, { "FireResist", "BASE", 30, enemy = true } } }, { enemyFireResist = 95 }, dots)
	end)

	local allCosts = { }
	for _, name in ipairs({ "Mana", "Life", "ES", "Rage", "Ward" }) do
		allCosts[#allCosts + 1] = { name .. "CostBase", "BASE", 11 }
	end
	local protects = flag("EnergyShieldProtectsMana")
	for _, use in ipairs({ { "attack", useStaff }, { "spell", useSpell }, { "crossbow", useCrossbow } }) do
		it("cost per second, " .. use[1], function()
			use[2]()
			tryMods({
				{ }, { protects }, { { "RepeatCount", "BASE", 2 } }, { skillData("cooldown", 2) }, { skillData("cooldown", 2), { "Speed", "MORE", -100 } }, { { "Speed", "MORE", -100 } }, { skillData("triggered", true), skillData("triggerRate", 2) }, { flag("HasNoCost") }, { { "ManaPerMinuteCostBase", "BASE", 90 } }, { { "ManaPerMinuteCostBase", "BASE", 90 }, protects }, { { "ManaCostAsEnergyShieldCost", "BASE", 30 }, protects }, { { "ManaCostAsEnergyShieldCost", "BASE", 30 } },
				{ { "ChanceToNotConsumeAmmo", "BASE", 100 } }, { flag("HasSeals"), flag("DamageSeal"), flag("UseMaxUnleash"), skillData("hitTimeOverride", 1.5), { "SealCount", "BASE", 3 } }, { flag("HasSeals"), flag("DamageSeal"), skillData("hitTimeOverride", 1.5) },
			}, { }, allCosts)
		end)
	end
	for _, change in ipairs({ { flags = { "trap" } }, { flags = { "mine" } }, { flags = { "totem" } }, { flags = { "trap", "mine" } } }) do
		it("cost per second, " .. table.concat(change.flags, " and "), function()
			changeSkill("SparkPlayer", change)
			useSpell()
			tryMods({ { }, { skillData("cooldown", 2) }, { skillData("trapCooldown", 3) }, { { "RepeatCount", "BASE", 2 } }, { skillData("cooldown", 2), { "TotemPlacementTime", "BASE", 0.5 } }, { skillData("cooldown", 2), { "TotemPlacementSpeed", "MORE", -100 } } }, { }, { allCosts[1], allCosts[2], { "TrapThrowingTime", "BASE", 0.6 }, { "MineLayingTime", "BASE", 0.4 } })
		end)
	end

	it("damage to yourself", function()
		useStaff()
		local trauma = { flag("HasTrauma"), { "TraumaDuration", "BASE", 6 }, { "TraumaSelfDamageTakenLife", "BASE", 21 } }
		tryMods({ { }, { { "Multiplier:TraumaStacks", "BASE", 4 } }, { { "PhysicalDamageTakenAsFire", "BASE", 30 } }, { { "DamageTaken", "INC", 14 } } }, { }, trauma)
		tryMods({ { skillData("fireDamagePerFlame", 30) }, { skillData("fireDamagePerFlame", 30), { "Multiplier:SacrificialFlame", "BASE", 5 } }, { skillData("fireDamagePerFlame", 30), { "FireResist", "BASE", 40 } } })
		tryMods({ { { "TraumaSelfDamageTakenLife", "BASE", 21 } } })
		configure({ }, function(modList)
			-- Only skills that have it themselves deal the damage
			modList:NewMod("HasTrauma", "FLAG", true, "Case")
		end)
		for _, damageType in ipairs({ "physical", "chaos" }) do
			newBuild()
			changeSkill("SparkPlayer", { name = "Summon Skeletons", flags = { "minion" }, types = { "CreatesMinion" } })
			useSpell()
			tryMods({ { }, { { "HeartboundLoopSelfDamage", "LIST", { baseDamage = 350, damageType = damageType } } }, { { "HeartboundLoopSelfDamage", "LIST", { baseDamage = 350, damageType = damageType } }, { "HeartboundLoopSelfDamage", "LIST", { baseDamage = 40, damageType = damageType } }, { "MinionPerCastCount", "BASE", 2 } } })
			common.restore()
		end
	end)
	it("damage to yourself of Trauma support", function()
		equip("Wrapped Quarterstaff" .. everyType)
		paste("Whirling Assault 20/0  1")
		select("WhirlingAssaultPlayer")
		tryMods({ { }, { { "Multiplier:TraumaStacks", "BASE", 4 } }, { { "TraumaSelfDamageTakenLife", "BASE", 21 } } })
	end)

	it("parry", function()
		useStaff()
		local parry = { skillData("parryDebuffBaseMagnitude", 50), skillData("parryDebuffDuration", 2), skillData("parryRangeNonProj", 3), skillData("parryRangeProj", 9) }
		tryMods({
			{ }, { { "ParryDebuffMagnitude", "INC", 30 } }, { { "ParryDebuffMagnitude", "MORE", 20 }, { "DebuffEffect", "INC", 15 } }, { { "ParryDebuffDuration", "INC", 40 } }, { { "BuffExpireFaster", "MORE", 40, enemy = true } }, { { "BuffExpireFaster", "MORE", -90, enemy = true } }, { { "ParryRangeNonProj", "INC", 25 }, { "ParryRangeProj", "INC", 35 } },
		}, { }, parry)
		tryMods({ { parry[1] }, { parry[1], { "ParryDebuffMagnitude", "INC", 30 } }, { { "ParryDebuffMagnitude", "INC", 30 } }, { parry[2] }, { parry[3] }, { parry[4] }, { skillData("parryDebuffDuration", 0) } })
	end)

	local ailments = { { "BleedChance", "BASE", 70 }, { "PoisonChance", "BASE", 60 }, { "EnemyIgniteChance", "BASE", 50 } }
	local stacking = { flag("BleedCanStack"), flag("PoisonCanStack"), flag("IgniteCanStack"), { "BleedStacks", "BASE", 2 } }
	for _, use in ipairs({ { "one weapon", useStaff }, { "two weapons", useTwoWeapons }, { "spell", useSpell } }) do
		it("combined DPS, " .. use[1], function()
			use[2]()
			local average = skillData("showAverage", true)
			local lists = {
				{ }, { average }, { dots[4] }, { average, dots[4] }, stacking, { average, stacking[1], stacking[2], stacking[3], stacking[4] }, { average, stacking[1] }, { average, stacking[2] }, { flag("CannotBleed") }, { flag("CannotBleed"), average }, { skillData("decay", 90) }, { ground }, { { "PoisonDpsAsCausticGround", "MAX", 40 } }, { flag("CanCull") }, { { "LifeReservationPercent", "BASE", 25, enemy = true } }, { flag("CanCull"), { "LifeReservationPercent", "BASE", 25, enemy = true }, dots[4] },
				{ { "Damage", "MORE", 90000000 } }, { { "Damage", "MORE", 90000000 }, average }, { dots[4], flag("DotCanStack"), { "Duration", "BASE", 4 } },
			}
			tryMods(lists, { }, ailments)
		end)
	end
	it("combined DPS of explosions", function()
		changeSkill("SparkPlayer", { flags = { "monsterExplode" } })
		useSpell()
		tryMods({ { skillData("PhysicalEffectiveExplodePercentage", 5), skillData("FireEffectiveExplodePercentage", 3) }, { skillData("PhysicalEffectiveExplodePercentage", 5), skillData("showAverage", true) } }, { enemyLevel = 80 }, ailments)
	end)

	it("modifiers for one type of skill", function()
		useStaff()
		local always = { dots[4], radius, second[1], third[1], skillData("projectileSpeedAppliesToMSAreaOfEffect", true), skillData("parryDebuffBaseMagnitude", 50), skillData("parryDebuffDuration", 2), skillData("parryRangeProj", 9), flag("HasTrauma"), { "TraumaDuration", "BASE", 6 }, { "TraumaSelfDamageTakenLife", "BASE", 21 }, { "ArmourBreakPerHit", "BASE", 9 } }
		for _, mod in ipairs({ { "ProjectileSpeed", "INC", 40 }, { "ParryRangeProj", "INC", 41 }, { "ParryDebuffMagnitude", "INC", 42 }, { "ParryDebuffDuration", "INC", 43 }, { "ArmourBreakPerHit", "INC", 44 }, { "AreaOfEffect", "INC", 45 }, { "Magnitude", "INC", 46 } }) do
			configure({ }, function(modList)
				for _, other in ipairs(always) do
					modList:NewMod(other[1], other[2], other[3], "Case always")
				end
				modList:NewMod(mod[1], mod[2], mod[3], "Case", { type = "SkillType", skillType = SkillType.Attack })
			end)
		end
		tryMods({ { { "ElementalResist", "BASE", 31, enemy = true } }, { { "ElementalResist", "INC", 32, enemy = true }, { "FireResist", "BASE", 33, enemy = true } }, { flag("dotIsHeraldOfAsh"), { "ElementalDamage", "INC", 34 } }, { skillData("PhysicalDot", 3) }, { { "Life", "BASE", 1 }, { "ManaCostBase", "BASE", 2 } } }, { }, always)
	end)
end)
