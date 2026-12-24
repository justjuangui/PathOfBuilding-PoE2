-- Path of Building
--
-- Module: Pipeline Order
-- Lists the steps of Steps.lua in the order they run, with the steps of a contained sequence below the step it belongs to.
--
---@param sequences table[]
---@return { step: table, sequence: table, depth: number }[]
return function(sequences)
	local byId, contained, order = { }, { }, { }
	for _, sequence in ipairs(sequences) do
		byId[sequence.id] = sequence
		for _, step in ipairs(sequence.steps) do
			if step.contains then
				contained[step.contains] = true
			end
		end
	end
	local listed = { }
	local function addSequence(sequence, depth)
		listed[sequence.id] = true
		for _, step in ipairs(sequence.steps) do
			table.insert(order, { step = step, sequence = sequence, depth = depth })
			-- A sequence that runs for several actors is only listed for the first one
			if step.contains and not listed[step.contains] then
				addSequence(byId[step.contains], depth + 1)
			end
		end
	end
	for _, sequence in ipairs(sequences) do
		if not contained[sequence.id] then
			addSequence(sequence, 0)
		end
	end
	return order
end
