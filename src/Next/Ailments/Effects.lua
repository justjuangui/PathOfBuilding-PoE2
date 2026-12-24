-- Path of Building
--
-- Module: Ailment Effects
-- How strong chill and shock are and how long they last, knockback, and stun.
--
local ipairs = ipairs
local m_floor = math.floor
local m_min = math.min
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Ailments/Data")
local source = LoadModule("Next/Ailments/Source")
local createStep = LoadModule("Next/Ailments/Step")

local steps = { }

steps.chillingAreas = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, cfg, output = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, hit.pass.output
	if skill.skillTypes[SkillType.ChillingArea] or skill.skillTypes[SkillType.NonHitChill] then
		local chill = data.nonDamagingAilment.Chill
		local inc, more = modList:Sum("INC", cfg, "EnemyChillMagnitude", "AilmentMagnitude"), modList:More(cfg, "EnemyChillMagnitude")
		local maximum = modList:Override(nil, "ChillMax") or chill.max
		flags.chill = true
		output.ChillEffectMod = (1 + inc / 100) * more
		output.ChillDurationMod = 1 + modList:Sum("INC", cfg, "EnemyChillDuration", "EnemyAilmentDuration", "EnemyElementalAilmentDuration") / 100
		output.ChillSourceEffect = m_min(maximum, m_floor(chill.default * output.ChillEffectMod))
		local breakdown = hit.pass.breakdown
		if breakdown then
			breakdown.DotChill = { }
			breakdown.multiChain(breakdown.DotChill, {
				label = s_format("Effect of Chill: ^8(capped at %d%%)", maximum),
				base = s_format("%d%% ^8(base)", chill.default),
				{ "%.2f ^8(increased/reduced effect of chill)", 1 + inc / 100 },
				{ "%.2f ^8(more/less effect of chill)", more },
				total = s_format("= %.0f%%", output.ChillSourceEffect),
			})
		end
	end
	-- Hits only build up to a freeze, so there is nothing else to work out for one
	output.FreezeDurationMod = 1 + modList:Sum("INC", cfg, "EnemyFreezeDuration", "EnemyAilmentDuration", "EnemyElementalAilmentDuration") / 100
		+ enemyDB:Sum("INC", nil, "SelfFreezeDuration", "SelfElementalAilmentDuration", "SelfAilmentDuration", "HoarfrostFreezeDuration") / 100
end)

-- The effects that the breakdown shows, from low to high
---@param shown { current: number, desired: number, maximum: number, minimum: number }
local function getShownEffects(rule, effect, shown)
	local effects = { }
	for index, value in ipairs(rule.effects) do
		effects[index] = value
	end
	t_insert(effects, shown.minimum)
	t_insert(effects, effect)
	if not isValueInArray(effects, shown.maximum) then
		t_insert(effects, shown.maximum)
	end
	if shown.current > 0 and not isValueInArray(effects, shown.current) then
		t_insert(effects, shown.current)
	end
	if shown.desired > 0 and shown.current == 0 and not isValueInArray(effects, shown.desired) then
		t_insert(effects, shown.desired)
	end
	table.sort(effects)
	return effects
end

-- A table with the ailment threshold that an enemy can have for each effect
local function addEffectTable(env, actor, hit, rule, damage, enemyThreshold)
	local ailmentData, effectMod, total = data.nonDamagingAilment[rule.name], hit.pass.output[rule.name .. "EffectMod"], actor.output
	local maximum = total["Maximum" .. rule.name] or ailmentData.max
	local shown = {
		maximum = maximum,
		minimum = ailmentData.min,
		current = m_max(m_min(total["Current" .. rule.name] or 0, maximum), 0),
		desired = m_max(m_min(actor.enemy.modDB:Sum("BASE", nil, "Desired" .. rule.name .. "Val"), maximum), 0),
	}
	local lines, scale = hit.pass.breakdown[rule.name .. "DPS"], 10 ^ ailmentData.precision
	lines.label = "Resulting ailment effect" .. (shown.current > 0 and rule.showsCurrent and s_format(" ^8(with a ^7%s%% ^8%s on the enemy)^7", shown.current, rule.name) or "")
	lines.colList = { { label = "Ailment Threshold", key = "thresh" }, { label = rule.name .. " Effect", key = "effect" } }
	lines.rowList = { }
	for _, effect in ipairs(getShownEffects(rule, rule.getEffect(damage / enemyThreshold, effectMod), shown)) do
		local threshold = rule.getThreshold(damage, effect, effectMod)
		local value = m_floor(effect * scale) / scale
		local labels = { }
		if effect == m_floor(effect) and value ~= 0 then
			for _, name in ipairs({ "current", "desired", "maximum", "minimum" }) do
				if value == shown[name] then
					t_insert(labels, name)
				end
			end
		end
		t_insert(lines.rowList, {
			effect = s_format("%." .. ailmentData.precision .. "f%%", value) .. (labels[1] and " ^8(" .. table.concat(labels, ", ") .. ")" or ""),
			thresh = s_format("%d", threshold) .. (m_floor(threshold + 0.5) == m_floor(enemyThreshold + 0.5) and s_format(" ^8(%s)", env.configInput.enemyIsBoss) or ""),
		})
	end
