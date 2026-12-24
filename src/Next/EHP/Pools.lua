-- Path of Building
--
-- Module: EHP Pools
-- Everything that damage is taken from: life, mana, energy shield, ward, guard, aegis and allies.
--
local ipairs = ipairs
local m_min = math.min
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/EHP/Data")
local damage = LoadModule("Next/EHP/Damage")

local steps = { }

function steps.life(env, actor)
	local modDB, output = actor.modDB, actor.output
	local recoverable = output.LifeUnreserved
	if env.configInput.conditionLowLife then
		recoverable = m_min(output.Life * (output.LowLifePercentage or data.misc.LowPoolThreshold) / 100, output.LifeUnreserved)
		if recoverable < output.LifeUnreserved then
			output.CappingLife = true
		end
	end
	-- Dissolution of the Flesh
	if modDB:Flag(nil, "DamageInsteadReservesLife") then
		recoverable = (output.LifeCancellableReservation / 100) * output.Life
	end
	output.LifeRecoverable = m_max(recoverable, 1)
end

local function describePreventedLoss(output, initialBelowHalf, lowLifePortion)
	local prevented, belowHalf = output.preventedLifeLoss, output.preventedLifeLossBelowHalf
	local lines = { "Total life protected:" }
	if prevented ~= 0 then
		t_insert(lines, s_format("%.2f ^8(portion taken over 4 seconds instead)", prevented / 100))
	end
	if belowHalf ~= 0 then
		local isPartOfLife = lowLifePortion ~= 1
		if isPartOfLife and prevented ~= 0 then
			t_insert(lines, "")
		end
		t_insert(lines, s_format("%s%.2f ^8(%s taken by petrified blood)", prevented ~= 0 and "+ " or "", initialBelowHalf / 100, (isPartOfLife or prevented ~= 0) and "initial portion" or "portion"))
		if prevented ~= 0 then
			t_insert(lines, s_format("* %.2f ^8(portion not already taken over time)", 1 - prevented / 100))
		end
		if isPartOfLife then
			t_insert(lines, s_format("* %.2f ^8(portion of life on low life)", lowLifePortion))
		end
		if isPartOfLife or prevented ~= 0 then
			t_insert(lines, s_format("= %.2f ^8(final portion taken by petrified blood)", belowHalf * lowLifePortion / 100))
		end
		if isPartOfLife then
			t_insert(lines, "")
		end
	end
	t_insert(lines, s_format("%.2f ^8(portion taken from life)", 1 - output.preventedLifeLossTotal / 100))
	return lines
end

-- Life loss that is taken over 4 seconds instead, and Petrified Blood
function steps.preventedLifeLoss(env, actor)
	local modDB, output = actor.modDB, actor.output
	local prevented = m_min(modDB:Sum("BASE", nil, "LifeLossPrevented"), 100)
	local initialBelowHalf = modDB:Sum("BASE", nil, "LifeLossBelowHalfPrevented")
	local lowLifePortion = env.configInput.conditionLowLife and 1 or m_min(output.Life * 0.5 / output.LifeRecoverable, 1)
	output.preventedLifeLoss = prevented
	output.preventedLifeLossBelowHalf = (1 - prevented / 100) * initialBelowHalf
	output.preventedLifeLossTotal = prevented + output.preventedLifeLossBelowHalf * lowLifePortion
	output.LifeHitPool = damage.getLifeHitPool(output.LifeRecoverable, output.Life, prevented, initialBelowHalf)
	if actor.breakdown then
		actor.breakdown.preventedLifeLossTotal = describePreventedLoss(output, initialBelowHalf, lowLifePortion)
	end
end

