-- Path of Building
--
-- Module: EHP Degens
-- Damage over time from your own build and from the enemy, and what is left of regeneration.
--
local ipairs = ipairs
local pairs = pairs
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/EHP/Data")
local settings = LoadModule("Next/EHP/Settings")
local createTable = LoadModule("Next/EHP/Breakdown").createTable

local steps = { }

local numberColumns = { { "base", "Base" }, { "conv", "Taken As Percent" }, { "mult", "Multiplier" }, { "total", "Total" } }
local function getColumns(hasSource, hasFinalType)
	local columns = { { "type", "Base Type" } }
	if hasSource then
		t_insert(columns, 1, { "source", "Source" })
	end
	if hasFinalType then
		t_insert(columns, { "type2", "Final Type" })
	end
	for _, column in ipairs(numberColumns) do
		t_insert(columns, column)
	end
	return columns
end

-- Adds damage over time to the output of the types it is taken as, and to the total
---@param kind string "BuildDegen" or "EnemyDegen"
---@param source string? Only shown for the enemy
local function addDegen(actor, kind, totalName, damageType, value, source)
	local output, breakdown = actor.output, actor.breakdown
	for takenAs, percent in pairs(actor.damageOverTimeShiftTable[damageType]) do
		if percent > 0 then
			local mult = output[takenAs .. "TakenDotMult"]
			local total = value * (percent / 100) * mult
			output[takenAs .. kind] = (output[takenAs .. kind] or 0) + total
			output[totalName] = output[totalName] + total
			if breakdown then
				local function addRow(name, finalType)
					breakdown[name] = breakdown[name] or createTable(nil, getColumns(source, finalType))
					t_insert(breakdown[name].rowList, {
						source = source,
						type = damageType,
						type2 = finalType,
						base = s_format("%.1f", value),
						conv = s_format("x %.2f%%", percent),
						mult = s_format("x %.2f", mult),
						total = s_format("%.1f", total),
					})
				end
				addRow(totalName, takenAs)
				addRow(takenAs .. kind)
			end
		end
	end
end

-- How damage over time is spread over life, mana and energy shield
local function splitDegen(actor, damageType, degen)
	local output = actor.output
	local fromMana = (output[damageType .. "MindOverMatter"] + output.sharedMindOverMatter) / 100
	if output.EnergyShieldRegenRecovery <= 0 then
		return { Life = degen * (1 - fromMana), Mana = degen * fromMana, EnergyShield = 0 }
	end
	local bypass = output[damageType .. "EnergyShieldBypass"] / 100
	local result = { Mana = degen * bypass * fromMana }
	if actor.modDB:Flag(nil, "EnergyShieldProtectsMana") then
		result.Life = degen * (1 - fromMana)
		result.EnergyShield = degen * (1 - bypass) * fromMana
	else
		result.Life = degen * bypass * (1 - fromMana)
		result.EnergyShield = degen * (1 - bypass)
	end
	return result
end

local pools = {
	Life = { label = "Life", recoup = "LifeRecoupRecoveryAvg", loss = "LifeLossLostAvg" },
	Mana = { label = "Mana", recoup = "ManaRecoupRecoveryAvg" },
	EnergyShield = { label = "Energy Shield", recoup = "EnergyShieldRecoupRecoveryAvg" },
	Ward = { label = "Runic Ward", hasNoDegen = true },
}

-- Regeneration minus damage over time.
---@param prefix string For the outputs
---@param degens table<string, number> By damage type
---@param order string[] Pools in the order that the breakdown lists them
---@param includesHits boolean? Whether to count what hits make you recoup and lose over time
local function setNetRegen(actor, prefix, degens, order, includesHits)
	local output, breakdown = actor.output, actor.breakdown
	local rows, totals = { Life = { }, Mana = { }, EnergyShield = { } }, { Life = 0, Mana = 0, EnergyShield = 0 }
	for _, damageType in ipairs(rules.damageTypes) do
		if degens[damageType] then
			for pool, degen in pairs(splitDegen(actor, damageType, degens[damageType])) do
				totals[pool] = totals[pool] + degen
				t_insert(rows[pool], { type = damageType, degen = s_format("%.2f", degen) })
			end
		end
	end
	local netTotal, summary = 0, { }
	for index, name in ipairs(order) do
		local pool = pools[name]
		local label = pool.label:lower()
		local regen = output[name .. "RegenRecovery"]
		local recoup = includesHits and pool.recoup and output[pool.recoup] or 0
		local loss = includesHits and pool.loss and output[pool.loss] or 0
		local net = regen + recoup - (totals[name] or 0) - loss
		output[prefix .. "Net" .. name .. "Regen"] = net
		netTotal = netTotal + net
		if breakdown then
			local lines = { s_format("%.1f ^8(total %s regen)", regen, label) }
			if not pool.hasNoDegen then
				local result = createTable("Total " .. pool.label .. " Degen", { { "type", "Type" }, { "degen", "Degen" } })
				result.rowList = rows[name]
				if recoup ~= 0 then
					t_insert(lines, s_format("+ %.1f ^8(average %s recoup)", recoup, label))
				end
				t_insert(lines, s_format("- %.1f ^8(total %s degen)", totals[name], label))
				if loss ~= 0 then
					t_insert(lines, s_format("- %.1f ^8(average life lost over time)", loss))
				end
				t_insert(lines, s_format("= %.1f", net))
				for _, line in ipairs(lines) do
					t_insert(result, line)
				end
				lines = result
			end
			breakdown[prefix .. "Net" .. name .. "Regen"] = lines
			t_insert(summary, s_format("%sNet %s Regen: %.1f", index > 1 and "+ " or "", pool.label, net))
		end
	end
	output[prefix .. "TotalNetRegen"] = netTotal
	if breakdown then
		t_insert(summary, s_format("= Total Net Regen: %.1f", netTotal))
		breakdown[prefix .. "TotalNetRegen"] = summary
	end
