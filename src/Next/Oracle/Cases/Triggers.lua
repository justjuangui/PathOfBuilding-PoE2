-- Path of Building
--
-- Module: Oracle Trigger Cases
-- Builds for branches of the trigger calculations that the project's own specs don't reach. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/Triggers.lua. The checks only make sure that a case still does what its name says. The engines are what is compared.
--
describe("Triggers", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local calculate, paste, equip, select, configure = common.calculate, common.paste, common.equip, common.select, common.configure

	local function skill()
		return build.calcsTab.mainEnv.player.mainSkill
	end

	local function output()
		return build.calcsTab.mainOutput
	end

	before_each(function()
		newBuild()
	end)

	it("two weapons that hit in turn give the average of their Energy", function()
		equip("Wooden Club\nAdds 40 to 80 Physical Damage", "Weapon 1")
		equip("Smithing Hammer\nAdds 5 to 9 Physical Damage", "Weapon 2")
		paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
		paste("Cast on Critical 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		assert.is_true(output().SkillTriggerRate > 0)
		configure({ customMods = "50% increased Attack Speed\n30% increased Critical Hit Chance" })
	end)

	it("a skill that hits with both weapons at once rolls each of them", function()
		equip("Wooden Club\nAdds 40 to 80 Physical Damage", "Weapon 1")
		equip("Smithing Hammer\nAdds 5 to 9 Physical Damage", "Weapon 2")
		paste("Boneshatter 20/0  1\nVolcanic Eruption 1/0  1")
		select("TriggeredVolcanicEruptionPlayer")
		configure({ conditionEnemyIgnited = true, enemyEvasion = 9000 })
		for _, candidate in ipairs(build.calcsTab.mainEnv.player.activeSkillList) do
			candidate.skillData.doubleHitsWhenDualWielding = true
		end
	end)

	it("skills without damaging hits or ailments give no Energy", function()
		paste("Spark 20/0  1")
		paste("Cast on Elemental Ailment 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ customMods = "Never deal Critical Hits\nDeal no Lightning Damage\n100% reduced chance to Shock\n100% less chance to Shock" })
	end)

	it("sources that never hit give no Energy", function()
		equip("Wrapped Quarterstaff")
		paste("Ice Strike 20/0  1")
		paste("Cast on Elemental Ailment 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ }, function(modList)
			modList:NewMod("Speed", "MORE", -100, "Case")
		end)
	end)

	it("sources generate less Energy", function()
		paste("Spark 20/0  1")
		paste("Cast on Critical 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ }, function(modList)
			modList:NewMod("EnergyGeneratedFromSkill", "MORE", -30, "Case")
		end)
		assert.is_true(output().SkillTriggerRate > 0)
	end)

	it("damage over time can't be blocked", function()
		equip("Crucible Tower Shield")
		paste("skillId:MetaCastOnBlockPlayer Cast on Block 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ enemyDamageType = "Average" })
		for _, damageType in ipairs({ "Melee", "Projectile", "Spell", "SpellProjectile", "Untyped", "DamageOverTime" }) do
			configure({ enemyDamageType = damageType })
		end
	end)

	for _, case in ipairs({ { "Frost Bomb", "FrostBombPlayer" }, { "Frost Wall", "FrostWallPlayer" } }) do
		it("the cooldown limits " .. case[1], function()
			paste("Spark 20/0  1")
			paste("Cast on Critical 20/0  1\n" .. case[1] .. " 20/0  1")
			for _, group in ipairs(build.skillsTab.socketGroupList) do
				for _, candidate in ipairs(group.displaySkillList or { }) do
					if candidate.activeEffect.grantedEffect.name == case[1] and candidate.skillData then
						case.id = candidate.activeEffect.grantedEffect.id
					end
				end
			end
			select(case.id)
			configure({ customMods = "1000% increased Critical Hit Chance\n500% increased Cast Speed\n5000% more Spell Damage" })
			configure({ customMods = "1000% increased Critical Hit Chance\n500% increased Cast Speed\n5000% more Spell Damage\n60% increased Cooldown Recovery Rate" })
			configure({ }, function(modList)
				modList:NewMod("AdditionalCooldownUses", "BASE", 2, "Case")
			end)
		end)
	end

	it("an Invocation has its own cooldown", function()
		paste("Spark 20/0  1")
		paste("Elemental Invocation 20/0  1\nFrost Bomb 20/0  1\nSpark 20/0  1")
		select("FrostBombPlayer")
		configure({ customMods = "500% increased Cast Speed\n500% increased chance to Shock" })
		configure({ customMods = "500% increased Cast Speed\n500% increased chance to Shock\n80% increased Cooldown Recovery Rate" })
		configure({ }, function(modList)
			modList:NewMod("EnergyConsumeHalfChance", "BASE", 40, "Case")
			modList:NewMod("EnergyRefundChance", "BASE", 30, "Case")
		end)
	end)

	it("chances to refund Energy and to consume half of it combine for every skill", function()
		paste("Spark 20/0  1")
		paste("Cast on Critical 20/0  1\nComet 20/0  1\nFireball 20/0  1")
		select("CometPlayer")
		for _, chances in ipairs({ { 0, 35 }, { 40, 0 }, { 40, 35 }, { 100, 100 }, { 150, 0 } }) do
			configure({ }, function(modList)
				modList:NewMod("EnergyConsumeHalfChance", "BASE", chances[1], "Case")
				modList:NewMod("EnergyRefundChance", "BASE", chances[2], "Case")
			end)
		end
		configure({ customMods = "50% increased Energy generated by Meta Skills\n" }, function(modList)
			modList:NewMod("TotalCastTime", "BASE", 0.4, "Case")
			modList:NewMod("EnergyGenerated", "INC", 45, "Case")
		end)
	end)

	it("skills can need no Energy", function()
		paste("Spark 20/0  1")
		paste("Cast on Critical 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ }, function(modList)
			modList:NewMod("TotalCastTime", "BASE", -5, "Case")
		end)
		assert.is_truthy(skill().infoMessage:find("no socketed skills"))
	end)

	it("a disabled meta gem doesn't trigger anything", function()
		paste("Spark 20/0  1")
		paste("Cast on Critical 20/0  1\nComet 20/0  1\nFireball 20/0  1")
		select("CometPlayer")
		build.skillsTab.socketGroupList[2].gemList[1].enabled = false
		calculate()
		build.skillsTab.socketGroupList[2].gemList[1].enabled = true
		build.skillsTab.socketGroupList[2].gemList[3].enabled = false
		calculate()
	end)

	it("unsupported meta gems are cast by yourself", function()
		for _, gem in ipairs({ "Cast on Minion Death", "Cast on Elemental Ailment", "Reaper's Invocation", "Barrier Invocation", "Lingering Illusion" }) do
			newBuild()
			paste("Spark 20/0  1")
			paste(gem .. " 20/0  1\nComet 20/0  1")
			pcall(select, "CometPlayer")
			calculate()
		end
	end)

	it("cooldowns of triggered skills", function()
		paste("Spark 20/0  1\nMana Flare 20/0  1")
		select("TriggeredManaFlarePlayer")
		for _, mod in ipairs({ { "CooldownRecovery", "OVERRIDE", 0.7 }, { "CooldownRecovery", "OVERRIDE", 0 }, { "CooldownRecovery", "BASE", 0.35 }, { "CooldownRecovery", "BASE", 5 }, { "CooldownRecovery", "INC", 37 },
			{ "CooldownRecovery", "INC", -40 }, { "CooldownRecoveryFromTemporalis", "BASE", -0.2 }, { "CooldownRecoveryFromTemporalis", "BASE", -9 }, { "AdditionalCooldownUses", "BASE", 1 } }) do
			for _, mode in ipairs({ "BASE", "AVERAGE" }) do
				configure({ cooldownMode = mode }, function(modList)
					modList:NewMod(mod[1], mod[2], mod[3], "Case")
					modList:NewMod("CooldownChanceNotConsume", "BASE", 0.25, "Case")
				end)
			end
		end
	end)

	it("triggered skills without a cooldown", function()
		equip("Wooden Club")
		paste("Rolling Slam 20/0  1\nBrambleslam 1/0  1")
		select("TriggeredBrambleslamPlayer")
		configure({ }, function(modList)
			modList:NewMod("CooldownRecovery", "BASE", 0.4, "Case")
		end)
		newBuild()
		paste("Despair 20/0  1\nImpending Doom 1/0  1")
		select("DoomBlastPlayer")
		configure({ }, function(modList)
			modList:NewMod("CooldownRecovery", "BASE", 0.4, "Case")
		end)
	end)

	it("sources that are never used trigger nothing", function()
		paste("Spark 20/0  1\nMana Flare 20/0  1")
		select("TriggeredManaFlarePlayer")
		configure({ }, function(modList)
			modList:NewMod("Speed", "MORE", -100, "Case")
		end)
	end)

	it("the fastest of several sources is used", function()
		paste("Spark 20/0  1")
		paste("Fireball 20/0  1")
		paste("Arc 20/0  1")
		paste("Cast on Critical 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		build.skillsTab.socketGroupList[1].enabled = false
		calculate()
		build.skillsTab.socketGroupList[3].enabled = false
		calculate()
		build.skillsTab.socketGroupList[2].enabled = false
		calculate()
		assert.is_truthy(skill().infoMessage:find("No "))
	end)

	it("a disabled main skill isn't triggered", function()
		equip("Wrapped Quarterstaff")
		paste("Lightning Arrow 20/0  1")
		calculate()
	end)

	it("a second copy of a support doesn't trigger the first one's skill", function()
		paste("Spark 20/0  1\nMana Flare 20/0  1\nFan The Flames II 1/0  1\nBone Shrapnel 1/0  1")
		paste("Fireball 20/0  1\nMana Flare 20/0  1")
		select("TriggeredManaFlarePlayer")
		select("TriggeredBoneShrapnelPlayer")
		configure({ conditionEnemyPinned = true, conditionEnemyIgnited = true })
	end)

	it("Doom Blast with curses that overlap", function()
		paste("Hexblast 20/0  1")
		paste("Despair 20/0  1\nImminent Doom 20/0  1")
		select("DoomBlastPlayerTwo")
		for _, source in ipairs({ "expiration", "replacement", "hexblast" }) do
			for _, overlaps in ipairs({ 1, 3 }) do
				configure({ doomBlastSource = source, curseOverlaps = overlaps })
			end
		end
		-- A curse that lasts longer than it takes to cast is replaced
		configure({ doomBlastSource = "expiration", customMods = "90% reduced Cast Speed" })
		configure({ doomBlastSource = "expiration" }, function(modList)
			modList:NewMod("Duration", "MORE", -95, "Case")
			modList:NewMod("PrimaryDuration", "MORE", -95, "Case")
		end)
		build.skillsTab.socketGroupList[1].enabled = false
		configure({ doomBlastSource = "hexblast" })
	end)

	it("frogs come out of cursed ground", function()
		paste("Despair 20/0  1\nDoedre's Undoing 1/0  1")
		select("ChaosFrogExplosionPlayer")
		configure({ customMods = "200% increased Cast Speed" })
		newBuild()
		paste("Despair 20/0  1\nDoedre's Undoing 1/0  1\nSpell Cascade 20/0  1")
		select("ChaosFrogExplosionPlayer")
		configure({ }, function(modList)
			modList:NewMod("SkillLimit", "BASE", 3, "Case")
			modList:NewMod("Duration", "INC", 80, "Case")
		end)
	end)

	it("Plague Bearer without poison", function()
		equip("Warmonger Bow")
		paste("Plague Bearer 20/20  1")
		select("PlagueBearerNovaPlayer")
		paste("Gas Arrow 20/0  1")
		select("PlagueBearerNovaPlayer")
	end)

	it("dodge rolling", function()
		paste("Cast on Dodge 20/0  1\nComet 20/0  1\nFireball 20/0  1")
		select("CometPlayer")
		for _, mods in ipairs({ "30% increased Movement Speed", "60% reduced Movement Speed", "+1.7 metres to Dodge Roll distance", "You cannot Dodge Roll" }) do
			configure({ customMods = mods })
		end
		configure({ }, function(modList)
			modList:NewMod("DodgeRollSpeed", "INC", 35, "Case")
			modList:NewMod("DodgeRollDistance", "BASE", 2.3, "Case")
			modList:NewMod("DodgeRollTime", "MORE", -20, "Case")
		end)
	end)

	it("charms", function()
		paste("skillId:MetaCastOnCharmUsePlayer Cast on Charm Use 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ }, function(modList)
			modList:NewMod("Multiplier:CharmChargesUsedPerSecond", "BASE", 3.4, "Case")
		end)
		assert.is_true(output().SkillTriggerRate > 0)
	end)

	it("Monster Power limits the Energy of each event", function()
		paste("Spark 20/0  1")
		paste("Cast on Critical 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ monsterPower = 1, enemyLevel = 1, customMods = "9000% more Damage" })
		configure({ monsterPower = 20, enemyLevel = 1 })
		configure({ }, function(modList)
			modList:NewMod("MonsterPower", "OVERRIDE", 7, "Case")
		end)
		newBuild()
		paste("Frostbolt 20/0  1")
		paste("Elemental Invocation 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ monsterPower = 20, enemyLevel = 1, customMods = "900% increased Freeze Buildup" })
		configure({ monsterPower = 20, enemyLevel = 1, customMods = "20% increased Freeze Buildup" })
		newBuild()
		paste("Fireball 20/0  1")
		paste("Elemental Invocation 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		configure({ monsterPower = 20, enemyLevel = 1, customMods = "900% increased Ignite chance\n9000% more Fire Damage" })
	end)

	-- A unique that is triggered by Critical Hits with any skill
	local function equipChoir()
		for _, raw in ipairs(data.uniques.amulet) do
			if raw:match("^Choir of the Storm") then
				build.itemsTab:CreateDisplayItemFromRaw(raw)
				build.itemsTab:AddDisplayItem()
				runCallback("OnFrame")
			end
		end
	end

	it("skills that are triggered can trigger others", function()
		equipChoir()
		paste("Cast on Dodge 20/0  1\nComet 20/0  1")
		select("UniqueBreachLightningBoltPlayer")
		assert.is_truthy(skill().infoMessage:find("Comet"))
		paste("Spark 20/0  1\nMana Flare 20/0  1")
		select("UniqueBreachLightningBoltPlayer")
		select("TriggeredManaFlarePlayer")
	end)

	it("the skill that crits most often is used, not the fastest", function()
		equipChoir()
		for _, gem in ipairs({ "Spark", "Arc", "Comet", "Fireball", "Frostbolt" }) do
			paste(gem .. " 20/0  1")
		end
		select("UniqueBreachLightningBoltPlayer")
		for _ = 1, 4 do
			local name = skill().infoMessage:match(": (.*)")
			for _, group in ipairs(build.skillsTab.socketGroupList) do
				if group.displayLabel == name then
					group.enabled = false
				end
			end
			calculate()
		end
	end)

	it("skills of totems don't trigger anything", function()
		equipChoir()
		paste("Spark 20/0  1\nSpell Totem 20/0  1")
		paste("Spell Totem 20/0  1\nSpark 20/0  1")
		select("UniqueBreachLightningBoltPlayer")
	end)

	it("hits that are evaded or dodged can't be blocked", function()
		equip("Crucible Tower Shield")
		paste("skillId:MetaCastOnBlockPlayer Cast on Block 20/0  1\nComet 20/0  1")
		select("CometPlayer")
		for _, damageType in ipairs({ "Average", "Melee", "Projectile", "Spell", "SpellProjectile", "Untyped" }) do
			configure({ enemyDamageType = damageType }, function(modList)
				for name, value in pairs({ Evasion = 4000, AttackDodgeChance = 20, SpellDodgeChance = 35, SpellDodgeChanceMax = 75, BlockChance = 10, SpellBlockChance = 22, ProjectileBlockChance = 7, ProjectileSpellBlockChance = 9 }) do
					modList:NewMod(name, "BASE", value, "Case")
				end
			end)
		end
	end)
end)
