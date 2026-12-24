-- Path of Building
--
-- Module: Oracle Offence Rate Cases
-- Damage conversion, accuracy, speed and how both weapons are combined. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/OffenceRate.lua. The engines are what is compared.
--
describe("Offence rate", function()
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
	local function useStaff()
		equip("Wrapped Quarterstaff\nAdds 41 to 83 Physical Damage\nAdds 5 to 9 Fire Damage\nAdds 3 to 7 Cold Damage\nAdds 1 to 30 Lightning Damage")
		paste("Whirling Assault 20/0  1")
		select("WhirlingAssaultPlayer")
	end
	local function useTwoWeapons()
		equip("Wooden Club\nAdds 40 to 80 Physical Damage\n20% increased Attack Speed", "Weapon 1")
		equip("Smithing Hammer\nAdds 5 to 9 Physical Damage\n+300 to Accuracy Rating", "Weapon 2")
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		select("MeleeMaceMacePlayer")
	end
	local function useSpell()
		paste("Spark 20/0  1")
		select("SparkPlayer")
	end

	it("conversion", function()
		useStaff()
		tryMods({
			{ }, { { "PhysicalDamageConvertToFire", "BASE", 40 } }, { { "PhysicalDamageConvertToFire", "BASE", 80 }, { "PhysicalDamageConvertToCold", "BASE", 60 } }, { { "SkillPhysicalDamageConvertToLightning", "BASE", 35 } },
			{ { "SkillPhysicalDamageConvertToLightning", "BASE", 35 }, { "PhysicalDamageConvertToFire", "BASE", 40 } }, { { "SkillPhysicalDamageConvertToLightning", "BASE", 35 }, { "LightningDamageConvertToChaos", "BASE", 45 } },
			{ { "SkillPhysicalDamageConvertToLightning", "BASE", 35 }, { "SkillPhysicalDamageConvertToCold", "BASE", 25 }, { "LightningDamageConvertToCold", "BASE", 45 }, { "ColdDamageConvertToFire", "BASE", 100 }, { "PhysicalDamageConvertToCold", "BASE", 13 } },
			{ { "SkillPhysicalDamageConvertToLightning", "BASE", 90 }, { "SkillDamageConvertToFire", "BASE", 70 }, { "PhysicalDamageConvertToCold", "BASE", 50 } }, { { "ElementalDamageConvertToChaos", "BASE", 33 } }, { { "NonChaosDamageConvertToChaos", "BASE", 21 } }, { { "DamageConvertToCold", "BASE", 17 } },
			{ { "ColdDamageConvertToFire", "BASE", -20 }, { "PhysicalDamageConvertToFire", "BASE", 12.4 } }, { { "ChaosDamageConvertToFire", "BASE", 30 }, { "PhysicalDamageConvertToChaos", "BASE", 50 } },
		})
	end)

	it("weapons", function()
		useTwoWeapons()
		local lists = {
			{ }, { { "WeaponBaseCritChance", "OVERRIDE", 9 } }, { skillData("CritChance", 11) }, { { "WeaponBaseCritChance", "OVERRIDE", 9 }, skillData("CritChance", 11) }, { skillData("attackTime", 700) },
			{ skillData("setOffHandPhysicalMin", 30), skillData("setOffHandPhysicalMax", 50) }, { skillData("setOffHandFireMin", 30), skillData("setOffHandFireMax", 50) }, { skillData("setOffHandColdMin", 30), skillData("setOffHandColdMax", 50) }, { skillData("setOffHandFireMin", 30) },
			{ skillData("combinesHitsWhenDualWielding", true) }, { skillData("doubleHitsWhenDualWielding", true) }, { { "UseOffhandAttackSpeed", "FLAG", true } }, { { "Condition:OffHandAccuracyIsMainHandAccuracy", "FLAG", true } },
			{ { "Speed", "INC", 30, ModFlag.Weapon1H } }, { { "Speed", "MORE", -100 } }, { { "BleedChance", "BASE", 40 }, { "PoisonChance", "BASE", 30 } }, { { "BleedChance", "BASE", 40 }, { "BleedStacksMax", "BASE", 3 } },
		}
		tryMods(lists)
		changeSkill("MeleeMaceMacePlayer", { flags = { "unarmed" } })
		common.calculate()
		tryMods({ { }, { { "WeaponBaseCritChance", "OVERRIDE", 9 } } })
	end)

	it("only one hand attacks", function()
		for _, slot in ipairs({ 1, 2 }) do
			newBuild()
			equip("Wooden Club\nAdds 40 to 80 Physical Damage", "Weapon 1")
			if slot == 2 then
				changeSkill("BoneshatterPlayer", { flags = { "forceMainHand" } })
				equip("Smithing Hammer\nAdds 5 to 9 Physical Damage", "Weapon 2")
			end
			paste("Boneshatter 20/0  1")
			select("BoneshatterPlayer")
			tryMods({ { }, { { "BlockChance", "BASE", 20, enemy = true } } })
		end
	end)

	it("Facebreaker", function()
		for _, raw in ipairs(data.uniques.gloves) do
			if raw:match("^Facebreaker") then
				build.itemsTab:CreateDisplayItemFromRaw(raw)
				build.itemsTab:AddDisplayItem()
				runCallback("OnFrame")
			end
		end
		paste("Boneshatter 20/0  1")
		select("BoneshatterPlayer")
		common.calculate()
	end)

	it("accuracy and hit chance", function()
		useStaff()
		local lists = {
			{ }, { { "Accuracy", "INC", 40 }, { "Accuracy", "MORE", 20 } }, { { "AccuracyVsEnemy", "BASE", 300 } }, { { "AccuracyVsEnemy", "INC", 30 }, { "AccuracyVsEnemy", "MORE", 10 } }, { { "AccuracyPenalty", "MORE", -60 } }, { { "NoAccuracyDistancePenalty", "FLAG", true } }, { { "CannotBeEvaded", "FLAG", true } },
			{ skillData("cannotBeEvaded", true) }, { { "CannotEvade", "FLAG", true, enemy = true } }, { { "HitChance", "MORE", -20 } }, { { "Condition:HitChanceCanExceed100", "FLAG", true } }, { { "Condition:HitChanceCanExceed100", "FLAG", true }, { "Accuracy", "BASE", 9000 } },
			{ { "Condition:HitChanceCanExceed100", "FLAG", true }, { "Accuracy", "BASE", 9000 }, { "CannotBeEvaded", "FLAG", true } }, { { "Condition:HitChanceCanExceed100", "FLAG", true }, { "Accuracy", "BASE", 9000 }, { "NoAccuracyDistancePenalty", "FLAG", true } }, { { "Accuracy", "BASE", -9000 } },
			{ { "BlockChance", "BASE", 30, enemy = true } }, { { "BlockChance", "BASE", 30, enemy = true }, { "reduceEnemyBlock", "BASE", 12 } }, { { "BlockChance", "BASE", 130, enemy = true } }, { { "BlockChance", "BASE", 30, enemy = true }, { "CannotBlockAttacks", "FLAG", true, enemy = true } }, { { "BlockChance", "BASE", 30, enemy = true }, { "CannotBeEvaded", "FLAG", true } },
			{ skillData("averageBurstHits", 4) }, { { "Life", "OVERRIDE", 1 } },
		}
		for _, distance in ipairs({ 20, 35, 70, 120 }) do
			tryMods(lists, { enemyDistance = distance, enemyLevel = distance == 35 and 60 or nil })
		end
	end)

	it("enemies can block spells", function()
		useSpell()
		tryMods({ { }, { { "BlockChance", "BASE", 30, enemy = true } }, { { "BlockChance", "BASE", 30, enemy = true }, { "CannotBlockAttacks", "FLAG", true, enemy = true } }, { { "RepeatCount", "BASE", 2 } } })
		changeSkill("SparkPlayer", { flags = { "fakeHit" } })
		tryMods({ { { "BlockChance", "BASE", 30, enemy = true } } })
	end)

	local triggered = { skillData("triggered", true) }
	it("time of a use", function()
		for _, use in ipairs({ useStaff, useSpell }) do
			newBuild()
			use()
			tryMods({
				{ skillData("timeOverride", 1.4) }, { skillData("fixedCastTime", true) }, { triggered[1], skillData("triggerTime", 2) }, { triggered[1], skillData("triggerTime", 2), { "ActiveSkillsLinkedToTrigger", "BASE", 3 }, { "CooldownRecovery", "INC", 25 } }, { triggered[1], skillData("triggerRate", 3) },
				{ skillData("triggerTime", 2) }, { skillData("triggerRate", 3) }, { skillData("castTimeOverride", 0.9) }, { skillData("castTimeOverridesAttackTime", true) }, { skillData("castTimeOverridesAttackTime", true), skillData("castTimeOverride", 0.9) }, { skillData("attackSpeedMultiplier", -30) },
				{ skillData("attackSpeedMultiplier", -30), skillData("attackSpeedFinal", 12), skillData("additionalAttackTime", 0.3) }, { { "SkillAttackTime", "MORE", 40 } }, { { "SkillAttackTime", "MORE", -100 } }, { { "Speed", "BASE", 0.2 } }, { { "TotalAttackTime", "BASE", 0.3 } }, { { "TotalCastTime", "BASE", 0.4 } },
				{ { "Speed", "INC", 33 }, { "Speed", "MORE", 21 } }, { { "Speed", "INC", 90000 } }, { { "Speed", "MORE", -100 } }, { { "ActionSpeed", "INC", 30 } }, { { "RepeatCount", "BASE", 2 }, { "Speed", "INC", 90000 } },
				{ skillData("cooldown", 2) }, { skillData("cooldown", 2), { "CooldownDoesNotLimitSkillSpeed", "FLAG", true } }, { skillData("cooldown", 2), { "RepeatCount", "BASE", 2 } }, { skillData("cooldown", 0.1) }, { skillData("showAverage", true), skillData("cooldown", 2) },
				{ skillData("showAverage", true), skillData("maxHitRatePerEnemy", 0.5) }, { { "OnlyFinalRepeat", "FLAG", true }, { "RepeatCount", "BASE", 2 } }, { { "TriggeredBySnipe", "FLAG", true } }, { { "Multiplier:VoltaxicWaitingStages", "BASE", 4 } }, { { "QuantityMultiplier", "BASE", 3 } },
			})
			tryMods({ { { "RepeatCount", "BASE", 2 } } }, { repeatMode = "FINAL" })
		end
	end)

	it("time between hits", function()
		local kinds = {
			{ }, { skillData("hitTimeOverride", 0.4) }, { skillData("maxHitRatePerEnemy", 0.5) }, { skillData("maxHitRatePerEnemy", 0.5), skillData("hitTimeOverride", 0.4) }, { skillData("maxHitRatePerEnemy", 0.5), skillData("hitTimeOverride", 0.7) }, { skillData("hitTimeMultiplier", 1.5) }, { skillData("hitTimeMultiplier", 2) },
			{ skillData("hitTimeMultiplier", 2), skillData("minChannelTime", 3) }, { skillData("hitTimeMultiplier", 1.5), skillData("cooldown", 0.8) }, { skillData("hitTimeMultiplier", 1.5), skillData("cooldown", 0.8), triggered[1], skillData("triggerRate", 2) }, { skillData("hitTimeMultiplier", 0.001) }, { skillData("timeOverride", 1.2) },
			{ skillData("channelTimeMultiplier", 3) }, { skillData("channelTimeMultiplier", 3), skillData("minChannelTime", 5) }, { skillData("channelTimeMultiplier", 3), skillData("channelTimeOverride", 0.3) }, { skillData("hitRateLimitedByDetonation", true) },
			{ skillData("hitRateLimitedByDetonation", true), { "DetonationTime", "BASE", 5 }, { "ActiveEarthquakeLimit", "BASE", 2 } }, { skillData("hitRateLimitedByDetonation", true), { "DetonationTime", "BASE", 0.1 }, { "ActiveEarthquakeLimit", "BASE", 2 } },
		}
		for _, setup in ipairs({ { useStaff, "WhirlingAssaultPlayer" }, { useSpell, "SparkPlayer" }, { useTwoWeapons, "MeleeMaceMacePlayer" } }) do
			newBuild()
			changeSkill(setup[2], { types = { "DetonatesAfterTime" } })
			setup[1]()
			tryMods(kinds)
			tryMods(kinds, { }, { skillData("triggeredOnDeath", true) })
			-- Let go after channelling
			tryMods({ kinds[6], kinds[8], kinds[9], kinds[10] }, { }, { { "TriggeredBySnipe", "FLAG", true } })
			changeSkill(setup[2], { flags = { "channelRelease" }, types = { "Channel" } })
			common.calculate()
			tryMods({ kinds[6], kinds[8], kinds[9], kinds[10], { { "Speed", "INC", 90000 } } })
			common.restore()
		end
		newBuild()
		changeSkill("SparkPlayer", { flags = { "brand" } })
		useSpell()
		tryMods({ { skillData("hitTimeOverride", 0.4) }, { skillData("hitTimeOverride", 0.4), { "UnlimitedBrandDuration", "FLAG", true } }, { skillData("maxHitRatePerEnemy", 0.5) }, { } }, { }, { { "Duration", "BASE", 5 } })
	end)

	it("trauma", function()
		local always = { { "HasTrauma", "FLAG", true }, { "TraumaDuration", "BASE", 6 } }
		local lists = {
			{ }, { { "ExtraTrauma", "BASE", 40 } }, { { "ExtraTrauma", "BASE", 140 } }, { { "SpeedPerTrauma", "INC", 1 } }, { { "SpeedPerTrauma", "INC", 60 } }, { { "SpeedPerTrauma", "INC", 1 }, { "Multiplier:TraumaStacks", "BASE", 5 } }, { { "Multiplier:TraumaStacks", "BASE", 5 } },
			{ { "RepeatCount", "BASE", 1 } }, { { "RepeatCount", "BASE", 1 }, { "SpeedPerTrauma", "INC", 1 } }, { { "RepeatCount", "BASE", 1 }, { "SpeedPerTrauma", "INC", 60 } }, { { "Duration", "INC", 50 }, { "Speed", "INC", 30 }, { "Speed", "MORE", 20 }, { "ActionSpeed", "INC", 15 } },
		}
		for _, use in ipairs({ useStaff, useTwoWeapons }) do
			newBuild()
			use()
			tryMods(lists, { }, always)
		end
	end)

	it("reloading", function()
		equip("Tense Crossbow\n20% increased Attack Speed")
		paste("Armour Piercing Rounds 20/0  1")
		select("ArmourPiercingBoltsPlayer")
		tryMods({
			{ }, { { "ChanceToNotConsumeAmmo", "BASE", 30 } }, { { "ChanceToNotConsumeAmmo", "BASE", 100 } }, { { "InstantReloadChance", "BASE", 25 } }, { { "InstantReloadChance", "BASE", 140 } }, { { "ReloadSpeed", "INC", 30 }, { "ReloadSpeed", "MORE", 15 } }, { { "Speed", "INC", 30 }, { "Speed", "MORE", 15 } },
			{ { "CrossbowBoltCount", "BASE", 4 } }, { { "Multiplier:BoltsReloadedPastFourSeconds", "OVERRIDE", 3 } }, { { "Multiplier:BoltsReloadedPastEightSeconds", "OVERRIDE", 0 } }, { skillData("cooldown", 3) },
		})
		configure({ }, function(modList)
			modList:NewMod("Multiplier:BoltsReloadedPastFourSeconds", "OVERRIDE", 3, "Config")
			modList:NewMod("Multiplier:BoltsReloadedPastEightSeconds", "OVERRIDE", 0, "Config")
		end)
	end)

	it("totems", function()
		paste("Spell Totem 20/0  1\nSpark 20/0  1")
		select("SparkPlayer")
		tryMods({ { }, { { "TotemActionSpeed", "INC", 40 } }, { skillData("channelTimeMultiplier", 3), { "TotemActionSpeed", "INC", 40 } } })
	end)

	it("movement while using a skill", function()
		useStaff()
		tryMods({ { } })
		changeSkill("WhirlingAssaultPlayer", { types = { "UsableWhileMoving" } })
		common.calculate()
		tryMods({ { }, { { "MovementSpeedPenalty", "INC", -30 } }, { { "MovementSpeedPenalty", "MORE", -30 } }, { { "MovementSpeedPenalty", "OVERRIDE", 0.2 } }, { { "MovementSpeedPenalty", "MORE", -300 } } }, { }, { { "SkillMovementSpeed", "MORE", -60 }, { "MovementSpeed", "INC", 25 } })
	end)

	it("ailments of both weapons", function()
		equip("Wooden Club\nAdds 400 to 800 Physical Damage\nAdds 40 to 90 Fire Damage", "Weapon 1")
		equip("Smithing Hammer\nAdds 90 to 150 Physical Damage\nAdds 90 to 200 Fire Damage\n30% increased Attack Speed", "Weapon 2")
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		select("MeleeMaceMacePlayer")
		local always = { { "BleedChance", "BASE", 40 }, { "PoisonChance", "BASE", 30 }, { "EnemyIgniteChance", "BASE", 35 }, { "EnemyShockChance", "BASE", 20 } }
		local lists = {
			{ }, { skillData("combinesHitsWhenDualWielding", true) }, { skillData("doubleHitsWhenDualWielding", true) }, { { "Speed", "INC", 300 }, { "EnemyBleedDuration", "INC", 200 } }, { { "BleedChance", "BASE", 100, ModFlag.Weapon1H }, { "Speed", "INC", 200 } }, { { "CritChance", "INC", 500 } },
		}
		tryMods(lists, { }, always)
		-- More stacks than there is time for, and fewer
		for _, ailment in ipairs({ "Bleed", "Poison", "Ignite" }) do
			always[#always + 1] = { ailment .. "CanStack", "FLAG", true }
			always[#always + 1] = { ailment .. "Stacks", "BASE", 8 }
		end
		tryMods(lists, { }, always)
		-- Ailments of only one of them
		for _, hand in ipairs({ "MainHandAttack", "OffHandAttack" }) do
			configure({ }, function(modList)
				modList:NewMod("BleedChance", "BASE", 60, "Case", { type = "Condition", var = hand })
				modList:NewMod("PoisonChance", "BASE", 60, "Case", { type = "Condition", var = hand })
				modList:NewMod("BleedCanStack", "FLAG", true, "Case")
				modList:NewMod("BleedStacks", "BASE", 3, "Case")
			end)
		end
	end)

	it("Plague Bearer is used when it is full", function()
		equip("Warmonger Bow\nAdds 100 to 200 Physical Damage")
		paste("Plague Bearer 20/20  1")
		paste("Gas Arrow 20/0  1")
		local gas = build.skillsTab.socketGroupList[#build.skillsTab.socketGroupList].gemList[1]
		gas.statSet, gas.statSetCalcs = { GasArrowPlayer = 2 }, { GasArrowPlayer = 2 }
		common.calculate()
		select("PlagueBearerNovaPlayer")
		tryMods({ { }, { { "Damage", "MORE", 9000 } }, { { "Damage", "MORE", 900000 } }, { { "Speed", "MORE", -100 } } })
		gas.enabled = false
		common.calculate()
	end)

	it("skills without a cast time", function()
		changeSkill("SparkPlayer", { })
		local grantedEffect = data.skills.SparkPlayer
		local castTime = grantedEffect.castTime
		grantedEffect.castTime = 0
		useSpell()
		tryMods({ { }, { skillData("castTimeOverride", 0.7) }, { skillData("triggered", true) } })
		grantedEffect.castTime = castTime
	end)

	it("trauma with faster attacks", function()
		useStaff()
		tryMods({ { }, { { "Speed", "MORE", 30 }, { "ActionSpeed", "INC", 20 } }, { { "SpeedPerTrauma", "INC", 60 }, { "Speed", "MORE", 30 }, { "ActionSpeed", "INC", 20 } } }, { }, { { "HasTrauma", "FLAG", true }, { "TraumaDuration", "BASE", 3 }, { "SpeedPerTrauma", "INC", 2 } })
	end)
end)
