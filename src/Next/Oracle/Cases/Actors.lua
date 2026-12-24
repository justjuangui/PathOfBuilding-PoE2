-- Path of Building
--
-- Module: Oracle Actors Cases
-- Attributes, conditions, charges, Decay, base modifiers of minions and buffs that aren't skills. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/Actors.lua. The engines are what is compared.
--
describe("Actors", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local paste, equip, select, changeSkill, tryMods, setParty = common.paste, common.equip, common.select, common.changeSkill, common.tryMods, common.setParty

	before_each(function()
		newBuild()
	end)
	after_each(function()
		common.restore()
	end)

	local function flag(name, enemy)
		return { name, "FLAG", true, enemy = enemy }
	end
	local function when(condition, enemy)
		return { "Damage", "INC", 7, { type = "Condition", var = condition }, enemy = enemy }
	end
	local function useSpell()
		paste("Spark 20/0  1")
		select("SparkPlayer")
	end
	local function useMinion()
		paste("Skeletal Sniper 20/0  1")
		select("SummonSkeletalSnipersPlayer")
	end
	local function useAttack(weapon)
		equip((weapon or "Wrapped Quarterstaff") .. "\nAdds 10 to 20 Physical Damage\nAdds 3 to 9 Fire Damage\n+40 to Accuracy Rating")
		paste("Whirling Assault 20/0  1")
		select("WhirlingAssaultPlayer")
	end
	local function forMinion(name, modType, value)
		return { "MinionModifier", "LIST", { mod = modLib.createMod(name, modType, value, "Case") } }
	end
	-- For the player, the minion and the enemy, each as the only one that has it
	local function forEach(lists)
		local all = { }
		for _, mods in ipairs(lists) do
			table.insert(all, mods)
			local ofMinion, ofEnemy = { }, { }
			for index, mod in ipairs(mods) do
				ofMinion[index] = { "MinionModifier", "LIST", { mod = modLib.createMod(mod[1], mod[2], mod[3], "Case", mod[4]) } }
				ofEnemy[index] = { mod[1], mod[2], mod[3], mod[4], enemy = true }
			end
			table.insert(all, ofMinion)
			table.insert(all, ofEnemy)
		end
		return all
	end

	it("equipment", function()
		local function try()
			common.calculate()
			for _, id in ipairs({ "SparkPlayer" }) do
				select(id)
			end
		end
		paste("Spark 20/0  1")
		try()
		for _, item in ipairs({ { "Torn Gloves" }, { "Twig Focus", "Weapon 2" }, { "Crucible Tower Shield", "Weapon 2" }, { "Wooden Club", "Weapon 1" }, { "Straw Sandals" }, { "Rusted Cuirass" }, { "Rusted Greathelm" }, { "Smithing Hammer\nAdds 10 to 20 Cold Damage", "Weapon 2" }, { "Withered Wand", "Weapon 1" }, { "Warmonger Bow", "Weapon 1" }, { "Broadhead Quiver", "Weapon 2" }, { "Wrapped Quarterstaff", "Weapon 1" }, { "Tense Crossbow", "Weapon 1" } }) do
			equip(item[1], item[2])
			try()
		end
	end)
	it("weapons that count as others", function()
		for _, pair in ipairs({ { "Glass Shank", "Glass Shank" }, { "Wooden Club", "Glass Shank" }, { "Wooden Club", "Wooden Club" }, { "Shortsword", "Dull Hatchet" }, { "Glass Shank", "Shortsword" } }) do
			for _, both in ipairs({ false, "first", "second", "both", "Varunastra" }) do
				newBuild()
				local ok = pcall(function()
					equip("Rarity: RARE\n" .. (both == "Varunastra" and "Varunastra" or "First") .. "\n" .. pair[1], "Weapon 1")
					equip("Rarity: RARE\nSecond\n" .. pair[2], "Weapon 2")
				end)
				if ok then
					for index, item in ipairs(build.itemsTab.items) do
						for _, weapon in pairs(both and item.weaponData or { }) do
							weapon.countsAsAll1H = both == "both" or both == (index == 1 and "first" or "second") or both == "Varunastra" and index == 1 or nil
						end
					end
					useSpell()
					tryMods({ { when("WieldingDifferentWeaponTypes"), when("DualWieldingClaws"), when("DualWieldingDaggers") } })
				end
			end
		end
	end)
	it("what was done recently", function()
		local ids = { "Whirling Assault", "WhirlingAssaultPlayer" }
		for _, change in ipairs({ { }, { flags = { "trap" } }, { flags = { "mine" } }, { flags = { "totem" } }, { flags = { "fakeHit" } }, { flags = { "duration", "minion" } }, { types = { "Vaal", "Movement", "Channel", "CanGainGlory" } }, { data = { triggered = true } }, { types = { "Bear" } }, { types = { "Wolf" } }, { types = { "Wyvern" } } }) do
			for _, spell in ipairs({ false, true }) do
				newBuild()
				if not spell then
					equip("Wrapped Quarterstaff")
				end
				changeSkill(spell and "SparkPlayer" or ids[2], change)
				paste((spell and "Spark" or ids[1]) .. " 20/0  1")
				select(spell and "SparkPlayer" or ids[2])
				common.calculate()
				build.calcsTab.input.misc_buffMode = "BUFFED"
				common.calculate()
				common.restore()
			end
		end
	end)
	it("alternate ailments", function()
		useSpell()
		local lists = { { flag("CritAlwaysAltAilments") }, { flag("CritAlwaysAltAilments"), flag("NeverCrit") }, { flag("IgniteCanScorch") } }
		for _, name in ipairs({ "Scorch", "Brittle", "Sap" }) do
			table.insert(lists, { { "Enemy" .. name .. "Chance", "BASE", 3 } })
		end
		tryMods(lists)
	end)
	it("shrines", function()
		useMinion()
		for _, name in ipairs({ "LesserMassiveShrine", "LesserBrutalShrine", "DiamondShrine", "MassiveShrine", "Gigantic" }) do
			tryMods(forEach({ { flag(name) }, { flag(name), { "ShrineBuffEffect", "INC", 37 } }, { flag(name), { "BuffEffectOnSelf", "INC", 28 } } }))
		end
	end)
	it("whether exposure can be applied", function()
		paste("Flame Wall 20/0  1")
		useMinion()
		local lists = { { flag("InflictExposure") } }
		for _, element in ipairs({ "Fire", "Cold", "Lightning" }) do
			table.insert(lists, { { element .. "ExposureChance", "BASE", 5 } })
			table.insert(lists, { { element .. "ExposureChance", "BASE", 5, { type = "SkillName", skillName = "Flame Wall" } } })
		end
		table.insert(lists, { { "InflictExposure", "FLAG", true, { type = "SkillName", skillName = "Flame Wall" } } })
		tryMods(forEach(lists))
		for _, mod in ipairs({ modLib.createMod("FireExposureChance", "BASE", 5), modLib.createMod("InflictExposure", "FLAG", true) }) do
			changeSkill("FlameWallPlayer", { mods = { mod } })
			common.calculate()
			common.restore()
		end
	end)
	it("attributes", function()
		useMinion()
		local lists = { }
		for _, values in ipairs({ { 0, 0, 0 }, { 50, 0, 0 }, { 0, 50, 0 }, { 0, 0, 50 }, { 50, 50, 0 }, { 0, 50, 50 }, { 50, 0, 50 }, { 90, 40, 20 }, { -900, -900, -900 }, { 33, 71, 50 } }) do
			table.insert(lists, { { "Str", "BASE", values[1] }, { "Dex", "BASE", values[2] }, { "Int", "BASE", values[3] }, { "Str", "INC", 11 }, { "Str", "BASE", 40, { type = "Condition", var = "DexHigherThanInt" } } })
		end
		for _, name in ipairs({ "NoAttributeBonuses", "DoubledInherentAttributeBonuses", "NoStrengthAttributeBonuses", "NoStrBonusToLife", "HalvesLifeFromStrength", "NoDexterityAttributeBonuses", "NoDexBonusToAccuracy", "NoIntelligenceAttributeBonuses", "NoIntBonusToMana" }) do
			table.insert(lists, { flag(name) })
			table.insert(lists, { flag(name), flag("DoubledInherentAttributeBonuses") })
		end
		table.insert(lists, { { "DexAccBonusOverride", "OVERRIDE", 3 } })
		table.insert(lists, { { "Devotion", "BASE", 3 }, { "Tribute", "BASE", 5 } })
		tryMods(forEach(lists))
	end)
	it("presence", function()
		useMinion()
		local lists = { }
		for _, name in ipairs({ "Presence", "Surrounded" }) do
			for _, mod in ipairs({ { "Radius", "BASE", 20 }, { "Radius", "INC", 35 }, { "Radius", "MORE", 25 }, { "Radius", "OVERRIDE", 31 }, { "Area", "INC", 45 }, { "Area", "MORE", 21 }, { "Area", "OVERRIDE", 5000 } }) do
				table.insert(lists, { { name .. mod[1], mod[2], mod[3] } })
			end
		end
		for _, distance in ipairs({ 5, 15, 40, 41, 900, -5 }) do
			table.insert(lists, { { "Multiplier:enemyDistance", "BASE", distance } })
			table.insert(lists, { { "Multiplier:enemyDistance", "BASE", distance }, { "SurroundedMinimum", "BASE", -9 } })
		end
		tryMods(forEach(lists))
	end)

	local charges = { { "Power", "Absorption" }, { "Frenzy", "Affliction" }, { "Endurance", "Brutal" } }
	for _, pair in ipairs(charges) do
		it(pair[1] .. " charges", function()
			useMinion()
			local name, other = pair[1] .. "Charges", pair[2] .. "Charges"
			local use, convert = flag("Condition:Use" .. name), flag(name .. "ConvertTo" .. other)
			local toMinimum, toMaximum = flag("Minimum" .. name .. "EqualsMinimum" .. other), flag("Maximum" .. name .. "EqualsMaximum" .. other)
			local always = flag("Minimum" .. name .. "IsMaximum" .. name)
			local minimum = { name .. "Min", "BASE", 2 }
			local lists = {
				{ use }, { use, { name .. "Max", "BASE", 2 } }, { use, { name .. "Max", "OVERRIDE", 1 } }, { use, { name .. "Max", "OVERRIDE", -1 } }, { use, { name .. "Max", "BASE", -90 } }, { use, { name, "OVERRIDE", 1 } }, { minimum }, { minimum, use, { name, "OVERRIDE", 1 } }, { { name .. "Min", "BASE", 9 } }, { { name .. "Min", "BASE", -9 } },
				{ always }, { always, use }, { convert, use }, { convert, use, toMinimum, toMaximum }, { convert, toMinimum, toMaximum, minimum }, { convert, toMinimum, toMaximum, always }, { convert, toMinimum, minimum }, { convert, use, toMaximum, { name, "OVERRIDE", 1 } },
				{ { "ChargeDuration", "BASE", 7 }, { "ChargeDuration", "INC", 35 }, { name .. "Duration", "INC", 22 } }, { flag("HaveMaximum" .. name) }, { flag("HaveMaximum" .. name), minimum }, { use, { "Multiplier:ExtraConsumable" .. name, "BASE", 3 } }, { always, { "Multiplier:ExtraConsumable" .. name, "BASE", 3 } },
			}
			local counted = { use }
			for _, multiplier in ipairs({ pair[1] .. "Charge", "Removable" .. pair[1] .. "Charge", pair[2] .. "Charge", "TotalCharges", "RemovableTotalCharges", pair[1] .. "ChargeMax" }) do
				table.insert(counted, { "Damage", "INC", 3, { type = "Multiplier", var = multiplier } })
			end
			table.insert(lists, counted)
			tryMods(lists)
			-- The enemy has no skill to look for extra charges with, so it only gets what it can't remove
			tryMods(forEach({ lists[7], lists[11], lists[15] }))
			tryMods({ { forMinion("Condition:Use" .. name, "FLAG", true), forMinion(name .. "Max", "BASE", 2) } })
		end)
	end
	it("maximum charges of another kind", function()
		useMinion()
		local frenzy, endurance = flag("MaximumFrenzyChargesIsMaximumPowerCharges"), flag("MaximumEnduranceChargesIsMaximumFrenzyCharges")
		local more = { { "PowerChargesMax", "BASE", 2 }, { "FrenzyChargesMax", "BASE", 5 } }
		tryMods({ { frenzy }, { endurance }, { frenzy, endurance, more[1] }, { endurance, more[2] }, { frenzy, more[1], { "FrenzyChargesMax", "OVERRIDE", 1 } }, { endurance, more[2], { "EnduranceChargesMax", "OVERRIDE", 1 } } })
		for _, party in ipairs({ { EnduranceChargesMax = 9 }, { } }) do
			build.partyTab.actor.modDB:NewMod("PartyMemberMaximumEnduranceChargesEqualToYours", "FLAG", true, "Party")
			for key, value in pairs(party) do
				build.partyTab.actor.output[key] = value
			end
			tryMods({ { }, { endurance }, { { "EnduranceChargesMax", "OVERRIDE", 1 } } })
			wipeTable(build.partyTab.actor.output)
		end
	end)
	it("other charges", function()
		useMinion()
		local lists = { }
		for _, name in ipairs({ "SiphoningCharges", "ChallengerCharges", "BlitzCharges", "InspirationCharges", "GhostShrouds", "BloodCharges", "SpiritCharges", "CrabBarriers" }) do
			local use, most = flag("Use" .. name), { name .. "Max", "BASE", 6 }
			for _, mods in ipairs({ { use }, { most }, { use, most }, { use, most, { name, "OVERRIDE", 2 } }, { most, { name, "OVERRIDE", 9 } }, { name = name, { name .. "Max", "BASE", -3 } } }) do
				table.insert(lists, mods)
			end
		end
		tryMods(forEach(lists))
	end)

	it("Cruelty and rage", function()
		useMinion()
		local gains = flag("Condition:CanGainRage")
		tryMods(forEach({
			{ { "MinimumRage", "BASE", 5 } }, { gains }, { gains, { "Multiplier:RageStack", "BASE", 12 } }, { gains, { "Multiplier:RageStack", "BASE", 99 } }, { gains, { "MinimumRage", "BASE", 8 }, { "Multiplier:RageStack", "BASE", 3 } }, { gains, { "MinimumRage", "BASE", 99 } }, { gains, { "MaximumRage", "BASE", 10 }, { "MaximumRage", "INC", 20 }, { "Multiplier:RageStack", "BASE", 99 } },
			{ { "RageRegen", "BASE", 3 } }, { gains, { "RageEffect", "OVERRIDE", 4 } }, { gains, { "Multiplier:RageStack", "BASE", 13 }, { "RageEffect", "INC", 37 } }, { gains, { "Multiplier:RageStack", "BASE", 13 }, flag("Condition:RageSpellDamage") }, { gains, { "InherentRageLossDelay", "BASE", 2 }, { "InherentRageLoss", "INC", 30 } }, { gains, flag("InherentRageLossIsPrevented") }, { gains, { "MaximumRage", "BASE", -90 } },
			{ gains, { "Multiplier:RageStack", "BASE", 13 }, { "Damage", "INC", 1, { type = "Multiplier", var = "Rage" } } },
		}))
		changeSkill("SparkPlayer", { mods = { modLib.createMod("Cruelty", "FLAG", true) } })
		useSpell()
		tryMods({ { }, { { "Cruelty", "OVERRIDE", 20 } } })
	end)
	it("Fortification", function()
		useMinion()
		local has = flag("Fortified")
		tryMods(forEach({ { has }, { has, { "MaximumFortification", "BASE", 5 } }, { has, { "MaximumFortification", "OVERRIDE", 7 } }, { has, { "MinimumFortification", "BASE", 4 } }, { has, { "MinimumFortification", "BASE", 99 } }, { { "MinimumFortification", "BASE", 4 } }, { has, { "FortificationStacks", "OVERRIDE", 3 } }, { { "Multiplier:Fortification", "BASE", 3 } }, { has, flag("Condition:NoFortificationMitigation") }, { has, { "BuffEffectOnSelf", "INC", 28 } }, { has, when("HaveMaximumFortification") } }))
		tryMods({ { has, forMinion("YourFortifyEqualToParent", "FLAG", true), { "FortificationStacks", "OVERRIDE", 6 } } })
		build.partyTab.actor.modDB:NewMod("PartyMemberFortifyEqualToYours", "FLAG", true, "Party")
		for _, stacks in ipairs({ 0, 8 }) do
			build.partyTab.actor.output.FortificationStacks = stacks > 0 and stacks or nil
			tryMods({ { }, { has }, { has, { "MinimumFortification", "BASE", 4 } } })
		end
	end)
	for _, names in ipairs({ { "Onslaught", "Fanaticism", "UnholyMight" }, { "Mysticism", "ChaoticMight", "Adrenaline" }, { "Convergence", "HerEmbrace", "Condition:PhantasmalMight" } }) do
		it("buffs: " .. table.concat(names, ", "), function()
			useMinion()
			for _, name in ipairs(names) do
				local lists = { { flag(name) }, { flag(name), { "BuffEffectOnSelf", "INC", 28 } } }
				if name == "Onslaught" or name == "Mysticism" then
					table.insert(lists, { flag(name), { name .. "Effect", "INC", 37 } })
				end
				-- The current engine stops with an error for the skills of a minion
				tryMods(name == "Fanaticism" and { } or forEach(lists))
			end
			tryMods({ { flag(names[1]), { "Damage", "INC", 9, { type = "Multiplier", var = "BuffOnSelf" } } } })
			if names[2] == "Fanaticism" then
				newBuild()
				useSpell()
				for _, group in ipairs(build.skillsTab.socketGroupList) do
					group.gemList[1].selfCast = true
				end
				tryMods({ { flag("Fanaticism") }, { flag("Fanaticism"), { "BuffEffectOnSelf", "INC", 28 } } })
			end
		end)
	end
	it("Elusive", function()
		useMinion()
		local has = flag("Elusive")
		-- Without the enemy, for which the current engine stops with an error
		tryMods({ { forMinion("Elusive", "FLAG", true) }, { forMinion("Elusive", "FLAG", true), forMinion("ElusiveEffect", "INC", 30) } })
		tryMods(({ { has }, { has, { "ElusiveEffect", "INC", 30 } }, { has, { "ElusiveEffect", "MORE", 20 }, { "BuffEffectOnSelf", "INC", 28 } }, { has, { "ElusiveEffect", "OVERRIDE", 60 } }, { has, { "ElusiveEffect", "OVERRIDE", 900 } }, { has, { "ElusiveEffectMinThreshold", "OVERRIDE", 45 } } }))
		common.configure({ }, function(modList)
			modList:NewMod("Elusive", "FLAG", true, "Case")
			modList:NewMod("ElusiveEffect", "MAX", 34, "Skill:Other")
			modList:NewMod("ElusiveEffect", "MAX", 44, "Tree:Other")
		end)
	end)
	it("Withered, incision, broken armour and blind", function()
		useMinion()
		local stack, onHit = { "WitherEffectStack", "MAX", 6 }, { "WitherChaosHitEffectStack", "MAX", 4 }
		local count, broken, blind = { "Multiplier:WitheredStack", "BASE", 12 }, { "Condition:ArmourFullyBroken", "FLAG", true, enemy = true }, flag("Blind")
		tryMods(forEach({
			{ stack }, { onHit }, { stack, onHit }, { flag("Condition:CanInflictIncision") }, { flag("Condition:CanInflictIncision"), { "IncisionEffect", "INC", 30 } }, { flag("Condition:CanBeWithered"), count }, { flag("Condition:CanBeWithered"), count, { "WitherEffectOnSelf", "INC", 30 }, { "WitherEffectOnSelf", "MORE", 20 } },
			{ blind }, { blind, flag("CannotBeBlinded") }, { blind, flag("IgnoreBlindHitChance") }, { blind, { "BlindEffect", "INC", 37 } }, { blind, { "BuffEffectOnSelf", "INC", 28 } }, { blind, { "BlindEffect", "OVERRIDE", 60 } }, { blind, { "BlindEffect", "OVERRIDE", 900 } }, { blind, flag("BlindEffectReversed") },
		}))
		local enemyStacks = { "Multiplier:WitheredStack", "BASE", 12, enemy = true }
		tryMods({ { stack, onHit, enemyStacks }, { flag("Condition:CanInflictIncision"), { "Multiplier:IncisionStack", "BASE", 12, enemy = true } }, { flag("Condition:CanInflictIncision"), { "IncisionEffect", "INC", 30 }, { "Multiplier:IncisionStack", "BASE", 6, enemy = true } } })
		local lists = { { broken }, { broken, { "FullyBrokenArmourEffect", "INC", 30 } }, { broken, flag("FullyBrokenArmourIncreasesAllDamageFromHits") } }
		for _, element in ipairs({ "Cold", "Fire", "Lightning" }) do
			table.insert(lists, { broken, flag("ArmourBreak" .. element .. "DamageTaken") })
			table.insert(lists, { broken, forMinion("ArmourBreak" .. element .. "DamageTaken", "FLAG", true) })
		end
		tryMods(lists)
	end)
	it("chill, freeze and leeching", function()
		useMinion()
		local chill = flag("Chill")
		tryMods(forEach({
			{ chill }, { chill, { "ChillVal", "OVERRIDE", 17 } }, { chill, { "SelfChillEffect", "INC", 37 } }, { chill, { "SelfChillEffect", "INC", -300 } }, { chill, { "ChillMax", "OVERRIDE", 12 } }, { chill, { "ChillVal", "OVERRIDE", 170 } }, { chill, { "SlowEffectOnSelf", "INC", -40 } }, { chill, flag("SelfChillEffectIsReversed") }, { chill, flag("Condition:ChilledSelf"), { "EnemyChillMagnitude", "INC", 33 } }, { chill, { "EnemyChillMagnitude", "INC", 33 } },
			{ flag("Freeze") }, { flag("Freeze"), { "SelfChillEffect", "INC", 37 } }, { flag("Freeze"), { "SelfChillEffect", "INC", -300 } },
			{ flag("CanLeechLifeOnFullLife") }, { flag("CanLeechLifeOnFullLife"), flag("GhostReaver") }, { flag("CanLeechEnergyShieldOnFullEnergyShield") },
			{ flag("Unravelling"), flag("Condition:ColdUnravel"), flag("Condition:FireUnravel"), flag("Condition:LightningUnravel") },
		}))
	end)
	it("mana burn and debuffs", function()
		useMinion()
		tryMods(forEach({
			{ { "CoveredInAshEffect", "BASE", 11 } }, { { "CoveredInAshEffect", "BASE", 90 } }, { { "CoveredInFrostEffect", "BASE", 11 } }, { { "CoveredInFrostEffect", "BASE", 90 } }, { flag("HasMalediction") }, { flag("HasMaddeningPresence") }, { flag("HasShapersPresence") },
			{ flag("Condition:CanHaveSoulEater"), { "Multiplier:SoulEaterStack", "BASE", 30 } }, { flag("Condition:CanHaveSoulEater"), { "Multiplier:SoulEaterStack", "BASE", 30 }, { "SoulEaterMax", "OVERRIDE", 7 } }, { flag("Condition:CanHaveSoulEater"), { "Multiplier:SoulEaterStack", "BASE", 90 }, { "SoulEaterMax", "BASE", 5 } },
		}))
		local perStack = { "Damage", "INC", 1, { type = "Multiplier", var = "ManaBurnStacks" } }
		local lists = { { perStack }, { perStack, { "MaxManaBurnStacks", "BASE", 6 } }, { { "EffectiveManaBurnStacks", "BASE", 4 }, { "Damage", "INC", 1, { type = "Multiplier", var = "EffectiveManaBurnStacks" } } } }
		tryMods(lists, { multiplierManaBurnStacks = 10 })
		tryMods(lists, { multiplierManaBurnStacks = 0 })
	end)
	it("slowed enemies", function()
		useMinion()
		local lists = { }
		for _, name in ipairs({ "ActionSpeed", "MovementSpeed", "TemporalChainsActionSpeed" }) do
			for _, value in ipairs({ -5, 5 }) do
				table.insert(lists, { { name, "INC", value } })
				table.insert(lists, { { name, "INC", value }, flag("UnaffectedBySlows") })
			end
		end
		tryMods(forEach(lists))
	end)
	it("modifiers for the enemy that buffs add", function()
		useSpell()
		tryMods({ { { "ExtraAura", "LIST", { mod = modLib.createMod("EnemyModifier", "LIST", { mod = modLib.createMod("DamageTaken", "INC", 9) }, "Case") } } }, { { "EnemyModifier", "LIST", { mod = modLib.createMod("DamageTaken", "INC", 9) } } } })
	end)

	it("Decay", function()
		local data = { { decayPerSecond = 300 }, { decayRemovedPerSecond = 700 }, { decayRemovedPerSecond = 200 } }
		for _, first in ipairs(data) do
			for _, second in ipairs({ false, data[1], data[2], data[3] }) do
				newBuild()
				changeSkill("FlameWallPlayer", { data = first })
				paste("Flame Wall 20/0  1")
				paste("Flame Wall 3/0  1")
				if second then
					changeSkill("SparkPlayer", { data = second })
				end
				useSpell()
				tryMods({ { }, { { "DecayInflicted", "INC", 30 } }, { { "DecayInflicted", "INC", 30, { type = "SkillName", skillName = "Flame Wall" } } }, { { "DecayInflictedPerSecond", "BASE", 90 } }, { flag("EnemyAlwaysDecayed") } })
				common.restore()
			end
		end
		newBuild()
		useSpell()
		tryMods({ { flag("EnemyAlwaysDecayed") }, { { "DecayInflictedPerSecond", "BASE", 90 } }, { when("Decayed") } })
	end)
	it("Decay of a part that isn't selected", function()
		for id, skill in pairs(data.skills) do
			local gem = data.gemForSkill[skill] and data.gems[data.gemForSkill[skill]]
			if #skill.statSets > 1 and gem and not skill.support and gem.name:match("^%u[%a ]+$") then
				for _, statSet in ipairs(skill.statSets) do
					local found
					local stats = { unpack(statSet.stats or { }) }
					for _, stat in ipairs(statSet.constantStats or { }) do
						table.insert(stats, stat[1])
					end
					for _, stat in ipairs(stats) do
						for _, entry in ipairs(statSet.statMap[stat] or { }) do
							for _, mod in ipairs(entry.name and { entry } or entry) do
								found = found or mod.name == "SkillData" and mod.value.key:match("^decay")
							end
						end
					end
					if found and pcall(paste, gem.name .. " 20/10  1") then
						useSpell()
						tryMods({ { }, { { "DecayInflicted", "INC", 30 } } })
						break
					end
				end
			end
		end
	end)

	it("base modifiers of minions", function()
		for _, name in ipairs({ "Skeletal Sniper", "Raging Spirits", "Companion: Lightless Abomination", "Spectre: Lightless Abomination" }) do
			newBuild()
			paste(name .. " 20/0  1")
			for _, skill in ipairs(build.calcsTab.mainEnv.player.activeSkillList) do
				if skill.minion then
					select(skill.activeEffect.grantedEffect.id)
				end
			end
			local lists = { { } }
			for _, sharing in ipairs({ "StrengthAddedToMinions", "StrengthAddedToCompanions", "HalfStrengthAddedToMinions", "DexterityAddedToMinions", "DexterityAddedToCompanions" }) do
				table.insert(lists, { flag(sharing), { "Str", "BASE", 31 }, { "Dex", "BASE", 43 } })
			end
			tryMods(lists)
		end
	end)
	it("minions with weapons and armour of theirs or yours", function()
		equip("Warmonger Bow\n30% increased Damage")
		equip("Broadhead Quiver\n+30 to maximum Life")
		equip("Rusted Cuirass\n+50 to maximum Life")
		useMinion()
		local kind = data.minions[build.calcsTab.mainEnv.minion.type]
		local skill = data.skills.SummonSkeletalSnipersPlayer
		local uses, hasItemSet = skill.minionUses, skill.minionHasItemSet
		skill.minionUses = { ["Weapon 1"] = true, ["Weapon 2"] = true, ["Body Armour"] = true, Helmet = true }
		common.calculate()
		skill.minionHasItemSet = true
		common.calculate()
		skill.minionUses, skill.minionHasItemSet = uses, hasItemSet
		local life, armour, evasion, energyShield = kind.life, kind.armour, kind.evasion, kind.energyShield
		kind.armour, kind.evasion, kind.energyShield = 1.7, 1.3, 0.4
		common.calculate()
		kind.armour, kind.evasion, kind.energyShield = nil, nil, nil
		common.calculate()
		kind.life, kind.armour, kind.evasion, kind.energyShield = life, armour, evasion, energyShield
	end)
	it("keystones", function()
		useMinion()
		tryMods({ { { "Keystone", "LIST", "Iron Reflexes" } }, { { "Keystone", "LIST", "Not a keystone" } }, { { "ExtraAura", "LIST", { mod = modLib.createMod("Keystone", "LIST", "Iron Reflexes", "Tree:5") } } }, { forMinion("Keystone", "LIST", "Iron Reflexes") } })
	end)
end)
