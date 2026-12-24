-- Path of Building
--
-- Module: Pipeline Dependencies
-- Works out where each step gets its values from, and what another order changes about that. From a recording, so without calculating.
--
local ipairs = ipairs
local pairs = pairs
local t_insert = table.insert

local getOrder = LoadModule("Next/Pipeline/Order")

-- Where a value ends up when no step reads it again
local result = "result"

-- A step gets the value that was last written before it
---@param sequences table[]
---@param access table<string, { reads: table, writes: table }> From the recording
---@param isOff fun(id: string): boolean
---@return table<string, table<string, string>> sources By step and value, the step that wrote it, or false
---@return table<string, table> steps
local function getSources(sequences, access, isOff)
	local sources, steps, lastWriter = { }, { }, { }
	local offDepth
	for _, entry in ipairs(getOrder(sequences)) do
		local id = entry.step.id
		-- The steps inside one that is off don't run either
		offDepth = offDepth and entry.depth > offDepth and offDepth or isOff(id) and entry.depth or nil
		steps[id] = entry.step
		if not offDepth and access[id] then
			sources[id] = { }
			for key in pairs(access[id].reads) do
				sources[id][key] = lastWriter[key] or false
			end
			for key in pairs(access[id].writes) do
				lastWriter[key] = id
			end
		end
	end
	sources[result] = lastWriter
	return sources, steps
end

---@class PipelineIssue
---@field reader table? The step, or nothing for the result of the calculation
---@field before table? The step that its values came from
---@field after table? The step that they come from now
---@field keys string[]

---@param defaults table[] Steps.lua
---@param editor PipelineOrderEditor
---@param access table
---@return PipelineIssue[] issues
return function(defaults, editor, access)
	local before = getSources(defaults, access, function() return false end)
	local after, steps = getSources(editor.sequences, access, editor.isOff)
	local issues, byLink = { }, { }
	local function compare(reader)
		for key, writer in pairs(before[reader]) do
			local other = after[reader][key] or false
			if writer ~= other then
				local link = reader .. "|" .. tostring(writer) .. "|" .. tostring(other)
				local issue = byLink[link]
				if not issue then
					issue = { reader = steps[reader], before = steps[writer], after = steps[other], keys = { } }
					byLink[link] = issue
					t_insert(issues, issue)
				end
				t_insert(issue.keys, key)
			end
		end
	end
	for _, entry in ipairs(getOrder(editor.sequences)) do
		local id = entry.step.id
		if before[id] and after[id] then
			-- In the order they run, and always in the same one
			local first = #issues + 1
			compare(id)
			local added = { }
			while #issues >= first do
				t_insert(added, table.remove(issues))
			end
			table.sort(added, function(a, b) return (a.before and a.before.id or "") .. "|" .. (a.after and a.after.id or "") < (b.before and b.before.id or "") .. "|" .. (b.after and b.after.id or "") end)
			for _, issue in ipairs(added) do
				t_insert(issues, issue)
			end
		end
	end
	compare(result)
	for _, issue in ipairs(issues) do
		table.sort(issue.keys)
	end
	return issues
end
