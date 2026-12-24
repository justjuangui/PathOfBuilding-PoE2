-- Path of Building
--
-- Module: Hit Data
-- Warcries, boosts, and other rules that only differ in names.
--
local ipairs = ipairs

local data = { }

data.damageTypes = { "Physical", "Lightning", "Cold", "Fire", "Chaos" }
data.isElemental = { Fire = true, Cold = true, Lightning = true }
data.resources = { "Life", "Mana", "EnergyShield" }

-- Modifiers for damage of each type
data.damageMods = { }
for _, damageType in ipairs(data.damageTypes) do
	data.damageMods[damageType] = { "Damage", damageType .. "Damage", data.isElemental[damageType] and "ElementalDamage" or nil }
end

-- Modifiers for damage of one type that is gained as another. The ones that are part of the skill count apart, so that neither can lower the other.
local function getGainNames(from, to, prefix, kinds)
	local names = { }
	local groups = { "", from, data.isElemental[from] and "Elemental" or false, from ~= "Chaos" and "NonChaos" or false }
	for _, group in ipairs(groups) do
		for _, kind in ipairs(group and kinds or { }) do
			names[#names + 1] = prefix .. group .. kind .. to
		end
	end
	return names
end
data.gains = { }
for _, from in ipairs(data.damageTypes) do
	data.gains[from] = { }
	for _, to in ipairs(data.damageTypes) do
		data.gains[from][to] = {
			getGainNames(from, to, "", { "DamageAs", "DamageGainAs" }),
			getGainNames(from, to, "Skill", { "DamageGainAs" }),
		}
	end
end

-- Warcries that change the attacks after them.
-- type: skill type an attack needs. usesType: the same, but only for what the attacks gain
-- name: what its outputs start with. uses: output and modifier with the number of attacks. uptime: output with the part of the attacks
-- hasSection: shown in a section of its own
data.warcries = {
	["Ancestral Cry"] = { type = "MeleeSingleTarget", name = "AncestralCry", uses = "AncestralExertsCount", usesMod = "NumAncestralExerts", uptime = "AncestralUpTimeRatio" },
	["Infernal Cry"] = { type = "Melee", name = "InfernalCry", uses = "InfernalEmpoweredCount", usesMod = "NumInfernalEmpowers", uptime = "InfernalCryUptimeRatio", hasSection = true, usesText = "(%.2f ^8(number of empowered)", timeText = "warcry cast time" },
	["Intimidating Cry"] = { type = "Melee", name = "IntimidatingCry", uses = "IntimidatingExertsCount", usesMod = "NumIntimidatingExerts", uptime = "IntimidatingUpTimeRatio", hasSection = true },
	["Rallying Cry"] = { type = "Melee", name = "RallyingCry", uses = "RallyingExertsCount", usesMod = "NumRallyingExerts", uptime = "RallyingUpTimeRatio", hasSection = true },
	["Seismic Cry"] = { type = "Slam", name = "SeismicCry", uses = "SeismicExertsCount", usesMod = "NumSeismicExerts", uptime = "SeismicUpTimeRatio", hasSection = true },
	["Battlemage's Cry"] = { usesType = "Melee", name = "BattleMageCry", uses = "BattleCryExertsCount", usesMod = "NumBattlemageExerts", uptime = "BattlemageUpTimeRatio" },
}

-- Outputs that the damage is multiplied by. label: in the breakdown
data.boosts = {
	{ output = "FistOfWarDamageEffect", label = "fist of war effect modifier" },
	{ output = "AncestralCallDamageEffect", label = "ancestral call effect modifier" },
	{ output = "AncestralEmpowermentDamageEffect", label = "ancestral empowerment effect modifier" },
	{ output = "AncestralEmpowermentCombinedDamageEffect", label = "ancestral empowerment combined effect modifier" },
}

-- Attacks that something makes stronger, for part of the time. The most frequent source counts.
-- uptimes: outputs of the sources. always: modifiers that make it all of them
-- mod: increases their damage. area: increases their area. source: of the modifiers that are added
local boostUptimes = { "AncestralEmpowermentCombinedUptimeRatio", "AncestralEmpowermentUptimeRatio", "FistOfWarUptimeRatio", "AncestralCallUptimeRatio" }
data.strongerAttacks = {
	-- Ancestrally boosted attacks are empowered as well
	{ name = "ExertedAttack", uptimes = { "InfernalCryUptimeRatio", unpack(boostUptimes) }, always = { "MaxBoostedUptimeRatio", "MaxEmpoweredUptimeRatio" }, mod = "EmpoweredIncrease", source = "Empowered Attacks", text = "average exerted damage" },
	{ name = "BoostedAttack", uptimes = boostUptimes, always = { "MaxBoostedUptimeRatio" }, mod = "AncestralBoostDamage", source = "Ancestrally Boosted Attacks", text = "average Boosted damage",
		area = "AncestralBoostAreaOfEffect", averageAreaSource = "Uptime Scaled Ancestrally Boosted AoE" },
}

-- Damage that the enemy takes more of. flags: only for skills with all of these
data.takenFrom = {
	{ mod = "ProjectileDamageTaken", flags = { "projectile" } },
	{ mod = "ProjectileAttackDamageTaken", flags = { "projectile", "attack" } },
}

return data
