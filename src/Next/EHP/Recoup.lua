-- Path of Building
--
-- Module: EHP Recoup
-- What is recovered or lost over time because of the hits of the enemy.
--
local ipairs = ipairs
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/EHP/Data")
local settings = LoadModule("Next/EHP/Settings")

local steps = { }

-- Damage that is recouped for a pool, as { percent, damage, label }.
-- Recoup of only elemental damage is missing, because CalcDefence never works out how much of it there is.
local function getRecoupSources(output, pool, total)
	local sources = { }
	local general = output[pool .. "Recoup"] or 0
	if general > 0 then
		t_insert(sources, { percent = general, damage = total, label = "" })
	end
	for _, damageType in ipairs(rules.damageTypes) do
		local percent, damage = output[damageType .. pool .. "Recoup"] or 0, output[damageType .. "RecoupableDamageTaken"]
		if percent > 0 and damage > 0 then
			t_insert(sources, { percent = percent, damage = damage, label = damageType .. " " })
		end
	end
	return sources
end

-- Regeneration of one pool that also recovers another one does the same with mitigated damage. Later pools are the only ones that can get it.
local function shareMitigated(actor, shared, index, amount, duration)
	local modDB, output = actor.modDB, actor.output
	local pool = rules.recoupedPools[index]
	for other = index + 1, #rules.recoupedPools do
		local to = rules.recoupedPools[other]
		if modDB:Flag(nil, pool .. "RegenerationRecovers" .. to) and not modDB:Flag(nil, "UnaffectedBy" .. to .. "Regen")
			and not modDB:Flag(nil, "No" .. to .. "Regen") and not modDB:Flag(nil, "CannotGain" .. to) then
			shared[to] = { amount = amount * output[to .. "RecoveryRateMod"] / output[pool .. "RecoveryRateMod"], duration = duration }
		end
	end
end

-- survivalTime: only for the average, where recoup goes on after the last hit
local function describeRecoup(sources, total, recouped, recoupTime, mitigated, perSecond, survivalTime)
	local lines = { }
	for index, source in ipairs(sources) do
		if index > 1 then
			t_insert(lines, "")
		end
		-- CalcDefence shows the damage of all types, also when only one type counts. Kept.
		t_insert(lines, s_format("%s%d ^8(total %sdamage taken during ehp calcs)", index > 1 and "+" or "", total, source.label))
		t_insert(lines, s_format("* %.2f ^8(percent of damage recouped)", source.percent / 100))
	end
	t_insert(lines, s_format("= %d ^8(total damage recoup amount)", recouped))
	local function addTime(duration, ending)
		if survivalTime then
			t_insert(lines, s_format("/ %.2f ^8(total time of the recoup (survival time + %d seconds)%s", survivalTime + duration, duration, ending))
		else
			t_insert(lines, s_format("/ %.2f ^8(over %d seconds)", duration, duration))
		end
	end
	addTime(recoupTime, ")")
	for _, part in ipairs(mitigated) do
		if part.isShared or part.amount > 0 then
			t_insert(lines, s_format("+ %.2f ^8(total damage mitigated pseudo recoup amount)", part.amount))
			addTime(part.duration, "")
		end
	end
	t_insert(lines, s_format("= %.2f per second ^8", perSecond))
	return lines
end