end

local function addDurationLines(hit, ailment, base, inc, more)
	local debuffMult, duration = hit.offence.debuffDurationMult, hit.pass.output[ailment .. "Duration"]
	if duration == base then
		return
	end
	local lines = hit.offence.isAttack and { hit.pass.label .. ":" } or { }
	t_insert(lines, s_format("%.2fs ^8(base duration)", base))
	if inc ~= 0 then
		t_insert(lines, s_format("x %.2f ^8(increased/reduced duration)", 1 + inc / 100))
	end
	if more ~= 1 then
		t_insert(lines, s_format("x %.2f ^8(more/less duration)", more))
	end
	if debuffMult ~= 1 then
		t_insert(lines, s_format("/ %.2f ^8(debuff expires slower/faster)", 1 / debuffMult))
	end
	t_insert(lines, s_format("= %.2fs", duration))
	hit.pass.breakdown[ailment .. "Duration"] = lines
end

steps.nonDamaging = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, cfg, output = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, hit.pass.output
	for _, rule in ipairs(rules.nonDamaging) do
		local ailment = rule.name
		if output[ailment .. "ChanceOnHit"] + output[ailment .. "ChanceOnCrit"] > 0 then
			if actor.breakdown then
				actor.breakdown[ailment .. "EffectMod"] = { rules.getModeLine(env) }
			end
			local onHit, onCrit = source.getAverage(skill, flags, hit, ailment, data.defaultAilmentDamageTypes[ailment].ScalesFrom)
			local damage = source.getDamage(skill, hit, ailment, output.CritChance, onHit, onCrit) * modList:More(cfg, ailment .. "AsThoughDealing")
			if damage > 0 then
				flags[ailment:lower()] = true
				local base = data.nonDamagingAilment[ailment].duration
				local inc = modList:Sum("INC", cfg, "Enemy" .. ailment .. "Duration", "EnemyElementalAilmentDuration", "EnemyAilmentDuration") + enemyDB:Sum("INC", nil, "Self" .. ailment .. "Duration", "SelfElementalAilmentDuration", "SelfAilmentDuration")
				local more = modList:More(cfg, "Enemy" .. ailment .. "Duration", "EnemyElementalAilmentDuration", "EnemyAilmentDuration") * enemyDB:More(nil, "Self" .. ailment .. "Duration", "SelfElementalAilmentDuration", "SelfAilmentDuration")
				output[ailment .. "Duration"] = base * (1 + inc / 100) * more * hit.offence.debuffDurationMult
				output[ailment .. "EffectMod"] = calcLib.mod(modList, cfg, "Enemy" .. ailment .. "Magnitude", "AilmentMagnitude") * calcLib.mod(enemyDB, cfg, "Self" .. ailment .. "Magnitude", "AilmentMagnitude")
				if hit.pass.breakdown then
					addEffectTable(env, actor, hit, rule, damage, hit.offence.enemyThreshold)
					addDurationLines(hit, ailment, base, inc, more)
				end
			end
		end
	end
end)

-- Skills always knock back or never do
steps.knockbackChance = createStep(function(env, actor, skill, flags, hit)
	local chance = skill.skillModList:Flag(hit.pass.cfg, "Knockback") and 100 or 0
	hit.pass.output.KnockbackChanceOnHit = chance
	hit.pass.output.KnockbackChanceOnCrit = chance
end)

