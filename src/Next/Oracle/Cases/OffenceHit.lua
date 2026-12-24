-- Path of Building
--
-- Module: Oracle Offence Hit Cases
-- Damage of hits: warcries, boosts, critical hits, enemy defences, leech and DPS. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/OffenceHit.lua. The engines are what is compared.
--
describe("Offence hit", function()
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
	-- One list for each modifier
	local function each(...)
		local lists = { { } }
		for index, mod in ipairs({ ... }) do
			lists[index + 1] = { mod }
		end
		return lists
	end
	local everyType = "\nAdds 41 to 83 Physical Damage\nAdds 5 to 9 Fire Damage\nAdds 3 to 7 Cold Damage\nAdds 1 to 30 Lightning Damage\nAdds 7 to 11 Chaos Damage"
	local function useStaff()
		equip("Wrapped Quarterstaff" .. everyType)
		paste("Whirling Assault 20/0  1")
		select("WhirlingAssaultPlayer")
	end
	local function useTwoWeapons()
		equip("Wooden Club\nAdds 40 to 80 Physical Damage\nAdds 4 to 9 Cold Damage\n20% increased Attack Speed", "Weapon 1")
		equip("Smithing Hammer\nAdds 5 to 9 Physical Damage\nAdds 11 to 31 Fire Damage\n30% increased Critical Hit Chance", "Weapon 2")
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		select("MeleeMaceMacePlayer")
	end
	local function useSpell()
		paste("Spark 20/0  1")
		select("SparkPlayer")
	end
	local setups = { useStaff, useTwoWeapons, useSpell }
	-- Declares a case for each of them. What comes after onEach in a case is only for the last one.
	local setup
	local function itEach(name, func)
		for index, kind in ipairs({ "one weapon", "two weapons", "spell" }) do
			it(name .. ", " .. kind, function()
				setup = index
				func(index == #setups)
			end)
		end
	end
	local function onEach(lists, config, always)
		newBuild()
		setups[setup]()
		tryMods(lists, config, always)
	end

	-- What a warcry exerts. Two of them have been in the code since before Path of Exile 2, so other warcries get their name.
	local warcries = {
		{ gem = "Ancestral Cry", id = "AncestralCryPlayer", uses = "NumAncestralExerts" }, { gem = "Infernal Cry", id = "InfernalCryPlayer", uses = "NumInfernalEmpowers" }, { gem = "Seismic Cry", id = "SeismicCryPlayer", uses = "NumSeismicExerts" },
		{ gem = "Infernal Cry", id = "InfernalCryPlayer", name = "Intimidating Cry", uses = "NumIntimidatingExerts" }, { gem = "Infernal Cry", id = "InfernalCryPlayer", name = "Rallying Cry", uses = "NumRallyingExerts" }, { gem = "Infernal Cry", id = "InfernalCryPlayer", name = "Battlemage's Cry", uses = "NumBattlemageExerts" },
	}
	for index, warcry in ipairs(warcries) do
		it("warcry " .. (warcry.name or warcry.gem), function()
			if warcry.name then
				changeSkill(warcry.id, { name = warcry.name })
			end
			changeSkill("MeleeMaceMacePlayer", { types = { "MeleeSingleTarget", "Slam" } })
			local always = { { warcry.uses, "BASE", 3 }, { "SeismicMoreAoE", "BASE", 35 }, { "RallyingExertMoreDamagePerAlly", "BASE", 4 }, { "InfernalExtraFireDamage", "BASE", 21 }, { "EmpoweredIncrease", "INC", 45 } }
			local lists = {
				{ }, { { warcry.uses, "BASE", 90 } }, { { "InstantWarcry", "FLAG", true } }, { { "Condition:WarcryMaxHit", "FLAG", true } }, { { "AdditionalCooldownUses", "BASE", 2 } }, { { "Multiplier:NearbyAlly", "BASE", 3 } }, { { "Multiplier:NearbyAlly", "BASE", 9 }, { "Condition:WarcryMaxHit", "FLAG", true } },
				{ { "ExertDoubleDamageChance", "BASE", 30 }, { "DoubleDamageChance", "BASE", 15 }, { "SelfDoubleDamageChance", "BASE", 5, enemy = true } }, { { "ExertDoubleDamageChance", "BASE", 130 } }, { { "TripleDamageChance", "BASE", 25 } }, { { "MaxEmpoweredUptimeRatio", "FLAG", true } },
			}
			for _, setup in ipairs({ useStaff, useTwoWeapons }) do
				newBuild()
				setup()
				paste(warcry.gem .. " 20/0  1")
				tryMods(lists, { }, always)
			end
			for _, kind in ipairs(index == 2 and { "Triggered", "Retaliation" } or { }) do
				changeSkill("MeleeMaceMacePlayer", { types = { kind } })
				common.calculate()
				tryMods({ { } }, { }, always)
			end
			if index == 6 then
				newBuild()
				useSpell()
				paste(warcry.gem .. " 20/0  1")
				tryMods({ { } }, { }, always)
			end
		end)
	end

	it("several warcries", function()
		changeSkill("MeleeMaceMacePlayer", { types = { "MeleeSingleTarget", "Slam" } })
		changeSkill("AncestralCryPlayer", { name = "Intimidating Cry" })
		changeSkill("SeismicCryPlayer", { name = "Rallying Cry" })
		useTwoWeapons()
		for _, gem in ipairs({ "Infernal Cry", "Ancestral Cry", "Seismic Cry" }) do
			paste(gem .. " 20/0  1")
		end
		paste("Infernal Cry 1/0  1")
		local always = { { "NumInfernalEmpowers", "BASE", 2 }, { "NumIntimidatingExerts", "BASE", 3 }, { "NumRallyingExerts", "BASE", 4 }, { "RallyingExertMoreDamagePerAlly", "BASE", 4 }, { "Multiplier:NearbyAlly", "BASE", 3 }, { "AncestralBoostMoreDamage", "BASE", 25 } }
		tryMods({ { }, { { "Condition:WarcryMaxHit", "FLAG", true } }, { { "FistOfWarCooldown", "BASE", 6 } } }, { }, always)
	end)

	it("ancestral boosts", function()
		changeSkill("MeleeMaceMacePlayer", { types = { "Slam" } })
		changeSkill("WhirlingAssaultPlayer", { types = { "Slam" } })
		local fistOfWar, call, empowerment = { "FistOfWarCooldown", "BASE", 2.5 }, { "AncestralCallCooldown", "BASE", 1.7 }, { "AncestralEmpowerment", "FLAG", true }
		local always = { { "AncestralBoostMoreDamage", "BASE", 25 }, { "AncestralBoostDamage", "INC", 33 }, { "AncestralBoostAreaOfEffect", "INC", 41 }, { "EmpoweredIncrease", "INC", 45 }, skillData("radius", 20) }
		local lists = { { }, { fistOfWar }, { call }, { empowerment }, { fistOfWar, call }, { fistOfWar, empowerment }, { fistOfWar, call, empowerment }, { fistOfWar, { "Speed", "MORE", -80 } }, { call, { "Speed", "MORE", -80 } }, { fistOfWar, empowerment, { "Speed", "MORE", -80 } } }
		local maximum = { always[1], always[2], always[3], always[4], always[5], { "Condition:WarcryMaxHit", "FLAG", true } }
		for _, setup in ipairs({ useStaff, useTwoWeapons }) do
			newBuild()
			setup()
			tryMods(lists, { }, always)
			tryMods({ lists[2], lists[3], lists[4], lists[6] }, { }, maximum)
			tryMods({ { fistOfWar, { "MaxBoostedUptimeRatio", "FLAG", true } }, { fistOfWar, { "MaxEmpoweredUptimeRatio", "FLAG", true } }, { { "MaxBoostedUptimeRatio", "FLAG", true } } }, { }, always)
		end
		for _, kind in ipairs({ "Vaal", "Channel" }) do
			changeSkill("MeleeMaceMacePlayer", { types = { kind } })
			common.calculate()
			tryMods({ { fistOfWar, call }, { fistOfWar, empowerment } }, { }, always)
		end
		common.restore()
		common.calculate()
		tryMods({ { fistOfWar, call }, { fistOfWar, empowerment } }, { }, always)
		-- The only ones that it makes stronger
		newBuild()
		changeSkill("SparkPlayer", { types = { "Slam" } })
		useSpell()
		tryMods(lists, { }, always)
		tryMods({ lists[2], lists[3], lists[4], lists[6] }, { }, maximum)
	end)

	itEach("Ruthless", function()
		local always = { { "RuthlessBlowMaxCount", "BASE", 3 }, { "RuthlessBlowStunMultiplier", "BASE", 80 } }
		for _, mode in ipairs({ "AVERAGE", "MAX" }) do
			onEach({ { }, { { "RuthlessBlowMaxCount", "BASE", 3 } } }, { ruthlessSupportMode = mode }, always)
		end
	end)

	itEach("critical hits", function(isLast)
		local function flag(name) return { name, "FLAG", true } end
		local lists = {
			{ }, { flag("NeverCrit") }, { flag("CritChanceLucky") }, { flag("BifurcateCrit") }, { flag("InevitableCriticalHits") }, { flag("BifurcateCrit"), flag("InevitableCriticalHits") }, { flag("CritChanceLucky"), flag("InevitableCriticalHits") }, { flag("CritChanceLucky"), flag("BifurcateCrit") }, { flag("NoCritMultiplier") },
			{ { "CritChance", "OVERRIDE", 100 } }, { { "CritChance", "OVERRIDE", 37 } }, { { "CritChanceBase", "OVERRIDE", 14 } }, { flag("BaseCritFromMainHand") }, { flag("BaseCritFromMainHand"), { "CritChance", "BASE", 3 } }, { { "CritChance", "BASE", 3.123 }, { "CritChance", "INC", 37 }, { "CritChance", "MORE", 21 } }, { { "CritChance", "INC", 9000 } },
			{ { "CritChance", "BASE", 40 }, { "CritChance", "INC", 300 }, { "CritChance", "MORE", 20 } }, { { "CritChance", "INC", -100 } }, { { "CritChance", "INC", -200 } }, { { "CritChance", "INC", -100 }, flag("InevitableCriticalHits") }, { { "CritChanceCap", "OVERRIDE", 30 }, { "CritChance", "INC", 9000 } }, { { "CritChance", "OVERRIDE", 0 }, flag("BifurcateCrit") }, { { "CritChanceCap", "BASE", 20 }, { "CritChance", "INC", 9000 } },
			{ { "SelfCritChance", "BASE", 4, enemy = true } }, { { "SelfCritChance", "INC", 40, enemy = true } }, { { "SelfCritMultiplier", "BASE", 35, enemy = true } }, { { "SelfCritMultiplier", "INC", 25, enemy = true } }, { { "SelfCritMultiplier", "INC", 25, enemy = true }, flag("BifurcateCrit") }, { { "SelfCritMultiplier", "BASE", -900, enemy = true } },
			{ { "CritMultiplier", "BASE", 71 }, { "CritMultiplier", "INC", 19 }, { "CritMultiplier", "MORE", 23 } }, { { "CritMultiplier", "OVERRIDE", 240 } }, { { "CritMultiplier", "BASE", 71 }, { "CritMultiplierAppliesToDegen", "BASE", 40 } }, { { "CritMultiplier", "BASE", -900 } }, { { "CritMultiplier", "BASE", 233 }, flag("InevitableCriticalHits") },
			{ { "AccuracyVsEnemy", "MORE", -80 } }, { { "AccuracyVsEnemy", "MORE", -80 }, flag("CritChanceLucky"), flag("BifurcateCrit") },
		}
		onEach(lists, { }, { { "CritChance", "BASE", 5 } })
		if not isLast then
			return
		end
		-- Without enemies
		build.calcsTab.input.misc_buffMode = "UNBUFFED"
		common.calculate()
		tryMods({ lists[1], lists[3], lists[4], lists[5], lists[24] })
	end)

	it("critical hits of repeats", function()
		local final = { "SpellSkillsCannotDealCriticalStrikesExceptOnFinalRepeat", "FLAG", true }
		local certain = { "SpellSkillsAlwaysDealCriticalStrikesOnFinalRepeat", "FLAG", true }
		useSpell()
		tryMods({ { final } })
		for _, mode in ipairs({ "None", "AVERAGE", "FINAL" }) do
			tryMods({ { final, certain, { "RepeatCount", "BASE", 2 } } }, { repeatMode = mode })
		end
	end)

	it("critical hits of someone else", function()
		useStaff()
		tryMods(each({ "MainHandCritIsEqualToPartyMember", "FLAG", true }))
		local function setPartyMember(output, weapon)
			local actor = build.partyTab.actor
			actor.output, actor.weaponData1 = output, weapon
			tryMods({ { { "MainHandCritIsEqualToPartyMember", "FLAG", true } } })
		end
		local actor = build.partyTab.actor
		local output, weapon = actor.output, actor.weaponData1
		setPartyMember(output, { CritChance = 9 })
		setPartyMember({ MainHand = { CritChance = 33 } })
		actor.output, actor.weaponData1 = output, weapon
		for _, weaponOfParent in ipairs({ "Rattling Sceptre\nImplicits: 1\nGrants Skill: Level 10 Skeletal Warrior Minion" }) do
			newBuild()
			equip(weaponOfParent)
			common.calculate()
			for _, name in ipairs({ "MainHandCritIsEqualToParent", "AttackCritIsEqualToParentMainHand" }) do
				tryMods({ { { "MinionModifier", "LIST", { mod = modLib.createMod(name, "FLAG", true, "Case") } } }, { { "MinionModifier", "LIST", { mod = modLib.createMod(name, "FLAG", true, "Case") } }, { "CritChance", "BASE", 11 } } })
			end
		end
	end)

	itEach("double and triple damage", function()
		onEach({
			{ { "DoubleDamageChance", "BASE", 23 } }, { { "TripleDamageChance", "BASE", 17 } }, { { "DoubleDamageChance", "BASE", 23 }, { "TripleDamageChance", "BASE", 17 } }, { { "DoubleDamageChanceOnCrit", "BASE", 60 }, { "CritChance", "BASE", 20 } }, { { "TripleDamageChanceOnCrit", "BASE", 130 }, { "CritChance", "BASE", 20 } },
			{ { "DoubleDamageChance", "BASE", 300 } }, { { "TripleDamageChance", "BASE", 300 }, { "DoubleDamageChance", "BASE", 23 } }, { { "SelfDoubleDamageChance", "BASE", 12, enemy = true } }, { { "SelfTripleDamageChance", "BASE", 12, enemy = true } }, { { "TripleDamageChance", "BASE", 0 }, { "SelfTripleDamageChance", "BASE", 12, enemy = true } }, { { "DoubleDamageChanceOnCrit", "BASE", 160 }, { "CritChance", "BASE", 20 } },
		})
	end)

	itEach("aftershocks and overlapping triggers", function()
		changeSkill("MeleeMaceMacePlayer", { types = { "Slam" } })
		changeSkill("WhirlingAssaultPlayer", { types = { "Slam" } })
		onEach({
			{ }, { { "AftershockChance", "BASE", 35 } }, { { "AftershockChance", "BASE", 135 }, { "DPS", "MORE", 30 } }, { { "AftershockChance", "BASE", 35 }, skillData("cannotCauseAftershock", true) }, { skillData("dpsMultiplier", 1.7) }, { { "DPS", "INC", 20 } }, { { "QuantityMultiplier", "BASE", 3 } },
			{ skillData("triggerOverlapsDuration", true), skillData("triggered", true), skillData("triggerRate", 3), { "Duration", "BASE", 4 } }, { skillData("triggerOverlapsDuration", true), { "Duration", "BASE", 4 } }, { skillData("triggerOverlapsDuration", true), skillData("triggerRate", 3) },
		})
	end)

	itEach("culling and reservation", function(isLast)
		local lists = {
			{ { "CanCull", "FLAG", true } }, { { "CritCanCull", "FLAG", true } }, { { "CanCull", "FLAG", true }, { "CullPercent", "INC", 35 } }, { { "CullPercent", "OVERRIDE", 12 } }, { { "CriticalCullPercent", "OVERRIDE", 24 } }, { { "CriticalCullPercent", "OVERRIDE", 24 }, { "CullPercent", "OVERRIDE", 12 } }, { { "CritCanCull", "FLAG", true }, { "CanCull", "FLAG", true } },
			{ { "LifeReservationPercent", "BASE", 25, enemy = true } },
		}
		onEach(lists)
		if not isLast then
			return
		end
		for _, condition in ipairs({ "Condition:Unique", "Condition:RareOrUnique" }) do
			tryMods({ lists[1], lists[2] }, { }, { { condition, "FLAG", true, enemy = true } })
		end
		tryMods({ lists[1], lists[2] }, { enemyIsBoss = "None" })
		changeSkill("SparkPlayer", { flags = { "fakeHit" } })
		common.calculate()
		tryMods({ lists[1], lists[4], lists[5] })
	end)

	itEach("added, gained and converted damage", function()
		local lists = {
			{ { "AddedDamage", "MORE", 60 } }, { { "AddedPhysicalDamage", "INC", 25 }, { "AddedFireDamage", "MORE", -40 } }, { skillData("baseMultiplier", 1.3) }, { { "PhysicalMin", "BASE", 11 }, { "PhysicalMax", "BASE", 29 } }, { { "SelfChaosMin", "BASE", 3, enemy = true }, { "SelfChaosMax", "BASE", 8, enemy = true } },
			{ { "DamageGainAsFire", "BASE", 20 }, { "DamageAsCold", "BASE", 10 } }, { { "PhysicalDamageGainAsChaos", "BASE", 35 }, { "FireDamageAsCold", "BASE", 12 } }, { { "ElementalDamageAsChaos", "BASE", 9 }, { "ElementalDamageGainAsPhysical", "BASE", 13 } }, { { "NonChaosDamageAsChaos", "BASE", 7 }, { "NonChaosDamageGainAsChaos", "BASE", 14 } },
			{ { "SkillDamageGainAsLightning", "BASE", 21 }, { "SkillPhysicalDamageGainAsCold", "BASE", 8 } }, { { "SkillElementalDamageGainAsFire", "BASE", 19 }, { "SkillNonChaosDamageGainAsChaos", "BASE", 6 } }, { { "DamageGainAsFire", "BASE", -20 } }, { { "DamageGainAsFire", "BASE", 20 }, { "PhysicalDamageGainAsCold", "BASE", 15 }, { "DamageGainIsOnlyCold", "FLAG", true } },
			{ { "PhysicalDamageConvertToFire", "BASE", 45 }, { "FireDamageGainAsChaos", "BASE", 30 } }, { { "PhysicalDamageConvertToFire", "BASE", 100 }, { "LightningDamageConvertToCold", "BASE", 100 }, { "DamageGainAsPhysical", "BASE", 12 } }, { { "DamageConvertToChaos", "BASE", 40 }, { "ChaosDamageGainAsLightning", "BASE", 25 } },
		}
		onEach(lists)
		onEach({ { } }, { }, { { "LightningMin", "BASE", 3 }, { "LightningMax", "BASE", 9 }, { "AddedDamage", "INC", 33 } })
	end)

	itEach("damage modifiers", function()
		local lists = { { { "Damage", "INC", 40 } }, { { "Damage", "MORE", 30 } }, { { "ElementalDamage", "INC", 44 }, { "ElementalDamage", "MORE", 12 } }, { { "Damage", "INC", -400 } } }
		for _, damageType in ipairs(types) do
			lists[#lists + 1] = { { damageType .. "Damage", "INC", 37 }, { damageType .. "Damage", "MORE", 18 } }
			lists[#lists + 1] = { { "Min" .. damageType .. "Damage", "MORE", 21 }, { "Max" .. damageType .. "Damage", "MORE", 34 } }
			lists[#lists + 1] = { { "DealNo" .. damageType, "FLAG", true } }
		end
		lists[#lists + 1] = { { "DealNoDamage", "FLAG", true } }
		lists[#lists + 1] = { skillData("unscalableDamage", true), { "Damage", "INC", 40 }, skillData("FireMin", 11), skillData("FireMax", 31) }
		lists[#lists + 1] = { { "PhysicalMin", "BASE", 5 }, { "PhysicalMax", "BASE", 9 }, { "PhysicalDamage", "INC", 60, ModFlag.Weapon1H } }
		onEach(lists)
	end)

	itEach("lucky hits", function()
		local always = { { "LightningMin", "BASE", 3 }, { "LightningMax", "BASE", 90 }, { "ColdMin", "BASE", 3 }, { "ColdMax", "BASE", 90 }, { "CritChance", "BASE", 20 } }
		local lists = each({ "LuckyHits", "FLAG", true }, { "LightningNoCritLucky", "FLAG", true }, { "CritLucky", "FLAG", true }, { "ElementalLuckHits", "FLAG", true }, { "LuckyHitsChance", "BASE", 30 }, { "ColdLuckyHitsChance", "BASE", 40 }, { "LuckyHitsChance", "BASE", 300 })
		lists[#lists + 1] = { { "LuckyHits", "FLAG", true }, { "CritLucky", "FLAG", true } }
		onEach(lists, { }, always)
	end)

	itEach("enemy armour", function(isLast)
		local chance = { "ChanceToIgnoreEnemyPhysicalDamageReduction", "BASE", 40 }
		local lists = {
			{ }, { { "ChanceToIgnoreEnemyArmour", "BASE", 30 } }, { { "ChanceToIgnoreEnemyArmour", "BASE", 300 } }, { { "IgnoreEnemyArmour", "FLAG", true } }, { { "IgnoreArmour", "BASE", 700, enemy = true } }, { { "IgnoreArmour", "BASE", 70000, enemy = true } }, { { "Armour", "OVERRIDE", -900, enemy = true } }, { { "Armour", "OVERRIDE", -900, enemy = true }, { "IgnoreEnemyArmour", "FLAG", true } },
			{ { "CalcArmourAsThoughDealing", "MORE", 200 } }, { chance }, { { "ChanceToIgnoreEnemyPhysicalDamageReduction", "BASE", 140 } }, { { "IgnoreEnemyPhysicalDamageReduction", "FLAG", true } }, { { "PartialIgnoreEnemyPhysicalDamageReduction", "BASE", 25 } }, { { "EnemyPhysicalDamageReduction", "BASE", 12 } }, { { "EnemyPhysicalDamageReduction", "BASE", -400 } }, { { "EnemyPhysicalDamageReduction", "BASE", 400 } },
			{ { "PhysicalDamageReduction", "BASE", 17, enemy = true } }, { { "PhysicalDamageTaken", "INC", 14, enemy = true } }, { { "DamageTaken", "INC", 14, enemy = true }, { "DamageTaken", "MORE", 11, enemy = true } }, { { "Condition:CanArmourBreakBelowZero", "FLAG", true } }, { { "Armour", "BASE", -90000, enemy = true } }, { { "Armour", "BASE", -90000, enemy = true }, { "Condition:CanArmourBreakBelowZero", "FLAG", true } },
			{ { "Condition:CanArmourBreakBelowZero", "FLAG", true }, { "Condition:ArmourBrokenBelowZeroMax", "FLAG", true, enemy = true } }, { { "Condition:CanArmourBreakBelowZero", "FLAG", true }, { "Condition:ArmourBrokenBelowZeroMax", "FLAG", true, enemy = true }, { "Armour", "OVERRIDE", 500, enemy = true } },
		}
		onEach(lists, { enemyArmour = 3000 }, { { "PhysicalMin", "BASE", 30 }, { "PhysicalMax", "BASE", 60 } })
		if not isLast then
			return
		end
		for _, mode in ipairs({ "MIN", "MAX", "AVERAGE" }) do
			tryMods({ { chance } }, { ChanceToIgnoreEnemyPhysicalDamageReductionMode = mode, enemyArmour = 3000 }, { { "PhysicalMin", "BASE", 30 }, { "PhysicalMax", "BASE", 60 } })
		end
	end)

	local resistances = { enemyFireResist = 40, enemyColdResist = 10, enemyLightningResist = -20, enemyChaosResist = 25 }
	local allTypes = { }
	for _, damageType in ipairs(types) do
		allTypes[#allTypes + 1] = { damageType .. "Min", "BASE", 13 }
		allTypes[#allTypes + 1] = { damageType .. "Max", "BASE", 47 }
	end
	itEach("enemy resistances", function(isLast)
		local function flag(name, enemy) return { name, "FLAG", true, enemy = enemy } end
		local pen, chaosPen, minimum = { "ElementalPenetration", "BASE", 22 }, { "ChaosPenetration", "BASE", 9 }, { "FirePenetrationMinimum", "BASE", -30 }
		onEach({
			{ }, { pen }, { chaosPen }, { { "FirePenetration", "BASE", 80 } }, { { "FirePenetration", "BASE", 80 }, minimum }, { { "FirePenetration", "BASE", 80 }, { "ElementalPenetrationMinimum", "BASE", -15 } }, { flag("IgnoreFireResistance") }, { flag("IgnoreElementalResistances") }, { flag("SelfIgnoreColdResistance", true) },
			{ flag("ChaosDamageUsesLowestResistance"), pen, chaosPen }, { flag("ChaosDamageUsesHighestResistance"), pen, chaosPen, minimum }, { flag("ElementalDamageUsesLowestResistance"), pen }, { flag("ElementalDamageUsesLowestResistance"), flag("IgnoreLightningResistance"), { "ColdPenetrationMinimum", "BASE", -44 }, { "ColdPenetration", "BASE", 31 } },
			{ flag("ChaosDamageUsesLowestResistance"), chaosPen, { "ElementalResist", "BASE", 60, enemy = true } }, { flag("ElementalDamageUsesLowestResistance"), flag("ChaosDamageUsesHighestResistance"), pen },
			{ flag("CannotElePenIgnore"), pen }, { flag("CannotElePenIgnore"), flag("IgnoreElementalResistances"), pen }, { flag("IgnoreNonNegativeEleRes"), pen }, { flag("IgnoreNonNegativeEleRes"), flag("CannotElePenIgnore"), pen }, { { "HitsInvertEleResChance", "CHANCE", 0.3 }, pen }, { { "HitsInvertEleResChance", "CHANCE", 3 } }, { { "HitsInvertEleResChance", "CHANCE", 0.3 }, flag("CannotElePenIgnore") }, { { "HitsInvertEleResChance", "CHANCE", 0.3 }, flag("IgnoreElementalResistances") },
			{ flag("EnemyFireResistEqualToYours"), { "FireResist", "BASE", 33 } }, { { "ElementalDamageTaken", "INC", 15, enemy = true } }, { { "FireDamageTaken", "INC", 15, enemy = true }, { "ChaosDamageTaken", "MORE", 15, enemy = true } }, { { "ElementalDamageTaken", "INC", 15, enemy = true }, flag("ElementalDamageUsesLowestResistance") }, { { "ProjectileDamageTaken", "INC", 15, enemy = true } }, { { "ProjectileAttackDamageTaken", "INC", 15, enemy = true } },
			{ { "FireResist", "OVERRIDE", 60, enemy = true } }, { { "FireResist", "BASE", 300, enemy = true } }, { { "FireResist", "BASE", -900, enemy = true } }, { flag("DoNotChangeMaxResFromConfig", true), { "ColdResist", "BASE", 900, enemy = true } },
		}, resistances, allTypes)
		if not isLast then
			return
		end
		for _, skillFlag in ipairs({ "trap", "mine", "attack" }) do
			changeSkill("SparkPlayer", { flags = { skillFlag } })
			common.calculate()
			tryMods({ { { "TrapMineDamageTaken", "INC", 15, enemy = true }, { "ProjectileAttackDamageTaken", "INC", 11, enemy = true } } }, resistances, allTypes)
			common.restore()
		end
		local party = build.partyTab.actor.modDB
		party:NewMod("EnemyFireResistEqualToYours", "FLAG", true, "Case")
		local output = build.partyTab.actor.output
		output.FireResist = 61
		tryMods({ { } }, resistances, allTypes)
		output.FireResist = nil
		party.mods.EnemyFireResistEqualToYours = nil
	end)

	itEach("highest damage type and Elemental Equilibrium", function(isLast)
		onEach({
			{ { "ElementalEquilibrium", "FLAG", true } }, { { "IsHighestDamageTypeOVERRIDE", "FLAG", true } }, { { "FireMin", "BASE", 900 }, { "FireMax", "BASE", 990 } }, { { "FireMin", "BASE", 900 }, { "FireMax", "BASE", 990 }, { "IsHighestDamageTypeOVERRIDE", "FLAG", true } }, { { "ElementalEquilibrium", "FLAG", true }, { "DealNoFire", "FLAG", true }, { "DealNoCold", "FLAG", true } },
			{ { "Damage", "INC", 80, ModFlag.Hit }, { "ChaosMin", "BASE", 900 }, { "ChaosMax", "BASE", 990 } },
		})
		if not isLast then
			return
		end
		tryMods({ { { "ElementalEquilibrium", "FLAG", true } } }, { EEIgnoreHitDamage = true })
	end)

	local resources = { "Life", "Mana", "EnergyShield" }
	itEach("leech", function(isLast)
		local always = { { "CritChance", "BASE", 20 } }
		for index, name in ipairs(resources) do
			always[#always + 1] = { "PhysicalDamage" .. name .. "Leech", "BASE", 3 + index }
			always[#always + 1] = { "ElementalDamage" .. name .. "Leech", "BASE", 1 + index }
			always[#always + 1] = { "Damage" .. name .. "Leech", "BASE", 0.7 * index }
		end
		for _, mod in ipairs(allTypes) do
			always[#always + 1] = mod
		end
		local lists = {
			{ }, { { "GhostReaver", "FLAG", true } }, { { "GhostReaver", "FLAG", true }, { "CannotLeechLife", "FLAG", true } }, { { "ManaLeechRecoversEnergyShield", "FLAG", true }, { "InstantManaLeech", "BASE", 40 }, { "InstantEnergyShieldLeech", "BASE", 30 } }, { { "UnaffectedByNonInstantLifeLeech", "FLAG", true }, { "InstantLifeLeech", "BASE", 20 } },
			{ { "ImmortalAmbition", "FLAG", true } }, { { "Damage", "MORE", 90000 } }, { { "PhysicalMax", "BASE", 90000 } }, { { "Speed", "INC", 900 } }, { { "Speed", "MORE", -90 } }, { skillData("showAverage", true) }, { skillData("showAverage", true), { "ImmortalAmbition", "FLAG", true }, { "InstantLifeLeech", "BASE", 40 } }, { { "CritChance", "OVERRIDE", 100 } }, { { "NeverCrit", "FLAG", true } },
			{ { "Condition:NoLifeLeechFromPhysicalDamage", "FLAG", true } }, { { "NoLifeLeechFromElementalDamage", "FLAG", true } }, { { "LifeLeechBasedOnElementalDamage", "FLAG", true } }, { { "LifeLeechBasedOnElementalDamage", "FLAG", true }, { "Condition:NoLifeLeechFromPhysicalDamage", "FLAG", true } }, { { "ManaLeechBasedOnChaosDamage", "FLAG", true } }, { { "ManaLeechBasedOnColdDamage", "FLAG", true }, { "ManaLeechBasedOnElementalDamage", "FLAG", true } },
			{ { "DealNoFire", "FLAG", true } }, { { "Damage", "MORE", 90000 }, { "Speed", "INC", 400 } }, { { "DamageLifeLeech", "BASE", 9, ModFlag.Weapon1H }, { "DamageLifeLeech", "BASE", 9 } },
		}
		for index, name in ipairs(resources) do
			for _, mod in ipairs({
				{ "CannotLeech" .. name, "FLAG", true }, { "CannotGain" .. name, "FLAG", true }, { "CannotLeech" .. name .. "FromSelf", "FLAG", true, enemy = true }, { "Instant" .. name .. "Leech", "BASE", 35 }, { "Instant" .. name .. "Leech", "BASE", 135 }, { "Instant" .. name .. "Leech", "BASE", -35 }, { name .. "LeechRate", "INC", 50 }, { name .. "LeechRate", "INC", -300 },
				{ name .. "LeechAmount", "INC", 40 }, { name .. "LeechAmount", "MORE", -100 }, { name .. "RecoveryRate", "INC", 30 }, { "SelfDamage" .. name .. "Leech", "BASE", 90, enemy = true }, { "Instant" .. name .. "Leech", "BASE", 100, ModFlag.Weapon1H },
			}) do
				lists[#lists + 1] = { mod }
			end
			lists[#lists + 1] = { { name .. "OnHit", "BASE", 5 }, { name .. "OnKill", "BASE", 8.6 }, { "Self" .. name .. "OnHit", "BASE", 2, enemy = true } }
			lists[#lists + 1] = { { name .. "OnHit", "BASE", 5 }, { name .. "OnKill", "BASE", 8.6 }, { "CannotGain" .. name, "FLAG", true } }
		end
		lists[#lists + 1] = { { "LifeOnHit", "BASE", 5 }, { "LifeOnKill", "BASE", 8.6 }, { "CannotRecoverLifeOutsideLeech", "FLAG", true } }
		lists[#lists + 1] = { { "LifeOnHit", "BASE", 5 }, skillData("showAverage", true) }
		lists[#lists + 1] = { { "LifeRegen", "INC", -20, enemy = true }, { "ManaRegen", "INC", -30, enemy = true }, { "EnergyShieldRegen", "INC", -40, enemy = true } }
		onEach(lists, { }, always)
		if not isLast then
			return
		end
		for _, skillFlag in ipairs({ "totem", "fakeHit" }) do
			changeSkill("SparkPlayer", { flags = { skillFlag } })
			common.calculate()
			tryMods({ { }, { { "DamageLifeLeechToPlayer", "BASE", 4 }, { "LifeOnHit", "BASE", 4 }, { "ManaOnKill", "BASE", 4 } } }, { }, always)
			common.restore()
		end
		tryMods({ { } }, { enemyLevel = 1 }, always)
	end)

	it("leech of two weapons", function()
		local both, double = skillData("combinesHitsWhenDualWielding", true), skillData("doubleHitsWhenDualWielding", true)
		local average, much = skillData("showAverage", true), { "Damage", "MORE", 40000 }
		local always = { { "PhysicalDamageLifeLeech", "BASE", 10 }, { "DamageManaLeech", "BASE", 4 }, { "CritChance", "BASE", 20 } }
		local lists = { { } }
		for _, kind in ipairs({ { }, { both }, { double } }) do
			for _, more in ipairs({ { }, { average }, { much }, { average, much }, { { "Speed", "INC", 900 } }, { { "Speed", "MORE", -95 } }, { { "InstantLifeLeech", "BASE", 40 } }, { { "InstantLifeLeech", "BASE", 100 } } }) do
				lists[#lists + 1] = { kind[1] or more[1], kind[1] and more[1] or more[2], kind[1] and more[2] }
			end
		end
		useTwoWeapons()
		tryMods(lists, { }, always)
		-- Different for each hand
		for _, hand in ipairs({ "MainHandAttack", "OffHandAttack" }) do
			for _, more in ipairs({ { }, { both }, { double }, { average } }) do
				configure({ }, function(modList)
					modList:NewMod("DamageLifeLeech", "BASE", 5, "Case", { type = "Condition", var = hand })
					modList:NewMod("InstantManaLeech", "BASE", 100, "Case", { type = "Condition", var = hand })
					modList:NewMod("DamageManaLeech", "BASE", 5, "Case")
					if more[1] then
						modList:NewMod(more[1][1], more[1][2], more[1][3], "Case")
					end
				end)
			end
		end
		-- Only the second one attacks
		newBuild()
		changeSkill("MeleeMaceMacePlayer", { flags = { "shieldAttack" } })
		equip("Smithing Hammer\nAdds 50 to 90 Physical Damage", "Weapon 2")
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		select("MeleeMaceMacePlayer")
		tryMods({ { }, { average } }, { }, always)
	end)

	itEach("average damage", function(isLast)
		onEach({
			{ skillData("averageBurstHits", 4) }, { { "HasSeals", "FLAG", true }, { "DamageSeal", "FLAG", true }, { "SealCount", "BASE", 3 }, { "SealRepeatPenalty", "MORE", -40 } }, { { "HasSeals", "FLAG", true }, { "DamageSeal", "FLAG", true }, { "SealCount", "BASE", 3 }, { "SealRepeatPenalty", "MORE", -40 }, { "BlockChance", "BASE", 30, enemy = true } },
			{ { "HasSeals", "FLAG", true }, { "DamageSeal", "FLAG", true }, { "SealCount", "BASE", 3 }, { "SealRepeatPenalty", "MORE", -40 }, { "NoRepeatBonuses", "FLAG", true } }, { { "BlockChance", "BASE", 30, enemy = true } }, { { "BlockChance", "BASE", 30, enemy = true }, skillData("averageBurstHits", 4) }, { { "AccuracyVsEnemy", "MORE", -70 } }, { skillData("triggered", true), skillData("triggerRate", 2) },
			{ skillData("triggered", true), skillData("triggerRate", 2), skillData("hitTimeOverride", 0.3) }, { skillData("hitTimeOverride", 0.3) }, { skillData("showAverage", true) },
		})
		if not isLast then
			return
		end
		for _, change in ipairs({ { flags = { "monsterExplode" } }, { flags = { "fakeHit" } }, { flags = { "minion" }, types = { "CreatesMinion" } } }) do
			changeSkill("SparkPlayer", change)
			common.calculate()
			tryMods({ { }, { skillData("PhysicalEffectiveExplodePercentage", 5), skillData("FireEffectiveExplodePercentage", 3) }, { skillData("hitTimeOverride", 0.3) } }, { enemyLevel = 80 })
			common.restore()
		end
	end)

	itEach("PvP", function(isLast)
		local only = { }
		for _, damageType in ipairs(types) do
			only[#only + 1] = { "DealNo" .. damageType, "FLAG", true }
		end
		local lists = {
			{ }, { { "PvpDamageMultiplier", "MORE", -30 } }, { { "PvpTvalueMultiplier", "MORE", 50 } }, { skillData("cooldown", 3) }, { only[2], only[3], only[4] }, { only[1], only[5] }, { only[2], only[3], only[4], { "PvpDamageMultiplier", "MORE", -30 } }, { only[1], only[5], { "PvpDamageMultiplier", "MORE", -30 } }, { { "DealNoDamage", "FLAG", true } }, { { "Speed", "MORE", -100 } },
			{ skillData("combinesHitsWhenDualWielding", true) }, { skillData("triggered", true), skillData("triggerRate", 2) }, { skillData("hitTimeOverride", 0.3) }, { { "DPS", "MORE", 40 }, { "QuantityMultiplier", "BASE", 3 } }, { skillData("showAverage", true) },
		}
		onEach(lists, { PvpScaling = true }, allTypes)
		if not isLast then
			return
		end
		tryMods({ { } }, { PvpScaling = true, multiplierPvpTvalueOverride = 700 }, allTypes)
		build.configTab.input.multiplierPvpTvalueOverride = nil
		for _, skillFlag in ipairs({ "trap", "mine" }) do
			changeSkill("SparkPlayer", { flags = { skillFlag } })
			common.calculate()
			tryMods({ { }, { { "TrapThrowingTime", "BASE", 0.6 }, { "MineLayingTime", "BASE", 0.4 } } }, { PvpScaling = true }, allTypes)
			common.restore()
		end
	end)

	it("crossbows", function()
		equip("Tense Crossbow\n20% increased Attack Speed")
		paste("Armour Piercing Rounds 20/0  1")
		select("ArmourPiercingBoltsPlayer")
		tryMods({ { }, { { "ChanceToNotConsumeAmmo", "BASE", 30 } }, { { "ChanceToNotConsumeAmmo", "BASE", 100 } }, { { "InstantReloadChance", "BASE", 25 } }, { skillData("showAverage", true) } })
		paste("Explosive Grenade 20/0  1")
		select("ExplosiveGrenadePlayer")
		tryMods({ { }, { { "ChanceToNotConsumeAmmo", "BASE", 30 } } })
	end)

	it("only one hand attacks", function()
		equip("Wooden Club\nAdds 40 to 80 Physical Damage", "Weapon 1")
		paste("Boneshatter 20/0  1")
		select("BoneshatterPlayer")
		tryMods({ { }, { { "CritChance", "BASE", 7 } }, { { "CritChance", "OVERRIDE", 100 } } })
	end)

	-- Modifiers that only apply to attacks, or to one of the weapons
	local limited = {
		critical = { { "CritChance", "BASE", 6 }, { "CritChanceCap", "OVERRIDE", 9 }, { "CritMultiplier", "BASE", 35 }, { "CritMultiplier", "OVERRIDE", 210 }, { "CritMultiplierAppliesToDegen", "BASE", 40 }, { "NeverCrit", "FLAG", true }, { "NoCritMultiplier", "FLAG", true } },
		multiple = { { "DoubleDamageChance", "BASE", 21 }, { "TripleDamageChance", "BASE", 3 }, { "DPS", "MORE", 31 }, { "AftershockChance", "BASE", 33 }, { "CanCull", "FLAG", true }, { "CullPercent", "OVERRIDE", 3 }, { "CriticalCullPercent", "OVERRIDE", 4 }, { "RuthlessBlowMaxCount", "BASE", 6 } },
		damage = { { "FireMin", "BASE", 9 }, { "FireMax", "BASE", 21 }, { "PhysicalDamage", "INC", 27 }, { "LuckyHits", "FLAG", true }, { "DamageGainAsFire", "BASE", 13 }, { "FirePenetration", "BASE", 17 }, { "IgnoreEnemyArmour", "FLAG", true }, { "ElementalEquilibrium", "FLAG", true } },
		leech = { { "DamageLifeLeech", "BASE", 5 }, { "DamageLifeLeechToPlayer", "BASE", 5 }, { "LifeLeechRate", "INC", 40 }, { "LifeLeechAmount", "INC", 60 }, { "InstantLifeLeech", "BASE", 30 }, { "LifeOnHit", "BASE", 7 }, { "ManaOnKill", "BASE", 5 }, { "CannotLeechMana", "FLAG", true } },
		other = { { "PvpTvalueMultiplier", "MORE", 40 }, { "PvpDamageMultiplier", "MORE", -25 }, { "AreaOfEffect", "INC", 30 }, { "FistOfWarCooldown", "BASE", 4 }, { "AncestralBoostMoreDamage", "BASE", 12 }, { "AncestralBoostDamage", "INC", 24 }, { "EmpoweredIncrease", "INC", 26 }, { "MaxBoostedUptimeRatio", "FLAG", true }, { "Multiplier:NearbyAlly", "BASE", 2 }, { "ExertDoubleDamageChance", "BASE", 30 } },
	}
	for _, name in ipairs({ "critical", "multiple", "damage", "leech", "other" }) do
		local mods = limited[name]
		it("modifiers for attacks or one weapon, " .. name, function()
			changeSkill("MeleeMaceMacePlayer", { types = { "Slam" } })
			changeSkill("InfernalCryPlayer", { name = "Intimidating Cry" })
			changeSkill("SeismicCryPlayer", { name = "Rallying Cry" })
			useTwoWeapons()
			paste("Infernal Cry 20/0  1")
			paste("Seismic Cry 20/0  1")
			for _, mod in ipairs(mods) do
				for _, limit in ipairs({ { flags = ModFlag.Attack }, { hand = "MainHandAttack" }, { hand = "OffHandAttack" }, { type = SkillType.Attack } }) do
					configure({ PvpScaling = name == "other", enemyArmour = 900 }, function(modList)
						modList:NewMod(mod[1], mod[2], mod[3], "Case", limit.flags or 0, 0, limit.hand and { type = "Condition", var = limit.hand } or limit.type and { type = "SkillType", skillType = limit.type } or nil)
						for _, always in ipairs({ { "CritChance", "BASE", 10 }, { "DamageManaLeech", "BASE", 2 }, { "FistOfWarCooldown", "BASE", 3 }, { "AncestralBoostMoreDamage", "BASE", 20 }, { "NumIntimidatingExerts", "BASE", 2 }, { "NumRallyingExerts", "BASE", 2 }, { "RallyingExertMoreDamagePerAlly", "BASE", 4 }, { "EnemyIgniteChance", "BASE", 40 }, skillData("radius", 22) }) do
							modList:NewMod(always[1], always[2], always[3], "Case always")
						end
					end)
				end
			end
		end)
	end

	it("life leech and gain on hit together", function()
		for _, use in ipairs({ useTwoWeapons, useSpell }) do
			newBuild()
			use()
			local always = { { "DamageLifeLeech", "BASE", 6 }, { "PhysicalMin", "BASE", 20 }, { "PhysicalMax", "BASE", 90 }, { "CritChance", "BASE", 20 } }
			tryMods({ { { "LifeOnHit", "BASE", 5 } }, { { "ManaOnHit", "BASE", 5 }, { "EnergyShieldOnKill", "BASE", 4 } }, { { "LifeLeechAmount", "MORE", -100 }, { "LifeOnHit", "BASE", 0.5 } }, { { "LifeOnHit", "BASE", 2 }, { "CannotLeechLife", "FLAG", true } }, { { "Speed", "MORE", -100 } }, { { "DamageLifeLeech", "BASE", 0.001 } } }, { }, always)
			tryMods({ { skillData("combinesHitsWhenDualWielding", true) }, { skillData("combinesHitsWhenDualWielding", true), { "InstantLifeLeech", "BASE", 50 } }, { skillData("doubleHitsWhenDualWielding", true) } }, { }, { always[1], always[2], always[3], { "Damage", "MORE", 9000000 } })
		end
	end)

	it("the enemy after Elemental Equilibrium", function()
		useTwoWeapons()
		local function calculate(config, mods)
			configure(config, function(modList, enemyModList)
				modList:NewMod("ElementalEquilibrium", "FLAG", true, "Case")
				modList:NewMod("BleedChance", "BASE", 50, "Case")
				modList:NewMod("LightningMax", "BASE", 0.4, "Case")
				for index, damageType in ipairs({ "Fire", "Cold", "Lightning" }) do
					enemyModList:NewMod("DamageTaken", "INC", 10 * index, "Case", { type = "Condition", var = "HitBy" .. damageType .. "Damage" })
				end
				for _, mod in ipairs(mods or { }) do
					modList:NewMod(mod[1], mod[2], mod[3], "Case")
				end
			end)
		end
		calculate({ })
		calculate({ }, { { "DealNoFire", "FLAG", true } })
		calculate({ }, { { "DealNoCold", "FLAG", true } })
		calculate({ }, { { "DealNoFire", "FLAG", true }, { "DealNoCold", "FLAG", true } })
		calculate({ }, { { "DealNoFire", "FLAG", true }, { "DealNoCold", "FLAG", true }, { "DealNoLightning", "FLAG", true } })
		calculate({ EEIgnoreHitDamage = true })
	end)

	it("limits", function()
		for index, use in ipairs(setups) do
			newBuild()
			use()
			tryMods({
				{ { "CritChance", "BASE", -50 } }, { { "CritChance", "BASE", -1 } }, { { "BifurcateCrit", "FLAG", true }, { "CritChance", "BASE", 30 }, { "CritMultiplier", "BASE", 71 } }, { { "SelfCritMultiplier", "INC", 25, enemy = true }, { "CritMultiplier", "BASE", 1900 } }, { { "TripleDamageChance", "BASE", 3 }, { "DoubleDamageChance", "BASE", 30 } },
				{ { "CullPercent", "OVERRIDE", 3 } }, { { "CriticalCullPercent", "OVERRIDE", 4 }, { "CritChance", "BASE", 90 } }, { { "FireMax", "BASE", 9 } }, { { "ColdMax", "BASE", 9 }, { "ColdDamageConvertToFire", "BASE", 50 } }, { { "ColdMax", "BASE", 9 }, { "ColdDamageGainAsChaos", "BASE", 50 } },
				{ { "PhysicalDamageReduction", "BASE", 3, enemy = true }, { "PartialIgnoreEnemyPhysicalDamageReduction", "BASE", 50 }, { "Armour", "OVERRIDE", 0, enemy = true } }, { { "Armour", "OVERRIDE", 4, enemy = true }, { "IgnoreArmour", "BASE", 3, enemy = true }, { "CalcArmourAsThoughDealing", "MORE", -99 } },
				{ { "ChanceToIgnoreEnemyPhysicalDamageReduction", "BASE", 3 } }, { skillData("explodeCorpse", true), skillData("corpseExplosionLifeMultiplier", 0.1), { "PhysicalMin", "BASE", 3 }, { "PhysicalMax", "BASE", 9 } }, { { "LightningMin", "BASE", 1 }, { "LightningMax", "BASE", 900 }, { "DamageLifeLeech", "BASE", 5 } },
			}, { enemyArmour = 500, ChanceToIgnoreEnemyPhysicalDamageReductionMode = index < 3 and "MAX" or "MIN" })
		end
		tryMods({ { } }, { ChanceToIgnoreEnemyPhysicalDamageReductionMode = "MAX", enemyArmour = 900 }, { { "PhysicalMin", "BASE", 30 }, { "PhysicalMax", "BASE", 60 } })
	end)

	it("uptimes that are low", function()
		changeSkill("MeleeMaceMacePlayer", { types = { "Slam" } })
		useTwoWeapons()
		paste("Infernal Cry 20/0  1")
		tryMods({ { { "InfernalExtraFireDamage", "BASE", 3 }, { "NumInfernalEmpowers", "BASE", 0.4 } }, { { "WarcrySpeed", "INC", 60 }, { "NumInfernalEmpowers", "BASE", 3 } }, { { "FistOfWarCooldown", "BASE", 40 }, { "AncestralBoostMoreDamage", "BASE", 20 } }, { { "AncestralBoostDamage", "INC", 20 }, { "FistOfWarCooldown", "BASE", 40 } } })
	end)
end)
