-- Path of Building
--
-- Module: Calculate Report
-- What is only for display or for other builds: exports for the party tab, the level of the gem and warnings. Also stores the result.
--
local ipairs = ipairs
local pairs = pairs
local m_max = math.max
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Calculate/Data")

local steps = { }

-- Modifiers on enemies that party members benefit from
local function isExported(name)
	return name:find("Resist") and not name:find("Totem") and not name:find("Max") or name:find("Damage") or name:find("ActionSpeed") or name:find("SelfCrit")
		or name:find("Multiplier") and not name:find("Max") and not name:find("Impale")
end

-- Whether the enemy has the first condition or multiplier that a modifier needs
local function isMet(enemyMods, tag)
	local function has(kind, name)
		local mods = enemyMods[kind .. ":" .. name]
		return mods and mods[1].value
	end
	if not tag then
		return true
	elseif tag.type == "Condition" then
		return tag.var and has("Condition", tag.var) or tag.varList and has("Condition", tag.varList[1])
	end
	return tag.type ~= "Multiplier" or has("Multiplier", tag.var)
end

local function comesFromAura(mod)
	for _, tag in ipairs(mod) do
		if tag.effectType == "Curse" or tag.effectType == "AuraDebuff" then
			return true
		end
	end
	return false
end

local function exportEnemy(exports, enemyMods)
	for name, mods in pairs(enemyMods) do
		if name:find("Condition") and not name:find("Party") then
			exports.EnemyConditions[name] = true
		elseif isExported(name) then
			for _, mod in ipairs(mods) do
				if not mod.party and mod.value ~= 0 and mod.source ~= "EnemyConfig" and mod.source ~= "Base" and not mod.source:find("Delirious") and not mod.source:find("^Party")
					and not comesFromAura(mod) and isMet(enemyMods, mod[1]) then
					local known = exports.EnemyMods[name]
					if not known then
						exports.EnemyMods[name] = mod
					elseif known.MultiStat then
						t_insert(known, mod)
					else
						exports.EnemyMods[name] = { MultiStat = true, known, mod }
					end
				end
			end
		end
	end
end

local function exportStats(env, exports, output)
	local stats, modDB = exports.PlayerMods, env.modDB
	local function add(name, value)
		stats[name .. "=" .. tostring(value)] = true
	end
	for _, damageType in ipairs(rules.damageTypes) do
		local flag = "Enemy" .. damageType .. "ResistEqualToYours"
		if modDB:Flag(nil, flag) and output[damageType .. "Resist"] then
			stats[flag] = true
			add(damageType .. "Resist", output[damageType .. "Resist"])
		end
	end
	if modDB:Flag(nil, "PartyMemberMaximumEnduranceChargesEqualToYours") and output.EnduranceChargesMax then
		stats.PartyMemberMaximumEnduranceChargesEqualToYours = true
		add("EnduranceChargesMax", output.EnduranceChargesMax)
	end
	add("MovementSpeedMod|percent|max", output.MovementSpeedMod * 100)
	for _, mod in ipairs(exports.Aura.extraAura.modList) do
		if mod.name == "YourFortifyEqualToParent" then
			stats.PartyMemberFortifyEqualToYours = true
			add("FortificationStacks", output.FortificationStacks or 0)
		end
	end
end

function steps.export(env, actor, context)
	if context.isExporting then
		exportEnemy(context.exports, env.enemyDB.mods)
		exportStats(env, context.exports, env.player.output)
		env.build.partyTab:setBuffExports(context.exports)
	end
end

function steps.gem(env)
	local skill, output, breakdown = env.player.mainSkill, env.player.output, env.player.breakdown
	local effect, modList, cfg = skill.activeEffect, skill.skillModList, skill.skillCfg
	for _, stat in ipairs(rules.gemStats) do
		if effect[stat.has] and effect.srcInstance then
			local base = modList:Sum("BASE", cfg, stat.base)
			local total, lines = base, { s_format("%d ^8(%s from gem)", base, stat.unit) }
			-- Support gems get the level of the gem they support, with its bonuses
			for _, part in ipairs(stat.inherits and skill.skillData.inheritsGemLevel and { } or stat.parts) do
				local value = modList:Sum("BASE", cfg, part.mod)
				total = total + value
				if value > 0 or value < 0 and part.canLower then
					t_insert(lines, s_format("%s%d ^8(%s from %s)", value > 0 and "+ " or "", value, stat.unit, part.source))
				end
			end
			output[stat.output] = stat.minimum and m_max(total, stat.minimum) or total
			if stat.output == "GemLevel" then
				output.GemHasLevel = true
			end
			if breakdown then
				t_insert(lines, s_format("= %d", output[stat.output]))
				breakdown[stat.output] = lines
			end
		end
	end
end

-- Added to the ones that the setup has found
function steps.warnings(env)
	local function warn(name, warning)
		env.itemWarnings[name] = env.itemWarnings[name] or { }
		t_insert(env.itemWarnings[name], warning)
	end
	for name, info in pairs(GlobalGemAssignments) do
		if name == "GemGroupCount" then
			local allowed = env.modDB:Sum("BASE", nil, "SkillSlots")
			if info > allowed then
				warn("gemGroupCountWarning", { allowed, info })
			end
		elseif info.support and info.lineage then
			local allowed = env.modDB:Sum("BASE", nil, "MaxLineageCount")
			if info.count > allowed then
				warn("lineageSupportGemLimitWarning", { name, allowed, info.groups })
			end
		end
	end
end

-- For what looks up the results of another skill, such as triggers and Full DPS
function steps.store(env)
	cacheData(cacheSkillUUID(env.player.mainSkill, env), env)
end

return steps
