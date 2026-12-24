-- Path of Building
--
-- Module: Oracle Buffs Others Cases
-- Buffs of party members, extra auras, chill, shock, exposure, life of allies, exports and warnings. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/BuffsOthers.lua. The engines are what is compared.
--
describe("Buffs from others", function()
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
	local function useSpell()
		paste("Spark 20/0  1")
		select("SparkPlayer")
	end
	local function useMinion()
		paste("Skeletal Sniper 20/0  1")
		select("SummonSkeletalSnipersPlayer")
	end
	local function useTotem()
		equip("Wooden Club")
		paste("Shockwave Totem 20/0  1")
		select("ShockwaveTotemPlayer")
	end
	local users = { useSpell, useMinion, useTotem }
	local function forMinion(name, modType, value)
		return { "MinionModifier", "LIST", { mod = modLib.createMod(name, modType, value, "Case") } }
	end
	local function effect(effectType, extra)
		local tag = { type = "GlobalEffect", effectType = effectType }
		for key, value in pairs(extra or { }) do
			tag[key] = value
		end
		return tag
	end
	local damage = { "Damage", "INC", 20, "Party", effect("Aura") }
	local onSelf = { { "BuffEffectOnSelf", "INC", 30 }, { "BuffEffectOnSelf", "MORE", 20 }, { "AuraEffectOnSelf", "INC", 15 } }
	local minionOnSelf = { forMinion("BuffEffectOnSelf", "INC", 30), forMinion("AuraEffectOnSelf", "MORE", 20) }

	it("auras of party members", function()
		for _, percent in ipairs({ 5, 100, 900 }) do
			for _, use in ipairs(users) do
				newBuild()
				setParty({ Aura = { Aura = { ["Purity of Fire"] = { percent, { { "FireResist", "BASE", 30, "Party", effect("Aura") } } }, ["Other Aura"] = { percent, { damage, { "Life", "BASE", 41, "Party", effect("Aura") } } }, ["Vaal Other"] = { percent, { damage } } } } })
				paste("skillId:PurityOfFirePlayer Purity of Fire 20/0  1")
				use()
				tryMods({ { }, onSelf, minionOnSelf, { flag("AlliesAurasCannotAffectSelf") }, { forMinion("HiddenMonster", "FLAG", true) }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByOther" } }, { "Damage", "INC", 9, { type = "Condition", var = "AffectedByOtherAura" } } }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByAura" } } } })
			end
		end
	end)
	it("debuffs of party members", function()
		changeSkill("FlameWallPlayer", { mods = { modLib.createMod("DamageTaken", "INC", 10, effect("AuraDebuff", { effectName = "Shared" })) } })
		for _, percent in ipairs({ 5, 100, 900 }) do
			newBuild()
			setParty({ Aura = { AuraDebuff = { Shared = { percent, { { "DamageTaken", "INC", 8, "Party", effect("AuraDebuff") } } }, Another = { percent, { { "FireResist", "BASE", -9, "Party", effect("AuraDebuff") } } }, ["Vaal Third"] = { percent, { { "ColdResist", "BASE", -9, "Party", effect("AuraDebuff") } } } } } })
			paste("Flame Wall 20/0  1")
			useSpell()
			tryMods({ { }, { { "DebuffEffect", "INC", 30 } }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByThird" } } }, { { "ExtraAuraDebuffEffect", "LIST", { mod = modLib.createMod("DamageTaken", "INC", 3, "Case") } } } })
			build.calcsTab.input.misc_buffMode = "BUFFED"
			tryMods({ { } })
		end
	end)
	it("other effects of party members", function()
		for _, use in ipairs(users) do
			newBuild()
			setParty({ Aura = { otherEffects = { ["Some Buff"] = { "120", { damage } }, ["Some Remnant"] = { "80", { { "Damage", "INC", 12, "Party", effect("Buff", { remnant = true }) } } } } } })
			use()
			tryMods({ { }, onSelf, minionOnSelf, { forMinion("HiddenMonster", "FLAG", true) }, { forMinion("HiddenMonster", "FLAG", true), forMinion("CanReceiveRemnantBuffs", "FLAG", true) } })
		end
	end)
	it("warcries and links of party members", function()
		for _, use in ipairs(users) do
			newBuild()
			setParty({
				Warcry = { Warcry = { ["Seismic Cry"] = { 130, { { "Damage", "INC", 20, "Party", effect("Warcry", { warcryPowerBonus = 3 }) }, { "Life", "BASE", 11, "Party", effect("Warcry") } } }, ["Other Cry"] = { nil, { { "Damage", "INC", 20, "Party", effect("Warcry") } } } } },
				Link = { Link = { ["Soul Link"] = { 130, { { "Damage", "INC", 20, "Party", effect("Global") } } }, ["Other Link"] = { nil, { { "Damage", "INC", 7, "Party", effect("Global") } } } } },
			})
			use()
			tryMods({ { }, { forMinion("HiddenMonster", "FLAG", true) }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByWarcry" } }, { "Damage", "INC", 9, { type = "Condition", var = "AffectedByLink" } } } })
		end
	end)
	it("curses of party members", function()
		local function curse(value, isMark, percent)
			return { percent or 90, { { "ChaosResist", "BASE", value, "Party", effect("Curse") } }, isMark = isMark }
		end
		for _, given in ipairs({ { Despair = curse(-15) }, { Despair = curse(-15), Enfeeble = curse(-5) }, { ["Sniper's Mark"] = curse(-3, true) }, { Despair = curse(-15), ["Sniper's Mark"] = curse(-3, true) } }) do
			for _, own in ipairs({ false, "Despair 20/0  1", "Sniper's Mark 20/0  1" }) do
				newBuild()
				setParty({ Curse = { Curse = given } })
				if own then
					paste(own)
				end
				useSpell()
				tryMods({ { }, { { "EnemyCurseLimit", "BASE", 1 }, { "EnemyMarkLimit", "BASE", 1 } }, { { "CurseEffectOnSelf", "INC", 30, enemy = true }, { "CurseEffectOnSelf", "MORE", -20, enemy = true } } })
			end
		end
	end)

	it("auras that aren't skills", function()
		local function aura(name, modType, value, extra)
			local list = { mod = modLib.createMod(name, modType, value, "Case") }
			for key, field in pairs(extra or { }) do
				list[key] = field
			end
			return { "ExtraAura", "LIST", list }
		end
		local always = { aura("Damage", "INC", 20), aura("CritChance", "INC", 21), aura("CritMultiplier", "BASE", 22), aura("Speed", "INC", 23), aura("Condition:Onslaught", "FLAG", true), aura("Life", "BASE", 11, { onlyAllies = true }), aura("Armour", "BASE", 13, { notBuff = true }), aura("YourFortifyEqualToParent", "FLAG", true, { onlyAllies = true }) }
		for _, use in ipairs(users) do
			newBuild()
			setParty({ Aura = { extraAura = { extraAura = { 100, { damage, { "Life", "BASE", 41, "Party" } } } } } })
			use()
			build.partyTab.enableExportBuffs = true
			tryMods({ { }, onSelf, minionOnSelf, { flag("SelfAurasCannotAffectAllies") }, { forMinion("HiddenMonster", "FLAG", true) }, { { "Damage", "INC", 9, { type = "Multiplier", var = "BuffOnSelf" } } }, { flag("Fortified"), { "FortificationStacks", "BASE", 9 } } }, { }, always)
		end
	end)
	it("impales", function()
		useSpell()
		local perStack = { "Damage", "INC", 5, { type = "Multiplier", var = "ImpaleStacks", actor = "enemy" } }
		local function stacks(count)
			return { "Multiplier:ImpaleStacks", "BASE", count, enemy = true }
		end
		tryMods({ { perStack }, { perStack, { "ImpaleStacksMax", "BASE", 3 } }, { perStack, { "ImpaleStacksMax", "BASE", 4 }, { "ImpaleAdditionalDurationChance", "BASE", 50 } }, { perStack, { "ImpaleStacksMax", "BASE", 3 }, stacks(2) }, { perStack, { "ImpaleStacksMax", "BASE", 3 }, stacks(9) } })
	end)

	it("chill and shock", function()
		useSpell()
		local shocked, chilled = flag("Condition:Shocked", true), flag("Condition:Chilled", true)
		for _, name in ipairs({ "Shock", "Chill" }) do
			local base, given = { name .. "Base", "BASE", 13 }, { name .. "Val", "BASE", 21, enemy = true }
			tryMods({
				{ base }, { given }, { base, given }, { { name .. "Override", "BASE", 17 } }, { { name .. "Minimum", "BASE", 12 }, { name .. "Minimum", "BASE", 9, { type = "Condition", var = "Combat" } } }, { base, { "Enemy" .. name .. "Magnitude", "INC", 40 }, { "AilmentMagnitude", "MORE", 20 } }, { base, { "Self" .. name .. "Magnitude", "INC", 40, enemy = true }, { "AilmentMagnitude", "MORE", 20, enemy = true } },
				{ given, { name .. "Max", "OVERRIDE", 15 } }, { { name .. "Val", "BASE", 90, enemy = true }, { name .. "Max", "BASE", 25 } }, { { name .. "Val", "BASE", 900, enemy = true } }, { given, { "Multiplier:" .. name .. "Effect", "BASE", 5, enemy = true } }, { given, { "Multiplier:" .. name .. "Effect", "BASE", 50, enemy = true } },
				{ base, { name .. "Override", "BASE", 17 }, { name .. "Minimum", "BASE", 40 } }, { { name .. "Val", "BASE", 21.7, enemy = true } },
			}, { }, { shocked, chilled })
			local stacks = { flag(name .. "CanStack"), given, { "Multiplier:" .. name .. "Stacks", "BASE", 4, enemy = true } }
			tryMods({ { }, { { name .. "StacksMax", "BASE", 3 } }, { { name .. "StacksMax", "OVERRIDE", 2 } }, { { "ShockStacksMax", "OVERRIDE", 5 } } }, { }, { shocked, chilled, unpack(stacks) })
		end
		tryMods({ { { "SlowEffectOnSelf", "INC", -30, enemy = true } }, { flag("ChillEffectIncDamageTaken") } }, { }, { chilled, { "ChillVal", "BASE", 21, enemy = true } })
	end)
	it("exposure", function()
		paste("Flame Wall 20/0  1")
		useSpell()
		for _, element in ipairs({ "Fire", "Cold", "Lightning" }) do
			local function exposure(value, source)
				return { element .. "Exposure", "BASE", value, enemy = true, source = source }
			end
			local balanced = flag("ElementalEquilibrium")
			local lists = {
				{ exposure(20) }, { exposure(20), exposure(25) }, { exposure(20), { "ExtraExposure", "BASE", 5 } }, { exposure(20), { "Extra" .. element .. "Exposure", "BASE", 5 } }, { exposure(20), { element .. "ExposureEffect", "INC", 40 } }, { exposure(20), { "ExposureEffectOnSelf", "MORE", 30, enemy = true } }, { exposure(20), { "ExposureMin", "OVERRIDE", 33 } }, { exposure(40), { "ExposureMin", "OVERRIDE", 33 } }, { exposure(-20) }, { exposure(3) }, { exposure(21), { element .. "ExposureEffect", "INC", 47 } },
				{ exposure(20), balanced }, { exposure(20), balanced, flag("Condition:HitBy" .. element .. "Damage", true) }, { exposure(20), balanced, flag("Condition:HitByFireDamage", true) }, { exposure(20), balanced, flag("Condition:HitByColdDamage", true) }, { exposure(20), { "Damage", "INC", 9, { type = "Condition", var = "AppliedExposureRecently" } } }, { exposure(20), { "Damage", "INC", 9, { type = "ActorCondition", actor = "enemy", var = "HasExposure" } } },
			}
			tryMods(lists)
			-- Exposure of a skill, and from the configuration
			for _, source in ipairs({ "Config", "Skill:FlameWallPlayer" }) do
				for _, change in ipairs({ { modLib.createMod(element .. "ExposureEffect", "INC", 35, "Skill:FlameWallPlayer") }, { modLib.createMod(element .. "ExposureEffect", "INC", 35, "Skill:FlameWallPlayer"), modLib.createMod(element .. "ExposureChance", "BASE", 10, "Skill:FlameWallPlayer") }, { modLib.createMod(element .. "ExposureEffect", "INC", 35, "Skill:FlameWallPlayer"), modLib.createMod("InflictExposure", "FLAG", true, "Skill:FlameWallPlayer") } }) do
					changeSkill("FlameWallPlayer", { mods = change })
					common.configure({ }, function(_, enemyModList)
						enemyModList:NewMod(element .. "Exposure", "BASE", 20, source)
						enemyModList:NewMod(element .. "Exposure", "BASE", 24, "Other")
					end)
					common.restore()
				end
			end
		end
	end)

	it("exposure of one skill only", function()
		paste("Flame Wall 20/0  1")
		useSpell()
		common.configure({ }, function(modList, enemyModList)
			modList:NewMod("FireExposureChance", "BASE", 10, "Case", { type = "SkillName", skillName = "Flame Wall" })
			modList:NewMod("FireExposureEffect", "INC", 30, "Skill:Other")
			enemyModList:NewMod("FireExposure", "BASE", 20, "Config")
		end)
	end)
	it("exports without fortification", function()
		useMinion()
		build.partyTab.enableExportBuffs = true
		tryMods({ { { "ExtraAura", "LIST", { mod = modLib.createMod("Damage", "INC", 20, "Case") } } } })
	end)
	it("life of allies", function()
		local fromSpectres, fromCompanions = { "TakenFromSpectresBeforeYou", "BASE", 10 }, { "TakenFromCompanionBeforeYou", "BASE", 10 }
		local lists = { { fromSpectres }, { fromCompanions }, { { "TakenFromCompanionBeforeYouFromDeflected", "BASE", 10 } }, { fromSpectres, fromCompanions, forMinion("Life", "INC", 40) }, { fromSpectres, fromCompanions, { "MinionModifier", "LIST", { mod = modLib.createMod("Life", "INC", 40, "Case") }, { type = "SkillName", skillNameList = { "Companion: {0}", "Spectre: {0}", "Spectre: Lightless Abomination", "Companion: Lightless Abomination" } } } }, { fromSpectres, { "TotalSpectreLife", "OVERRIDE", 900 } }, { fromCompanions, { "TotalCompanionLife", "OVERRIDE", 900 } }, { fromSpectres, fromCompanions, forMinion("Keystone", "LIST", "Eldritch Battery") }, { fromSpectres, fromCompanions, { "ExtraAura", "LIST", { mod = modLib.createMod("Life", "INC", 30, "Case") } } } }
		for _, loyal in ipairs({ "", "\nLoyalty 1/0  1" }) do
			newBuild()
			paste("Spectre: Lightless Abomination 20/0  1")
			paste("Companion: Lightless Abomination 20/0  1" .. loyal)
			paste("Companion: Lightless Abomination 5/0  1")
			useSpell()
			tryMods(lists)
			tryMods({ { } })
			for groupIndex, group in ipairs(build.skillsTab.socketGroupList) do
				if group.gemList[1].nameSpec:match("^Companion") or group.gemList[1].nameSpec:match("^Spectre") then
					build.mainSocketGroup, build.calcsTab.input.skill_number = groupIndex, groupIndex
					tryMods({ lists[1], lists[2], lists[4] })
				end
			end
		end
		changeSkill("FlameWallPlayer", { mods = { modLib.createMod("MinionModifier", "LIST", { mod = modLib.createMod("Life", "INC", 40, "Case") }, effect("Buff")) } })
		paste("Flame Wall 20/0  1")
		tryMods({ lists[4] })
		changeSkill("SummonBeastPlayer", { types = { "MinionsAreUndamagable" } })
		tryMods({ lists[4] })
	end)

	it("exports for party members", function()
		for _, use in ipairs(users) do
			newBuild()
			paste("skillId:PurityOfFirePlayer Purity of Fire 20/0  1")
			paste("Despair 20/0  1")
			use()
			build.partyTab.enableExportBuffs = true
			local lists = { { }, { flag("PartyMemberMaximumEnduranceChargesEqualToYours") }, { flag("Condition:Party:Chilled", true), flag("Condition:Chilled", true) } }
			for _, damageType in ipairs({ "Physical", "Lightning", "Cold", "Fire", "Chaos" }) do
				table.insert(lists, { flag("Enemy" .. damageType .. "ResistEqualToYours") })
			end
			local sources = { }
			for _, source in ipairs({ "EnemyConfig", "Base", "Delirious", "Party - Other", "Tree:1" }) do
				table.insert(sources, { source, "FireResist", -7 })
			end
			for _, name in ipairs({ "ColdResistMax", "TotemFireResist", "DamageTaken", "ActionSpeed", "SelfCritChance", "Multiplier:Things", "Multiplier:ThingsMax", "Multiplier:ImpaleStacks", "Armour" }) do
				table.insert(sources, { "Tree:2", name, 5 })
				table.insert(sources, { "Tree:3", name, 6 })
			end
			tryMods(lists)
			common.configure({ }, function(_, enemyModList)
				for _, entry in ipairs(sources) do
					enemyModList:NewMod(entry[2], "INC", entry[3], entry[1])
				end
				enemyModList:NewMod("DamageTaken", "INC", 0, "Tree:4")
				enemyModList:NewMod("FireDamageTaken", "INC", 3, "Tree:4", { type = "Condition", var = "Chilled" })
				enemyModList:NewMod("ColdDamageTaken", "INC", 3, "Tree:4", { type = "Condition", var = "Combat2" })
				enemyModList:NewMod("LightningDamageTaken", "INC", 3, "Tree:4", { type = "Condition", varList = { "Chilled", "Other" } })
				enemyModList:NewMod("ChaosDamageTaken", "INC", 3, "Tree:4", { type = "Condition", varList = { "Other", "Chilled" } })
				enemyModList:NewMod("PhysicalDamageTaken", "INC", 3, "Tree:4", { type = "Multiplier", var = "Things" })
				enemyModList:NewMod("ElementalDamageTaken", "INC", 3, "Tree:4", { type = "Multiplier", var = "Nothing" })
				enemyModList:NewMod("DamageTakenOverTime", "INC", 3, "Tree:4", { type = "StatThreshold", stat = "Life", threshold = 1 })
				enemyModList:NewMod("Condition:Chilled", "FLAG", true, "Tree:4")
			end)
			build.partyTab.enableExportBuffs = false
			tryMods({ { } })
		end
	end)
	it("level and quality of a gem", function()
		useSpell()
		local lists = { { } }
		for _, name in ipairs({ "Level", "Quality" }) do
			for _, kind in ipairs({ "", "Global", "Support", "Corruption" }) do
				for _, value in ipairs({ 3, -2, -90 }) do
					table.insert(lists, { { "Gem" .. kind .. name, "BASE", value } })
				end
			end
		end
		for _, name in ipairs({ "GemLevel", "GemGlobalLevel", "GemSupportQuality" }) do
			table.insert(lists, { { name, "BASE", 4, { type = "SkillName", skillName = "Spark" } } })
		end
		tryMods(lists)
		changeSkill("SparkPlayer", { data = { inheritsGemLevel = true } })
		tryMods(lists)
		common.restore()
		newBuild()
		tryMods({ { } })
	end)
	it("warnings", function()
		for _ = 1, 3 do
			paste("Spark 20/0  1\nMultishot I 1/0  1")
		end
		select("SparkPlayer")
		tryMods({ { }, { { "SkillSlots", "BASE", -90 } }, { { "MaxLineageCount", "BASE", -1 } } })
		for _, info in pairs(GlobalGemAssignments) do
			if type(info) == "table" and info.support then
				info.lineage = true
			end
		end
		tryMods({ { }, { { "MaxLineageCount", "BASE", 5 } }, { { "MaxLineageCount", "BASE", 2 } } })
	end)
end)
