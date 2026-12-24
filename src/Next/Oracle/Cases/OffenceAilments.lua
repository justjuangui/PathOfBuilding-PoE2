-- Path of Building
--
-- Module: Oracle Offence Ailment Cases
-- Ailments, stun and knockback of hits. In the format of a spec, run with --specs=Next/Oracle/Cases/OffenceAilments.lua.
-- The engines are what is compared.
--
describe("Offence ailments", function()
	local common = LoadModule("Next/Oracle/Cases/Common")
	local paste, equip, select, configure, changeSkill, tryMods = common.paste, common.equip, common.select, common.configure, common.changeSkill, common.tryMods
	local types = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }
	local damaging = { "Bleed", "Poison", "Ignite" }
	local elemental = { "Chill", "Shock" }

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
	local setups = {
		{ name = "one weapon", id = "WhirlingAssaultPlayer", use = function()
			equip("Wrapped Quarterstaff" .. everyType)
			paste("Whirling Assault 20/0  1")
			select("WhirlingAssaultPlayer")
		end },
		{ name = "two weapons", id = "MeleeMaceMacePlayer", use = function()
			equip("Wooden Club" .. everyType .. "\n20% increased Attack Speed", "Weapon 1")
			equip("Smithing Hammer\nAdds 85 to 199 Physical Damage\nAdds 111 to 131 Fire Damage\nAdds 41 to 63 Cold Damage\n60% increased Critical Hit Chance", "Weapon 2")
			paste("skillId:MeleeMaceMacePlayer Mace Strike 20/0  1")
			select("MeleeMaceMacePlayer")
		end },
		{ name = "spell", id = "SparkPlayer", use = function()
			paste("Spark 20/0  1")
			select("SparkPlayer")
		end },
	}
	-- Damage of all types for the spell, and chances, so that every ailment is there. critical hits do as well
	local always = { { "BleedChance", "BASE", 40 }, { "PoisonChance", "BASE", 30 }, { "EnemyIgniteChance", "BASE", 12 }, { "EnemyShockChance", "BASE", 15 }, { "CritChance", "BASE", 21 }, { "CritMultiplier", "BASE", 35 } }
	for index, damageType in ipairs(types) do
		always[#always + 1] = { damageType .. "Min", "BASE", 30 * index }
		always[#always + 1] = { damageType .. "Max", "BASE", 71 * index }
	end

	---@param change table? For the skill, as in common.changeSkill
	local function itEach(name, lists, config, change, only)
		for index, setup in ipairs(setups) do
			if not only or only == index then
				it(name .. ", " .. setup.name, function()
					if change then
						changeSkill(setup.id, change)
					end
					setup.use()
					tryMods(lists, config, always)
				end)
			end
		end
	end
	local function join(...)
		local all = { }
		for _, lists in ipairs({ ... }) do
			for _, mods in ipairs(lists) do
				all[#all + 1] = mods
			end
		end
		return all
	end
	-- One list for each name and each kind of modifier
	local function forEach(names, create)
		local lists = { }
		for _, name in ipairs(names) do
			for _, mods in ipairs(create(name)) do
				lists[#lists + 1] = mods
			end
		end
		return lists
	end

	itEach("chance of bleeding and poison", join({ { }, { { "AilmentChance", "BASE", 11 } }, { { "AilmentChance", "INC", 22 } }, { { "AilmentChance", "MORE", 33 } }, { { "BleedChance", "BASE", -40 }, { "PoisonChance", "BASE", -30 } } }, forEach({ "Bleed", "Poison" }, function(name)
		return {
			{ { name .. "Chance", "INC", 25 }, { name .. "Chance", "MORE", 14 } }, { { name .. "Chance", "BASE", 300 } }, { { name .. "Chance", "OVERRIDE", 63 } }, { { "Self" .. name .. "Chance", "BASE", 9, enemy = true } }, { flag("Cannot" .. name) },
			{ flag("AilmentsAreNeverFromCrit") }, { flag("PhysicalCannot" .. name) }, { flag("FireCan" .. name) }, { flag("Can" .. name) },
		}
	end)))
	itEach("bleeding and poison only from some hits", forEach({ "Bleed", "Poison" }, function(name)
		return { { { name .. "Chance", "BASE", -100 } }, { { name .. "Chance", "BASE", -100 }, flag("NeverCrit") }, { flag("NeverCrit") }, { { "CritChance", "OVERRIDE", 100 } }, { { name .. "AsThoughDealing", "MORE", 40 } }, { { name .. "AsThoughDealing", "MORE", 40 }, flag("NeverCrit") } }
	end))
	for _, setup in ipairs(setups) do
		it("ailments of critical hits, " .. setup.name, function()
			setup.use()
			for _, isCrit in ipairs({ true, false }) do
				for _, more in ipairs({ 0, 30 }) do
					for _, critChance in ipairs({ 21, 0, 95 }) do
						configure({ }, function(modList)
							for _, mod in ipairs(always) do
								if not mod[1]:match("^Bleed") and not mod[1]:match("^Poison") and mod[1] ~= "CritChance" then
									modList:NewMod(mod[1], mod[2], mod[3], "Case")
								end
							end
							modList:NewMod("CritChance", "OVERRIDE", critChance, "Case")
							for _, ailment in ipairs(damaging) do
								modList:NewMod((ailment == "Ignite" and "Enemy" or "") .. ailment .. "Chance", "BASE", 60, "Case", { type = "Condition", var = "CriticalStrike", neg = not isCrit })
								modList:NewMod(ailment .. "AsThoughDealing", "MORE", more, "Case")
							end
						end)
					end
				end
			end
		end)
	end

	itEach("chill", { { { "ColdMin", "BASE", 9000 }, { "ColdMax", "BASE", 9900 } }, { { "ColdMin", "BASE", 9000 }, { "ColdMax", "BASE", 9900 }, flag("CannotChill") }, { { "ColdMin", "BASE", 9000 }, { "ColdMax", "BASE", 9900 }, flag("ColdCannotChill") }, { { "FireMin", "BASE", 9000 }, { "FireMax", "BASE", 9900 }, flag("FireCanChill") }, { { "ColdMin", "BASE", 9000 }, { "ColdMax", "BASE", 9900 }, flag("AilmentsAreNeverFromCrit") }, { { "EnemyAilmentThreshold", "MORE", -90, enemy = true } } })
	local chill = { "EnemyAilmentThreshold", "MORE", -95, enemy = true }
	itEach("effect of chill and shock", join({ { chill }, { chill, { "AilmentMagnitude", "INC", 25 } }, { chill, { "AilmentMagnitude", "INC", 20, enemy = true } }, { chill, { "EnemyAilmentDuration", "INC", 30 } }, { chill, { "EnemyElementalAilmentDuration", "MORE", 20 } }, { chill, { "SelfAilmentDuration", "INC", 13, enemy = true } }, { chill, { "SelfElementalAilmentDuration", "MORE", 16, enemy = true } }, { chill, { "BuffExpireFaster", "MORE", 40, enemy = true } } }, forEach(elemental, function(name)
		return {
			{ chill, { "Enemy" .. name .. "Magnitude", "INC", 40 } }, { chill, { "Self" .. name .. "Magnitude", "MORE", 21, enemy = true } }, { chill, { "Enemy" .. name .. "Duration", "INC", 35 } }, { chill, { "Enemy" .. name .. "Duration", "MORE", 35 } }, { chill, { "Self" .. name .. "Duration", "INC", 15, enemy = true } }, { chill, { "Self" .. name .. "Duration", "MORE", 15, enemy = true } },
			{ chill, { name .. "AsThoughDealing", "MORE", 60 } }, { chill, { "Desired" .. name .. "Val", "BASE", 33, enemy = true } }, { chill, { "Desired" .. name .. "Val", "BASE", 900, enemy = true } }, { chill, { name .. "Max", "OVERRIDE", 45 } }, { chill, { name .. "Max", "BASE", 12 } }, { chill, { name .. "Val", "BASE", 35, enemy = true } },
		}
	end)))
	itEach("chill and shock on the enemy", { { chill }, { chill, { "ShockMax", "BASE", 40 } } }, { conditionEnemyShocked = true, conditionShockEffect = 40, conditionEnemyChilled = true, conditionEnemyChilledEffect = 30 })
	itEach("mode for critical hits", { { chill }, { chill, { "EnemyChillDuration", "INC", 20 } }, { flag("NeverCrit"), chill } }, { ailmentMode = "CRIT" })
	itEach("skills that chill an area", { { }, { { "EnemyChillMagnitude", "INC", 30 }, { "EnemyChillMagnitude", "MORE", 20 } }, { { "AilmentMagnitude", "INC", 30 } }, { { "ChillMax", "OVERRIDE", 20 } }, { { "EnemyChillMagnitude", "INC", 900 } }, { { "EnemyChillDuration", "INC", 10 }, { "EnemyAilmentDuration", "INC", 20 }, { "EnemyElementalAilmentDuration", "INC", 40 } } }, nil, { types = { "ChillingArea" } })
	itEach("skills that chill without hits", { { } }, nil, { types = { "NonHitChill" } }, 3)
	itEach("freeze duration", { { { "EnemyFreezeDuration", "INC", 10 }, { "EnemyAilmentDuration", "INC", 20 }, { "EnemyElementalAilmentDuration", "INC", 40 } }, { { "SelfFreezeDuration", "INC", 10, enemy = true }, { "SelfElementalAilmentDuration", "INC", 20, enemy = true }, { "SelfAilmentDuration", "INC", 30, enemy = true }, { "HoarfrostFreezeDuration", "INC", 40, enemy = true } } })

	itEach("buildup", join({ { { "EnemyImmobilisationBuildup", "INC", 24 } }, { { "EnemyImmobilisationBuildup", "MORE", 24 } }, { { "ImmobilisationBuildup", "INC", 18, enemy = true } }, { { "PoiseThreshold", "INC", 19, enemy = true } }, { { "EnemyStunThreshold", "INC", 23, enemy = true } }, { { "EnemyAilmentThreshold", "INC", 31, enemy = true } }, { { "StunBuildup", "INC", 17, enemy = true } }, { flag("PinBuildupInsteadOfHeavyStunBuildup"), { "EnemyHeavyStunBuildup", "INC", 40 } }, { flag("AilmentsAreNeverFromCrit") }, { { "CritChance", "OVERRIDE", 100 } }, { { "Armour", "OVERRIDE", 900, enemy = true }, { "FireResist", "BASE", 40, enemy = true } } },
		forEach({ "Freeze", "Electrocute", "HeavyStun", "Pin" }, function(name)
			return {
				{ { "Enemy" .. name .. "Buildup", "INC", 40 }, { "Enemy" .. name .. "Buildup", "MORE", 15 } }, { { name .. "Buildup", "INC", 22, enemy = true } }, { { name .. "Threshold", "INC", 33, enemy = true } }, { flag("Cannot" .. name) }, { flag("LightningCan" .. name), flag("PhysicalCan" .. name) }, { flag("Can" .. name) }, { { "Cold" .. name .. "Buildup", "MORE", 70 }, { "Physical" .. name .. "Buildup", "MORE", 70 }, flag("PhysicalCan" .. name) },
				{ { name .. "ColdHitDamage", "OVERRIDE", 77 }, { name .. "ColdCritDamage", "OVERRIDE", 99 }, flag("ColdCan" .. name) }, { flag("ColdCannot" .. name) },
			}
		end)))
	itEach("buildup without enemies", { { } }, { enemyLevel = 40 })

	itEach("chance of ignite and shock", join({ { { "AilmentChance", "BASE", 7 } }, { { "AilmentChance", "INC", 27 } }, { { "AilmentChance", "MORE", 27 } }, { { "Speed", "MORE", -90 } }, { { "HitChance", "MORE", -50 }, { "DPS", "MORE", 30 } }, { flag("NeverCrit") } }, forEach({ "Ignite", "Shock" }, function(name)
		return {
			{ { "Enemy" .. name .. "Chance", "INC", 25 }, { "Enemy" .. name .. "Chance", "MORE", 14 } }, { { "Enemy" .. name .. "Chance", "BASE", 300 } }, { { "Self" .. name .. "Chance", "BASE", 9, enemy = true } }, { { "Self" .. name .. "Chance", "INC", 19, enemy = true } }, { { "Self" .. name .. "Chance", "MORE", 29, enemy = true } }, { flag("Cannot" .. name) }, { { "Enemy" .. name .. "Chance", "BASE", -100 }, { "EnemyAilmentThreshold", "MORE", 900000, enemy = true } },
			{ flag("ColdCan" .. name) }, { { "Fire" .. name .. "Buildup", "MORE", 60 }, { "Lightning" .. name .. "Buildup", "MORE", 60 } }, { { name .. "FireHitDamage", "OVERRIDE", 501 }, { name .. "FireCritDamage", "OVERRIDE", 777 }, { name .. "LightningHitDamage", "OVERRIDE", 401 } }, { flag("FireCannot" .. name), flag("LightningCannot" .. name) }, { { "FireResist", "BASE", 40, enemy = true }, { "LightningResist", "BASE", 40, enemy = true } },
		}
	end)))
	itEach("exposure", { { flag("InflictExposure") }, { { "FireExposureChance", "BASE", 20 } }, { { "ColdExposureChance", "BASE", 20 } }, { { "LightningExposureChance", "BASE", 20 } } })

	local stacking = { flag("BleedCanStack"), flag("PoisonCanStack"), flag("IgniteCanStack"), { "BleedStacks", "BASE", 2 }, { "PoisonStacks", "BASE", 3 }, { "IgniteStacks", "BASE", 1 } }
	local function stack(...)
		local mods = { ... }
		for _, mod in ipairs(stacking) do
			mods[#mods + 1] = mod
		end
		return mods
	end
	itEach("stacks", {
		stack(), stack({ "Speed", "MORE", 900 }), stack({ "Speed", "MORE", -90 }), stack({ "Speed", "MORE", -100 }), stack({ "BleedStacks", "MORE", 100 }, { "PoisonStacks", "OVERRIDE", 7 }), stack(skillData("cooldown", 2)), stack(skillData("cooldown", 0.1)), stack(skillData("cooldown", 2), skillData("hitTimeOverride", 3)), stack(skillData("triggeredOnDeath", true)), { skillData("triggeredOnDeath", true) },
		stack({ "DPS", "MORE", 40 }), stack({ "Multiplier:BleedStacks", "BASE", 5, enemy = true }, { "Multiplier:PoisonStacks", "BASE", 1, enemy = true }, { "Multiplier:IgniteStacks", "BASE", 2, enemy = true }), { { "Multiplier:BleedStacks", "BASE", 5, enemy = true }, { "Multiplier:IgniteStacks", "BASE", 0.5, enemy = true } }, stack({ "BleedChance", "BASE", 100 }, { "PoisonChance", "BASE", 100 }, { "EnemyIgniteChance", "BASE", 100 }, { "Speed", "MORE", 400 }),
		stack({ "HitChance", "MORE", -40 }), { { "Speed", "MORE", 900 }, { "BleedStacks", "BASE", 5 } }, stack(skillData("hitTimeOverride", 0.4)),
	})
	itEach("ailments of totems", { { }, stack(), { { "TotemsSummoned", "OVERRIDE", 4 } }, { { "ActiveTotemLimit", "BASE", 2 }, { "ActiveBallistaLimit", "BASE", 1 }, { "ActiveTotemLimit", "INC", 50 } } }, nil, { flags = { "totem" } }, 3)
	itEach("gas clouds", { { }, stack(), stack({ "Speed", "MORE", 900 }) }, nil, { flags = { "gasCloudPoison" } })
	itEach("necrotic poison", { { }, stack(), stack({ "Speed", "MORE", 900 }), { { "Multiplier:PoisonStacks", "BASE", 4, enemy = true } } }, nil, { flags = { "necroticPoison" } })

	itEach("duration of damaging ailments", join({
		{ { "EnemyAilmentDuration", "INC", 23 } }, { { "DamagingAilmentDuration", "INC", 24 } }, { { "EnemyElementalAilmentDuration", "INC", 25 } }, { { "EnemyPhysicalAilmentDuration", "INC", 26 } }, { { "EnemyChaosAilmentDuration", "INC", 27 } }, { { "SelfAilmentDuration", "INC", 28, enemy = true } }, { { "SelfElementalAilmentDuration", "INC", 29, enemy = true } }, { { "SelfPhysicalAilmentDuration", "INC", 31, enemy = true } }, { { "SelfChaosAilmentDuration", "INC", 32, enemy = true } },
		{ { "BuffExpireFaster", "MORE", 40, enemy = true } }, { { "EnemyAilmentDuration", "MORE", -100 } }, { { "EnemyAilmentDuration", "INC", -300 } }, { { "EnemyAilmentDuration", "INC", 23 }, { "BuffExpireFaster", "MORE", 40, enemy = true }, { "BleedFaster", "INC", 30 }, { "PoisonFaster", "INC", 30 }, { "IgniteFaster", "INC", 30 } },
	}, forEach(damaging, function(name)
		return {
			{ { "Enemy" .. name .. "Duration", "INC", 30 }, { "Enemy" .. name .. "Duration", "MORE", 12 } }, { { "Self" .. name .. "Duration", "INC", 17, enemy = true } }, { { name .. "Faster", "INC", 40 } }, { { name .. "Slower", "INC", 40 } }, { { "Self" .. name .. "Faster", "INC", 40, enemy = true } }, { { name .. "DurationBase", "OVERRIDE", 9 } }, { skillData(name:lower() .. "DurationIsSkillDuration", true), skillData("duration", 6), { "Duration", "INC", 30 } }, { skillData("duration", 6), { "Duration", "INC", 30 } },
		}
	end)))
	itEach("damage of damaging ailments", join({ { { "AilmentMagnitude", "INC", 44 } }, { { "AilmentEffect", "MORE", 21 } }, { { "AilmentEffect", "INC", 30 }, { "AilmentMagnitude", "MORE", 9 } }, { { "Damage", "MORE", 90000000 } }, { { "Damage", "MORE", 3000000 } }, stack({ "Damage", "MORE", 9000000 }), { flag("AilmentsAreNeverFromCrit") }, { flag("DealNoDamageOverTime") }, { flag("DealNoPhysical") }, { flag("DealNoPhysical"), flag("FireCanBleed"), flag("ColdCanBleed") }, { flag("DealNoFire"), flag("ColdCanIgnite") }, { flag("DealNoChaos"), flag("FireCanPoison") }, { flag("DealNoChaos") } },
		forEach(damaging, function(name)
			local lists = { { { "Fire" .. name .. "Buildup", "MORE", 55 }, { "Physical" .. name .. "Buildup", "MORE", 45 } }, { { name .. "PhysicalHitDamage", "OVERRIDE", 300 }, { name .. "PhysicalCritDamage", "OVERRIDE", 700 }, { name .. "FireHitDamage", "OVERRIDE", 250 } } }
			for _, element in ipairs({ "Chaos", "Fire" }) do
				lists[#lists + 1] = { flag(name .. "To" .. element) }
				lists[#lists + 1] = { flag(name .. "To" .. element), { element .. "DamageTaken", "INC", 11, enemy = true }, { element .. "DamageTakenOverTime", "MORE", 12, enemy = true }, { "ElementalDamageTaken", "INC", 13, enemy = true } }
				lists[#lists + 1] = { flag(name .. "To" .. element), flag("Enemy" .. element .. "ResistEqualToYours"), { element .. "Resist", "BASE", 21 } }
			end
			return lists
		end)))
	itEach("damage that ailments of the enemy take", join({ { { "DamageTaken", "INC", 14, enemy = true } }, { { "DamageTakenOverTime", "MORE", 15, enemy = true } }, { { "ElementalDamageTaken", "INC", 16, enemy = true }, { "ElementalDamageTaken", "MORE", 17, enemy = true } } }, forEach({ "Physical", "Fire", "Chaos" }, function(name)
		return { { { name .. "DamageTaken", "INC", 14, enemy = true } }, { { name .. "DamageTakenOverTime", "INC", 14, enemy = true } }, { { name .. "Resist", "BASE", 33, enemy = true } }, { { name .. "Resist", "BASE", 21 }, flag("Enemy" .. name .. "ResistEqualToYours") } }
	end)))
	itEach("ailments on the ground", { { { "IgniteDpsAsBurningGround", "MAX", 40 } }, { { "IgniteDpsAsBurningGround", "MAX", 30, enemy = true } }, { { "PoisonDpsAsCausticGround", "MAX", 40 } }, { { "PoisonDpsAsCausticGround", "MAX", 30, enemy = true } }, { { "IgniteDpsAsBurningGround", "MAX", 40 }, { "PoisonDpsAsCausticGround", "MAX", 40 }, { "Damage", "MORE", 90000000 }, { "AilmentEffect", "INC", 20 }, { "IgniteFaster", "INC", 20 } } })

	itEach("knockback", { { flag("Knockback") }, { flag("Knockback"), { "EnemyKnockbackDistance", "INC", 60 } }, { { "SelfKnockbackChance", "BASE", 14, enemy = true } }, { flag("Knockback"), { "SelfKnockbackChance", "BASE", 14, enemy = true } } })
	local crit, faster = { "CritChance", "OVERRIDE", 100 }, { "EnemyStunDurationOnCrit", "INC", 30 }
	itEach("stun", {
		{ { "EnemyStunThreshold", "INC", -40 } }, { { "EnemyStunThreshold", "INC", -90 } }, { { "EnemyStunThreshold", "INC", 20 } }, { { "EnemyStunDuration", "INC", 25 } }, { { "EnemyStunDuration", "MORE", 25 } }, { skillData("baseStunDuration", 0.8) }, { faster }, { faster, crit }, { faster, flag("NeverCrit") }, { faster, { "EnemyStunDuration", "INC", 25 } }, { faster, crit, { "EnemyStunDuration", "INC", 25 } },
		{ { "DoubleEnemyStunDurationChance", "BASE", 30 } }, { { "DoubleEnemyStunDurationChance", "BASE", 100 } }, { { "DoubleEnemyStunDurationChance", "BASE", 30 }, { "SelfDoubleStunDurationChance", "BASE", 90, enemy = true } }, { { "SelfDoubleStunDurationChance", "BASE", 20, enemy = true }, faster }, { { "StunRecovery", "INC", 35, enemy = true } }, { { "ActionSpeed", "INC", -20, enemy = true }, { "EnemyStunDuration", "INC", 25 } }, { { "ActionSpeed", "INC", -20, enemy = true }, faster },
	})

	for _, change in ipairs({ { flags = { "fakeHit" } }, { flags = { "minion" } }, { without = { "Spell" } } }) do
		itEach("other skills, " .. (change.flags and change.flags[1] or "no type"), { { chill }, stack(chill) }, nil, change, 3)
	end
	-- Modifiers that only apply to attacks, to one of the weapons or to the skill
	local limitedMods = {
		{ "BleedChance", "BASE", 45 }, { "AilmentChance", "INC", 30 }, { "PoisonChance", "OVERRIDE", 80 }, { "CannotBleed", "FLAG", true }, { "BleedCanStack", "FLAG", true }, { "BleedStacks", "BASE", 4 }, { "BleedFaster", "INC", 30 }, { "EnemyBleedDuration", "INC", 40 }, { "AilmentMagnitude", "INC", 27 }, { "AilmentEffect", "INC", 26 }, { "BleedAsThoughDealing", "MORE", 25 }, { "PhysicalBleedBuildup", "MORE", 24 }, { "AilmentsAreNeverFromCrit", "FLAG", true },
		{ "EnemyShockChance", "BASE", 23 }, { "EnemyShockMagnitude", "INC", 22 }, { "EnemyShockDuration", "INC", 21 }, { "EnemyIgniteChance", "BASE", 20 }, { "BleedToFire", "FLAG", true }, { "EnemyHeavyStunBuildup", "INC", 19 }, { "EnemyFreezeBuildup", "MORE", 18 }, { "EnemyFreezeDuration", "INC", 17 }, { "Knockback", "FLAG", true }, { "EnemyKnockbackDistance", "INC", 60 }, { "EnemyStunThreshold", "INC", -16 }, { "EnemyStunDuration", "INC", 15 }, { "EnemyStunDurationOnCrit", "INC", 14 }, { "DoubleEnemyStunDurationChance", "BASE", 13 }, { "FireExposureChance", "BASE", 12 },
	}
	for part = 1, 4 do
		it("modifiers for attacks or one weapon, " .. part, function()
			setups[2].use()
			for index, mod in ipairs(limitedMods) do
				for _, limit in ipairs(index % 4 == part - 1 and { { flags = ModFlag.Attack }, { flags = ModFlag.Weapon1H }, { hand = "MainHandAttack" }, { hand = "OffHandAttack" }, { type = SkillType.Attack } } or { }) do
					configure({ }, function(modList, enemyModList)
						for _, other in ipairs(always) do
							modList:NewMod(other[1], other[2], other[3], "Case always")
						end
						modList:NewMod("Knockback", "FLAG", true, "Case always", { type = "Condition", var = "MainHandAttack" })
						enemyModList:NewMod("EnemyAilmentThreshold", "MORE", -95, "Case always")
						modList:NewMod(mod[1], mod[2], mod[3], "Case", limit.flags or 0, 0, limit.hand and { type = "Condition", var = limit.hand } or limit.type and { type = "SkillType", skillType = limit.type } or nil)
					end)
				end
			end
		end)
	end

	it("modifiers for ailments", function()
		for index, setup in ipairs(setups) do
			if index < 3 then
				newBuild()
				setup.use()
				for _, limit in ipairs({ { ModFlag.Ailment }, { ModFlag.Dot }, { ModFlag.Melee }, { ModFlag.MeleeHit }, { ModFlag.Weapon1H }, { ModFlag.Hit }, { 0, KeywordFlag.Ailment }, { 0, KeywordFlag.Bleed }, { 0, KeywordFlag.Poison }, { 0, KeywordFlag.Hit }, { 0, KeywordFlag.PhysicalDot }, { 0, 0, { type = "Condition", var = "CriticalStrike" } }, { 0, 0, { type = "Condition", var = "CriticalStrike", neg = true } } }) do
					configure({ }, function(modList)
						for _, mod in ipairs(always) do
							modList:NewMod(mod[1], mod[2], mod[3], "Case always")
						end
						modList:NewMod("AilmentMagnitude", "INC", 37, "Case", limit[1], limit[2] or 0, limit[3])
						modList:NewMod("EnemyAilmentDuration", "INC", 19, "Case", limit[1], limit[2] or 0, limit[3])
					end)
				end
			end
		end
	end)

	it("flags for attacks or one weapon", function()
		setups[2].use()
		for _, name in ipairs({ "CannotBleed", "CannotIgnite", "CannotHeavyStun", "FireCanBleed", "CanFreeze", "PhysicalCannotBleed", "AilmentsAreNeverFromCrit", "BleedCanStack", "BleedToFire", "PoisonToFire", "InflictExposure" }) do
			for _, limit in ipairs({ { ModFlag.Attack }, { 0, { type = "Condition", var = "OffHandAttack" } }, { 0, { type = "SkillType", skillType = SkillType.Attack } } }) do
				configure({ }, function(modList)
					for _, mod in ipairs(always) do
						modList:NewMod(mod[1], mod[2], mod[3], "Case always")
					end
					modList:NewMod(name, "FLAG", true, "Case", limit[1], 0, limit[2])
				end)
			end
		end
	end)

	itEach("limits", {
		{ { "BleedCanStack", "FLAG", true }, { "BleedStacks", "BASE", 2 }, { "BleedStacks", "MORE", 100 } }, { faster, crit, { "EnemyStunDuration", "INC", 25 } }, { { "StunRecovery", "INC", 35, enemy = true } }, { flag("Knockback"), { "EnemyKnockbackDistance", "INC", 40 } }, { { "SelfKnockbackChance", "BASE", 3, enemy = true } }, { flag("Knockback"), { "SelfKnockbackChance", "BASE", -30, enemy = true } }, { { "FireExposureChance", "BASE", 3 } },
		{ { "Multiplier:BleedStacks", "BASE", 0.5, enemy = true } }, { { "CritChance", "OVERRIDE", 3 }, { "CritMultiplier", "OVERRIDE", 0 } }, { chill, { "ChillVal", "BASE", 3, enemy = true } }, { chill, { "DesiredShockVal", "BASE", 3, enemy = true } }, { { "EnemyImmobilisationBuildup", "INC", 24 }, { "EnemyHeavyStunBuildup", "INC", 40 }, flag("PinBuildupInsteadOfHeavyStunBuildup") }, { flag("DealNoPhysical"), flag("FireCanBleed") },
		{ { "PhysicalMax", "BASE", 0 }, { "Damage", "MORE", -97 } },
	})
	it("chill and shock that the enemy has already", function()
		setups[1].use()
		tryMods({ { chill } }, { conditionEnemyChilled = true, conditionEnemyChilledEffect = 3, conditionEnemyShocked = true, conditionShockEffect = 3 }, always)
		tryMods({ { chill } }, { conditionEnemyChilled = true, conditionEnemyChilledEffect = 35, conditionEnemyShocked = true, conditionShockEffect = 25 }, always)
	end)
end)