function steps.energyShieldBypass(env, actor)
	local modDB, output = actor.modDB, actor.output
	local bypassesAll = modDB:Flag(nil, "UnblockedDamageDoesBypassES")
	output.AnyBypass = false
	output.MinimumBypass = 100
	for _, damageType in ipairs(rules.damageTypes) do
		local name = damageType .. "EnergyShieldBypass"
		local bypass = bypassesAll and 100 or modDB:Override(nil, name) or modDB:Sum("BASE", nil, name)
		output.AnyBypass = output.AnyBypass or bypass ~= 0
		output[name] = m_max(m_min(bypass, 100), 0)
		output.MinimumBypass = m_min(output.MinimumBypass, output[name])
	end
end

-- How much damage a pool takes when part of it goes to another pool, until that one is empty.
-- Also returns how much of the pool is protected.
local function splitPool(pool, other, share)
	local protected = other / share * (1 - share)
	return m_max(pool - protected, 0) + m_min(pool, protected) / (1 - share), protected
end
local function protectPool(pool, other, share)
	if share >= 1 then
		return pool + other, math.huge
	end
	return splitPool(pool, other, share)
end

-- Life with Mind over Matter. manaPerShield: how much mana the energy shield protects while part of the damage bypasses it
local function setMindOverMatter(actor, prefix, percent, bypass, getProtectedMana)
	local output = actor.output
	local share = percent / 100
	local mana = m_max(output.ManaUnreserved or 0, 0)
	local hitMana = mana
	local label = "unreserved mana"
	if actor.modDB:Flag(nil, "EnergyShieldProtectsMana") and bypass < 1 then
		label = label .. " + non-bypassed energy shield"
		if bypass > 0 then
			local protected = getProtectedMana(mana)
			mana = m_max(mana - protected, -output.LifeRecoverable) + m_min(mana + output.LifeRecoverable, protected) / bypass
			hitMana = m_max(hitMana - protected, -output.LifeHitPool) + m_min(hitMana + output.LifeHitPool, protected) / bypass
		else
			mana = mana + output.EnergyShieldRecoveryCap
			hitMana = mana
		end
	end
	local life, protected = protectPool(output.LifeRecoverable, mana, share)
	output[prefix .. "ManaEffectiveLife"] = life
	output[prefix .. "MoMHitPool"] = protectPool(output.LifeHitPool, hitMana, share)
	if actor.breakdown then
		actor.breakdown[prefix .. "MindOverMatter"] = {
			"Total life protected:",
			s_format("%d ^8(%s)", mana, label),
			s_format("/ %.2f ^8(portion taken from mana)", share),
			s_format("x %.2f ^8(portion taken from life)", 1 - share),
			s_format("= %d", protected),
			s_format("Effective life: %d", life),
		}
	end
end

function steps.mindOverMatter(env, actor)
	local modDB, output = actor.modDB, actor.output
	local shieldCap = output.EnergyShieldRecoveryCap
	output.ehpSectionAnySpecificTypes = false
	output.OnlySharedMindOverMatter = false
	output.AnySpecificMindOverMatter = false
	output.sharedMindOverMatter = m_min(modDB:Sum("BASE", nil, "DamageTakenFromManaBeforeLife"), 100)
	if output.sharedMindOverMatter > 0 then
		output.OnlySharedMindOverMatter = true
		local bypass = output.MinimumBypass / 100
		setMindOverMatter(actor, "shared", output.sharedMindOverMatter, bypass, function(mana)
			return m_min(mana / bypass - mana, shieldCap)
		end)
	else
		output.sharedManaEffectiveLife = output.LifeRecoverable
		output.sharedMoMHitPool = output.LifeHitPool
	end
	for _, damageType in ipairs(rules.damageTypes) do
		local specific = m_min(modDB:Sum("BASE", nil, damageType .. "DamageTakenFromManaBeforeLife"), 100 - output.sharedMindOverMatter)
		output[damageType .. "MindOverMatter"] = specific
		if specific > 0 or output[damageType .. "EnergyShieldBypass"] > output.MinimumBypass and output.sharedMindOverMatter > 0 then
			output.ehpSectionAnySpecificTypes = true
			output.AnySpecificMindOverMatter = true
			output.OnlySharedMindOverMatter = false
			local bypass = output[damageType .. "EnergyShieldBypass"] / 100
			-- Not limited by the mana there is, unlike the shared one
			setMindOverMatter(actor, damageType, specific + output.sharedMindOverMatter, bypass, function()
				return shieldCap / (1 - bypass) * bypass
			end)
		else
			output[damageType .. "ManaEffectiveLife"] = output.sharedManaEffectiveLife
			output[damageType .. "MoMHitPool"] = output.sharedMoMHitPool
		end
	end
