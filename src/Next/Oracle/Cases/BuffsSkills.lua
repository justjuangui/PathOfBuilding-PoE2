-- Path of Building
--
-- Module: Oracle Buffs Skills Cases
-- Buffs, warcries, auras, debuffs and curses of skills and minions. In the format of a spec, run with
-- --specs=Next/Oracle/Cases/BuffsSkills.lua. The engines are what is compared.
--
describe("Buffs of skills", function()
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
	-- A modifier in a buff. tag: other fields of the tag that makes it one
	local function buff(effectType, name, modType, value, tag)
		local effect = { type = "GlobalEffect", effectType = effectType }
		for key, field in pairs(tag or { }) do
			effect[key] = field
		end
		return modLib.createMod(name, modType, value, effect)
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
	local users = { spell = useSpell, minion = useMinion, totem = useTotem }
	local function forMinion(name, modType, value)
		return { "MinionModifier", "LIST", { mod = modLib.createMod(name, modType, value, "Case") } }
	end
	-- One case for each main skill, so that they can be divided over several runs
	local only
	local function itForAll(label, func)
		for name in pairsSortByKey(users) do
			it(label .. ", with a " .. name, function()
				only = name
				func()
				only = nil
			end)
		end
	end
	-- Calculates with a changed Flame Wall next to the main skill
	local function tryFlameWall(change, lists, always, user)
		for name, use in pairsSortByKey(users) do
			if (user or only or name) == name then
				newBuild()
				changeSkill("FlameWallPlayer", change)
				paste("Flame Wall 20/0  1")
				use()
				build.partyTab.enableExportBuffs = true
				tryMods(lists, { }, always)
				build.partyTab.enableExportBuffs = false
				common.restore()
			end
		end
	end

	-- What can change the effect of anything that a skill applies
	local effects = { { } }
	for _, name in ipairs({ "BuffEffect", "BuffEffectOnSelf", "BuffEffectOnPlayer", "AuraEffect", "AuraEffectOnSelf", "AuraBuffEffect", "SkillAuraEffectOnSelf", "DebuffEffect", "CurseEffect", "Magnitude", "FlameWallEffect", "FlameWallMagnitude" }) do
		table.insert(effects, { { name, "INC", 30 }, { name, "MORE", 20 } })
	end
	for _, name in ipairs({ "BuffEffectOnSelf", "AuraEffectOnSelf", "HiddenMonster", "CanReceiveRemnantBuffs" }) do
		table.insert(effects, { name:match("Effect") and forMinion(name, "INC", 30) or forMinion(name, "FLAG", true), name:match("Effect") and forMinion(name, "MORE", 20) or nil })
	end
	-- The same, but only for one skill
	local forSkill = { }
	for _, name in ipairs({ "BuffEffect", "AuraEffect", "AuraBuffEffect", "DebuffEffect", "CurseEffect", "Magnitude" }) do
		table.insert(forSkill, { name, "INC", 40, { type = "SkillName", skillNameList = { "Flame Wall", "Despair", "Seismic Cry" } } })
	end
	table.insert(effects, forSkill)
	table.insert(effects, { { "CurseEffectOnSelf", "INC", 30, enemy = true }, { "CurseEffectOnSelf", "MORE", 20, enemy = true } })
	local mods = { buff("Buff", "Damage", "INC", 20), buff("Buff", "Life", "BASE", 31), buff("Buff", "Armour", "BASE", 100) }

	itForAll("buffs", function()
		tryFlameWall({ mods = mods }, effects)
		tryFlameWall({ mods = mods }, { { flag("BuffAppliesToAllies") }, { flag("BuffAppliesToPartyMembers") }, { flag("BuffAppliesToAllies"), forMinion("HiddenMonster", "FLAG", true) }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByFlameWall" } } }, { { "Damage", "INC", 9, { type = "Multiplier", var = "BuffOnSelf" } } } })
	end)
	itForAll("buffs for others", function()
		for _, data in ipairs({ { buffMinions = true }, { buffNotPlayer = true, buffMinions = true }, { buffNotPlayer = true }, { buffAllies = true }, { allowTotemBuff = true } }) do
			tryFlameWall({ mods = mods, data = data }, { effects[1], effects[2], effects[3], effects[4], effects[12], effects[14], effects[16] })
		end
	end)
	itForAll("buffs with modifiers of a support", function()
		for _, tag in ipairs({ { }, { applyNotPlayer = true, applyMinions = true }, { allowTotemBuff = true } }) do
			local mod = buff("Buff", "Damage", "INC", 20, tag)
			mod.source = "Skill:Other"
			tryFlameWall({ mods = { mod } }, { effects[1], effects[2], effects[3], effects[4], effects[10], effects[11], effects[14] })
		end
	end)
	it("buffs with conditions of the skill", function()
		local cond = { flag("Condition:Special"), { "Condition:Special2", "FLAG", true, { type = "SkillName", skillName = "Flame Wall" } } }
		for _, name in ipairs({ "Special", "Special2" }) do
			tryFlameWall({ mods = { buff("Buff", "Damage", "INC", 20, { effectCond = name }) } }, { { }, cond }, nil, "spell")
		end
	end)
	it("warcries and auras with modifiers for one skill", function()
		for _, kind in ipairs({ { "SeismicCryPlayer", "Seismic Cry", "Warcry" }, { "FlameWallPlayer", "Flame Wall", "Aura" } }) do
			for _, use in ipairs({ useSpell, useMinion }) do
				newBuild()
				changeSkill(kind[1], { mods = { buff(kind[3], "Damage", "INC", 220), buff(kind[3], "Life", "BASE", 311) } })
				paste(kind[2] .. " 20/0  1")
				use()
				build.partyTab.enableExportBuffs = true
				local only = { type = "SkillName", skillName = kind[2] }
				tryMods({
					forSkill, { { "BuffEffectOnPlayer", "INC", 45 } }, { { "Duration", "INC", 90, only } }, { { "CooldownRecovery", "INC", 90, only } }, { { "BuffEffectOnPlayer", "INC", 45, only } },
					{ { "ExtraAuraDebuffEffect", "LIST", { mod = modLib.createMod("DamageTaken", "INC", 13, "Case") }, only } }, { { "ExtraAuraEffect", "LIST", { mod = modLib.createMod("Damage", "INC", 13, "Case") }, only } },
				}, { }, { flag("Condition:WarcryMaxHit") })
				tryMods({ { }, forSkill, { { "Duration", "INC", 90, only } }, { { "CooldownRecovery", "INC", 90, only } } })
				common.restore()
			end
		end
	end)
	it("buffs with conditions", function()
		for _, tag in ipairs({ { effectCond = "Combat" }, { effectCond = "NotThere" }, { effectEnemyCond = "Chilled" } }) do
			tryFlameWall({ mods = { buff("Buff", "Damage", "INC", 20, tag) } }, { { }, { flag("Condition:Chilled", true) } }, nil, "spell")
		end
	end)
	itForAll("buffs from remnants", function()
		local change = { types = { "GeneratesRemnants" }, mods = { buff("Buff", "Damage", "INC", 20, { remnant = true }), modLib.createMod("RemnantsAffectAllies", "FLAG", true) } }
		tryFlameWall(change, { effects[1], effects[2], effects[12], effects[14], effects[16], effects[17], { forMinion("HiddenMonster", "FLAG", true), forMinion("CanReceiveRemnantBuffs", "FLAG", true) }, { { "BreachFlameChaosGain", "BASE", 5 }, { "Multiplier:PurpleFlamesCount", "BASE", 3 } } })
		change.mods[2] = nil
		tryFlameWall(change, { effects[1], { { "BreachFlameChaosGain", "BASE", 5 }, { "Multiplier:PurpleFlamesCount", "BASE", 3 } } })
		newBuild()
		change.mods[2] = modLib.createMod("RemnantsAffectAllies", "FLAG", true)
		changeSkill("FlameWallPlayer", change)
		paste("Flame Wall 20/0  1")
		paste("Flame Wall 4/0  1")
		useSpell()
		build.partyTab.enableExportBuffs = true
		common.calculate()
	end)
	it("the same buff twice", function()
		changeSkill("FlameWallPlayer", { mods = { buff("Buff", "Damage", "INC", 20), buff("Buff", "Keystone", "LIST", "Iron Reflexes"), buff("Buff", "CannotBeFrozen", "FLAG", true) } })
		paste("Flame Wall 20/0  1")
		changeSkill("FrostWallPlayer", { mods = { buff("Buff", "Damage", "INC", 35, { effectName = "Flame Wall" }), buff("Buff", "Keystone", "LIST", "Iron Reflexes", { effectName = "Flame Wall" }), buff("Buff", "CannotBeFrozen", "FLAG", true, { effectName = "Flame Wall" }) } })
		paste("Frost Wall 20/0  1")
		useSpell()
	end)
	it("skills without buffs", function()
		changeSkill("FlameWallPlayer", { mods = mods })
		paste("Flame Wall 20/0  1")
		useSpell()
		for _, mode in ipairs({ "UNBUFFED", "BUFFED", "COMBAT", "EFFECTIVE" }) do
			build.calcsTab.input.misc_buffMode = mode
			tryMods({ { } })
		end
	end)

	it("warcries", function()
		local lists = { }
		for index, list in ipairs(effects) do
			lists[index] = index < 13 and index ~= 11 and list or nil
		end
		for _, list in ipairs({
			{ flag("CannotGainWarcryBuffs") }, { flag("CannotShareWarcryBuffs") }, { flag("Condition:WarcryMaxHit") }, { { "WarcryPower", "BASE", 21 } }, { { "WarcryPower", "BASE", 21 }, { "WarcryPower", "INC", 40 } }, { { "MinimumWarcryPower", "BASE", 35 } }, { { "WarcryPower", "OVERRIDE", 11 } },
			{ { "WarcryPower", "BASE", 21 }, { "SeismicEmpoweredAttacks", "BASE", 2 } }, { { "WarcryPower", "BASE", 21 }, { "ExtraEmpoweredAttacks", "BASE", 1 }, { "ExtraEmpoweredAttacks", "MORE", 100 } }, { { "WarcryPower", "BASE", 100 }, { "WarcryPower", "INC", 43 }, { "WarcryPowerCap", "BASE", 900 }, { "WarcryPowerPer", "BASE", 1 }, { "ExtraEmpoweredAttacks", "BASE", 3 } }, { { "Damage", "INC", 9, { type = "Multiplier", var = "EmpoweringWarcryCount" } }, { "WarcryPower", "BASE", 21 } }, { { "Duration", "INC", 90 }, { "CooldownRecovery", "INC", 50 } },
			{ forMinion("BuffEffectOnSelf", "INC", 30), forMinion("BuffEffectOnSelf", "MORE", 20) }, { forMinion("HiddenMonster", "FLAG", true) }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedBySeismic" } } },
		}) do
			table.insert(lists, list)
		end
		for _, tag in ipairs({ { }, { div = 5 }, { div = 5, limit = 15 }, { div = 5, applyNotPlayer = true } }) do
			for _, use in ipairs(tag.div and not tag.limit and { useMinion } or { useMinion, useTotem }) do
				newBuild()
				changeSkill("SeismicCryPlayer", { mods = { buff("Warcry", "Damage", "INC", 120, tag), buff("Warcry", "Life", "BASE", 311, tag) } })
				paste("Seismic Cry 20/0  1")
				paste("Seismic Cry 6/0  1")
				paste("Infernal Cry 6/0  1")
				use()
				build.partyTab.enableExportBuffs = true
				local some = { }
				for index, list in pairs(lists) do
					if tag.div == nil or index > 12 then
						table.insert(some, list)
					end
				end
				tryMods(some)
				common.restore()
			end
		end
		build.calcsTab.input.misc_buffMode = "UNBUFFED"
		tryMods({ { } })
	end)

	local auraMods = { buff("Aura", "Damage", "INC", 20), buff("Aura", "Armour", "BASE", 101), buff("Aura", "FireResist", "BASE", 11), buff("Aura", "ColdResistMax", "BASE", 2), buff("Aura", "EnergyShield", "BASE", 33.5), buff("Aura", "Evasion", "BASE", 40), buff("Aura", "Keystone", "LIST", "Iron Reflexes") }
	local function extraAura(value, name)
		return { name or "ExtraAuraEffect", "LIST", { mod = modLib.createMod("Damage", "INC", value, "Case") } }
	end
	itForAll("auras", function()
		tryFlameWall({ mods = auraMods }, effects)
		local lists = { { extraAura(5) }, { extraAura(5), extraAura(8), { "ExtraAuraEffect", "LIST", { mod = modLib.createMod("FireResist", "BASE", 3, "Case") } }, { "AuraEffect", "INC", 50 } }, { { "AuraEffect", "INC", -300 } } }
		for _, name in ipairs({ "SelfAurasCannotAffectAllies", "SelfAurasOnlyAffectYou", "SelfAuraSkillsCannotAffectAllies", "AlliesAurasCannotAffectSelf", "AurasAffectEnemies" }) do
			table.insert(lists, { flag(name) })
		end
		table.insert(lists, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByAura" } } })
		tryFlameWall({ mods = auraMods }, lists)
		tryFlameWall({ mods = auraMods, data = { auraCannotAffectSelf = true } }, { { } })
		tryFlameWall({ mods = auraMods, name = "Vaal Flame Wall" }, { { }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByFlameWall" } } } })
		build.calcsTab.input.misc_buffMode = "UNBUFFED"
		tryMods({ { } })
	end)
	itForAll("auras that affect enemies", function()
		local debuff = extraAura(5, "ExtraAuraDebuffEffect")
		local lists = { { debuff }, { debuff, extraAura(8, "ExtraAuraDebuffEffect"), { "ExtraAuraDebuffEffect", "LIST", { mod = modLib.createMod("DamageTaken", "INC", 3, "Case") } } }, { debuff, flag("SelfAurasOnlyAffectYou") }, { debuff, { "AuraEffect", "INC", 40 }, { "DebuffEffect", "INC", 30 } }, { debuff, flag("SelfAurasCannotAffectAllies") } }
		tryFlameWall({ mods = auraMods }, lists)
		local both = { auraMods[1], buff("AuraDebuff", "DamageTaken", "INC", 10), buff("AuraDebuff", "FireResist", "BASE", -12) }
		tryFlameWall({ mods = both }, lists)
		tryFlameWall({ mods = { both[2], both[3] } }, effects)
		tryFlameWall({ mods = { both[2], both[3] } }, lists)
		build.calcsTab.input.misc_buffMode = "BUFFED"
		tryMods({ { debuff } })
	end)
	itForAll("debuffs", function()
		local list = { buff("Debuff", "DamageTaken", "INC", 10), buff("Debuff", "FireResist", "BASE", -12) }
		tryFlameWall({ mods = list }, effects)
		tryFlameWall({ mods = list, data = { stackCount = 3 } }, { { }, { { "DebuffEffect", "INC", 30 } }, { { "Damage", "INC", 9, { type = "Condition", var = "AffectedByFlameWall" } } } }, nil, "spell")
		tryFlameWall({ mods = list, data = { stackCount = 0 } }, { { } }, nil, "spell")
		build.calcsTab.input.misc_buffMode = "BUFFED"
		tryMods({ { { "Multiplier:WallStacks", "BASE", 5 } } })
	end)
	it("debuffs with stacks", function()
		for _, tag in ipairs({ { effectStackVar = "WallStacks" }, { effectStackVar = "WallStacks", effectStackLimit = 2 }, { effectStackVar = "WallStacks", effectStackLimitVar = "WallLimit" } }) do
			tryFlameWall({ mods = { buff("Debuff", "DamageTaken", "INC", 10, tag) } }, { { }, { { "Multiplier:WallStacks", "BASE", 5 } }, { { "Multiplier:WallStacks", "BASE", 5 }, { "Multiplier:WallLimit", "BASE", 4 } } }, nil, "spell")
		end
	end)

	local curseLists = {
		{ }, forSkill, { { "CurseEffect", "INC", 30 }, { "CurseEffect", "MORE", 20 } }, { { "Magnitude", "INC", 30 } }, { { "AuraEffect", "INC", 30 } }, { { "CurseEffectOnSelf", "INC", 30, enemy = true }, { "CurseEffectOnSelf", "MORE", 20, enemy = true } }, { { "EnemyCurseLimit", "BASE", 1 } }, { { "EnemyMarkLimit", "BASE", 1 } }, { { "EnemyCurseLimit", "BASE", 3 } }, { { "EnemyCurseLimit", "BASE", -1 } },
		{ flag("Hexproof", true) }, { flag("Hexproof", true), flag("CursesIgnoreHexproof") }, { flag("CursesIgnoreCurseLimit") }, { flag("CursesIgnoreCurseLimit"), { "EnemyCurseLimit", "BASE", 1 } }, { flag("SelfAurasOnlyAffectYou") }, { flag("SocketedCursesAdditionalLimit"), { "SocketedCursesHexLimitValue", "BASE", 1 } }, { flag("SocketedCursesAdditionalLimit"), { "SocketedCursesHexLimitValue", "BASE", 2 } }, { flag("SocketedCursesAdditionalLimit") },
		{ flag("SocketedCursesAdditionalLimit"), { "SocketedCursesHexLimitValue", "BASE", 3 }, flag("CursesIgnoreCurseLimit") }, { flag("CurseLimitIsMaximumPowerCharges") }, { flag("CurseLimitIsMaximumPowerCharges"), { "PowerChargesMax", "BASE", 1 } }, { { "Damage", "INC", 9, { type = "Multiplier", var = "CurseOnEnemy" } }, { "EnemyCurseLimit", "BASE", 2 } }, { { "Damage", "INC", 9, { type = "Condition", var = "SelfCastDespair" } } },
		{ { "Damage", "INC", 9, { type = "ActorCondition", actor = "enemy", var = "Marked" } } }, { { "Damage", "INC", 9, { type = "ActorCondition", actor = "enemy", var = "Cursed" } } },
	}
	local curses = { "Despair 20/0  1", "Enfeeble 20/0  1", "Temporal Chains 20/0  1", "Elemental Weakness 20/0  1", "Despair 3/0  1", "Sniper's Mark 20/0  1", "Freezing Mark 20/0  1" }
	it("an aura and a debuff with the same name", function()
		local both = { buff("AuraDebuff", "DamageTaken", "INC", 10), auraMods[1] }
		for _, list in ipairs({ both, { both[2], both[1] } }) do
			tryFlameWall({ mods = list }, { { } }, nil, "minion")
		end
	end)
	it("curses", function()
		for shift = 0, 2 do
			newBuild()
			for index = 1, #curses do
				paste(curses[(index + shift * 2) % #curses + 1])
			end
			useSpell()
			build.partyTab.enableExportBuffs = true
			tryMods(curseLists)
		end
		build.calcsTab.input.misc_buffMode = "BUFFED"
		tryMods({ { } })
	end)
	it("curses of auras and rings", function()
		paste("Blasphemy 20/0  1\nEnfeeble 20/0  1")
		paste("Despair 20/0  1")
		paste("Enfeeble 9/0  1")
		useSpell()
		build.partyTab.enableExportBuffs = true
		tryMods(curseLists)
		for _, setting in ipairs({ { source = "Item:1:Ring", slot = "Ring 2" }, { source = "Item:1:Ring", slot = "Ring 3" }, { source = "Item:1:Hat", slot = "Helmet" }, { slot = "Gloves" }, { slot = "Ring 2" }, { slot = "Weapon 1 Swap" } }) do
			for index, group in ipairs(build.skillsTab.socketGroupList) do
				if group.gemList[1].nameSpec == "Enfeeble" then
					group.source, group.slot = setting.source, setting.slot
				end
			end
			tryMods({ curseLists[1], curseLists[7] })
		end
	end)
	it("the same curse twice, over the limit", function()
		for _, order in ipairs({ { 3, 20 }, { 20, 3 } }) do
			for _, data in ipairs({ { ignoreCurseLimit = true }, { } }) do
				newBuild()
				changeSkill("DespairPlayer", { data = data })
				-- The second gem in a group has a higher priority
				paste("Despair " .. order[1] .. "/0  1")
				paste("Enfeeble 1/0  1\nDespair " .. order[2] .. "/0  1")
				paste("Despair 11/0  1")
				useSpell()
				tryMods({ { }, { flag("SocketedCursesAdditionalLimit"), { "SocketedCursesHexLimitValue", "BASE", 5 } }, { flag("SocketedCursesAdditionalLimit"), { "SocketedCursesHexLimitValue", "BASE", 1 } } })
				common.restore()
			end
		end
	end)
	it("curses from items", function()
		local texts = { ["Ring 1"] = "Iron Ring\nGrants Skill: Level %d ", ["Ring 2"] = "Iron Ring\nGrants Skill: Level %d ", Helmet = "Twig Circlet\nGrants Skill: Level %d ", Gloves = "Torn Gloves\nGrants Skill: Level %d " }
		for _, slots in ipairs({ { "Ring 1", "Ring 2" }, { "Ring 2", "Ring 1" }, { "Helmet", "Ring 1" }, { "Ring 2", "Helmet" }, { "Gloves", "Helmet" } }) do
			newBuild()
			paste("Temporal Chains 20/0  1")
			equip(texts[slots[1]]:format(8) .. "Despair", slots[1])
			equip(texts[slots[2]]:format(12) .. (slots[1] == "Gloves" and "Despair" or "Enfeeble"), slots[2])
			useSpell()
			tryMods({ curseLists[1], curseLists[7] })
		end
	end)
	it("curses later in a group", function()
		paste("Despair 20/0  1\nEnfeeble 20/0  1\nTemporal Chains 20/0  1")
		paste("Spark 20/0  1\nMultishot I 1/0  1\nDespair 1/0  1\nEnfeeble 1/0  1")
		select("SparkPlayer")
		tryMods({ { }, curseLists[7] })
	end)
	it("curses with data of their own", function()
		for _, change in ipairs({ { data = { ignoreCurseLimit = true } }, { data = { ignoreHexproof = true } }, { types = { "Triggered" } } }) do
			newBuild()
			changeSkill("DespairPlayer", change)
			paste("Enfeeble 20/0  1")
			paste("Despair 20/0  1")
			useSpell()
			tryMods(curseLists)
			common.restore()
		end
	end)
	it("curses that aren't skills", function()
		useMinion()
		local function curse(id, extra)
			local value = { skillId = id, level = 12 }
			for key, field in pairs(extra or { }) do
				value[key] = field
			end
			return { "ExtraCurse", "LIST", value }
		end
		local onYou = curse("DespairPlayer", { applyToPlayer = true })
		tryMods({
			{ curse("DespairPlayer") }, { curse("DespairPlayer"), curse("EnfeeblePlayer"), { "EnemyCurseLimit", "BASE", 1 } }, { curse("NotThere") }, { curse("DespairPlayer"), flag("Hexproof", true) }, { curse("DespairPlayer"), flag("Hexproof", true), flag("CursesIgnoreHexproof") }, { curse("DespairPlayer"), { "CurseEffectOnSelf", "INC", 30, enemy = true }, { "CurseEffectOnSelf", "MORE", 20, enemy = true } },
			{ onYou }, { onYou, curse("EnfeeblePlayer", { applyToPlayer = true }), { "Damage", "INC", 9, { type = "Multiplier", var = "CurseOnSelf" } } }, { onYou, { "AvoidCurse", "BASE", 100 } }, { onYou, { "AvoidCurse", "BASE", 99 } }, { onYou, { "CurseEffectOnSelf", "INC", 30 }, { "CurseEffectOnSelf", "MORE", 20 } }, { onYou, { "CurseEffectOnSelf", "INC", -200 } }, { onYou, { "CurseEffectOnSelf", "INC", 30, { type = "SkillName", skillName = "Despair" } } },
			{ { "MinionModifier", "LIST", { mod = modLib.createMod("ExtraCurse", "LIST", { skillId = "DespairPlayer", level = 5 }, "Case") } }, curse("EnfeeblePlayer"), { "EnemyCurseLimit", "BASE", 1 } },
			{ { "MinionModifier", "LIST", { mod = modLib.createMod("ExtraCurse", "LIST", { skillId = "DespairPlayer", level = 5, applyToPlayer = true }, "Case") } } },
		})
	end)

	it("withered, critical weakness and parry", function()
		local wither = flag("Condition:CanWither")
		local lists = { { wither }, { wither, { "WitherEffect", "INC", 57 } }, { wither, flag("WitheredAddsChaosHitDamageTaken") }, { forMinion("Condition:CanWither", "FLAG", true) }, { flag("ApplyCriticalWeakness") }, { flag("CanParry") } }
		for _, use in ipairs({ useSpell, useMinion }) do
			newBuild()
			use()
			tryMods(lists)
		end
		newBuild()
		paste("Withering Presence 20/0  1")
		useMinion()
		tryMods(lists)
	end)
	it("combustion", function()
		local ignited = flag("Condition:Ignited", true)
		paste("Fireball 20/0  1\nCombustion 1/0  1")
		-- After another skill, since only the first one counts
		paste("Flame Wall 20/0  1\nCombustion 1/0  1")
		for _, id in ipairs({ "FireballPlayer", "FlameWallPlayer" }) do
			select(id)
			tryMods({ { }, { ignited }, { ignited, flag("CannotIgnite") }, { ignited, { "CombustionFireResist", "BASE", -5 } }, { ignited, { "CombustionFireResist", "BASE", -7, { type = "SkillName", skillNameList = { "Fireball", "Flame Wall" } } } }, { ignited, { "CannotIgnite", "FLAG", true, { type = "SkillName", skillNameList = { "Fireball", "Flame Wall" } } } } })
		end
	end)

	local function tryMinionSkill(mods, data, lists, config)
		for _, others in ipairs({ false, true }) do
			newBuild()
			paste("Skeletal Sniper 20/0  1")
			select("SummonSkeletalSnipersPlayer")
			local id = data and build.calcsTab.mainEnv.minion.mainSkill.activeEffect.grantedEffect.id
			local settings = { enable = true }
			for key, value in pairs(data) do
				settings[key] = value
			end
			changeSkill(id, { mods = mods, data = settings })
			if others then
				useSpell()
			end
			build.partyTab.enableExportBuffs = true
			tryMods(lists, config)
			common.restore()
		end
	end
	-- Only for the skill that is used
	local function forMinionSkill(name)
		return { "MinionModifier", "LIST", { mod = modLib.createMod(name, "INC", 40, "Case", { type = "SkillType", skillType = SkillType.Attack }) } }
	end
	local minionSkillOnly = { forMinionSkill("BuffEffect"), forMinionSkill("CurseEffect"), forMinionSkill("DebuffEffect"), forMinionSkill("Magnitude") }
	it("buffs of minions", function()
		for _, data in ipairs({ { }, { buffAllies = true }, { buffMinions = true }, { enable = false } }) do
			tryMinionSkill(mods, data, data.enable == nil and { effects[1], effects[2], effects[3], effects[4], effects[11], effects[14], effects[16], minionSkillOnly, { forMinion("BuffEffect", "INC", 40), forMinion("BuffEffectOnPlayer", "INC", 25), forMinion("Magnitude", "INC", 15) }, { { "BuffEffectOnSelf", "INC", -60 } }, { flag("Condition:Chilled"), { "Damage", "INC", 9, { type = "Condition", var = "AffectedByBasicAttack" } } } } or { { } })
		end
		local other = buff("Buff", "Damage", "INC", 20, { applyMinions = true })
		other.source = "Skill:Other"
		tryMinionSkill({ other }, { }, { effects[1], { forMinion("BuffEffect", "INC", 40), forMinion("BuffEffectOnSelf", "MORE", 25), forMinion("Magnitude", "INC", 15) } })
	end)
	it("debuffs of minions", function()
		tryMinionSkill({ buff("Debuff", "DamageTaken", "INC", 10) }, { }, { { }, minionSkillOnly, { forMinion("DebuffEffect", "INC", 30), forMinion("DebuffEffect", "MORE", 20) }, { forMinion("HiddenMonster", "FLAG", true) } })
		tryMinionSkill({ buff("Debuff", "DamageTaken", "INC", 10) }, { stackCount = 3 }, { { } })
		tryMinionSkill({ buff("Debuff", "DamageTaken", "INC", 10) }, { stackCount = 0 }, { { } })
		tryMinionSkill({ buff("AuraDebuff", "DamageTaken", "INC", 10) }, { }, { { }, { forMinion("AuraEffect", "INC", 30), forMinion("DebuffEffect", "MORE", 20) }, { forMinion("SelfAurasOnlyAffectYou", "FLAG", true) } })
		-- With the same one from two minions
		changeSkill("FlameWallPlayer", { mods = { buff("AuraDebuff", "DamageTaken", "INC", 6, { effectName = "Both" }) } })
		paste("Flame Wall 20/0  1")
		tryMinionSkill({ buff("AuraDebuff", "DamageTaken", "INC", 10, { effectName = "Both" }) }, { }, { { } })
		newBuild()
		changeSkill("FlameWallPlayer", { mods = { buff("AuraDebuff", "DamageTaken", "INC", 6, { effectName = "Both" }) } })
		paste("Flame Wall 20/0  1")
		useMinion()
		changeSkill(build.calcsTab.mainEnv.minion.mainSkill.activeEffect.grantedEffect.id, { mods = { buff("AuraDebuff", "DamageTaken", "INC", 10, { effectName = "Both" }) } })
		common.calculate()
	end)
	it("debuffs of minions with stacks, or that party members have", function()
		for _, percent in ipairs({ 5, 900 }) do
			newBuild()
			common.setParty({ Aura = { AuraDebuff = { Both = { percent, { { "DamageTaken", "INC", 6, "Party", { type = "GlobalEffect", effectType = "AuraDebuff" } } } } } } })
			useMinion()
			changeSkill(build.calcsTab.mainEnv.minion.mainSkill.activeEffect.grantedEffect.id, { mods = { buff("AuraDebuff", "DamageTaken", "INC", 10, { effectName = "Both" }) } })
			common.calculate()
			common.restore()
		end
		tryMinionSkill({ buff("Debuff", "DamageTaken", "INC", 10, { effectStackVar = "Things" }) }, { stackCount = 2 }, { { }, { forMinion("Multiplier:Things", "BASE", 3) } })
	end)
	it("curses of minions", function()
		local minionCurse = { buff("Curse", "Damage", "MORE", -11) }
		tryMinionSkill(minionCurse, { }, { { }, minionSkillOnly, { forMinion("CurseEffect", "INC", 30), forMinion("CurseEffect", "MORE", 20), forMinion("Magnitude", "INC", 15) }, { { "CurseEffectOnSelf", "INC", 30, enemy = true }, { "CurseEffectOnSelf", "MORE", 20, enemy = true } }, { flag("Hexproof", true) } })
		tryMinionSkill(minionCurse, { enable = false }, { { } })
		newBuild()
		paste("Despair 20/0  1")
		useMinion()
		local id = build.calcsTab.mainEnv.minion.mainSkill.activeEffect.grantedEffect.id
		changeSkill(id, { mods = minionCurse, data = { enable = true }, types = { "Mark" } })
		tryMods({ { }, { { "EnemyCurseLimit", "BASE", 1 } }, { flag("Hexproof", true) } })
	end)
end)
