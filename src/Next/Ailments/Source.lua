-- Path of Building
--
-- Module: Ailment Source
-- The damage of a hit that an ailment comes from.
--
local ipairs = ipairs
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Ailments/Data")

local source = { }

-- Hits that don't deal damage can still have one ailment
function source.isAllowed(skill, flags, ailment)
	return not flags.fakeHit or skill.fakeHitAilment == ailment
end

---@param defaults table<string, boolean> Damage types that the ailment comes from without any modifiers
local function canInflict(skill, flags, hit, ailment, damageType, defaults)
	if not hit.offence.canDeal[damageType] or not source.isAllowed(skill, flags, ailment) then
		return false
	end
	local modList, cfg = skill.skillModList, hit.pass.cfg
	local ailmentData = data.nonDamagingAilment[ailment]
	if defaults[damageType] or ailmentData and ailmentData.associatedType == damageType then
		return not modList:Flag(cfg, damageType .. "Cannot" .. ailment) and not modList:Flag(cfg, "Cannot" .. ailment)
	end
	return modList:Flag(cfg, damageType .. "Can" .. ailment) or modList:Flag(cfg, "Can" .. ailment)
end

local function getTypes(skill, flags, hit, ailment, defaults)
	local types = { }
	for _, damageType in ipairs(rules.damageTypes) do
		if canInflict(skill, flags, hit, ailment, damageType, defaults) then
			types[#types + 1] = damageType
		end
	end
	return types
end

---@return number hit, number crit Average damage against the enemy
function source.getAverage(skill, flags, hit, ailment, defaults)
	local output, ignoresCrits = hit.pass.output, skill.skillModList:Flag(hit.pass.cfg, "AilmentsAreNeverFromCrit")
	local normal, crit = 0, 0
	for _, damageType in ipairs(getTypes(skill, flags, hit, ailment, defaults)) do
		normal = normal + output[damageType .. "HitAverage"]
		crit = crit + (ignoresCrits and 0 or output[damageType .. "CritAverage"])
	end
	return normal, crit
end

-- Damage of each type that counts, before the enemy's defences. Overrides are for the values that the configuration sets.
---@param add fun(damageType: string, more: number, hitOverride: number?, critOverride: number?)
local function eachType(skill, flags, hit, ailment, defaults, add)
	local modList, cfg = skill.skillModList, hit.pass.cfg
	for _, damageType in ipairs(getTypes(skill, flags, hit, ailment, defaults)) do
		add(damageType, modList:More(cfg, damageType .. ailment .. "Buildup"), modList:Override(cfg, ailment .. damageType .. "HitDamage"), modList:Override(cfg, ailment .. damageType .. "CritDamage"))
	end
end

---@param isAfterMitigation boolean?
---@return { hitMin: number, hitMax: number, critMin: number, critMax: number }
function source.getRange(skill, flags, hit, ailment, defaults, isAfterMitigation)
	local output, ignoresCrits = hit.pass.output, skill.skillModList:Flag(hit.pass.cfg, "AilmentsAreNeverFromCrit")
	local range = { hitMin = 0, hitMax = 0, critMin = 0, critMax = 0 }
	eachType(skill, flags, hit, ailment, defaults, function(damageType, more, hitOverride, critOverride)
		more = more * (isAfterMitigation and output[damageType .. "EffMult"] or 1)
		local min, max = (hitOverride or output[damageType .. "StoredHitMin"] or 0) * more, (hitOverride or output[damageType .. "StoredHitMax"] or 0) * more
		range.hitMin, range.hitMax = range.hitMin + min, range.hitMax + max
		output[ailment .. damageType .. "Min"] = min
		output[ailment .. damageType .. "Max"] = max
		if not ignoresCrits then
			range.critMin = range.critMin + (critOverride or output[damageType .. "StoredCritMin"] or 0) * more
			range.critMax = range.critMax + (critOverride or output[damageType .. "StoredCritMax"] or 0) * more
		end
	end)
	return range
end

-- The same for buildup, always after the enemy's defences, with the average
---@return table range As from getRange, with hitAverage, critAverage and average
function source.getBuildupRange(skill, flags, hit, ailment, defaults)
	local output, ignoresCrits = hit.pass.output, skill.skillModList:Flag(hit.pass.cfg, "AilmentsAreNeverFromCrit")
	local range = { hitMin = 0, hitMax = 0, hitAverage = 0, critMin = 0, critMax = 0, critAverage = 0 }
	eachType(skill, flags, hit, ailment, defaults, function(damageType, more, hitOverride, critOverride)
		local taken = output[damageType .. "EffMult"] or 1
		local min, average = hitOverride or output[damageType .. "StoredHitMin"] or 0, hitOverride or output[damageType .. "HitAverage"] or 0
		range.hitMin = range.hitMin + min * more * taken
		range.hitMax = range.hitMax + (hitOverride or output[damageType .. "StoredHitMax"] or 0) * more * taken
		range.hitAverage = range.hitAverage + average * more
		output[ailment .. damageType .. "Min"] = min * more
		-- CalcOffence puts the average here
		output[ailment .. damageType .. "Max"] = average * more
		if not ignoresCrits then
			range.critMin = range.critMin + (critOverride or output[damageType .. "StoredCritMin"] or 0) * more * taken
			range.critMax = range.critMax + (critOverride or output[damageType .. "StoredCritMax"] or 0) * more * taken
			range.critAverage = range.critAverage + (critOverride or output[damageType .. "CritAverage"] or 0) * more
		end
	end)
	range.average = ignoresCrits and range.hitAverage or range.hitAverage * (1 - output.CritChance / 100) + range.critAverage * output.CritChance / 100
	return range
end

-- Lines for an output, after the ones that are there already
local function continueLines(breakdown, name, label)
	local lines = breakdown[name] or { }
	breakdown[name] = lines
	if lines[1] then
		t_insert(lines, "")
	end
	if label then
		t_insert(lines, label .. ":")
	end
	return lines
end

local function addChanceLines(lines, onHit, onCrit, critChance)
	t_insert(lines, s_format("Chance on Non-crit: %d%%", onHit))
	t_insert(lines, s_format("Chance on Crit: %d%%", onCrit))
	if onHit ~= onCrit then
		t_insert(lines, "Combined chance:")
		t_insert(lines, s_format("%d x (1 - %.4f) ^8(chance from non-crits)", onHit, critChance / 100))
		t_insert(lines, s_format("+ %d x %.4f ^8(chance from crits)", onCrit, critChance / 100))
		t_insert(lines, s_format("= %.2f", onHit * (1 - critChance / 100) + onCrit * critChance / 100))
	end
end

---@param parts { damage: number, share: number, base: number, name: string, text: string }[] For hits and critical hits
local function addDamageLines(lines, ailment, parts, base, dealt, isSame)
	if isSame then
		t_insert(lines, "Total base DPS per " .. ailment .. ":")
		t_insert(lines, s_format("%.1f ^8(source damage)", parts[1].damage))
	else
		for index, part in ipairs(parts) do
			if part.base > 0 then
				t_insert(lines, "Damage from " .. part.name .. ":")
				t_insert(lines, s_format("%.1f ^8(source damage from " .. part.text .. ")", part.damage))
				t_insert(lines, s_format("x %.3f ^8(portion of instances created by " .. part.text .. ")", part.share))
				if dealt == 1 or parts[3 - index].base ~= 0 then
					t_insert(lines, s_format("= %.1f", part.base))
				end
			end
		end
		if parts[1].base > 0 and parts[2].base > 0 then
			t_insert(lines, "Total base DPS per " .. ailment .. ":")
			t_insert(lines, s_format("%.1f + %.1f", parts[1].base, parts[2].base))
			if dealt == 1 then
				t_insert(lines, s_format("= %.1f", base))
			end
		end
	end
	if dealt > 1 then
		t_insert(lines, s_format("x %.2f ^8(inflicting as though dealing more damage)", dealt))
		t_insert(lines, s_format("= %.1f", base * dealt))
	end
end

-- Damage that an ailment comes from on average. Also sets the chance of the ailment.
---@param critChance number Chance that the ailment that counts is from a critical hit
---@param isHidden boolean? Leaves it out of the breakdown
function source.getDamage(skill, hit, ailment, critChance, hitDamage, critDamage, isHidden)
	local output, breakdown = hit.pass.output, not isHidden and hit.pass.breakdown
	local onHit, onCrit = output[ailment .. "ChanceOnHit"], output[ailment .. "ChanceOnCrit"]
	local fromHit, fromCrit = onHit * (1 - critChance / 100), onCrit * critChance / 100
	local chance = fromHit + fromCrit
	output[ailment .. "Chance"] = chance
	-- Not a number when there is no chance
	local hitBase, critBase = hitDamage * fromHit / chance, critDamage * fromCrit / chance
	local base = hitBase + critBase
	if breakdown then
		local label = hit.offence.isAttack and hit.pass.label
		if chance ~= 0 then
			addChanceLines(continueLines(breakdown, ailment .. "Chance", label), onHit, onCrit, critChance)
		end
		if base > 0 then
			addDamageLines(continueLines(breakdown, ailment .. "DPS", label), ailment, {
				{ damage = hitDamage, share = fromHit / chance, base = hitBase, name = "Non-crits", text = "non-crits" },
				{ damage = critDamage, share = fromCrit / chance, base = critBase, name = "Crits", text = "crits" },
			}, base, skill.skillModList:More(hit.pass.cfg, ailment .. "AsThoughDealing"), hitDamage == critDamage or output.CritChance == 0)
		end
	end
	return base
end

return source
