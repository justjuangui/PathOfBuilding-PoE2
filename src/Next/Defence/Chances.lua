-- Path of Building
--
-- Module: Defence Chances
-- Block, evade, deflect, suppress and dodge.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local m_floor = math.floor
local s_format = string.format

local rules = LoadModule("Next/Defence/Data")

local steps = { }

-- Lucky rolls twice and keeps the best, unlucky keeps the worst. The configuration can add more unlucky rolls.
local function applyLuck(env, modDB, name, chance)
	local luck = 1
	if env.mode_effective then
		luck = luck * (modDB:Flag(nil, name .. "IsLucky") and 2 or 1) / (modDB:Flag(nil, name .. "IsUnlucky") and 2 or 1)
	end
	luck = luck / (env.configInput.EHPUnluckyWorstOf or 1)
	while luck ~= 1 do
		if luck > 1 then
			luck = luck / 2
			chance = (1 - (1 - chance / 100) ^ 2) * 100
		else
			luck = luck * 2
			chance = chance / 100 * chance
		end
	end
	return chance
end

local function setMaximumBlock(actor)
	local modDB, output = actor.modDB, actor.output
	local override = modDB:Override(nil, "BlockChanceMax")
	if modDB:Flag(nil, "MaxBlockChanceModsApplyMaxResist") then
		output.BlockChanceMax = override or modDB:Sum("BASE", nil, "BaseBlockChanceMax")
	else
		output.BlockChanceMax = m_min(override or (modDB:Sum("BASE", nil, "BaseBlockChanceMax") + modDB:Sum("BASE", nil, "BlockChanceMax")), data.misc.BlockChanceCap)
	end
	if modDB:Flag(nil, "MaximumBlockAttackChanceIsEqualToParent") then
		output.BlockChanceMax = actor.parent.output.BlockChanceMax
	elseif modDB:Flag(nil, "MaximumBlockAttackChanceIsEqualToPartyMember") then
		output.BlockChanceMax = actor.partyMembers.output.BlockChanceMax
	end
	if modDB:Flag(nil, "SpellBlockChanceMaxIsBlockChanceMax") then
		output.SpellBlockChanceMax = output.BlockChanceMax
	else
		output.SpellBlockChanceMax = m_min(override or (modDB:Sum("BASE", nil, "BaseSpellBlockChanceMax") + modDB:Sum("BASE", nil, "SpellBlockChanceMax") + modDB:Sum("BASE", nil, "BlockChanceMax")), data.misc.BlockChanceCap)
	end
end

local function setAttackBlock(actor)
	local modDB, output = actor.modDB, actor.output
	local base = 0
	for _, slot in ipairs({ "Weapon 2", "Weapon 3" }) do
		local item = actor.itemList[slot]
		base = base + (item and item.armourData and item.armourData.BlockChance or 0)
	end
	output.ShieldBlockChance = base
	base = modDB:Override(nil, "ReplaceShieldBlock") or base
	output.BlockChanceOverCap = 0
	if modDB:Flag(nil, "BlockAttackChanceIsEqualToParent") then
		output.BlockChance = m_min(actor.parent.output.BlockChance, output.BlockChanceMax)
	elseif modDB:Flag(nil, "BlockAttackChanceIsEqualToPartyMember") then
		output.BlockChance = m_min(actor.partyMembers.output.BlockChance, output.BlockChanceMax)
	elseif modDB:Flag(nil, "MaxBlockIfNotBlockedRecently") then
		output.BlockChance = output.BlockChanceMax
	else
		local total = round((base + modDB:Sum("BASE", nil, "BlockChance")) * (1 + modDB:Sum("INC", nil, "BlockChance") / 100) * modDB:More(nil, "BlockChance"))
		output.BlockChance = m_min(total, output.BlockChanceMax)
		output.BlockChanceOverCap = m_max(0, total - output.BlockChanceMax)
	end
	output.ProjectileBlockChance = m_min(output.BlockChance + modDB:Sum("BASE", nil, "ProjectileBlockChance") * calcLib.mod(modDB, nil, "BlockChance"), output.BlockChanceMax)
	return base
end

local function setSpellBlock(actor)
	local modDB, output = actor.modDB, actor.output
	output.SpellBlockChanceOverCap = 0
	if modDB:Flag(nil, "MaxSpellBlockIfNotBlockedRecently") then
		output.SpellBlockChance = output.SpellBlockChanceMax
		output.SpellProjectileBlockChance = output.SpellBlockChanceMax
	elseif modDB:Flag(nil, "SpellBlockChanceIsBlockChance") then
		output.SpellBlockChance = output.BlockChance
		output.SpellProjectileBlockChance = output.ProjectileBlockChance
		output.SpellBlockChanceOverCap = output.BlockChanceOverCap
	else
		local total = round(output.BlockChance + modDB:Sum("BASE", nil, "SpellBlockChance") * (1 + modDB:Sum("INC", nil, "BlockChance") / 100) * modDB:More(nil, "BlockChance"))
		output.SpellBlockChance = m_min(total, output.SpellBlockChanceMax)
		output.SpellBlockChanceOverCap = m_max(0, total - output.SpellBlockChanceMax)
		local projectile = m_min(output.SpellBlockChance + modDB:Sum("BASE", nil, "ProjectileSpellBlockChance") * calcLib.mod(modDB, nil, "SpellBlockChance"), output.SpellBlockChanceMax)
		output.SpellProjectileBlockChance = m_max(projectile, output.ProjectileBlockChance, 0)
	end
