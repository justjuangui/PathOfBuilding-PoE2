-- Path of Building
--
-- Module: Oracle Offence Setup Cases
-- Modifiers that also apply to something else, and what else the offence calculations prepare before they start. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/OffenceSetup.lua. The engines are what is compared.
--
describe("Offence setup", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local calculate, paste, equip, select, configure = common.calculate, common.paste, common.equip, common.select, common.configure

	before_each(function()
		newBuild()
	end)

	-- Modifiers of every kind that can be made to apply to something else
	local function addSources(modList)
		local flags, keywords = ModFlag, KeywordFlag
		local function add(name, modType, value, modFlags, keywordFlags, ...)
			modList:NewMod(name, modType, value, "Case " .. name .. value, modFlags or 0, keywordFlags or 0, ...)
		end
		local limited = { type = "PerStat", stat = "Str", div = 10, limit = 30, limitTotal = true }
		local combat = { type = "Condition", var = "Combat" }
		for index, damageFlags in ipairs({ 0, flags.Spell, flags.Attack, flags.Claw, flags.Thorns, flags.Projectile, OR64(flags.Spell, flags.Projectile), OR64(flags.Claw, flags.Attack), OR64(flags.Thorns, flags.Projectile), OR64(flags.Claw, flags.Hit) }) do
			add("Damage", "INC", 10 + index, damageFlags)
			add("Damage", "INC", 20 + index, damageFlags, 0, combat)
			add("Damage", "MORE", 2 + index, damageFlags)
		end
		add("Damage", "INC", 2, flags.Spell, 0, limited)
		add("Damage", "INC", 33, 0, keywords.Warcry)
		add("Damage", "INC", 34, 0, OR64(keywords.Warcry, keywords.Fire), combat)
		add("Damage", "MORE", 35, 0, keywords.Warcry)
		modList:NewMod("Damage", "INC", 12, "Strength", flags.Spell)
		modList:NewMod("PhysicalDamage", "INC", 13, "Strength", flags.Melee)
		modList:NewMod("PhysicalDamage", "INC", 14, "Strength", OR64(flags.Attack, flags.Projectile))
		for index, speedFlags in ipairs({ 0, flags.Cast, flags.Attack, flags.Claw, OR64(flags.Claw, flags.Attack), OR64(flags.Cast, flags.Attack) }) do
			add("Speed", "INC", 4 + index, speedFlags)
			add("Speed", "INC", 14 + index, speedFlags, 0, combat)
		end
		add("Speed", "INC", 1, flags.Cast, 0, limited)
		for index, critFlags in ipairs({ 0, flags.Claw, OR64(flags.Claw, flags.Hit), flags.Spell }) do
			add("CritChance", "INC", 40 + index, critFlags)
			add("CritChance", "INC", 50 + index, critFlags, 0, combat)
			add("CritMultiplier", "BASE", 6 + index, critFlags)
			add("CritMultiplier", "BASE", 16 + index, critFlags, 0, combat)
		end
		for index, speedFlags in ipairs({ 0, flags.Bow, flags.Projectile }) do
			add("ProjectileSpeed", "INC", 7 + index, speedFlags)
			add("ProjectileSpeed", "INC", 17 + index, speedFlags, 0, combat)
		end
		for index, name in ipairs({ "EnemyHeavyStunBuildup", "LightRadius" }) do
			add(name, "INC", 21 + index)
			add(name, "INC", 25 + index, flags.Attack, 0, combat)
			add(name, "MORE", 15 + index)
		end
		for index, mod in ipairs({
			modLib.createMod("Damage", "INC", 31, "Case minion"), modLib.createMod("Damage", "MORE", 32, "Case minion"), modLib.createMod("Damage", "INC", 33, "Case minion", flags.Attack, 0, { type = "ActorCondition", actor = "parent", var = "Combat" }),
			modLib.createMod("Damage", "INC", 3, "Case minion", 0, 0, limited), modLib.createMod("Speed", "INC", 34, "Case minion"), modLib.createMod("Speed", "INC", 35, "Case minion", flags.Attack), modLib.createMod("Speed", "INC", 36, "Case minion", flags.Cast),
			modLib.createMod("Speed", "MORE", 37, "Case minion", flags.Attack), modLib.createMod("Life", "INC", 38, "Case minion"),
		}) do
			modList:NewMod("MinionModifier", "LIST", { mod = mod }, "Case minion " .. index)
			-- Another one, so that there are not as many for companions
			modList:NewMod("MinionModifier", "LIST", { mod = mod }, "Case other minion " .. index)
			modList:NewMod("MinionModifier", "LIST", { mod = mod }, "Case companion " .. index, { type = "SkillType", skillType = SkillType.CreatesCompanion })
			modList:NewMod("MinionModifier", "LIST", { mod = mod }, "Case listed companion " .. index, { type = "SkillType", skillTypeList = { SkillType.CreatesMinion, SkillType.CreatesCompanion } })
			modList:NewMod("MinionModifier", "LIST", { mod = mod }, "Case listed other " .. index, { type = "SkillType", skillTypeList = { SkillType.Spell, SkillType.Attack } })
			modList:NewMod("MinionModifier", "LIST", { mod = mod }, "Case other " .. index, { type = "SkillType", skillType = SkillType.CreatesMinion })
		end
	end

	-- Flags with the modifiers that change how much of it applies
	local transfers = {
		{ "MinionDamageAppliesToPlayer", "ImprovedMinionDamageAppliesToPlayer" }, { "CompanionDamageAppliesToPlayer" }, { "MinionAttackSpeedAppliesToPlayer", "ImprovedMinionAttackSpeedAppliesToPlayer" },
		{ "SpellDamageAppliesToAttacks", "ImprovedSpellDamageAppliesToAttacks" }, { "ThornsDamageApplyToAttackDamage" }, { "CastSpeedAppliesToAttacks", "ImprovedCastSpeedAppliesToAttacks" },
		{ "CastSpeedAppliesToProjectileSpeed", "ImprovedCastSpeedAppliesToProjectileSpeed" }, { "ProjectileSpeedAppliesToBowDamage" }, { "WarcryDamageAppliesToSkill" }, { "PinBuildupInsteadOfHeavyStunBuildup" },
		{ "FreezeBuildupInsteadOfStunBuildup" }, { "ProjectileSpeedAppliesToProjectileDamage" }, { "ClawDamageAppliesToUnarmed" }, { "ClawAttackSpeedAppliesToUnarmed" }, { "ClawCritChanceAppliesToUnarmed" },
		{ "CritChanceIncreasedByUncappedLightningRes" }, { "CritChanceIncreasedByLightningRes" }, { "CritChanceIncreasedByOvercappedLightningRes" }, { "CritChanceIncreasedBySpellSuppressChance" },
		{ "LightRadiusAppliesToAccuracy" }, { "LightRadiusAppliesToAreaOfEffect" }, { "LightRadiusAppliesToDamage" }, { "CastSpeedAppliesToTrapThrowingSpeed" },
		{ "TransfigurationOfBody" }, { "TransfigurationOfMind" }, { "TransfigurationOfSoul" },
	}
	local function addOther(modList)
		modList:NewMod("LightningResist", "BASE", 170, "Case")
		modList:NewMod("SpellSuppressionChance", "BASE", 24, "Case")
		for index, name in ipairs({ "Life", "Mana", "EnergyShield" }) do
			modList:NewMod(name, "INC", 40 + index, "Case")
			modList:NewMod(name, "INC", 7, "Case attack", ModFlag.Attack)
		end
	end

	local skills = {
		{ name = "an attack", weapon = "Wrapped Quarterstaff", gems = "Ice Strike 20/0  1", id = "IceStrikePlayer" },
		{ name = "a bow", weapon = "Warmonger Bow", gems = "Lightning Arrow 20/0  1", id = "LightningArrowPlayer" },
		{ name = "a spell", gems = "Spark 20/0  1", id = "SparkPlayer" },
		{ name = "bare hands" },
	}
	for _, setup in ipairs(skills) do
		it("modifiers that also apply to something else with " .. setup.name, function()
			if setup.weapon then
				equip(setup.weapon)
			end
			-- Without any skill it is the default attack
			if setup.gems then
				paste(setup.gems)
				select(setup.id)
			end
			for _, transfer in ipairs(transfers) do
				for _, improved in ipairs(transfer[2] and { false, 150 } or { false }) do
					configure({ }, function(modList)
						addSources(modList)
						addOther(modList)
						modList:NewMod(transfer[1], "FLAG", true, "Case flag")
						if improved then
							modList:NewMod(transfer[2], "MAX", improved, "Case")
						end
					end)
				end
			end
			-- The order matters when one leads to another
			configure({ }, function(modList)
				addSources(modList)
				addOther(modList)
				for _, transfer in ipairs(transfers) do
					modList:NewMod(transfer[1], "FLAG", true, "Case flag")
				end
			end)
			configure({ }, function(modList)
				addSources(modList)
				modList:NewMod("MinionDamageAppliesToPlayer", "FLAG", true, "Case flag", ModFlag.Attack)
				modList:NewMod("SkillData", "LIST", { key = "arrowSpeedAppliesToAreaOfEffect", value = true }, "Case")
			end)
		end)
	end

	it("damage from strength only goes away when it applies to attacks as spell damage", function()
		equip("Wrapped Quarterstaff")
		paste("Ice Strike 20/0  1")
		select("IceStrikePlayer")
		for _, source in ipairs({ "Strength", "Case" }) do
			configure({ }, function(modList)
				modList:NewMod("SpellDamageAppliesToAttacks", "FLAG", true, "Case flag")
				modList:NewMod("Damage", "INC", 12, source, ModFlag.Spell)
				modList:NewMod("PhysicalDamage", "INC", 13, "Strength", ModFlag.Melee)
			end)
		end
	end)

	it("critical hit modifiers of claws apply to minions", function()
		equip("Rattling Sceptre\nImplicits: 1\nGrants Skill: Level 10 Skeletal Warrior Minion")
		paste("Skeletal Sniper 20/0  1")
		configure({ }, function(modList)
			addSources(modList)
			modList:NewMod("ClawCritChanceAppliesToMinions", "FLAG", true, "Case flag")
			modList:NewMod("ClawCritMultiplierAppliesToMinions", "FLAG", true, "Case flag")
		end)
	end)

	it("skill data from modifiers", function()
		paste("Spark 20/0  1")
		select("SparkPlayer")
		configure({ }, function(modList)
			for _, value in ipairs({ { key = "caseMaximum", value = 5, merge = "MAX" }, { key = "caseMaximum", value = 9, merge = "MAX" }, { key = "caseMaximum", value = 7, merge = "MAX" }, { key = "caseLast", value = 1 }, { key = "caseLast", value = 2 }, { key = "chanceToTriggerOnFocus", value = 20 } }) do
				modList:NewMod("SkillData", "LIST", value, "Case")
			end
			modList:NewMod("ActiveTrapLimit", "BASE", 3, "Case")
			modList:NewMod("ActiveMineLimit", "BASE", 4, "Case")
			modList:NewMod("ArmourBreakPerHit", "BASE", 80, "Case")
			modList:NewMod("ArmourBreakPerHit", "INC", 50, "Case")
		end)
		paste("Cast on Dodge 20/0  1\nComet 20/0  1")
		select("CometPlayer")
	end)

	it("flasks", function()
		equip("Ultimate Life Flask")
		equip("Ultimate Mana Flask")
		paste("Spark 20/0  1")
		select("SparkPlayer")
	end)

	it("Elusive with Nightblade", function()
		paste("Spark 20/0  1")
		select("SparkPlayer")
		for _, effect in ipairs({ 100, 63 }) do
			configure({ }, function(modList)
				modList:NewMod("Elusive", "FLAG", true, "Case")
				modList:NewMod("ElusiveEffect", "OVERRIDE", effect, "Case")
				modList:NewMod("SupportedByNightblade", "FLAG", true, "Case")
				modList:NewMod("NightbladeElusiveCritMultiplier", "BASE", 77, "Case")
			end)
		end
	end)

	local weapons = {
		{ "one weapon", { "Wooden Club\nAdds 41 to 83 Physical Damage\nAdds 5 to 9 Fire Damage", "Weapon 1" } },
		{ "two weapons", { "Wooden Club\nAdds 41 to 83 Physical Damage\nAdds 5 to 9 Fire Damage", "Weapon 1" }, { "Smithing Hammer\nAdds 3 to 90 Lightning Damage", "Weapon 2" } },
		{ "a two handed weapon", { "Wrapped Quarterstaff\nAdds 41 to 83 Physical Damage" } },
		{ "a wand", { "Bone Wand", "Weapon 1" } },
		{ "a dagger", { "Glass Shank\nAdds 11 to 18 Physical Damage", "Weapon 1" } },
		{ "two daggers", { "Glass Shank\nAdds 11 to 18 Physical Damage", "Weapon 1" }, { "Glass Shank\nAdds 5 to 9 Cold Damage", "Weapon 2" } },
		{ "a shield", { "Crucible Tower Shield" } },
		{ "a weapon and an off hand dagger", { "Wooden Club", "Weapon 1" }, { "Glass Shank\nAdds 5 to 9 Cold Damage", "Weapon 2" } },
		{ "no weapon" },
	}
	for _, setup in ipairs(weapons) do
		it("weapon damage applies to spells with " .. setup[1], function()
			for index = 2, #setup do
				equip(setup[index][1], setup[index][2])
			end
			paste("Spark 20/0  1")
			select("SparkPlayer")
			for _, mods in ipairs({
				{ { "Battlemage", "FLAG", true } }, { { "Battlemage", "FLAG", true }, { "MainHandWeaponDamageAppliesToSpells", "MAX", 45 } }, { { "OneHandWeaponDamageAppliesToSpells", "MAX", 70 } },
				{ { "SkillData", "LIST", { key = "gainPercentBaseWandDamageToSpells", value = 35 } } }, { { "SkillData", "LIST", { key = "gainPercentBaseDaggerDamageToSpells", value = 35 } } },
			}) do
				configure({ }, function(modList)
					for _, mod in ipairs(mods) do
						modList:NewMod(mod[1], mod[2], mod[3], "Case")
					end
				end)
			end
		end)
	end

	it("weapons change type for spells that use them", function()
		equip("Bone Wand", "Weapon 1")
		equip("Bone Wand", "Weapon 2")
		paste("Spark 20/0  1")
		select("SparkPlayer")
		configure({ }, function(modList)
			modList:NewMod("SkillData", "LIST", { key = "gainPercentBaseWandDamageToSpells", value = 35 }, "Case")
		end)
	end)

	it("allies gain weapon damage", function()
		equip("Wooden Club\nAdds 41 to 83 Physical Damage\nAdds 5 to 9 Fire Damage", "Weapon 1")
		paste("Companion: Lightless Abomination 15/0  1")
		configure({ }, function(modList)
			modList:NewMod("Multiplier:MainHandDamageToAllies", "BASE", 25, "Case")
			modList:NewMod("Multiplier:MainHandDamageToAllies", "BASE", 11, "Another case")
			modList:NewMod("MinionModifier", "LIST", { mod = modLib.createMod("GainMainHandDmgFromParent", "FLAG", true, "Case") }, "Case")
		end)
	end)

	it("supports of each colour", function()
		paste("Spark 20/0  1\nMultishot I 1/0  1\nConsidered Casting 1/0  1\nPierce I 1/0  1\nHeft 1/0  1\nMana Flare 1/0  1")
		select("SparkPlayer")
		local flags = { "SkillDamageIncreasedPerRedSupport", "SkillSpeedIncreasedPerGreenSupport", "SkillCritChanceIncreasedPerBlueSupport" }
		for index = 1, 4 do
			configure({ }, function(modList)
				for flagIndex, flag in ipairs(flags) do
					if flagIndex == index or index == 4 then
						modList:NewMod(flag, "FLAG", 6 + flagIndex, "Case " .. flag)
					end
				end
			end)
		end
	end)

	it("projectiles fired one after another", function()
		equip("Warmonger Bow")
		paste("Lightning Arrow 20/0  1")
		select("LightningArrowPlayer")
		for _, mods in ipairs({
			{ }, { { "ProjectileCount", "BASE", 3 } }, { { "BarrageRepeats", "BASE", 4 }, { "BarrageRepeatDamage", "MORE", -40 } }, { { "ProjectileCount", "BASE", 3 }, { "BarrageAttackTimePenalty", "BASE", 35 } },
			{ { "TwoAdditionalProjectilesChance", "BASE", 40 } }, { { "SurpassingProjectileChance", "BASE", 130 } }, { { "ProjectileCount", "BASE", 3 }, { "ProjectileCount", "MORE", 50 } }, { { "ProjectileCount", "BASE", 3 }, { "OneShotProj", "FLAG", true } },
			{ { "ProjectileCount", "BASE", 3 }, { "NoAdditionalProjectiles", "FLAG", true } }, { { "ProjectileCount", "BASE", 3 }, { "TriggeredBySnipe", "FLAG", true } },
		}) do
			configure({ }, function(modList)
				modList:NewMod("SequentialProjectiles", "FLAG", true, "Case")
				for _, mod in ipairs(mods) do
					modList:NewMod(mod[1], mod[2], mod[3], "Case")
				end
			end)
		end
	end)

	it("repeats", function()
		paste("Spark 20/0  1")
		select("SparkPlayer")
		local kinds = {
			{ }, { { "RepeatAreaOfEffect", "INC", 21 } }, { { "RepeatFinalAreaOfEffect", "INC", 22 } }, { { "RepeatPerRepeatAreaOfEffect", "INC", 23 } }, { { "RepeatFinalDoubleDamageChance", "BASE", 24 } }, { { "RepeatFinalDamage", "MORE", 25 } },
			{ { "RepeatPerRepeatDamage", "MORE", 26 } }, { { "RepeatFinalDamage", "MORE", 25 }, { "RepeatPerRepeatDamage", "MORE", 26 } }, { { "RepeatOneDamage", "MORE", 11 }, { "RepeatTwoDamage", "MORE", 12 }, { "RepeatThreeDamage", "MORE", 13 } },
			{ { "RepeatOneDamage", "MORE", 11 }, { "RepeatTwoDamage", "MORE", 12 }, { "RepeatFinalDamage", "MORE", 25 } }, { { "FinalRepeatSumsDamage", "FLAG", true } }, { { "FinalRepeatSumsDamage", "FLAG", true }, { "RepeatFinalDamage", "MORE", 25 } },
			{ { "OnlyFinalRepeat", "FLAG", true }, { "RepeatFinalDamage", "MORE", 25 } }, { { "CannotRepeat", "FLAG", true }, { "RepeatFinalDamage", "MORE", 25 } },
		}
		for _, mode in ipairs({ "NONE", "AVERAGE", "FINAL" }) do
			for index, mods in ipairs(kinds) do
			for _, count in ipairs(index == 1 and { 0, 1, 3 } or { 1 + index % 2 * 2, 2 }) do
				configure({ repeatMode = mode }, function(modList)
					modList:NewMod("RepeatCount", "BASE", count, "Case")
					for _, mod in ipairs(mods) do
						modList:NewMod(mod[1], mod[2], mod[3], "Case", mod[2] == "FLAG" and 0 or ModFlag.Spell, 0, { type = "Condition", var = "Combat" })
					end
				end)
			end
			end
		end
	end)

	for _, gem in ipairs({ { "Spark", "SparkPlayer" }, { "Comet", "CometPlayer" }, { "Flame Wall", "FlameWallPlayer" } }) do
		it("what can repeat: " .. gem[1], function()
			paste("Cast on Dodge 20/0  1\n" .. gem[1] .. " 20/0  1")
			select(gem[2])
			configure({ repeatMode = "AVERAGE" }, function(modList)
				modList:NewMod("RepeatCount", "BASE", 2, "Case")
			end)
			newBuild()
			paste(gem[1] .. " 20/0  1")
			select(gem[2])
			configure({ repeatMode = "AVERAGE" }, function(modList)
				modList:NewMod("RepeatCount", "BASE", 2, "Case")
			end)
		end)
	end

	it("crossbows and grenades", function()
		equip("Tense Crossbow\n20% increased Attack Speed")
		paste("Armour Piercing Rounds 20/0  1")
		for _, group in ipairs(build.skillsTab.socketGroupList) do
			for _, skill in ipairs(group.displaySkillList or { }) do
				select(skill.activeEffect.grantedEffect.id)
				configure({ }, function(modList)
					modList:NewMod("CrossbowBoltCount", "BASE", 4, "Case")
					modList:NewMod("ReloadSpeed", "INC", 30, "Case")
				end)
			end
		end
		paste("Explosive Grenade 20/0  1")
		select("ExplosiveGrenadePlayer")
		for _, chance in ipairs({ 0, 35, 140 }) do
			configure({ }, function(modList)
				modList:NewMod("GrenadeActivateTwice", "BASE", chance, "Case")
			end)
		end
	end)

	it("hits with both weapons", function()
		equip("Wooden Club\nAdds 40 to 80 Physical Damage", "Weapon 1")
		equip("Smithing Hammer\nAdds 5 to 9 Physical Damage", "Weapon 2")
		paste("Boneshatter 20/0  1")
		select("BoneshatterPlayer")
		configure({ }, function(modList)
			modList:NewMod("SkillData", "LIST", { key = "doubleHitsWhenDualWielding", value = true }, "Case")
		end)
	end)

	it("seals", function()
		paste("Spark 20/0  1")
		select("SparkPlayer")
		for _, flags in ipairs({ { "DamageSeal" }, { "DamageSeal", "UseMaxUnleash" }, { "AreaSeal" }, { "AreaSeal", "UseMaxUnleash" }, { "DamageSeal", "NoRepeatBonuses" }, { } }) do
			for _, source in ipairs({ "Skill:SparkPlayer", "Case" }) do
				configure({ }, function(modList)
					modList:NewMod("HasSeals", "FLAG", true, source)
					for _, flag in ipairs(flags) do
						modList:NewMod(flag, "FLAG", true, source)
					end
					modList:NewMod("SealCount", "BASE", 3, "Case")
					modList:NewMod("SealGainFrequency", "BASE", 85, "Case")
					modList:NewMod("SealGainFrequency", "INC", 20, "Case")
					modList:NewMod("SealRepeatPenalty", "MORE", 30, "Case")
					modList:NewMod("MaxSealCrit", "INC", 44, "Case")
					modList:NewMod("Speed", "INC", 37, "Case")
				end)
			end
		end
		configure({ }, function(modList)
			modList:NewMod("HasSeals", "FLAG", true, "Case")
			modList:NewMod("DamageSeal", "FLAG", true, "Case")
			modList:NewMod("SealCount", "BASE", 3, "Case")
			modList:NewMod("SealGainFrequency", "BASE", 85, "Case")
			modList:NewMod("SkillData", "LIST", { key = "hitTimeOverride", value = 2 }, "Case")
		end)
	end)

	it("damage gained as a random type", function()
		equip("Wrapped Quarterstaff")
		paste("Ice Strike 20/0  1")
		select("IceStrikePlayer")
		for _, mode in ipairs({ "AVERAGE", "FIRE", "COLD", "LIGHTNING" }) do
			for index, name in ipairs({ "PhysicalDamageGainAsRandom", "PhysicalDamageConvertToRandom", "PhysicalDamageGainAsColdOrLightning", "DamageGainAsRandom" }) do
				configure({ physMode = mode }, function(modList)
					modList:NewMod(name, "BASE", 20 + index, "Case", ModFlag.Attack, 0, { type = "Condition", var = "Combat" })
				end)
			end
		end
		configure({ physMode = nil }, function(modList)
			for index, name in ipairs({ "PhysicalDamageGainAsRandom", "PhysicalDamageConvertToRandom", "PhysicalDamageGainAsColdOrLightning", "DamageGainAsRandom" }) do
				modList:NewMod(name, "BASE", 20 + index, "Case")
			end
		end)
	end)

	it("momentum", function()
		equip("Wrapped Quarterstaff")
		paste("Ice Strike 20/0  1")
		select("IceStrikePlayer")
		for _, stacks in ipairs({ { 8, 2 }, { 8, 20 }, { 8, 2, 3 }, { 8, 2, 30 }, { 0, 0, 5 }, { 0, 0 } }) do
			configure({ }, function(modList)
				modList:NewMod("SupportedByMomentum", "FLAG", true, "Case")
				modList:NewMod("MomentumStacksMax", "BASE", stacks[1], "Case")
				modList:NewMod("MomentumStacksExtra", "BASE", stacks[2], "Case")
				if stacks[3] then
					modList:NewMod("Multiplier:MomentumStacks", "BASE", stacks[3], "Config")
				end
			end)
		end
	end)
end)
