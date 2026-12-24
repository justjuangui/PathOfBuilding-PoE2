-- Path of Building
--
-- Module: Engine Queries
-- Records which modifiers a calculation looks up, by step, and which values of the setup it uses. What nothing looks up can't change the result,
-- and what is first looked up in some step leaves everything before that step as it was.
--
local pairs = pairs
local rawset = rawset
local select = select

-- Where the arguments are: the first one is the type of the modifiers unless they all have the same one, and many is whether there can be several names
local lookups = {
	SumInternal = { typeAt = 2, flagsAt = 4 }, SumInternalMulti = { typeAt = 2, flagsAt = 4, many = true },
	MoreInternal = { type = "MORE", flagsAt = 3 }, MoreInternalMulti = { type = "MORE", flagsAt = 3, many = true },
	FlagInternal = { type = "FLAG", flagsAt = 3 }, FlagInternalMulti = { type = "FLAG", flagsAt = 3, many = true },
	OverrideInternal = { type = "OVERRIDE", flagsAt = 3 }, OverrideInternalMulti = { type = "OVERRIDE", flagsAt = 3, many = true },
	ListInternal = { type = "LIST", flagsAt = 4 }, ListInternalMulti = { type = "LIST", flagsAt = 4, many = true },
	TabulateInternal = { typeAt = 3, flagsAt = 5 }, TabulateInternalMulti = { typeAt = 3, flagsAt = 5, many = true },
	HasModInternal = { typeAt = 1, flagsAt = 2 }, HasModInternalMulti = { typeAt = 1, flagsAt = 2, many = true },
}

---@class QueryRecording
---@field run number Which calculation the next queries are for. 0 is what comes before all of them, such as the setup.
---@field step number Which step of it

---@return QueryRecording recording
---@return fun() stop
return function()
	-- skills: the names that are looked up in the modifiers of each skill itself
	local recording = { run = 0, step = 0, names = { }, uses = { }, allUses = { }, skills = { } }
	local patched, skillOfList = { }, { }

	local function noteIn(names, name, modType, flags, keywordFlags)
		local queries = names[name]
		if not queries then
			queries = { }
			names[name] = queries
		end
		local key = (modType or "any") .. "|" .. (flags or 0) .. "|" .. (keywordFlags or 0)
		local query = queries[key]
		if not query then
			query = { type = modType, flags = flags or 0, keywordFlags = keywordFlags or 0, steps = { } }
			queries[key] = query
		end
		-- The steps of a calculation come in order, so the first one is the one to keep
		query.steps[recording.run] = query.steps[recording.run] or recording.step
	end
	local function note(store, name, modType, flags, keywordFlags)
		noteIn(recording.names, name, modType, flags, keywordFlags)
		local skill = skillOfList[store]
		if skill then
			noteIn(recording.skills[skill], name, modType, flags, keywordFlags)
		end
	end

	---@param store ModList The modifiers of a skill
	---@param skill string
	function recording.watchSkillMods(store, skill)
		skillOfList[store] = skill
		recording.skills[skill] = recording.skills[skill] or { }
	end

	for _, className in ipairs({ "ModDB", "ModList" }) do
		local class = common.classes[className]
		for method, lookup in pairs(lookups) do
			local original = class[method]
			patched[#patched + 1] = { class = class, method = method, original = original }
			class[method] = function(store, ...)
				local modType = lookup.type or (select(lookup.typeAt, ...))
				local flags, keywordFlags = select(lookup.flagsAt, ...)
				-- After the flags comes the source, and then the name or the number of names
				if lookup.many then
					for index = 1, (select(lookup.flagsAt + 3, ...)) do
						local name = select(lookup.flagsAt + 3 + index, ...)
						if name then
							note(store, name, modType, flags, keywordFlags)
						end
					end
				else
					local name = select(lookup.flagsAt + 3, ...)
					if name then
						note(store, name, modType, flags, keywordFlags)
					end
				end
				return original(store, ...)
			end
		end
	end

	---@param mod Mod
	---@param first table<number, number> The first step of each calculation that looks up a modifier like this, brought forward if needed
	---@param skill string? Only what is looked up for this skill, for a modifier that only it has
	function recording.addFirstSteps(mod, first, skill)
		local names = not skill and recording.names or recording.skills[skill] or { }
		for _, query in pairs(names[mod.name] or { }) do
			if (not query.type or query.type == mod.type) and AND64(query.flags, mod.flags) == mod.flags and MatchKeywordFlags(query.keywordFlags, mod.keywordFlags) then
				for run, step in pairs(query.steps) do
					first[run] = first[run] and first[run] < step and first[run] or step
				end
			end
		end
	end

	-- A step that sets a value also uses it, because it would be lost otherwise
	---@param allSteps table<number, table<number, boolean>>? Where to keep every step instead of only the first one, by calculation
	local function use(key, allSteps)
		if allSteps then
			allSteps[recording.run] = allSteps[recording.run] or { }
			allSteps[recording.run][recording.step] = true
			return
		end
		local steps = recording.uses[key]
		if not steps then
			steps = { }
			recording.uses[key] = steps
		end
		steps[recording.run] = steps[recording.run] or recording.step
	end

	local watched = { }
	-- Makes it a normal table again
	function recording.unwatch(target)
		local values = watched[target]
		if values then
			watched[target] = nil
			setmetatable(target, nil)
			for key, value in pairs(values) do
				target[key] = value
			end
		end
	end

	-- Records every use of a table from now on. It can't be iterated in the meantime.
	---@param target table
	---@param prefix string
	---@param keepsAll table<string, boolean>? Keys for which every step counts, for recording.allUses
	function recording.watch(target, prefix, keepsAll)
		if watched[target] then
			return
		end
		local values = { }
		watched[target] = values
		for key, value in pairs(target) do
			values[key] = value
		end
		for key in pairs(values) do
			rawset(target, key, nil)
		end
		for key in pairs(keepsAll or { }) do
			recording.allUses[prefix .. key] = recording.allUses[prefix .. key] or { }
		end
		setmetatable(target, {
			__index = function(_, key)
				use(prefix .. tostring(key), recording.allUses[prefix .. tostring(key)])
				return values[key]
			end,
			__newindex = function(_, key, value)
				use(prefix .. tostring(key))
				values[key] = value
			end,
		})
	end

	---@param key string With the prefix
	---@param first table<number, number> As in addFirstSteps
	function recording.addFirstUses(key, first)
		for run, step in pairs(recording.uses[key] or { }) do
			first[run] = first[run] and first[run] < step and first[run] or step
		end
	end

	return recording, function()
		for _, entry in ipairs(patched) do
			entry.class[entry.method] = entry.original
		end
	end
end
