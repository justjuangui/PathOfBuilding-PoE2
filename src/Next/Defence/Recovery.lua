-- Path of Building
--
-- Module: Defence Recovery
-- Regeneration, energy shield recharge and recoup.
--
local ipairs = ipairs
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Defence/Data")

local steps = { }

-- Force of Will adds to the effect per maximum mana, so this has to come after the pools and before regeneration
function steps.arcaneSurge(env, actor)
	local modDB = actor.modDB
	if not (modDB.conditions["AffectedByArcaneSurge"] or modDB:Flag(nil, "Condition:ArcaneSurge")) then
		return
	end
	modDB.conditions["AffectedByArcaneSurge"] = true
	local effect = 1 + modDB:Sum("INC", nil, "ArcaneSurgeEffect", "BuffEffectOnSelf") / 100
	local regen = modDB:Flag(nil, "ArcaneSurgeLifeRegen") and "LifeRegen" or "ManaRegen"
	modDB:NewMod(regen, "MORE", (modDB:Max(nil, "ArcaneSurgeManaRegen") or 20) * effect, "Arcane Surge")
	modDB:NewMod("Speed", "INC", (modDB:Max(nil, "ArcaneSurgeCastSpeed") or 15) * effect, "Arcane Surge", ModFlag.Cast)
	local damage = modDB:Max(nil, "ArcaneSurgeDamage") or 0
	if damage ~= 0 then
		modDB:NewMod("Damage", "MORE", damage * effect, "Arcane Surge", ModFlag.Spell)
	end
end

local function canRecoverLife(modDB)
	return not modDB:Flag(nil, "CannotRecoverLifeOutsideLeech")
end

local function canGain(modDB, resource)
	return not modDB:Flag(nil, "No" .. resource .. "Regen") and not modDB:Flag(nil, "CannotGain" .. resource)
end

local function describeRegeneration(breakdown, resource, values, isUnaffected, hasZealotsOath)
	local lines = { }
	breakdown[resource.name .. "RegenRecovery"] = lines
	breakdown.multiChain(lines, {
		label = resource.label .. " Regeneration:",
		base = { "%.1f ^8(base)", values.base },
		{ "%.2f ^8(increased/reduced)", 1 + values.inc / 100 },
		{ "%.2f ^8(more/less)", values.more },
		total = s_format("= %.1f ^8per second", values.regen),
	})
	if isUnaffected then
		t_insert(lines, "Unaffected by " .. resource.label .. " Regen")
	end
	if values.degen ~= 0 then
		t_insert(lines, s_format("- %.1f ^8(degen)", values.degen))
		t_insert(lines, s_format("= %.1f ^8per second", (isUnaffected and 0 or values.regen) - values.degen))
	end
	if values.recovery ~= 0 then
		t_insert(lines, s_format("+ %.1f ^8(recovery)", values.recovery))
		t_insert(lines, s_format("= %.1f ^8per second", values.total - values.overflow))
	end
	if values.overflow ~= 0 then
		t_insert(lines, s_format("+ %.1f ^8(overflow recovery)", values.overflow))
		t_insert(lines, s_format("= %.1f ^8per second", values.total))
	end
	if hasZealotsOath then
		t_insert(lines, "Excess recovery applied to Energy Shield")
	end
end

