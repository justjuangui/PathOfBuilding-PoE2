-- Path of Building
--
-- Module: EHP Breakdown
-- Tables and lists that several EHP breakdowns share.
--
local ipairs = ipairs
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/EHP/Data")

local breakdowns = { }

-- A breakdown with columns. columns: { key, label } pairs
function breakdowns.createTable(label, columns)
	local result = { label = label, rowList = { }, colList = { } }
	for _, column in ipairs(columns) do
		t_insert(result.colList, { label = column[2], key = column[1] })
	end
	return result
end

-- Adds what a hit takes from each pool, and what is left of it
---@param lines table
---@param pools table What is left after the hit, from Damage.lua
function breakdowns.addDrainedPools(lines, pools, output)
	local function add(color, label, amount, remaining)
		t_insert(lines, s_format("\t%d " .. colorCodes[color] .. label .. " ^7(%d remaining)", amount, remaining))
	end
	local function addPart(color, label, maximum, remaining)
		add(color, label, maximum - remaining, remaining)
	end
	for _, protector in ipairs(rules.protectors) do
		local life = output[protector.life]
		if life and life > 0 then
			addPart("GEM", protector.label, life, pools.protectors[protector.key].remaining)
		end
	end
	for _, damageType in ipairs(rules.damageTypes) do
		local taken = pools.lost[damageType].aegis
		if taken then
			add("GEM", damageType .. " Aegis charge", taken, pools.aegis[damageType])
		end
	end
	if output.sharedElementalAegis ~= pools.aegis.sharedElemental then
		addPart("GEM", "Elemental Aegis charge", output.sharedElementalAegis, pools.aegis.sharedElemental)
	end
	if output.sharedAegis > 0 then
		addPart("GEM", "Shared Aegis charge", output.sharedAegis, pools.aegis.shared)
	end
	local eternalLifePrevented = 0
	for _, damageType in ipairs(rules.damageTypes) do
		local lost = pools.lost[damageType]
		eternalLifePrevented = eternalLifePrevented + (lost.eternalLifePrevented or 0)
		if lost.guard then
			t_insert(lines, s_format("\n\t%d " .. colorCodes.SCOURGE .. "%s Guard charge ^7(%d remaining)", lost.guard, damageType, pools.guard[damageType]))
		end
	end
	if output.sharedGuardAbsorb and output.sharedGuardAbsorb > 0 then
		addPart("SCOURGE", "Shared Guard charge", output.sharedGuardAbsorb, pools.guard.shared)
	end
	if output.EnergyShieldRecoveryCap ~= pools.energyShield and output.EnergyShieldRecoveryCap > 0 then
		addPart("ES", "Energy Shield", output.EnergyShieldRecoveryCap, pools.energyShield)
	end
	if eternalLifePrevented > 0 then
		t_insert(lines, s_format("\t%d " .. colorCodes.POSITIVE .. "Life change prevented by Eternal Life", eternalLifePrevented))
	end
	if output.ManaUnreserved and output.ManaUnreserved ~= pools.mana and output.ManaUnreserved > 0 then
		addPart("MANA", "Mana", output.ManaUnreserved, pools.mana)
	end
	if pools.lostLater + pools.lostLaterBelowHalf > 0 then
		t_insert(lines, s_format("\t%d " .. colorCodes.LIFE .. "Life ^7Loss Prevented", pools.lostLater + pools.lostLaterBelowHalf))
	end
	addPart("LIFE", "Life", output.LifeRecoverable, pools.life)
	if output.Ward and output.Ward > 0 then
		addPart("WARD", "Runic Ward", output.Ward, pools.ward)
	end
	if pools.overkill >= 1 then
		t_insert(lines, s_format("\t%d " .. colorCodes.NEGATIVE .. "Overkill damage", pools.overkill))
	end
end

return breakdowns