end

-- Explains a pool that takes a share of the damage before life. absorbed: what the pool can take
local function describeAbsorption(absorbed, share, label, limitLabel)
	return {
		"Total life protected:",
		s_format("%d ^8(%s limit)", absorbed, limitLabel or label),
		s_format("/ %.2f ^8(portion taken from %s)", share, label),
		s_format("x %.2f ^8(portion taken from life and energy shield)", 1 - share),
		s_format("= %d", absorbed / share * (1 - share)),
	}
end

function steps.guard(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	output.AnyGuard = false
	local rate = m_min(modDB:Sum("BASE", nil, "GuardAbsorbRate"), 100)
	output.sharedGuardAbsorbRate = rate
	if rate > 0 then
		output.OnlySharedGuard = true
		local limit = modDB:Max(nil, "GuardAbsorbLimit") or 0
		local usesEnergyShield = modDB:Flag(nil, "GuardMaximumBasedOnEnergyShield")
		local cap = 2 * (usesEnergyShield and output.EnergyShield or output.Life)
		output.sharedGuardAbsorb = m_min(limit, cap)
		if breakdown and rate >= 100 then
			breakdown.sharedGuardAbsorb = {
				s_format("%d ^8(guard)", limit),
				s_format("%d ^8(maximum guard: 200%% of maximum %s)", cap, usesEnergyShield and "energy shield" or "life"),
				s_format("= %d", output.sharedGuardAbsorb),
			}
		elseif breakdown then
			breakdown.sharedGuardAbsorb = describeAbsorption(output.sharedGuardAbsorb, rate / 100, "guard")
		end
	end
	for _, damageType in ipairs(rules.damageTypes) do
		local typeRate = m_min(modDB:Sum("BASE", nil, damageType .. "GuardAbsorbRate"), 100)
		output[damageType .. "GuardAbsorbRate"] = typeRate
		if typeRate > 0 then
			output.ehpSectionAnySpecificTypes = true
			output.AnyGuard = true
			output.OnlySharedGuard = false
			output[damageType .. "GuardAbsorb"] = calcLib.val(modDB, damageType .. "GuardAbsorbLimit")
			if breakdown then
				breakdown[damageType .. "GuardAbsorb"] = describeAbsorption(output[damageType .. "GuardAbsorb"], typeRate / 100, "guard")
			end
		end
	end
end

function steps.aegis(env, actor)
	local modDB, output = actor.modDB, actor.output
	output.sharedAegis = modDB:Max(nil, "AegisValue") or 0
	output.sharedElementalAegis = modDB:Max(nil, "ElementalAegisValue") or 0
	local anySpecific = output.sharedElementalAegis > 0
	for _, damageType in ipairs(rules.damageTypes) do
		local value = m_max(modDB:Max(nil, damageType .. "AegisValue") or 0, 0)
		output[damageType .. "Aegis"] = value
		anySpecific = anySpecific or value > 0
		if rules.isElemental[damageType] then
			output[damageType .. "AegisDisplay"] = value + output.sharedElementalAegis
		end
	end
	output.AnyAegis = anySpecific or output.sharedAegis > 0
	output.ehpSectionAnySpecificTypes = output.ehpSectionAnySpecificTypes or anySpecific
end

-- Companions can also take part of the hits that are deflected, and Loyalty makes the supported ones take more
local function setCompanions(actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local fromHits = modDB:Sum("BASE", nil, "TakenFromCompanionBeforeYou")
	local fromDeflected = modDB:Sum("BASE", nil, "TakenFromCompanionBeforeYouFromDeflected")
	local deflectChance = (output.DeflectChance or 0) / 100
	output.CompanionAllyDamageMitigation = fromHits + fromDeflected * deflectChance
	if output.CompanionAllyDamageMitigation == 0 then
		return
	end
	local override = modDB:Override(nil, "TotalCompanionLife")
	local companions = not override and actor.companionLifeList or { }
	output.TotalCompanionLife = override or modDB:Sum("BASE", nil, "TotalCompanionLife")
	-- Life counts as far as the redirection applies to each companion
	local globalWeight, supportedLife = 1, 0
	for _, companion in ipairs(companions) do
		if companion.loyaltyRedirect then
			supportedLife = supportedLife + companion.life
			globalWeight = 1 - companion.loyaltyRedirect / output.CompanionAllyDamageMitigation
		end
	end
	output.TotalCompanionLife = supportedLife + (output.TotalCompanionLife - supportedLife) * globalWeight
	if not breakdown then
		return
	end
	local lines = { }
	breakdown.TotalCompanionLife = lines
	if override then
		t_insert(lines, s_format("%d ^8(from config)", output.TotalCompanionLife))
	end
	for _, companion in ipairs(companions) do
		if not companion.loyaltyRedirect and globalWeight < 1 then
			t_insert(lines, s_format("%d x %.1f%% = %.1f ^8(%s)", companion.life, globalWeight * 100, companion.life * globalWeight, companion.name))
		else
			t_insert(lines, s_format("%d ^8(%s)", companion.life, companion.name))
		end
	end
	if fromDeflected ~= 0 then
		breakdown.CompanionAllyDamageMitigation = {
			s_format("%d%% ^8(taken from hits)", fromHits),
			s_format("+ %d%% x %.2f ^8(taken from deflected hits, scaled by deflect chance)", fromDeflected, deflectChance),
			s_format("= %.1f%%", output.CompanionAllyDamageMitigation),
		}
	end
end

function steps.allies(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	output.FrostShieldLife = modDB:Sum("BASE", nil, "FrostGlobeHealth")
	output.FrostShieldDamageMitigation = modDB:Sum("BASE", nil, "FrostGlobeDamageMitigation")
	if breakdown then
		breakdown.FrostShieldLife = describeAbsorption(output.FrostShieldLife, output.FrostShieldDamageMitigation / 100, "frost shield")
	end
	for _, ally in ipairs(rules.allies) do
		local mitigation = modDB:Sum("BASE", nil, ally.mod)
		output[ally.output] = mitigation + (ally.addedTo and output[ally.addedTo] or 0)
		if mitigation ~= 0 then
			local override = ally.canOverride and modDB:Override(nil, ally.life)
			output[ally.life] = override or modDB:Sum("BASE", nil, ally.life)
			if breakdown and ally.lifeList then
				local lines = { }
				breakdown[ally.life] = lines
				if override then
					t_insert(lines, s_format("%d ^8(from config)", override))
				end
				for _, member in ipairs(not override and actor[ally.lifeList] or { }) do
					t_insert(lines, s_format("%d ^8(%s)", member.life, member.name))
				end
			end
		end
	end
	setCompanions(actor)

	-- Energy shield of the actor that summoned this one, or of a party member
	output.SoulLinkMitigation = modDB:Sum("BASE", nil, "TakenFromParentESBeforeYou")
	local protector = actor.parent
	if output.SoulLinkMitigation == 0 then
		output.SoulLinkMitigation = modDB:Sum("BASE", nil, "TakenFromPartyMemberESBeforeYou")
		protector = actor.partyMembers
	end
	if output.SoulLinkMitigation ~= 0 then
		output.AlliedEnergyShield = protector.output.EnergyShieldRecoveryCap or 0
	end

	output.VaalArcticArmourLife = modDB:Sum("BASE", nil, "VaalArcticArmourMaxHits")
	output.VaalArcticArmourMitigation = m_min(-modDB:Sum("MORE", nil, "VaalArcticArmourMitigation") / 100, 1)
end

function steps.totalPool(env, actor, context)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local ward = modDB:Sum("BASE", nil, "WardBypass") == 0 and output.Ward or 0
	context.ward = ward
	local hasEternalLife = modDB:Flag(nil, "EternalLife")
	for _, damageType in ipairs(rules.damageTypes) do
		local life = output[damageType .. "ManaEffectiveLife"]
		local bypass = output[damageType .. "EnergyShieldBypass"] / 100
		local isDouble = damageType == "Chaos" and not modDB:Flag(nil, "ChaosNotDoubleESDamage")
		local shield = output.EnergyShieldRecoveryCap
		local shieldTaken = shield / (isDouble and 2 or 1)
		local function addShield(pool)
			if hasEternalLife then
				return pool + shield / (1 - bypass) / (isDouble and 2 or 1)
			elseif bypass >= 1 then
				return pool
			elseif bypass > 0 then
				local protected = shield / (1 - bypass) * bypass / (isDouble and 2 or 1)
				return m_max(pool - protected, 0) + m_min(pool, protected) / bypass
			end
			return pool + shieldTaken
		end
		local pool = addShield(life)
		output[damageType .. "TotalPool"] = pool + ward
		output[damageType .. "TotalHitPool"] = addShield(output[damageType .. "MoMHitPool"])
		if breakdown then
			local lines = { s_format("Life: %d", output.LifeRecoverable) }
			breakdown[damageType .. "TotalPool"] = lines
			if life ~= output.LifeRecoverable then
				t_insert(lines, s_format("Mana through MoM: %d", life - output.LifeRecoverable))
			end
			if hasEternalLife then
				-- CalcDefence shows "true" here, in place of its note that chaos damage counts double
				t_insert(lines, s_format("Energy Shield: %d%s", shieldTaken, isDouble and "true" or ""))
				t_insert(lines, s_format("Life change prevented by Eternal Life: %d", pool - life - shieldTaken))
			elseif bypass < 1 then
				t_insert(lines, s_format("Non-bypassed Energy Shield: %d", pool - life))
			end
			if ward > 0 then
				t_insert(lines, s_format("Runic Ward: %d", ward))
			end
			t_insert(lines, s_format("Total Pool: %d", output[damageType .. "TotalPool"]))
		end
	end
end

-- Adds everything that is used up before life to what a single hit can take
function steps.hitPool(env, actor, context)
	local output = actor.output
	for _, damageType in ipairs(rules.damageTypes) do
		local pool = output[damageType .. "TotalHitPool"] + context.ward
		pool = pool + m_max(output[damageType .. "Aegis"], output.sharedAegis, output[damageType .. "AegisDisplay"] or 0)
		-- Guard of only this damage type is missing here. CalcDefence never gets to it, since "or" comes after "+" in Lua.
		if output.sharedGuardAbsorbRate > 0 then
			pool = protectPool(pool, output.sharedGuardAbsorb, output.sharedGuardAbsorbRate / 100)
		end
		for _, protector in ipairs(rules.protectors) do
			local life = output[protector.life]
			if life and life > 0 then
				pool = (protector.canTakeAll and protectPool or splitPool)(pool, life, output[protector.mitigation] / 100)
			end
		end
		output[damageType .. "TotalHitPool"] = pool
	end
end

function steps.dotPool(env, actor)
	local output, breakdown = actor.output, actor.breakdown
	for _, damageType in ipairs(rules.damageTypes) do
		local name = damageType .. "DotEHP"
		output[name] = output[damageType .. "TotalPool"] / output[damageType .. "TakenDotMult"]
		if breakdown then
			breakdown[name] = {
				s_format("Total Pool: %d", output[damageType .. "TotalPool"]),
				s_format("Dot Damage Taken modifier: %.2f", output[damageType .. "TakenDotMult"]),
				s_format("Total Effective Dot Pool: %d", output[name]),
			}
		end
	end
end

return steps