end

function steps.block(env, actor)
	local modDB, enemyDB, output, breakdown = actor.modDB, actor.enemy.modDB, actor.output, actor.breakdown
	setMaximumBlock(actor)
	local base = setAttackBlock(actor)
	setSpellBlock(actor)
	if breakdown then
		breakdown.BlockChance = {
			"Base: " .. base .. "%",
			"Max: " .. output.BlockChanceMax .. "%",
			"Total: " .. output.BlockChance + output.BlockChanceOverCap .. "%",
		}
		breakdown.SpellBlockChance = {
			"Max: " .. output.SpellBlockChanceMax .. "%",
			"Total: " .. output.SpellBlockChance + output.SpellBlockChanceOverCap .. "%",
		}
	end
	if modDB:Flag(nil, "CannotBlockAttacks") or enemyDB:Flag(nil, "CannotBeBlocked") then
		output.BlockChance = 0
		output.ProjectileBlockChance = 0
	end
	if modDB:Flag(nil, "CannotBlockSpells") or enemyDB:Flag(nil, "CannotBeBlocked") then
		output.SpellBlockChance = 0
		output.SpellProjectileBlockChance = 0
	end

	for _, blockType in ipairs(rules.blockTypes) do
		local chance = output[blockType]
		if env.mode_effective then
			chance = m_max(chance - enemyDB:Sum("BASE", nil, "reduceEnemyBlock"), 0)
		end
		output["Effective" .. blockType] = applyLuck(env, modDB, blockType, chance)
	end
	output.EffectiveAverageBlockChance = (output.EffectiveBlockChance + output.EffectiveProjectileBlockChance + output.EffectiveSpellBlockChance + output.EffectiveSpellProjectileBlockChance) / 4
	output.BlockEffect = 100 - modDB:Sum("BASE", nil, "BlockEffect")
	if output.BlockEffect ~= 0 then
		output.ShowBlockEffect = true
		output.DamageTakenOnBlock = 100 - output.BlockEffect
	end
end

local function getEnemyAccuracy(actor)
	local modDB = actor.modDB
	local accuracy = round(calcLib.val(actor.enemy.modDB, "Accuracy"))
	if modDB:Flag(nil, "EnemyAccuracyDistancePenalty") then
		local distance = m_max(m_min(modDB:Sum("BASE", nil, "Multiplier:enemyDistance"), 120), 20)
		accuracy = m_floor(accuracy * (1 - ((distance - 20) / 100) * (1 - 0.1)))
	end
	return accuracy
end

local function describeEnemy(env, enemyAccuracy)
	return s_format("Enemy level: %d ^8(%s the Configuration tab)", env.enemyLevel, env.configInput.enemyLevel and "overridden from" or "can be overridden in"),
		s_format("Average enemy accuracy: %d", enemyAccuracy)
end

local function setEvadeChances(actor, chance)
	actor.output.EvadeChance = chance
	for _, evade in ipairs(rules.evadeTypes) do
		actor.output[evade.name .. "EvadeChance"] = chance
	end
end

function steps.evade(env, actor, context)
	local calcs = context.calcs
	local modDB, enemyDB, output, breakdown = actor.modDB, actor.enemy.modDB, actor.output, actor.breakdown
	local enemyAccuracy = getEnemyAccuracy(actor)
	context.enemyAccuracy = enemyAccuracy
	if modDB:Flag(nil, "CannotEvade") or enemyDB:Flag(nil, "CannotBeEvaded") then
		return setEvadeChances(actor, 0)
	elseif modDB:Flag(nil, "AlwaysEvade") then
		return setEvadeChances(actor, 100)
	end

	local evadeBonus = modDB:Sum("BASE", nil, "EvadeChance")
	local hitChance = calcLib.mod(enemyDB, nil, "HitChance")
	local maximum = modDB:Max(nil, "EvadeChanceMax") or data.misc.EvadeChanceCap
	local function getChance(evasion)
		return 100 - (calcs.monsterHitChance(evasion, enemyAccuracy) - evadeBonus) * hitChance
	end
	output.EvadeChance = getChance(output.Evasion)
	for _, evade in ipairs(rules.evadeTypes) do
		output[evade.name .. "EvadeChance"] = m_max(0, m_min(maximum, getChance(output[evade.name .. "Evasion"]) * calcLib.mod(modDB, nil, unpack(evade.mods))))
	end
	-- Only show the separate chances when the one for melee differs from all others
	if output.MeleeEvadeChance ~= output.ProjectileEvadeChance and output.MeleeEvadeChance ~= output.SpellEvadeChance and output.MeleeEvadeChance ~= output.SpellProjectileEvadeChance then
		output.splitEvade = true
	else
		output.EvadeChance = output.MeleeEvadeChance
		output.noSplitEvade = true
	end
	output.EvadeChance = m_min(output.EvadeChance, maximum)
	if modDB:Flag(nil, "UnluckyEvade") then
		output.EvadeChance = output.EvadeChance * output.EvadeChance / 100
		for _, evade in ipairs(rules.evadeTypes) do
			local name = evade.name .. "EvadeChance"
			output[name] = output[name] * output[name] / 100
		end
	end
	if breakdown then
		local level, accuracy = describeEnemy(env, enemyAccuracy)
		breakdown.EvadeChance = { level, accuracy, s_format("Approximate evade chance: %d%%", output.EvadeChance) }
		for _, evade in ipairs(rules.evadeTypes) do
			breakdown[evade.name .. "EvadeChance"] = {
				level,
				accuracy,
				s_format("Effective Evasion: %d", output[evade.name .. "Evasion"]),
				s_format("Approximate %s evade chance: %d%%", evade.label, output[evade.name .. "EvadeChance"]),
			}
		end
	end