end

function steps.buildDegens(env, actor)
	local modDB, output = actor.modDB, actor.output
	output.TotalBuildDegen = 0
	for _, damageType in ipairs(rules.damageTypes) do
		local value = modDB:Sum("BASE", nil, damageType .. "Degen")
		if value > 0 then
			addDegen(actor, "BuildDegen", "TotalBuildDegen", damageType, value)
		end
	end
	if output.TotalBuildDegen == 0 then
		output.TotalBuildDegen = nil
		return
	end
	local degens = { }
	for _, damageType in ipairs(rules.damageTypes) do
		degens[damageType] = output[damageType .. "BuildDegen"]
	end
	setNetRegen(actor, "", degens, { "Life", "Mana", "EnergyShield", "Ward" })
end

-- How likely it is doesn't matter here: the damage is what one ailment does
local function canInflict(actor, ailment)
	local modDB, output = actor.modDB, actor.output
	if output["Self" .. ailment.name .. "Effect"] == 0 or output["Self" .. ailment.name .. "Duration"] == 0 or output[ailment.name .. "AvoidChance"] >= 100 then
		return false
	end
	return actor.enemy.modDB:Sum("BASE", nil, unpack(ailment.chances)) > 0
		or ailment.isFromCrits and output.EnemyCritChance > rules.enemyCritAilmentThreshold and not modDB:Flag(nil, "CritsOnYouDontAlwaysApplyElementalAilments")
end

local function addEnemyAilments(actor)
	local enemyDB, output = actor.enemy.modDB, actor.output
	local critEffect = 1 + output.EnemyCritChance / 100 * 0.5 * (1 - output.CritExtraDamageReduction / 100)
	for _, ailment in ipairs(rules.enemyAilments) do
		if canInflict(actor, ailment) then
			local damage = 0
			for _, damageType in ipairs(ailment.allDamageFlag and enemyDB:Flag(nil, ailment.allDamageFlag) and rules.damageTypes or ailment.sources) do
				damage = damage + output[damageType .. "TakenDamage"]
			end
			local value = damage * data.misc[ailment.name .. "PercentBase"] * (critEffect / output.EnemyCritEffect) * output["Self" .. ailment.name .. "Effect"] / 100
			if value > 0 then
				addDegen(actor, "EnemyDegen", "TotalDegen", ailment.damageType, value, ailment.name)
			end
		end
	end
end

function steps.enemyDegens(env, actor)
	local output = actor.output
	local fromBuild = output.TotalBuildDegen or 0
	output.TotalDegen = fromBuild
	if settings.getCategory(env) == "DamageOverTime" then
		for _, damageType in ipairs(rules.damageTypes) do
			local value, source = settings.getEnemySetting(env, "enemy" .. damageType .. "Damage")
			if value > 0 then
				addDegen(actor, "EnemyDegen", "TotalDegen", damageType, value, source)
			end
		end
	else
		addEnemyAilments(actor)
	end
	if output.TotalDegen == fromBuild then
		output.TotalDegen = nil
		return
	end
	local degens = { }
	for _, damageType in ipairs(rules.damageTypes) do
		local degen = (output[damageType .. "BuildDegen"] or 0) + (output[damageType .. "EnemyDegen"] or 0)
		degens[damageType] = degen ~= 0 and degen or nil
	end
	setNetRegen(actor, "Comprehensive", degens, { "Life", "Mana", "Ward", "EnergyShield" }, true)
end

return steps
