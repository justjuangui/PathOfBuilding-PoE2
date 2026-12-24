-- Path of Building
--
-- Module: Pipeline Model
-- Turns a recording into what the viewer shows: a row per step in the order of the editor, and how steps depend on each other.
--
local pairs = pairs
local ipairs = ipairs
local t_insert = table.insert

local getOrder = LoadModule("Next/Pipeline/Order")

local function sortedKeys(keys)
	local list = { }
	for key in pairs(keys) do
		t_insert(list, key)
	end
	table.sort(list)
	return list
end

-- Adds a value that goes from one step to another
local function link(row, field, otherId, key)
	row[field][otherId] = row[field][otherId] or { }
	row[field][otherId][key] = true
end

---@param editor PipelineOrderEditor
---@param recording PipelineRecording
---@return table model
return function(editor, recording)
	local model = { rows = { }, byId = { }, total = recording.total, slowest = 0, reviewCount = 0 }
	local parents = { }
	local group
	for _, entry in ipairs(getOrder(editor.sequences)) do
		local step, sequence = entry.step, entry.sequence
		local parent = entry.depth > 0 and parents[entry.depth - 1] or nil
		group = entry.depth == 0 and sequence.label or group
		local stat = recording.stats[step.id]
		local row = {
			id = step.id,
			label = step.label,
			depth = entry.depth,
			parent = parent,
			pass = step.pass,
			group = group,
			sequence = sequence,
			contains = step.contains,
			source = step.contains and "Its steps are listed below it"
				or entry.depth > 0 and "Part of " .. sequence.label
				or step.hook and "Runs " .. step.hook
				or "Code inside " .. sequence.entry,
			-- A step that only some builds need has no time
			time = stat and stat.time or 0,
			runs = stat and stat.runs or 0,
			access = recording.access[step.id],
			isOff = editor.isOff(step.id) or parent ~= nil and parent.isOff,
			isMoved = editor.isMoved(step.id),
			-- What has no function of its own runs between two others, so there is nothing to move
			isFixed = not step.hook,
			gives = { }, uses = { }, early = { },
		}
		parents[entry.depth] = row
		t_insert(model.rows, row)
		row.index = #model.rows
		model.byId[step.id] = row
		model.slowest = math.max(model.slowest, row.time)
	end
	-- A step uses the value that was last written before it
	local writers = { }
	for _, row in ipairs(model.rows) do
		if row.access and not row.isOff then
			for key in pairs(row.access.reads) do
				local list = writers[key]
				if list then
					link(row, "uses", list[#list].id, key)
					link(list[#list], "gives", row.id, key)
				end
			end
			for key in pairs(row.access.writes) do
				writers[key] = writers[key] or { }
				t_insert(writers[key], row)
			end
		end
	end
	-- Values that a step reads although a later one still changes them
	for _, row in ipairs(model.rows) do
		if row.access and not row.isOff then
			for key in pairs(row.access.reads) do
				for _, writer in ipairs(writers[key] or { }) do
					if writer.index > row.index then
						link(row, "early", writer.id, key)
						break
					end
				end
			end
		end
	end
	for _, row in ipairs(model.rows) do
		for _, field in ipairs({ "gives", "uses", "early" }) do
			local list = { }
			for id, keys in pairs(row[field]) do
				t_insert(list, { row = model.byId[id], keys = sortedKeys(keys) })
			end
			table.sort(list, function(a, b) return a.row.index < b.row.index end)
			row[field .. "List"] = list
		end
		row.needsReview = #row.earlyList > 0
		model.reviewCount = model.reviewCount + (row.needsReview and 1 or 0)
	end
	return model
end
