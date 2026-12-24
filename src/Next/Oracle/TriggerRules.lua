-- Path of Building
--
-- Module: Oracle Trigger Rules
-- Compares the trigger rules of the new engine with those of the current code one by one, since no build uses all of them.
-- Also notices when upstream adds or changes one.
--
local ipairs = ipairs
local pairs = pairs
local s_format = string.format
local t_insert = table.insert

local rules = LoadModule("Next/Triggers/Data")

local function getUpvalue(func, name)
	for index = 1, 60 do
		local found, value = debug.getupvalue(func, index)
		if found == name then
			return value
		elseif not found then
			break
		end
	end
	error("the current trigger code has no " .. name)
end

local types = { "Attack", "Spell", "Melee", "Projectile" }

-- Which combinations of skill types a condition of the current code accepts
local function describeCondition(accepts)
	local result = ""
	for bits = 0, 2 ^ #types - 1 do
		local skill = { skillTypes = { } }
		for index, name in ipairs(types) do
			if math.floor(bits / 2 ^ (index - 1)) % 2 == 1 then
				skill.skillTypes[SkillType[name]] = true
			end
		end
		result = result .. (accepts(skill) and "1" or "0")
	end
	return result
end

local function describeTypes(from)
	return describeCondition(function(skill)
		for _, name in ipairs(from or { }) do
			if not skill.skillTypes[SkillType[name]] then
				return false
			end
		end
		return true
	end)
end

---@param calcs Calcs The current engine
---@return string[] problems
return function(calcs)
	local problems = { }
	local function check(id, what, current, new)
		if (current or false) ~= (new or false) then
			t_insert(problems, s_format("%s: %s is %s in the current code and %s here", id, what, tostring(current), tostring(new)))
		end
	end
	local function checkIds(current, new)
		for id in pairs(current) do
			check(id, "rule", true, new[id] ~= nil)
		end
		for id in pairs(new) do
			check(id, "rule", current[id] ~= nil, true)
		end
	end
	local function getCondition(config)
		return describeCondition(config.sourceCond or function() return true end)
	end

	local configs = getUpvalue(calcs.hasTriggerConfig, "configTable")
	local handler = getUpvalue(calcs.triggers, "defaultTriggerHandler")
	local best = { [getUpvalue(handler, "defaultComparer")] = "uses" }
	-- The other ways to choose are only known by their use
	best[configs.HollowResonancePlayer.comparer] = "crits"
	best[configs.ElementalStormPlayer.comparer] = "elementalCrits"
	checkIds(configs, rules.rules)
	for id, config in pairs(configs) do
		local rule = rules.rules[id]
		if rule then
			check(id, "from", getCondition(config), describeTypes(rule.from))
			check(id, "best", config.comparer and (best[config.comparer] or "unknown") or "uses", rule.best or "uses")
			check(id, "onUse", config.triggerOnUse, rule.onUse)
			check(id, "isSupport", config.fromSupport, rule.isSupport)
			check(id, "includesTriggered", config.allowTriggered, rule.includesTriggered)
			check(id, "isOnKill", config.assumingEveryHitKills, rule.isOnKill)
			check(id, "hasChance", config.chanceFromMods, rule.hasChance)
			check(id, "overlaps", config.triggerOverlapsDuration, rule.overlaps)
			check(id, "own handler", config.triggerHandler ~= nil, rule.isPlagueBearer)
			check(id, "rate", config.sourceRate ~= nil, rule.rate ~= nil)
			check(id, "shares", config.rateMult ~= nil, rule.shares ~= nil)
		end
	end

	local metaGems = getUpvalue(calcs.triggers, "metaGemConfigs")
	checkIds(metaGems, rules.metaGems)
	for id, config in pairs(metaGems) do
		local metaGem = rules.metaGems[id]
		if metaGem then
			check(id, "event", config.eventName, metaGem.event)
			check(id, "from", getCondition(config), describeTypes(metaGem.from))
			check(id, "onlyCrits", config.onCrit, metaGem.onlyCrits)
			check(id, "includesFakeHits", config.allowFakeHit, metaGem.includesFakeHits)
			check(id, "own energy", config.energy ~= nil, metaGem.gain ~= "hits" and metaGem.gain ~= "ailments")
			check(id, "ailments", config.sourceEnergy ~= nil, metaGem.gain == "ailments")
			if config.energyStat then
				check(id, "amount", config.energyStat, metaGem.amount)
			end
		end
	end
	return problems
end