function steps.regeneration(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	output.LifeRecoveryRateMod = canRecoverLife(modDB) and calcLib.mod(modDB, nil, "LifeRecoveryRate") or 1
	output.ManaRecoveryRateMod = calcLib.mod(modDB, nil, "ManaRecoveryRate")
	output.EnergyShieldRecoveryRateMod = calcLib.mod(modDB, nil, "EnergyShieldRecoveryRate")

	local resources = rules.regeneratedResources
	for index, resource in ipairs(resources) do
		local name = resource.name
		local pool = output[name] or 0
		local values = {
			base = 0, regen = 0,
			inc = modDB:Sum("INC", nil, name .. "Regen", name .. "RecoveryRate"),
			more = modDB:More(nil, name .. "Regen", name .. "RecoveryRate"),
		}
		if canGain(modDB, name) then
			-- Chain Breaker: increases apply to another resource instead
			if values.inc ~= 0 then
				for other = index + 1, #resources do
					if modDB:Flag(nil, name .. "RegenTo" .. resources[other].name .. "Regen") then
						modDB:NewMod(resources[other].name .. "Regen", "INC", values.inc, resource.label .. " instead applies to " .. resources[other].label)
						values.inc = 0
					end
				end
			end
			values.base = modDB:Sum("BASE", nil, name .. "Regen") + pool * modDB:Sum("BASE", nil, name .. "RegenPercent") / 100
			local regen = values.base * (1 + values.inc / 100) * values.more
			-- Pious Path: regeneration also recovers another resource
			if regen ~= 0 then
				for other = index + 1, #resources do
					if modDB:Flag(nil, name .. "RegenerationRecovers" .. resources[other].name) then
						modDB:NewMod(resources[other].name .. "Recovery", "BASE", regen, resource.label .. " Regeneration Recovers " .. resources[other].label)
					end
				end
			end
			values.regen = round(regen, 1)
		end
		output[name .. "Regen"] = values.regen
		output[name .. "RegenInc"] = values.inc

		local baseDegen = modDB:Sum("BASE", nil, name .. "Degen") + pool * modDB:Sum("BASE", nil, name .. "DegenPercent") / 100
		values.degen = baseDegen > 0 and baseDegen * calcLib.mod(modDB, nil, name .. "Degen") or 0
		output[name .. "Degen"] = values.degen
		values.recovery = modDB:Sum("BASE", nil, name .. "Recovery") * (output[name .. "RecoveryRateMod"] or 1)
		output[name .. "Recovery"] = values.recovery
		values.overflow = modDB:Sum("BASE", nil, "Overflow" .. name .. "Recovery")

		local isUnaffected = modDB:Flag(nil, "UnaffectedBy" .. name .. "Regen")
		values.total = (isUnaffected and 0 or values.regen) - values.degen + values.recovery + values.overflow
		local hasZealotsOath = name == "Life" and modDB:Flag(nil, "ZealotsOath")
		if hasZealotsOath and values.total > 0 then
			modDB:NewMod("OverflowEnergyShieldRecovery", "BASE", values.total - values.recovery, "Zealot's Oath")
			values.total = 0
		end
		output[name .. "RegenRecovery"] = values.total
		if values.total > 0 then
			modDB:NewMod("Condition:CanGain" .. name, "FLAG", true, resource.label .. "Regen")
		end
		output[name .. "RegenPercent"] = pool > 0 and round(values.total / pool * 100, 1) or 0
		if breakdown then
			describeRegeneration(breakdown, resource, values, isUnaffected, hasZealotsOath)
		end
	end
end

-- Recharges a pool, and explains it
local function setRecharge(actor, pool, inc, more)
	local output, breakdown = actor.output, actor.breakdown
	local base = output[pool] * data.misc.EnergyShieldRechargeBase
	local recharge = base * (1 + inc / 100) * more
	local rateMod = output[pool .. "RecoveryRateMod"]
	output[pool .. "Recharge"] = round(recharge * rateMod, 1)
	if breakdown then
		local lines = { }
		breakdown[pool .. "Recharge"] = lines
		breakdown.multiChain(lines, {
			label = "Recharge rate:",
			base = { "%.1f ^8(%.1f%% per second)", base, data.misc.EnergyShieldRechargeBase * 100 },
			{ "%.2f ^8(increased/reduced)", 1 + inc / 100 },
			{ "%.2f ^8(more/less)", more },
			total = s_format("= %.1f ^8per second", recharge),
		})
		breakdown.multiChain(lines, {
			label = "Effective Recharge rate:",
			base = { "%.1f", recharge },
			{ "%.2f ^8(recovery rate modifier)", rateMod },
			total = s_format("= %.1f ^8per second", output[pool .. "Recharge"]),
		})
	end
end

function steps.recharge(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	output.EnergyShieldRechargeAppliesToLife = modDB:Flag(nil, "EnergyShieldRechargeAppliesToLife") and canRecoverLife(modDB)
	output.EnergyShieldRechargeAppliesToEnergyShield = not (modDB:Flag(nil, "NoEnergyShieldRecharge") or modDB:Flag(nil, "CannotGainEnergyShield"))
	if not output.EnergyShieldRechargeAppliesToLife and not output.EnergyShieldRechargeAppliesToEnergyShield then
		output.EnergyShieldRecharge = 0
		return
	end
	local inc, more = modDB:Sum("INC", nil, "EnergyShieldRecharge"), modDB:More(nil, "EnergyShieldRecharge")
	if output.EnergyShieldRechargeAppliesToLife then
		setRecharge(actor, "Life", inc, more)
	end
	if output.EnergyShieldRechargeAppliesToEnergyShield then
		setRecharge(actor, "EnergyShield", inc, more)
	end
	local base = modDB:Override(nil, "EnergyShieldRechargeBase") or (data.misc.EnergyShieldRechargeDelay + modDB:Sum("BASE", nil, "EnergyShieldRechargeFaster"))
	local faster = 1 + modDB:Sum("INC", nil, "EnergyShieldRechargeFaster") / 100
	output.EnergyShieldRechargeDelay = base / faster
	if breakdown and output.EnergyShieldRechargeDelay ~= base then
		breakdown.EnergyShieldRechargeDelay = {
			s_format("%.2fs ^8(base)", base),
			s_format("/ %.2f ^8(faster start)", faster),
			s_format("= %.2fs", output.EnergyShieldRechargeDelay),
		}
	end
end

-- damageType is empty for recoup of all damage
local function setRecoup(actor, resource, damageType)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local name = damageType .. resource .. "Recoup"
	local recoup = modDB:Sum("BASE", nil, name)
	local rateMod = output[resource .. "RecoveryRateMod"]
	output[name] = recoup * rateMod
	output.anyRecoup = output.anyRecoup + output[name]
	if breakdown then
		local duration = (modDB:Flag(nil, "4Second" .. resource .. "Recoup") or modDB:Flag(nil, "4SecondRecoup")) and 4 or 8
		if rateMod ~= 1 then
			breakdown[name] = {
				s_format("%d%% ^8(base)", recoup),
				s_format("* %.2f ^8(recovery rate modifier)", rateMod),
				s_format("= %.1f%% over %d seconds", output[name], duration),
			}
		else
			breakdown[name] = { s_format("%d%% over %d seconds", output[name], duration) }
		end
	end
	-- Sacrosanctum
	local flag = "Add" .. resource .. "RecoupToEnergyShieldRecoup"
	if modDB:Flag(nil, flag) then
		modDB:ReplaceMod(damageType .. "EnergyShieldRecoup", "BASE", recoup, modDB:Tabulate("FLAG", nil, flag)[1].mod.source)
	end
end

-- Physical damage prevented from hits that is regenerated, which works like recoup
local function setMitigatedRecoup(actor, resource)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local name = "PhysicalDamageMitigated" .. resource .. "PseudoRecoup"
	local base = canGain(modDB, resource) and modDB:Sum("BASE", nil, name) or 0
	if base <= 0 then
		return
	end
	local duration = modDB:Sum("BASE", nil, name .. "Duration")
	output[name .. "Duration"] = duration ~= 0 and duration or 4
	local inc, more = modDB:Sum("INC", nil, resource .. "Regen"), modDB:More(nil, resource .. "Regen")
	local rateMod = output[resource .. "RecoveryRateMod"]
	output[name] = base * (1 + inc / 100) * more * rateMod
	output.anyRecoup = output.anyRecoup + output[name]
	if breakdown then
		local lines = { }
		breakdown[name] = lines
		local isScaled = inc ~= 0 or more ~= 1
		if rateMod ~= 1 or isScaled then
			t_insert(lines, s_format("%d%% ^8(base)", base))
			if isScaled then
				t_insert(lines, s_format("* %.2f ^8(regeneration rate modifier)", (1 + inc / 100) * more))
			end
			if rateMod ~= 1 then
				t_insert(lines, s_format("* %.2f ^8(recovery rate modifier)", rateMod))
			end
		end
		t_insert(lines, s_format("= %.1f%% over %d seconds", output[name], output[name .. "Duration"]))
	end
end

function steps.recoup(env, actor)
	actor.output.anyRecoup = 0
	for _, resource in ipairs(rules.recoupedResources) do
		setRecoup(actor, resource, "")
	end
	for _, resource in ipairs(rules.recoupedResources) do
		for _, damageType in ipairs(rules.damageTypes) do
			setRecoup(actor, resource, damageType)
		end
	end
	for _, resource in ipairs(rules.recoupedResources) do
		setMitigatedRecoup(actor, resource)
	end
end

function steps.recoveryOnDefence(env, actor)
	local modDB, output = actor.modDB, actor.output
	for _, rule in ipairs(rules.recoveryOnDefence) do
		output[rule.name] = (not rule.needsLifeRecovery or canRecoverLife(modDB)) and modDB:Sum("BASE", nil, rule.name) or 0
	end
end

return steps
