-- Path of Building
--
-- Module: Oracle Buffs Setup Cases
-- Limits, items, flasks, charms, requirements and what else happens before buffs are applied. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/BuffsSetup.lua. The engines are what is compared.
--
describe("Buffs setup", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local paste, equip, select, changeSkill, tryMods = common.paste, common.equip, common.select, common.changeSkill, common.tryMods

	before_each(function()
		newBuild()
	end)
	after_each(function()
		common.restore()
	end)

	local function flag(name, enemy)
		return { name, "FLAG", true, enemy = enemy }
	end
	local function useSpell()
		paste("Spark 20/0  1")
		select("SparkPlayer")
	end
	local function useMinion()
		paste("Skeletal Sniper 20/0  1")
		select("SummonSkeletalSnipersPlayer")
	end

	it("banners and warcry power", function()
		useSpell()
		local valour = { "Multiplier:ValourStacks", "BASE", 30 }
		local perValour = { "Damage", "INC", 1, { type = "Multiplier", var = "BannerValour" } }
		local perPower = { "Damage", "INC", 1, { type = "Multiplier", var = "WarcryPower" } }
		tryMods({
			{ flag("Condition:BannerPlanted"), valour, perValour }, { flag("Condition:BannerPlanted"), valour, perValour, { "MaximumValour", "BASE", 50 } }, { valour, perValour },
			{ perPower }, { perPower, { "WarcryPower", "BASE", -16 } }, { perPower, flag("CryWolfMinimumPower"), { "WarcryPower", "BASE", -16 } }, { perPower, flag("CryWolfMinimumPower"), { "WarcryPower", "BASE", -6 } },
			{ perPower, flag("WarcryInfinitePower") }, { perPower, { "WarcryPower", "OVERRIDE", 7 } }, { perPower, flag("CryWolfMinimumPower") },
		})
	end)
	it("Alchemist's Genius", function()
		useSpell()
		tryMods({ { flag("AlchemistsGenius") }, { flag("AlchemistsGenius"), { "BuffEffectOnSelf", "INC", 43 } } })
	end)
	it("Abyssal Wasting", function()
		useSpell()
		local always = { flag("AbyssalWasted", true) }
		local implied = { { "AbyssalWastingImpliesCondition", "LIST", { condition = "Chilled", applyToEnemy = true } }, { "AbyssalWastingImpliesCondition", "LIST", { condition = "CanWither" } }, { "AbyssalWastingImpliesCondition", "LIST", { condition = "NeverCrit", applyToEnemy = true } } }
		local grants = { { "AbyssalWastingAlsoGrants", "LIST", { mod = modLib.createMod("FireResist", "BASE", -13), applyToEnemy = true } }, { "AbyssalWastingAlsoGrants", "LIST", { mod = modLib.createMod("AilmentChance", "INC", 31), unscalable = true } }, { "AbyssalWastingAlsoGrants", "LIST", { mod = modLib.createMod("Damage", "INC", 21) } } }
		tryMods({ { }, implied, grants, { grants[1], grants[2], grants[3], { "AbyssalWastingEffect", "INC", 37 } } }, { }, always)
		tryMods({ { implied[1], implied[2], grants[1], grants[3] } })
	end)

	it("totem limits", function()
		paste("Shockwave Totem 20/0  1")
		paste("Spark 20/0  1")
		equip("Wooden Club")
		for _, id in ipairs({ "ShockwaveTotemPlayer", "SparkPlayer" }) do
			select(id)
			tryMods({ { }, { { "ActiveTotemLimit", "BASE", 2 } }, { { "ActiveTotemLimit", "BASE", 2 }, { "ActiveTotemLimit", "INC", 50 } }, { { "ActiveTotemLimit", "OVERRIDE", 5 } }, { { "ActiveBallistaLimit", "BASE", 3 } }, { { "TotemsSummoned", "OVERRIDE", 1 } }, { { "Damage", "INC", 10, { type = "Multiplier", var = "TotemsSummoned", actor = "enemy" } }, { "ActiveTotemLimit", "BASE", 3 } } })
		end
	end)
	it("skills that chill without hitting", function()
		for _, change in ipairs({ { types = { "ChillingArea" } }, { types = { "NonHitChill" } } }) do
			for _, bonechill in ipairs({ false, true }) do
				newBuild()
				change.data = bonechill and { supportBonechill = true } or nil
				changeSkill("FrostWallPlayer", change)
				paste("Frost Wall 20/0  1")
				useSpell()
				tryMods({ { }, { flag("CannotChill") }, { { "EnemyChillMagnitude", "INC", 40 }, { "EnemyChillMagnitude", "MORE", 20 } }, { { "ChillVal", "BASE", 30, enemy = true } }, { { "ChillVal", "BASE", 30, enemy = true }, flag("CannotChill") } })
				common.restore()
			end
		end
		changeSkill("FrostWallPlayer", { data = { supportBonechill = true } })
		newBuild()
		paste("Frost Wall 20/0  1")
		useSpell()
		tryMods({ { }, { { "ChillVal", "BASE", 17, enemy = true } }, { { "ChillVal", "BASE", 3, enemy = true } }, { { "ChillVal", "BASE", 17, enemy = true }, flag("CannotChill") } }, { }, { flag("Condition:Chilled", true) })
	end)
	it("limits and chill of one skill only", function()
		changeSkill("FrostWallPlayer", { types = { "ChillingArea" } })
		paste("Frost Wall 20/0  1")
		useMinion()
		tryMods({ { { "EnemyChillMagnitude", "INC", 40, { type = "SkillName", skillName = "Frost Wall" } } }, { { "ActiveMinionLimit", "MORE", 90, { type = "SkillType", skillType = SkillType.Minion } }, { "ActiveSkeletonLimit", "BASE", 5 } } })
	end)
	it("minion limits and counts", function()
		useMinion()
		local perMinion = { "Damage", "INC", 1, { type = "Multiplier", var = "SummonedMinion" } }
		local perPresence = { "Damage", "INC", 2, { type = "Multiplier", var = "MinionPresenceCount" } }
		local only = { "Damage", "INC", 50, { type = "Condition", var = "OnlyMinion" } }
		local lists = { { perMinion, perPresence, only }, { perMinion, only, { "ActiveSkeletonLimit", "BASE", 3 } }, { perMinion, { "ActiveSkeletonLimit", "BASE", 3 }, { "ActiveSkeletonLimit", "INC", 40 }, { "ActiveMinionLimit", "MORE", 50 } }, { perMinion, { "ActiveSkeletonLimit", "OVERRIDE", 9 } }, { perMinion, { "ActiveSkeletonLimit", "BASE", 4 }, { "ActiveMinionLimit", "MORE", -60 } } }
		tryMods(lists)
		tryMods({ lists[2] }, { conditionStationary = true, enemyIsBoss = "None" })
		paste("Skeletal Arsonist 20/0  1")
		tryMods(lists)
		paste("Raging Spirits 20/0  1")
		tryMods({ lists[1], lists[2] })
	end)
	it("kinds of skills", function()
		useMinion()
		paste("Skeletal Arsonist 20/0  1")
		paste("Skeletal Arsonist 5/0  1")
		paste("Companion: Lightless Abomination 20/0  1")
		paste("Explosive Grenade 20/0  1")
		paste("Gas Grenade 20/0  1")
		paste("Armour Piercing Rounds 20/0  1")
		local mods = { }
		for _, name in ipairs({ "PersistentMinionTypes", "PersistentUndeadMinionTypes", "AmmoTypes", "GrenadeTypes" }) do
			table.insert(mods, { "Damage", "INC", 3, { type = "Multiplier", var = name } })
		end
		table.insert(mods, { "Damage", "INC", 41, { type = "Condition", var = "HaveCompanion" } })
		tryMods({ mods })
	end)
	it("Umbral Well", function()
		for index, name in ipairs({ "Warrior", "Sniper", "Cleric", "Arsonist", "Storm Mage", "Frost Mage", "Brute", "Reaver" }) do
			newBuild()
			if name == "Warrior" then
				equip("Rattling Sceptre\nGrants Skill: Level 20 Skeletal Warrior Minion")
			else
				paste("Skeletal " .. name .. " 20/0  1")
			end
			useSpell()
			tryMods({ { flag("UmbralWell") }, index == 1 and { flag("UmbralWell"), { "UmbralWellBuffValue", "BASE", 7 } } or { flag("UmbralWell"), { "UmbralWellBuffValue", "BASE", -100 } }, { } })
		end
	end)
	it("Infernal Cry", function()
		equip("Wooden Club")
		paste("Infernal Cry 20/0  1")
		paste("Infernal Cry 10/0  1")
		paste("Earthquake 20/0  1")
		for _, id in ipairs({ "EarthquakePlayer", "InfernalCryPlayer" }) do
			select(id)
			tryMods({ { }, { { "InfernalExtraFireDamageMultiplier", "BASE", 5 } }, { flag("InfernalActive") } })
		end
	end)
	it("skills that are triggered by something else", function()
		for _, data in ipairs({ { triggeredOnDeath = true }, { triggeredBySaviour = true } }) do
			changeSkill("FlameWallPlayer", { data = data })
			newBuild()
			paste("Flame Wall 20/0  1")
			select("FlameWallPlayer")
			common.calculate()
			common.restore()
		end
		changeSkill("FlameWallPlayer", { name = "Reflection" })
		newBuild()
		paste("Flame Wall 20/0  1")
		select("FlameWallPlayer")
		common.restore()
		changeSkill("SummonSkeletalSnipersPlayer", { data = { triggeredOnDeath = true } })
		newBuild()
		useMinion()
	end)

	it("loot", function()
		useSpell()
		tryMods({ { { "LootRarity", "INC", 30 }, { "LootQuantity", "INC", 12 } }, { { "LootRarity", "INC", 30 }, { "LootRarity", "MORE", 5 }, { "LootRarityMagicEnemies", "INC", 11 } }, { { "LootQuantity", "INC", 12 }, { "LootQuantityNormalEnemies", "INC", 9 } }, { { "LootQuantityNormalEnemies", "INC", 3 }, { "LootRarityMagicEnemies", "INC", 3 } } })
	end)
	it("armour that gives something else", function()
		useSpell()
		tryMods({ { flag("ConvertArmourESToLife") }, { flag("ConvertBodyArmourArmourEvasionToWard"), { "BodyArmourArmourEvasionToWardPercent", "BASE", 40 } } })
		equip("Tattered Robe")
		equip("Twig Circlet")
		equip("Torn Gloves")
		equip("Straw Sandals")
		equip("Twig Focus")
		tryMods({ { flag("ConvertArmourESToLife") }, { } })
		equip("Rusted Cuirass", "Body Armour")
		tryMods({ { flag("ConvertArmourESToLife") }, { flag("ConvertBodyArmourArmourEvasionToWard"), { "BodyArmourArmourEvasionToWardPercent", "BASE", 40 } }, { flag("ConvertBodyArmourArmourEvasionToWard") }, { } })
		equip("Leather Vest", "Body Armour")
		tryMods({ { flag("ConvertBodyArmourArmourEvasionToWard"), { "BodyArmourArmourEvasionToWardPercent", "BASE", 40 } } })
		equip("Tattered Robe", "Body Armour")
		tryMods({ { flag("ConvertBodyArmourArmourEvasionToWard"), { "BodyArmourArmourEvasionToWardPercent", "BASE", 40 } } })
	end)
	it("increased bonuses from equipment", function()
		useSpell()
		local ring = "Iron Ring\n+31 to maximum Life\n+7 to Strength\n+5 to Strength\n12% increased Fire Damage\nCannot be Frozen\nAdds 3 to 9 Fire Damage to Attacks"
		equip("Rarity: RARE\nFirst\n" .. ring)
		equip("Rarity: RARE\nSecond\nSapphire Ring\n+33 to maximum Mana\n20% increased Mana Regeneration Rate", "Ring 2")
		local function bonus(slot, value)
			return { "EffectOfBonusesFrom" .. slot, "INC", value }
		end
		tryMods({ { bonus("Ring 1", 25) }, { bonus("Ring 2", 33) }, { bonus("Ring 1", 25), bonus("Ring 2", 70) }, { bonus("Ring 1", -25) }, { bonus("Amulet", 40) } })
		equip("Rarity: RARE\nThird\nCrimson Amulet\n+31 to maximum Life")
		tryMods({ { bonus("Amulet", 40) } })
		equip("Rarity: UNIQUE\nKalandra's Touch\nRing\nReflects opposite Ring", "Ring 2")
		tryMods({ { bonus("Ring 2", 33) }, { bonus("Ring 1", 25), bonus("Ring 2", 70) }, { } })
		equip("Rarity: UNIQUE\nKalandra's Touch\nRing\nReflects opposite Ring", "Ring 1")
		equip("Rarity: RARE\nFirst\n" .. ring, "Ring 2")
		tryMods({ { bonus("Ring 1", 25) } })
		build.itemsTab.slots["Ring 2"]:SetSelItemId(0)
		tryMods({ { bonus("Ring 1", 25) } })
		newBuild()
		equip("Warmonger Bow")
		equip("Rarity: RARE\nArrows\nBroadhead Quiver\n30% increased Damage with Bows\nAdds 3 to 9 Fire Damage to Attacks")
		paste("Lightning Arrow 20/0  1")
		select("LightningArrowPlayer")
		tryMods({ { bonus("Weapon 2", 50) }, { bonus("Weapon 1", 50) } })
		for _, item in pairs(build.itemsTab.items) do
			for _, mod in ipairs(item.modList or { }) do
				table.insert(mod, { type = "SocketedIn", slotName = "Weapon 2" })
				break
			end
		end
		tryMods({ { bonus("Weapon 2", 50) } })
	end)
	it("increased bonuses of modifiers that aren't simple", function()
		useSpell()
		equip("Rarity: RARE\nFirst\nIron Ring\n12% increased Fire Damage\n13% increased Fire Damage\n14% increased Fire Damage while Shocked")
		for _, item in pairs(build.itemsTab.items) do
			item.modList = item.modList or item.slotModList[1]
			table.insert(item.modList, modLib.createMod("Damage", "MORE", 11, "Case"))
			table.insert(item.modList, modLib.createMod("ColdDamage", "INC", 15, "Case"))
			table.insert(item.modList, modLib.createMod("ColdDamage", "INC", 14, "Case"))
			table.insert(item.modList, modLib.createMod("LightningDamage", "INC", 33, "Case", { type = "Condition", var = "Combat" }))
			table.insert(item.modList, modLib.createMod("Life", "BASE", 15, "Case", { type = "SocketedIn", slotName = "Ring 1" }))
		end
		tryMods({ { { "EffectOfBonusesFromRing 1", "INC", 25 } }, { { "EffectOfBonusesFromRing 1", "INC", 4 } } })
	end)
	it("skills that a group has more than one of", function()
		useSpell()
		paste("Skeletal Sniper 20/0  3")
		tryMods({ { flag("UmbralWell") } })
	end)
	it("legacies of Mageblood", function()
		useSpell()
		local always = { flag("MagebloodEquipped") }
		local all, lists = { }, { { }, { { "MagesLegacyEffect", "INC", 20 } } }
		for _, legacy in ipairs(LoadModule("Next/Calculate/Data").legacies) do
			table.insert(all, { legacy.name, "BASE", 1 })
			table.insert(lists, { { legacy.name, "BASE", 1 } })
		end
		table.insert(lists, all)
		table.insert(lists, { { "LegacyOfRuby", "BASE", 3 }, { "LegacyOfJade", "BASE", 2 }, { "LegacyOfGold", "BASE", 1 }, { "MagesLegacyEffect", "INC", 17 } })
		table.insert(lists, { { "LegacyOfRuby", "BASE", 3 } })
		tryMods(lists, { }, always)
		tryMods({ all })
	end)

	local function useFlasks()
		equip("Rarity: MAGIC\nUltimate Life Flask\n30% increased Amount Recovered")
		equip("Rarity: MAGIC\nUltimate Mana Flask\n25% increased Recovery rate")
	end
	it("flasks", function()
		useSpell()
		useFlasks()
		local lists = { { }, { { "FlaskEffect", "INC", 30 } }, { { "FlaskChargesGenerated", "BASE", 0.3 }, { "LifeFlaskChargesGenerated", "BASE", 0.1 }, { "ManaFlaskChargesGenerated", "BASE", 0.2 }, { "UtilityFlaskChargesGenerated", "BASE", 0.4 } }, { flag("FlasksDoNotApplyToPlayer") }, { flag("CannotRecoverLifeOutsideLeech") } }
		local stays = { flag("LifeFlaskEffectNotRemoved"), flag("ManaFlaskEffectNotRemoved") }
		local changes = {
			{ }, { { "FlaskEffect", "INC", 30 } }, { { "FlaskLifeRecovery", "INC", 20 }, { "FlaskManaRecovery", "INC", 25 } }, { { "FlaskLifeRecovery", "MORE", 20 }, { "FlaskManaRecovery", "MORE", 25 } }, { { "FlaskLifeRecoveryRate", "INC", 20 }, { "FlaskManaRecoveryRate", "INC", 25 } },
			{ { "FlaskRecoveryRate", "INC", 33 } }, { { "FlaskDuration", "INC", 15 } }, { { "FlaskLifeRecoveryLowLife", "MORE", 40 } }, { { "FlaskLifeRecoveryLowLife", "MORE", 40 }, { "FlaskEffect", "INC", 30 } }, { { "FlaskLifeRecoveryLowLife", "MORE", -40 } },
			{ flag("LifeFlaskDoesNotApply") }, { flag("ManaFlaskDoesNotApply") }, { flag("LifeFlaskAppliesToEnergyShield") }, { flag("ManaFlaskAppliesToEnergyShield") }, { flag("ManaFlaskAppliesToLife") }, { { "LifeFlaskRecoveryAppliesToWard", "BASE", 30 } },
			{ { "FlaskEffect", "INC", 30, { type = "ActorCondition", actor = "player", var = "UsingFlask" } } }, { flag("FlasksDoNotApplyToPlayer") }, { flag("CannotRecoverLifeOutsideLeech") },
		}
		for _, conditions in ipairs({ { "UsingFlask", "UsingLifeFlask", "UsingManaFlask", "UsingUltimateLifeFlask" } }) do
			for _, name in ipairs(conditions) do
				table.insert(lists, { { "Damage", "INC", 10, { type = "Condition", var = name } } })
			end
		end
		tryMods(lists)
		for _, slot in ipairs({ "Flask 1", "Flask 2" }) do
			build.itemsTab.activeItemSet[slot].active = true
			build.itemsTab.slots[slot].active = true
		end
		tryMods(lists)
		tryMods(changes, { }, stays)
		tryMods({ { stays[1] }, { stays[2] } })
		for _, name in ipairs({ "Life", "Mana" }) do
			tryMods({ { }, { { "Flask" .. name .. "Recovery", "INC", 20 }, { "Flask" .. name .. "Recovery", "MORE", 10 } }, { { "FlaskDuration", "INC", 15 } }, { flag("CannotRecoverLifeOutsideLeech") }, { flag("FlasksDoNotApplyToPlayer") } }, { }, { { "GuardFrom" .. name .. "FlaskRecovery", "BASE", 12 } })
		end
	end)
	it("a flask that restores nothing, and Bloodwell", function()
		local function consumed(count) return { "BloodwellChargesConsumed", "OVERRIDE", count } end
		local lists = { { }, { { "BuffEffectOnSelf", "INC", 28 } }, { consumed(0) }, { consumed(7) }, { consumed(9999) }, { flag("FlasksDoNotApplyToPlayer") }, { flag("CannotRecoverLifeOutsideLeech") } }
		for _, name in ipairs({ "UsingFlask", "UsingManaFlask", "UsingAnemicFlask", "UsedManaFlaskInPast8Sec", "UsingLifeFlask" }) do
			table.insert(lists, { { "Damage", "INC", 10, { type = "Condition", var = name } } })
		end
		for _, withLife in ipairs({ false, true }) do
			newBuild()
			useSpell()
			tryMods({ { flag("Bloodwell") }, { flag("Bloodwell"), consumed(7) } }) -- without a flask
			equip("Rarity: UNIQUE\nCradle of Blood\nAnemic Flask\nNo Mana Recovery\n300% increased maximum Charges\nConsumes all charges when used to grant Bloodwell for 10 seconds", "Flask 2")
			build.itemsTab.activeItemSet["Flask 2"].active = true
			build.itemsTab.slots["Flask 2"].active = true
			if withLife then
				equip("Rarity: MAGIC\nUltimate Life Flask\n30% increased Amount Recovered", "Flask 1")
				build.itemsTab.activeItemSet["Flask 1"].active = true
				build.itemsTab.slots["Flask 1"].active = true
			end
			tryMods(lists)
			tryMods({ { flag("Bloodwell") }, { flag("Bloodwell"), flag("ManaFlaskEffectNotRemoved") } })
		end
	end)
	it("bonuses of flasks", function()
		for _, use in ipairs({ useSpell, useMinion }) do
			newBuild()
			use()
			equip("Rarity: MAGIC\nUltimate Life Flask\n30% increased Amount Recovered")
			equip("Rarity: UNIQUE\nBlood of the Warrior\nUltimate Mana Flask\n25% increased effect")
			for index, item in ipairs({ build.itemsTab.items[1], build.itemsTab.items[2] }) do
				for _, mod in ipairs({ modLib.createMod("Damage", "INC", 7 * index, item.name), modLib.createMod("Speed", "INC", 5 * index, item.name) }) do
					table.insert(item.modList, mod)
				end
				item.buffModList = { modLib.createMod("Life", "BASE", 21 * index, item.name) }
				item.flaskData.effectInc = 10 * index
				item.flaskData.instantPerc = 20 * index
			end
			for _, slot in ipairs({ "Flask 1", "Flask 2" }) do
				build.itemsTab.activeItemSet[slot].active = true
				build.itemsTab.slots[slot].active = true
			end
			tryMods({ { }, { { "FlaskEffect", "INC", 30 } }, { flag("FlasksApplyToMinion") }, { flag("FlasksApplyToMinion"), { "FlaskEffect", "INC", 30 }, { "FlaskEffect", "INC", 15, { type = "Condition", var = "Combat" } } }, { flag("FlasksApplyToMinion"), flag("FlasksDoNotApplyToPlayer") }, { flag("LifeFlaskEffectNotRemoved"), flag("FlasksApplyToMinion") } })
			-- The configuration can also leave out everything that needs combat
			build.calcsTab.input.misc_buffMode = "UNBUFFED"
			tryMods({ { flag("FlasksApplyToMinion") } })
			build.calcsTab.input.misc_buffMode = "BUFFED"
			tryMods({ { } })
		end
	end)
	it("charms", function()
		useSpell()
		local texts = { "Rarity: MAGIC\nThawing Charm\n25% increased effect", "Rarity: UNIQUE\nNgamahu's Chosen\nRuby Charm\n", "Rarity: MAGIC\nSapphire Charm\n" }
		for index, text in ipairs(texts) do
			equip(text, "Charm " .. index)
			local item = build.itemsTab.items[index]
			table.insert(item.modList, modLib.createMod("Damage", "INC", 7 * index, item.name))
			build.itemsTab.activeItemSet["Charm " .. index].active = true
			build.itemsTab.slots["Charm " .. index].active = true
		end
		-- PoB takes off the ones over the limit
		local order = { 1, 2, 3 }
		local function tryCharms(lists)
			for _, mods in ipairs(lists) do
				for index = 1, 3 do
					local slot = build.itemsTab.slots["Charm " .. index]
					slot:SetSelItemId(build.itemsTab.items[order[index]].id)
					slot.active = true
					build.itemsTab.activeItemSet[slot.slotName].active = true
				end
				tryMods({ mods })
			end
		end
		local using = { "Damage", "INC", 10, { type = "Condition", var = "UsingCharm" } }
		tryCharms({ { using }, { { "CharmLimit", "BASE", 1 } }, { using, { "CharmLimit", "BASE", 2 } }, { { "CharmLimit", "BASE", 12 } }, { using, { "CharmLimit", "OVERRIDE", 1 } }, { using, { "CharmLimit", "OVERRIDE", 0 } }, { { "CharmLimit", "OVERRIDE", 5 }, { "CharmEffect", "INC", 40 } }, { { "CharmLimit", "BASE", 2 }, { "MagicCharmEffect", "INC", 60 } }, { using, flag("CannotUseCharms"), { "CharmLimit", "BASE", 2 } }, { { "Damage", "INC", 10, { type = "Condition", var = "UsingRubyCharm" } }, { "CharmLimit", "BASE", 2 } } })
		tryCharms({ { { "CharmLimit", "BASE", 3 }, { "MagicCharmEffect", "INC", 60 } }, { { "CharmLimit", "BASE", 3 }, { "CharmEffect", "INC", 57 } } })
		-- The slots are not in the order of the items
		order = { 3, 2, 1 }
		for _, name in ipairs({ "ThawingCharm", "RubyCharm", "SapphireCharm" }) do
			tryCharms({ { { "CharmLimit", "OVERRIDE", 1 }, { "Damage", "INC", 10, { type = "Condition", var = "Using" .. name } } } })
		end
	end)

	it("attribute requirements", function()
		equip("Rarity: RARE\nBig\nWarmonger Bow")
		equip("Rarity: RARE\nHat\nRusted Greathelm")
		equip("Rarity: RARE\nPlate\nFull Plate")
		paste("Lightning Arrow 20/0  1\nMultishot I 1/0  1\nRapid Attacks I 1/0  1")
		paste("Whirling Assault 20/0  1")
		paste("Spark 20/0  1")
		select("LightningArrowPlayer")
		local lists = { { } }
		for _, name in ipairs({ "GlobalAttributeRequirements", "GlobalItemAttributeRequirements", "GlobalGemAttributeRequirements", "GlobalWeaponAttributeRequirements" }) do
			table.insert(lists, { { name, "INC", 40 } })
			table.insert(lists, { { name, "MORE", -30 } })
		end
		local flags = { "GemAttributeRequirementsSatisfiedByHighestAttribute", "StrengthSatisfiesMeleeWeaponsAndSkills", "IgnoreAttributeRequirements" }
		for _, name in ipairs(flags) do
			for _, values in ipairs({ { 0, 0, 0 }, { 300, 0, 0 }, { 0, 300, 0 }, { 40, 30, 60 }, { 90, 0, 0 } }) do
				table.insert(lists, { flag(name), { "Str", "BASE", values[1] }, { "Dex", "BASE", values[2] }, { "Int", "BASE", values[3] } })
			end
		end
		table.insert(lists, { flag(flags[1]), flag(flags[2]), { "Str", "BASE", 90 } })
		tryMods(lists)
		equip("Rarity: RARE\nStick\nWrapped Quarterstaff\nRequires Level 5, 60 Dex, 70 Int")
		paste("Falling Thunder 20/0  1")
		tryMods(lists)
	end)
	it("heralds and auras", function()
		paste("Herald of Ash 20/0  1")
		paste("Herald of Ash 10/0  1")
		paste("Herald of Ice 20/0  1")
		paste("skillId:PurityOfFirePlayer Purity of Fire 20/0  1")
		paste("skillId:PurityOfFirePlayer Purity of Fire 4/0  1")
		paste("skillId:DisciplinePlayer Discipline 20/0  1")
		useSpell()
		local mods = { { "Damage", "INC", 7, { type = "Multiplier", var = "Herald" } }, { "Damage", "INC", 11, { type = "Multiplier", var = "AuraAffectingSelf" } }, { "Damage", "INC", 13, { type = "Condition", var = "AffectedByHerald" } } }
		tryMods({ mods })
		changeSkill("DisciplinePlayer", { data = { auraCannotAffectSelf = true } })
		tryMods({ mods })
		common.restore()
		changeSkill("DisciplinePlayer", { types = { "AuraAffectsEnemies" } })
		tryMods({ mods })
		build.calcsTab.input.misc_buffMode = "UNBUFFED"
		tryMods({ mods })
	end)
	it("consecrated ground", function()
		useSpell()
		tryMods({ { flag("Condition:OnConsecratedGround") }, { flag("Condition:OnConsecratedGround"), { "ConsecratedGroundEffect", "INC", 30 } }, { flag("Condition:OnConsecratedGround", true), { "DamageTakenConsecratedGround", "INC", 10, enemy = true } }, { flag("Condition:OnConsecratedGround", true), { "DamageTakenConsecratedGround", "INC", 10, enemy = true }, { "ConsecratedGroundEffect", "INC", 30 } } })
	end)
	it("mana that increases something else", function()
		useSpell()
		local always = { { "Mana", "INC", 21 }, { "Mana", "INC", 13, { type = "Multiplier", var = "Level", div = 10, limit = 30, limitTotal = true } }, { "ManaRegen", "INC", 33 }, { "ManaRegen", "INC", 9, { type = "Condition", var = "Combat" } } }
		tryMods({ { flag("ManaAppliesToShockEffect") }, { flag("ManaAppliesToShockEffect"), { "ImprovedManaAppliesToShockEffect", "MAX", 30 } }, { flag("ManaRegenAppliesToRageRegen") } }, { }, always)
	end)
	it("modifiers for minions", function()
		useMinion()
		tryMods({ { { "MinionModifier", "LIST", { mod = modLib.createMod("Keystone", "LIST", "Iron Reflexes", "Case") } } }, { { "MinionModifier", "LIST", { mod = modLib.createMod("Keystone", "LIST", "Not a keystone", "Case") } } }, { { "MinionModifier", "LIST", { mod = modLib.createMod("Damage", "INC", 30, "Case") } }, { "MinionModifier", "LIST", { mod = modLib.createMod("Damage", "INC", 30, "Case"), type = "Other" } } } })
	end)
	it("minions that are hostile", function()
		useMinion()
		local minion = data.minions[build.calcsTab.mainEnv.minion.type]
		local hostile = minion.hostile
		minion.hostile = true
		tryMods({ { }, { { "EnemyModifier", "LIST", { mod = modLib.createMod("Damage", "INC", 30, "Another") } }, { "EnemyModifier", "LIST", { mod = modLib.createMod("Speed", "INC", 10) } }, { "EnemyModifier", "LIST", { } } } })
		paste("skillId:PurityOfFirePlayer Purity of Fire 20/0  1")
		tryMods({ { }, { flag("AurasAffectEnemies") } })
		minion.hostile = hostile
	end)
	it("keystones from different sources", function()
		useSpell()
		useFlasks()
		tryMods({ { { "Keystone", "LIST", "Chaos Inoculation" } }, { { "Keystone", "LIST", "Eldritch Battery" }, { "Keystone", "LIST", "Eldritch Battery" } }, { { "ExtraAura", "LIST", { mod = modLib.createMod("Keystone", "LIST", "Mind Over Matter", "Case") } } } })
	end)
	it("Necromantic Talisman", function()
		equip("Rarity: RARE\nNeck\nCrimson Amulet\n+31 to maximum Life\n20% increased Damage")
		useMinion()
		for _, node in pairs(build.spec.nodes) do
			if node.dn == "Necromantic Talisman" then
				build.spec.allocNodes[node.id] = node
			end
		end
		tryMods({ { }, { { "EffectOfBonusesFromAmulet", "INC", 50 } } })
	end)
end)
