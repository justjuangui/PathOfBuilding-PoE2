-- Path of Building
--
-- Module: Offence Area of Effect
-- Radii of a skill. Slams work them out again when a boost changes their area.
--
local ipairs = ipairs
local pairs = pairs
local m_floor = math.floor
local m_ceil = math.ceil
local m_sqrt = math.sqrt
local m_min = math.min
local m_max = math.max
local m_huge = math.huge
local s_format = string.format
local t_insert = table.insert

-- In whole percents, rounded where the game does
---@param inc number From increases, where 1 is no change
local function getAreaMod(inc, more)
	local percent = roundSymmetric(inc * 100) * roundSymmetric(m_max(0, more) * 100) / 100
	return m_max(0, percent >= 0 and m_floor(percent) or m_ceil(percent)) / 100
end

-- Modifiers to the radius itself come after those to the area
local function getRadius(base, areaMod, radiusMod)
	return m_floor(base * m_floor(m_floor(100 * m_sqrt(areaMod)) * radiusMod) / 100)
end

-- The first whole percent, counting up from 1, that changes a result
---@param get fun(percent: number): number
---@param isChanged fun(value: number): boolean
local function findPercent(get, isChanged)
	local percent = 0
	repeat
		percent = percent + 1
	until isChanged(get(percent))
	return percent
end

-- How much more or less area it takes for another radius
---@return number? increased, number? more, number? reduced, number? less
local function getBreakpoints(base, inc, more, radiusMod)
	local radius = getRadius(base, getAreaMod(inc, more), radiusMod)
	if radius <= 0 then
		return
	end
	local function isLarger(value) return value > radius end
	local function isSmaller(value) return value < radius end
	local function withIncrease(sign)
		return function(percent) return getRadius(base, getAreaMod(inc + sign * percent / 100, more), radiusMod) end
	end
	local function withMore(sign)
		return function(percent) return getRadius(base, getAreaMod(inc, more * (1 + sign * percent / 100)), radiusMod) end
	end
	return findPercent(withIncrease(1), isLarger), findPercent(withMore(1), isLarger), findPercent(withIncrease(-1), isSmaller), findPercent(withMore(-1), isSmaller)
end

-- Molten Strike: how far the balls land. They never land closer than the inner radius, and projectile speed counts too.
local function setBallDistance(skill, output, breakdown, base, inner, inc, more)
	local incSpeed, moreSpeed = calcLib.mods(skill.skillModList, skill.skillCfg, "ProjectileSpeed")
	local function getDistance(areaMod, speedMod)
		return m_floor((m_sqrt(base * base * areaMod - inner * inner * (areaMod - 1)) - inner) * speedMod + inner)
	end
	output.SpeedModTertiary = round(round(incSpeed * moreSpeed, 10), 2)
	output.AreaOfEffectRadiusTertiary = getDistance(output.AreaOfEffectModTertiary, output.SpeedModTertiary)
	if not breakdown then
		return
	end
	local function getChanged(extra)
		local areaMod = round(round((inc + extra[1] / 100) * more * (1 + extra[2] / 100), 10), 2)
		local speedMod = round(round((incSpeed + extra[3] / 100) * moreSpeed * (1 + extra[4] / 100), 10), 2)
		return getDistance(areaMod, speedMod), areaMod, speedMod
	end
	local current, areaMod, speedMod = getChanged({ 0, 0, 0, 0 })
	-- Added to what is there already, when it is worked out again
	local lines = breakdown.AreaOfEffectRadiusTertiary or { }
	breakdown.AreaOfEffectRadiusTertiary = lines
	t_insert(lines, skill.skillData.radiusTertiaryLabel)
	t_insert(lines, " = (sqrt(R*R*a - r*r*(a-1)) - r) * s + r")
	t_insert(lines, s_format(" = %d", current))
	if current > 0 then
		local function find(sign, index)
			return findPercent(function(percent)
				local extra = { 0, 0, 0, 0 }
				extra[index] = sign * percent
				return (getChanged(extra))
			end, function(distance) return distance ~= current or distance == 0 end)
		end
		for _, direction in ipairs({ { "Next", 1 }, { "Previous", -1 } }) do
			for _, kind in ipairs({ { "AoE", 1 }, { "Proj. Speed", 3 } }) do
				t_insert(lines, s_format("^8" .. direction[1] .. " " .. kind[1] .. " breakpoint: %d%% increased or %d%% more", find(direction[2], kind[2]), find(direction[2], kind[2] + 1)))
			end
		end
	end
	lines.label = "Inputs"
	lines.colList = { { label = "Variable", key = "name" }, { label = "Value", key = "value" }, { label = "Description", key = "description" } }
	lines.rowList = {
		{ name = "r", value = s_format("%d", inner), description = "fixed deadzone radius" },
		{ name = "R", value = s_format("%d", base), description = "base outer radius" },
		{ name = "a", value = s_format("%.2f", areaMod), description = "net AoE multiplier (scales area)" },
		{ name = "s", value = s_format("%.2f", speedMod), description = "net projectile speed multiplier (scales range)" },
	}
	lines.radius = current
end