steps.knockback = createStep(function(env, actor, skill, flags, hit)
	local output, critPart = hit.pass.output, hit.pass.output.CritChance / 100
	output.KnockbackChance = m_min(100, output.KnockbackChanceOnHit * (1 - critPart) + output.KnockbackChanceOnCrit * output.CritChance / 100 + actor.enemy.modDB:Sum("BASE", nil, "SelfKnockbackChance"))
	if output.KnockbackChance > 0 then
		output.KnockbackDistance = round(4 * calcLib.mod(skill.skillModList, hit.pass.cfg, "EnemyKnockbackDistance"))
		if hit.pass.breakdown then
			hit.pass.breakdown.KnockbackDistance = { radius = output.KnockbackDistance }
		end
	end
end)

---@param stun { base: number, inc: number, onCrit: number, more: number, doubleChance: number, recovery: number, average: number, min: number, max: number }
local function addStunLines(calcs, actor, breakdown, stun, critChance)
	local lines = { s_format("%.2fs ^8(base duration)", stun.base) }
	if stun.inc ~= 0 or stun.onCrit ~= 0 and critChance ~= 0 then
		t_insert(lines, s_format("x %.2f ^8(increased/reduced stun duration)", 1 + (stun.inc + stun.onCrit * critChance / 100) / 100))
	end
	if stun.more ~= 1 then
		t_insert(lines, s_format("x %.2f ^8(more/less stun duration)", stun.more))
	end
	if stun.doubleChance ~= 0 then
		t_insert(lines, s_format("x %.2f ^8(chance to double stun duration)", 1 + stun.doubleChance / 100))
	end
	if stun.recovery ~= 0 then
		t_insert(lines, s_format("/ %.2f ^8(increased/reduced enemy stun recovery)", 1 + stun.recovery / 100))
	end
	local function addRange(divisor)
		if stun.min ~= stun.max then
			t_insert(lines, s_format("(minimum: %.2fs, maximum: %.2fs)", stun.min / divisor, stun.max / divisor))
		end
	end
	t_insert(lines, s_format("= %.2fs", stun.average))
	addRange(1)
	local actionSpeed = calcs.actionSpeedMod(actor.enemy)
	if actionSpeed ~= 1 then
		t_insert(lines, s_format("/ %.2f ^8(enemy action speed)", actionSpeed))
		t_insert(lines, s_format("= %.2fs (note that for effects that care about duration this is ignored)", stun.average / actionSpeed))
		addRange(actionSpeed)
	end
	breakdown.EnemyStunDuration = lines
end

steps.stun = createStep(function(env, actor, skill, flags, hit)
	local modList, enemyDB, cfg, output = skill.skillModList, actor.enemy.modDB, hit.pass.cfg, hit.pass.output
	local reduced = -modList:Sum("INC", cfg, "EnemyStunThreshold")
	if reduced > 75 then
		-- Less and less effect, up to 100%
		reduced = 75 + (reduced - 75) * 25 / (reduced - 50)
	end
	output.EnemyStunThresholdMod = 1 - reduced / 100

	local stun = {
		base = skill.skillData.baseStunDuration or 0.35,
		inc = modList:Sum("INC", cfg, "EnemyStunDuration"),
		onCrit = modList:Sum("INC", cfg, "EnemyStunDurationOnCrit"),
		more = modList:More(cfg, "EnemyStunDuration"),
		doubleChance = m_min(modList:Sum("BASE", cfg, "DoubleEnemyStunDurationChance") + enemyDB:Sum("BASE", cfg, "SelfDoubleStunDurationChance"), 100),
		recovery = enemyDB:Sum("INC", nil, "StunRecovery"),
	}
	local duration, critChance = stun.base * stun.more / (1 + stun.recovery / 100), output.CritChance
	-- Shortest for a hit that isn't critical, if there are any
	local function withIncrease(inc)
		return duration * (1 + inc / 100)
	end
	stun.min = withIncrease(critChance == 100 and stun.inc + stun.onCrit or stun.inc)
	stun.max = withIncrease(critChance ~= 0 and stun.inc + stun.onCrit or stun.inc)
	stun.average = withIncrease(stun.inc + stun.onCrit * critChance / 100)
	if stun.doubleChance ~= 0 then
		stun.min = stun.doubleChance == 100 and stun.min * 2 or stun.min
		stun.max = stun.max * 2
		stun.average = stun.average * (1 + stun.doubleChance / 100)
	end
	output.EnemyStunDuration = stun.average
	if hit.pass.breakdown and stun.average ~= stun.base then
		addStunLines(hit.calcs, actor, hit.pass.breakdown, stun, critChance)
	end
end)

return steps