function steps.recoup(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	if output.anyRecoup <= 0 or settings.getCategory(env) == "DamageOverTime" then
		return
	end
	local total = 0
	for _, damageType in ipairs(rules.damageTypes) do
		total = total + output[damageType .. "RecoupableDamageTaken"]
	end
	local mitigatedDamage = output.NumberOfMitigatedDamagingHits * (output.PhysicalTakenDamage - output.PhysicalTakenHit)
	local shared = { }
	for index, pool in ipairs(rules.recoupedPools) do
		local recoupTime = (modDB:Flag(nil, "4Second" .. pool .. "Recoup") or modDB:Flag(nil, "4SecondRecoup")) and 4 or 8
		local sources, recouped = getRecoupSources(output, pool, total), 0
		for _, source in ipairs(sources) do
			recouped = recouped + source.percent / 100 * source.damage
		end
		local name = "PhysicalDamageMitigated" .. pool .. "PseudoRecoup"
		local amount, duration = (output[name] or 0) / 100 * mitigatedDamage, output[name .. "Duration"] or 4
		if amount ~= 0 then
			shareMitigated(actor, shared, index, amount, duration)
		end
		local mitigated = { { amount = modDB:Flag(nil, "UnaffectedBy" .. pool .. "Regen") and 0 or amount, duration = duration } }
		if shared[pool] then
			t_insert(mitigated, { amount = shared[pool].amount, duration = shared[pool].duration, isShared = true })
		end
		local maximum, average = recouped / recoupTime, recouped / (output.EHPSurvivalTime + recoupTime)
		for _, part in ipairs(mitigated) do
			maximum = maximum + part.amount / part.duration
			average = average + part.amount / (output.EHPSurvivalTime + part.duration)
		end
		output["Total" .. pool .. "RecoupRecovery"] = recouped
		output["Total" .. pool .. "PseudoRecoup"] = mitigated[1].amount
		output[pool .. "RecoupRecoveryMax"] = maximum
		output[pool .. "RecoupRecoveryAvg"] = average
		if breakdown then
			breakdown[pool .. "RecoupRecoveryMax"] = describeRecoup(sources, total, recouped, recoupTime, mitigated, maximum)
			breakdown[pool .. "RecoupRecoveryAvg"] = describeRecoup(sources, total, recouped, recoupTime, mitigated, average, output.EHPSurvivalTime)
		end
	end
end

-- Life loss that was prevented and is lost over 4 seconds instead
function steps.petrifiedBlood(env, actor)
	local modDB, output, breakdown = actor.modDB, actor.output, actor.breakdown
	local later, laterBelowHalf = output.LifeLossLostOverTime, output.LifeBelowHalfLossLostOverTime
	if output.preventedLifeLossTotal <= 0 or not later then
		return
	end
	local share = modDB:Sum("BASE", nil, "LifeLossLost") / 100
	local shareBelowHalf = modDB:Sum("BASE", nil, "LifeLossBelowHalfLost") / 100
	local total = later * share + laterBelowHalf * shareBelowHalf
	local function setLoss(name, time, label)
		output[name] = total / time
		if breakdown then
			local lines = { }
			breakdown[name] = lines
			if later ~= 0 then
				t_insert(lines, s_format("( %d ^8(total damage prevented by Grasping Wounds / Sacrifice of Flesh)", later))
				if share ~= 0 then
					t_insert(lines, s_format("* %.2f ^8(percent of damage taken from Sacrifice of Flesh)", share))
				end
			end
			if laterBelowHalf ~= 0 then
				t_insert(lines, s_format("%s %d ^8(total damage prevented by petrified blood)", later ~= 0 and "+" or "(", laterBelowHalf))
				t_insert(lines, s_format("* %.2f ^8(percent of damage taken from petrified blood)", shareBelowHalf))
			end
			t_insert(lines, s_format(") / %.2f ^8(%s)", time, label))
			t_insert(lines, s_format("= %.2f per second", output[name]))
		end
	end
	setLoss("LifeLossLostMax", 4, "over 4 seconds")
	setLoss("LifeLossLostAvg", output.EHPSurvivalTime + 4, "total time of the degen (survival time + 4 seconds)")
end

function steps.netRecovery(env, actor)
	local output, breakdown = actor.output, actor.breakdown
	local hasRecoup, losesLifeLater = (output.LifeRecoupRecoveryAvg or 0) > 0, output.preventedLifeLossTotal > 0
	if not hasRecoup and not losesLifeLater then
		return
	end
	output.showNetRecoup = hasRecoup and losesLifeLater or nil
	for _, kind in ipairs({ "Max", "Avg" }) do
		local name = "netLifeRecoupAndLossLostOverTime" .. kind
		local recouped, lost = output["LifeRecoupRecovery" .. kind] or 0, output["LifeLossLost" .. kind] or 0
		output[name] = recouped - lost
		if breakdown and output.showNetRecoup then
			breakdown[name] = {
				s_format("%.2f ^8(total life recouped per second)", recouped),
				s_format("- %.2f ^8(total life taken over time per second)", lost),
				s_format("= %.2f per second", output[name]),
			}
		end
	end
end

return steps
