-- Path of Building
--
-- Module: Calculate Conditions
-- Effects that depend on where you are, which skills you have on, or on your other modifiers.
--
local ipairs = ipairs
local m_floor = math.floor

local modifiers = LoadModule("Next/Calculate/Modifiers")

local steps = { }

-- How many heralds and auras you have on
function steps.auraCounts(env)
	if not env.mode_buffs then
		return
	end
	local modDB, seen = env.modDB, { }
	for _, skill in ipairs(env.player.activeSkillList) do
		local types, name = skill.skillTypes, skill.skillCfg.skillName
		local counts
		if types[SkillType.Herald] and not (seen.Herald and seen.Herald[name]) then
			counts = "Herald"
			modDB.conditions.AffectedByHerald = true
		elseif types[SkillType.Aura] and not types[SkillType.AuraAffectsEnemies] and not skill.skillData.auraCannotAffectSelf and not (seen.AuraAffectingSelf and seen.AuraAffectingSelf[name]) then
			counts = "AuraAffectingSelf"
		end
		if counts then
			seen[counts] = seen[counts] or { }
			seen[counts][name] = true
			modDB.multipliers[counts] = (modDB.multipliers[counts] or 0) + 1
		end
	end
end

local function getConsecratedEffect(modDB)
	return 1 + modDB:Sum("INC", nil, "ConsecratedGroundEffect") / 100
end

function steps.consecratedGround(env)
	local modDB = env.modDB
	if modDB:Flag(nil, "Condition:OnConsecratedGround") then
		local effect = getConsecratedEffect(modDB)
		modDB:NewMod("LifeRegenPercent", "BASE", 5 * effect, "Consecrated Ground")
		modDB:NewMod("CurseEffectOnSelf", "INC", -50 * effect, "Consecrated Ground")
	end
end

function steps.enemyConsecratedGround(env)
	local enemyDB = env.enemyDB
	if enemyDB:Flag(nil, "Condition:OnConsecratedGround") then
		enemyDB:NewMod("DamageTaken", "INC", enemyDB:Sum("INC", nil, "DamageTakenConsecratedGround") * getConsecratedEffect(env.modDB), "Consecrated Ground")
	end
end

-- Mana that increases something else as well
function steps.manaTransfers(env)
	local modDB = env.modDB
	if modDB:Flag(nil, "ManaAppliesToShockEffect") then
		local multiplier = (modDB:Max(nil, "ImprovedManaAppliesToShockEffect") or 100) / 100
		for _, entry in ipairs(modDB:Tabulate("INC", nil, "Mana")) do
			local mod = entry.mod
			modDB:NewMod("EnemyShockMagnitude", "INC", m_floor(mod.value * multiplier), mod.source, mod.flags, mod.keywordFlags, unpack(calcLib.getConvertedModTags(mod, multiplier)))
		end
	end
	-- Furious Wellspring
	if modDB:Flag(nil, "ManaRegenAppliesToRageRegen") then
		for _, entry in ipairs(modDB:Tabulate("INC", nil, "ManaRegen")) do
			local mod = entry.mod
			modDB:NewMod("RageRegen", "INC", mod.value, mod.source, mod.flags, mod.keywordFlags, unpack(mod))
		end
	end
end

-- Modifiers that enemies or your skills give to your minion
function steps.minionModifiers(env)
	local minion = env.minion
	if minion.hostile then
		for _, value in ipairs(env.modDB:Tabulate(nil, nil, "EnemyModifier")) do
			local mod = value.value and value.value.mod
			if mod then
				minion.modDB:AddMod(modLib.setSource(copyTable(mod, true), mod.source or value.mod.source))
			end
		end
		return
	end
	modifiers.addToMinion(env.player.mainSkill.skillModList, env.player.mainSkill.skillCfg, minion)
	modifiers.addMinionKeystones(env, minion)
end

return steps