end

function steps.deflect(env, actor, context)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local gained = output.Evasion * modDB:Sum("BASE", nil, "EvasionGainAsDeflection") / 100 + output.Armour * modDB:Sum("BASE", nil, "ArmourGainAsDeflection") / 100
	output.DeflectionRating = modDB:Sum("BASE", nil, "DeflectionRating") + gained * calcLib.mod(modDB, nil, "DeflectionRating")
	output.DeflectChance = context.calcs.deflectChance(output.DeflectionRating, context.enemyAccuracy)
	if modDB:Flag(nil, "DeflectIsLucky") then
		local notDeflect = 1 - output.DeflectChance / 100
		output.DeflectChance = (1 - notDeflect * notDeflect) * 100
	end
	output.DeflectEffect = m_min(m_max(data.misc.DeflectEffect + modDB:Sum("BASE", nil, "DeflectEffect"), 0), 100)
	if breakdown then
		local level, accuracy = describeEnemy(env, context.enemyAccuracy)
		breakdown.DeflectChance = { level, accuracy, s_format("Approximate deflect chance: %d%%", output.DeflectChance) }
	end
end

function steps.suppress(env, actor, context)
	local modDB, output = actor.modDB, actor.output
	local base = modDB:Sum("BASE", nil, "SpellSuppressionChance")
	local total = modDB:Override(nil, "SpellSuppressionChance") or base
	context.spellSuppressionChance = base -- before the override, for avoiding ailments
	-- Acrobatics
	if modDB:Flag(nil, "ConvertSpellSuppressionToSpellDodge") then
		modDB:NewMod("SpellDodgeChance", "BASE", base / 2, "Acrobatics")
	end
	output.SpellSuppressionChance = m_min(total, data.misc.SuppressionChanceCap)
	output.SpellSuppressionEffect = m_max(data.misc.SuppressionEffect + modDB:Sum("BASE", nil, "SpellSuppressionEffect"), 0)
	output.EffectiveSpellSuppressionChance = applyLuck(env, modDB, "SpellSuppressionChance",
		actor.enemy.modDB:Flag(nil, "CannotBeSuppressed") and 0 or output.SpellSuppressionChance)
	output.SpellSuppressionChanceOverCap = m_max(0, total - data.misc.SuppressionChanceCap)
end

function steps.dodge(env, actor)
	local modDB, enemyDB, output, breakdown = actor.modDB, actor.enemy.modDB, actor.output, actor.breakdown
	local reduction = enemyDB:Sum("BASE", nil, "reduceEnemyDodge") or 0
	local cannotBeDodged = enemyDB:Flag(nil, "CannotBeDodged")
	local isUnlucky = env.mode_effective and modDB:Flag(nil, "DodgeChanceIsUnlucky")
	local maximums = {
		Attack = data.misc.DodgeChanceCap,
		Spell = modDB:Override(nil, "SpellDodgeChanceMax") or modDB:Sum("BASE", nil, "SpellDodgeChanceMax"),
	}
	for source, maximum in pairs(maximums) do
		local name = source .. "DodgeChance"
		local total = modDB:Sum("BASE", nil, name)
		local effective = cannotBeDodged and 0 or m_min(m_max(total - reduction, 0), maximum)
		output[name] = m_min(total, maximum)
		output["Effective" .. name] = isUnlucky and effective / 100 * effective or effective
		output[name .. "OverCap"] = m_max(0, total - maximum)
		if breakdown then
			breakdown[name] = {
				"Base: " .. total .. "%",
				"Max: " .. maximum .. "%",
				"Total: " .. output[name] + output[name .. "OverCap"] .. "%",
			}
		end
	end
end

return steps