-- Explosive Trap: explosions with a base radius that is up to this much lower or higher
---@param margin number In percent
local function setRandomRadius(skill, output, breakdown, base, margin, inc, more, radiusMod)
	local areaMod, count = output.AreaOfEffectModTertiary, margin * 2 + 1
	local bases = { }
	for factor = 1 - margin / 100, 1 + margin / 100 + 0.01, 0.01 do
		local radius = m_floor(base * factor)
		bases[radius] = (bases[radius] or 0) + 1
	end
	local sum, results, sorted = 0, { }, { }
	for radius, times in pairs(bases) do
		local result = getRadius(radius, areaMod, radiusMod)
		sum = sum + result * times
		results[result] = (results[result] or 0) + times
		t_insert(sorted, radius)
	end
	output.AreaOfEffectRadiusTertiary = sum / count
	output.AreaOfEffectRadiusTertiaryOccurrences = results
	if not breakdown then
		return
	end
	table.sort(sorted)
	local lines = { skill.skillData.radiusTertiaryLabel, s_format("R ^8(base radius)^7 x %.2f ^8(square root of area of effect modifier)", m_floor(100 * m_sqrt(areaMod)) / 100) }
	if radiusMod ~= 1 then
		t_insert(lines, s_format("x %.2f ^8(final radius modifier)", radiusMod))
	end
	local closest = { m_huge, m_huge, m_huge, m_huge }
	for _, radius in ipairs(sorted) do
		t_insert(lines, s_format("%.1f%% ^8chance of^7 %.1fm ^8base radius resulting in^7 %.1fm ^8final radius", bases[radius] / count * 100, radius / 10, getRadius(radius, areaMod, radiusMod) / 10))
		for index, percent in ipairs({ getBreakpoints(radius, inc, more, radiusMod) }) do
			closest[index] = m_min(closest[index], percent)
		end
	end
	t_insert(lines, s_format("^8Next closest 0.1m breakpoint: %d%% increased AoE / a %d%% more AoE multiplier", closest[1], closest[2]))
	t_insert(lines, s_format("^8Previous closest 0.1m breakpoint: %d%% reduced AoE / a %d%% less AoE multiplier", closest[3], closest[4]))
	t_insert(lines, s_format("On average, the radius is %.2fm", output.AreaOfEffectRadiusTertiary / 10))
	breakdown.AreaOfEffectRadiusTertiary = lines
end

-- suffix: of the outputs, the modifiers and the skill data of a radius
local radii = { "", "Secondary", "Tertiary" }

---@param suffix string From radii
local function setRadius(skill, output, breakdown, suffix, radiusMod)
	local modList, cfg, skillData = skill.skillModList, skill.skillCfg, skill.skillData
	local inc, more = calcLib.mods(modList, cfg, "AreaOfEffect", "AreaOfEffect" .. (suffix == "" and "Primary" or suffix))
	local areaMod = getAreaMod(inc, more)
	local name = "AreaOfEffectRadius" .. suffix
	output["AreaOfEffectMod" .. suffix] = areaMod
	local base = skillData["radius" .. suffix] + (skillData.radiusExtra or 0) + (suffix == "" and modList:Sum("BASE", cfg, "AreaOfEffect") or 0)
	if suffix == "Tertiary" and skillData.projectileSpeedAppliesToMSAreaOfEffect then
		setBallDistance(skill, output, breakdown, base, skillData.radiusSecondary, inc, more)
	elseif suffix == "Tertiary" and skillData.radiusTertiaryBaseMargin then
		setRandomRadius(skill, output, breakdown, base, skillData.radiusTertiaryBaseMargin, inc, more, radiusMod)
	else
		output[name] = getRadius(base, areaMod, radiusMod)
		if breakdown then
			local percents = { }
			if suffix ~= "Secondary" or not skillData.projectileSpeedAppliesToMSAreaOfEffect then
				percents = { getBreakpoints(base, inc, more, radiusMod) }
			end
			breakdown[name] = breakdown.area(base, areaMod, output[name], percents[1], percents[2], percents[3], percents[4], skillData["radius" .. suffix .. "Label"], radiusMod)
		end
	end
	output[name .. "Metres"] = output[name] / 10
end

---@param actor Actor
---@param skill ActiveSkill
---@param flags table<string, boolean>
return function(actor, skill, flags)
	local modList, cfg, skillData, output, breakdown = skill.skillModList, skill.skillCfg, skill.skillData, actor.output, actor.breakdown
	output.AreaOfEffectMod = getAreaMod(calcLib.mods(modList, cfg, "AreaOfEffect", "AreaOfEffectPrimary"))
	if skillData.radiusIsWeaponRange then
		skillData.radius = 2 + m_max(flags.weapon1Attack and actor.weaponRange1 or 0, flags.weapon2Attack and actor.weaponRange2 or 0)
	end
	if skillData.radius then
		flags.area = true
		local radiusMod = calcLib.mod(modList, cfg, "AreaOfEffectRadius")
		for _, suffix in ipairs(radii) do
			if skillData["radius" .. suffix] then
				setRadius(skill, output, breakdown, suffix, radiusMod)
			end
		end
	end
	if breakdown then
		breakdown.AreaOfEffectMod = { }
		if output.AreaOfEffectMod ~= 1 then
			breakdown.multiChain(breakdown.AreaOfEffectMod, {
				{ "%.2f ^8(increased/reduced)", 1 + modList:Sum("INC", cfg, "AreaOfEffect") / 100 },
				{ "%.2f ^8(more/less)", modList:More(cfg, "AreaOfEffect") },
				total = s_format("= %.2f", output.AreaOfEffectMod),
			})
		end
	end
end
