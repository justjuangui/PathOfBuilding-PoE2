-- Path of Building
--
-- Module: Pipeline View
-- Shows what a calculation runs, how long each step takes and which steps depend on each other. Steps can be moved and turned off,
-- and the view shows what that changes in the build that is open. PoB itself keeps using its own calculation.
--
local ipairs = ipairs
local s_format = string.format
local t_insert = table.insert

local ui = LoadModule("Next/UI/Ui")
local createModel = LoadModule("Next/Viewer/PipelineModel")
local createEditor = LoadModule("Next/Pipeline/OrderEditor")
local findIssues = LoadModule("Next/Pipeline/Dependencies")
local steps = LoadModule("Next/Pipeline/Steps")

local filters = {
	{ id = "all", label = "All steps", matches = function() return true end },
	{ id = "slow", label = "Slowest", matches = function(row, model) return row.time >= model.total * 0.02 end },
	{ id = "review", label = "To review", matches = function(row) return row.needsReview or row.pass ~= nil end },
	{ id = "changed", label = "Changed", matches = function(row) return row.isMoved or row.isOff end },
}
local maxKeys = 12

local view = { editor = createEditor(steps), filter = "all", search = "", tab = "step", open = { }, expanded = { }, share = 0.6, revealFrames = 0 }
view.usesEscape, view.getArea = ui.usesEscape, ui.getArea

local function updateModel()
	view.model = createModel(view.editor, view.recording)
	view.issues = findIssues(steps, view.editor, view.recording.access)
	view.modelVersion = view.editor.version
end

---@param recording PipelineRecording
---@param revision number
function view.setRecording(recording, revision)
	view.recording, view.revision = recording, revision
	view.recordedVersion = view.editor.version
	view.expanded = { }
	updateModel()
	if not view.selected or not view.model.byId[view.selected] then
		view.selected = view.model.rows[1].id
	end
end

---@param comparison PipelineComparison
function view.setComparison(comparison)
	view.comparison, view.comparedVersion = comparison, view.editor.version
end

---@return boolean needsComparison The order has changed since the last comparison
function view.needsComparison()
	return view.recording ~= nil and view.comparedVersion ~= view.editor.version
end

-- A short text that disappears with the next one
function view.setMessage(message, isProblem)
	view.message, view.isProblem = message, isProblem
end

local function getFilter()
	for _, filter in ipairs(filters) do
		if filter.id == view.filter then
			return filter
		end
	end
end

local function getVisibleRows()
	local rows, filter, search = { }, getFilter(), view.search:lower()
	local showsAll = filter.id == "all" and search == ""
	for _, row in ipairs(view.model.rows) do
		local isVisible = true
		if showsAll then
			-- The steps inside a step are only listed while it is open
			local parent = row.parent
			while parent do
				isVisible = isVisible and view.open[parent.id] or false
				parent = parent.parent
			end
		end
		if isVisible and filter.matches(row, view.model) and (search == "" or row.label:lower():find(search, 1, true) or row.id:lower():find(search, 1, true)) then
			t_insert(rows, row)
		end
	end
	return rows, showsAll
end

local function select(row)
	view.selected = row.id
	local parent = row.parent
	while parent do
		view.open[parent.id] = true
		parent = parent.parent
	end
	-- Selecting a step changes the height of the rows it is linked to, so its position is only right a frame later
	view.revealFrames = 2
end

local function selectNext(offset)
	local rows = getVisibleRows()
	local position = 0
	for index, row in ipairs(rows) do
		position = row.id == view.selected and index or position
	end
	local other = rows[position == 0 and 1 or position + offset]
	if other then
		select(other)
	end
end

local function edit(name, ...)
	if view.editor[name](...) then
		view.message = nil
		view.revealFrames = 2
	end
end

-- After the controls, which use the keys first
local function useKeys()
	local id = view.selected
	local row = view.model.byId[id]
	local isAlt = IsKeyDown("ALT")
	for key, offset in pairs({ UP = -1, DOWN = 1 }) do
		if ui.takeKey(key) then
			if not isAlt then
				selectNext(offset)
			elseif not row.isFixed and view.editor.canMove(id, offset) then
				edit("move", id, offset)
			end
		end
	end
	if ui.takeKey("RIGHT") and row.contains then
		view.open[id] = true
	elseif ui.takeKey("LEFT") then
		if row.contains and view.open[id] then
			view.open[id] = nil
		elseif row.parent then
			select(row.parent)
		end
	end
	if ui.takeKey("DELETE") and not row.isFixed then
		edit("setOff", id, not view.editor.isOff(id))
	elseif ui.takeKey("z", true) then
		edit("undo")
	elseif ui.takeKey("y", true) then
		edit("redo")
	end
end

local function getStatus(revision)
	if view.message then
		return view.message, view.isProblem and "warning" or "gives"
	elseif not view.model then
		return "Recording...", "quiet"
	elseif revision ~= view.revision then
		return "The build has changed since this recording", "warning"
	elseif view.recordedVersion ~= view.editor.version then
		return "The times are from before the last change. Record again to measure them.", "quiet"
	end
	return s_format("%.1f ms per refresh, %d steps", view.model.total, #view.model.rows), "quiet"
end

local function drawHeader(actions, revision)
	local editor = view.editor
	ui.row({ wrap = true, gap = "md" }, function()
		ui.column({ min = 260, grow = 1 }, function()
			ui.text("Calculation pipeline", { style = "title" })
			local text, colour = getStatus(revision)
			ui.text(text, { colour = colour })
		end)
		if ui.button("undo", "Undo", { disabled = not editor.canUndo(), hint = "CTRL+Z" }) then
			edit("undo")
		end
		if ui.button("redo", "Redo", { disabled = not editor.canRedo(), hint = "CTRL+Y" }) then
			edit("redo")
		end
		if ui.button("reset", "Reset", { disabled = not editor.isChanged(), hint = "Puts every step back. This can be undone." }) then
			edit("reset")
		end
		if ui.button("save", "Save", { hint = "Keeps this order for the next time that the editor opens. PoB itself goes on with its own calculation." }) then
			actions.save()
		end
		if ui.button("copy", "Copy", { disabled = not editor.isChanged(), hint = "Copies the changed order as text" }) then
			actions.copy()
		end
		if ui.button("record", "Record again") then
			actions.record()
		end
		if ui.button("close", "Close") then
			actions.close()
		end
	end)
	if view.model then
		ui.row({ wrap = true, gap = "md" }, function()
			view.search = ui.textInput("search", view.search, { min = 200, grow = 1, max = 420, placeholder = "Search steps", canClear = true })
			view.filter = ui.tabs("filter", filters, view.filter)
		end)
	end
end

-- Where a dragged step would go: next to the row at the cursor, when that is a step of the same sequence
local function getDropTarget(row)
	local dragged = view.dragged
	if not dragged or dragged == row or dragged.sequence ~= row.sequence or not ui.isHovered(row.id) then
		return
	end
	local area = ui.getArea(row.id)
	local _, y = ui.getCursor()
	return y > area.y + area.h / 2 and "after" or "before"
end

local function drawStep(row, selected, width, canDrag)
	local isSelected = row == selected
	local gives, uses = selected.uses[row.id], selected.gives[row.id]
	local target = getDropTarget(row)
	if target then
		view.target = { id = row.id, isAfter = target == "after" }
	end
	local isWaiting = view.dragged and view.dragged.sequence ~= row.sequence
	local colour = (row.isOff or isWaiting) and "disabled" or "text"
	local clicked = ui.clickable(row.id, { gap = "md", padding = "sm", canFocus = false, background = isSelected and "selected" or "row", selected = isSelected, mark = target }, function()
		if row.depth > 0 then
			ui.fill({ width = 12 * row.depth, colour = "page" })
		end
		ui.fill({ width = 4, colour = isSelected and "text" or gives and "gives" or uses and "uses" or "row" })
		local isOff = view.editor.isOff(row.id)
		local isOn = ui.checkbox(row.id .. " on", not row.isOff, nil, { canFocus = false, centre = true, disabled = row.isFixed or row.isOff and not isOff, hint = "Whether this step runs" })
		if isOn == row.isOff then
			edit("setOff", row.id, not isOn)
		end
		if row.contains then
			local isOpen = view.open[row.id]
			if ui.button(row.id .. " open", nil, { kind = "quiet", icon = isOpen and "down" or "right", padding = "xs", canFocus = false, centre = true, hint = isOpen and "Hide its steps" or "Show its steps" }) then
				view.open[row.id] = not isOpen or nil
			end
		end
		ui.column({ min = 100, grow = 3, centre = true }, function()
			ui.text(row.label, { colour = colour })
			if gives or uses then
				local other = selected.label
				ui.text(gives and "gives values to " .. other or "uses values from " .. other, { style = "small", colour = gives and "gives" or "uses" })
			elseif row.isOff or row.isMoved then
				ui.text(row.isOff and "Off" or "Moved", { style = "small", colour = "accent" })
			elseif row.needsReview then
				ui.text("Reads values that change later", { style = "small", colour = "warning" })
			elseif row.pass then
				ui.text("Extra pass", { style = "small", colour = "quiet" })
			end
		end)
		if width >= 520 then
			ui.text(row.runs > 0 and s_format("%dx", row.runs) or "-", { width = 44, align = "right", colour = "quiet", centre = true })
		end
		if width >= 420 then
			ui.bar(view.model.slowest > 0 and row.time / view.model.slowest or 0, { min = 40, grow = 1, max = 160 })
		end
		ui.text(row.runs > 0 and s_format("%.2f ms", row.time) or "-", { width = 68, align = "right", centre = true, colour = colour })
		if canDrag and not row.isFixed then
			ui.icon("grip", { colour = isSelected and "text" or "disabled" })
		end
	end)
	if clicked then
		view.selected = row.id
	end
end

local function drawSteps(selected, width)
	local rows, showsAll = getVisibleRows()
	local group
	for _, row in ipairs(rows) do
		if row.group ~= group then
			group = row.group
			ui.text(group, { style = "strong", colour = "quiet" })
		end
		drawStep(row, selected, width, showsAll)
	end
	if #rows == 0 then
		ui.text(view.filter == "changed" and "Nothing is changed. Drag a step, or select it and press ALT+UP or ALT+DOWN." or "No step matches.", { colour = "quiet", wrap = true })
	end
end

-- A step that can be clicked to go to it
local function drawStepLink(id, row, note)
	if ui.clickable(id, { padding = "sm", background = "row", gap = "md", hint = "Go to this step" }, function()
		ui.text(row.label, { min = 80, grow = 1 })
		if note then
			ui.text(note, { colour = "quiet" })
		end
	end) then
		select(row)
	end
end

local function drawKeys(id, keys)
	local isExpanded = view.expanded[id]
	local shown = isExpanded and #keys or math.min(maxKeys, #keys)
	ui.text(table.concat(keys, ", ", 1, shown), { style = "small", colour = "quiet", wrap = true })
	if #keys > maxKeys and ui.clickable(id .. "more", { padding = "xs" }, function()
		ui.text(isExpanded and "Show fewer" or s_format("Show %d more", #keys - shown), { style = "small" })
	end) then
		view.expanded[id] = not isExpanded
	end
end

local function countValues(count)
	return count == 1 and "1 value" or count .. " values"
end

local function drawLinks(row, field, title, colour, explanation)
	local list = row[field .. "List"]
	if #list == 0 then
		return
	end
	ui.column({ gap = "sm" }, function()
		ui.text(title, { style = "strong", colour = colour })
		if explanation then
			ui.text(explanation, { style = "small", colour = "quiet", wrap = true })
		end
		for _, entry in ipairs(list) do
			local id = row.id .. field .. entry.row.id
			drawStepLink(id, entry.row, countValues(#entry.keys))
			drawKeys(id, entry.keys)
		end
	end)
end

local function drawStepDetail(row)
	local editor = view.editor
	ui.column({ gap = "xs" }, function()
		ui.text(row.label, { style = "heading", wrap = true })
		ui.text(row.group .. ". " .. row.source .. ".", { colour = "quiet", wrap = true })
		if row.runs > 0 then
			ui.text(s_format("%.2f ms in %d runs per refresh, %.0f%% of the total", row.time, row.runs, row.time / view.model.total * 100), { wrap = true })
		else
			ui.text("Did not run in this recording.", { wrap = true })
		end
	end)
	if not row.isFixed then
		ui.row({ gap = "md", wrap = true }, function()
			if ui.button("step up", "Earlier", { icon = "up", disabled = not editor.canMove(row.id, -1), hint = "ALT+UP" }) then
				edit("move", row.id, -1)
			end
			if ui.button("step down", "Later", { icon = "down", disabled = not editor.canMove(row.id, 1), hint = "ALT+DOWN" }) then
				edit("move", row.id, 1)
			end
			local isOff = editor.isOff(row.id)
			if ui.button("step off", isOff and "Turn on" or "Turn off", { hint = "DELETE" }) then
				edit("setOff", row.id, not isOff)
			end
			if (isOff or row.isMoved) and ui.button("step restore", "Put back") then
				edit("restore", row.id)
			end
		end)
	end
	if row.pass then
		ui.column({ }, function()
			ui.text("Why this is a separate pass", { style = "strong" })
			ui.text(row.pass, { wrap = true })
		end)
	end
	if not row.access then
		ui.text("This step didn't run for the main skill, so its values were not recorded.", { colour = "quiet", wrap = true })
		return
	end
	if #row.usesList == 0 and #row.givesList == 0 and #row.earlyList == 0 then
		ui.text("No values recorded in common with other steps.", { colour = "quiet", wrap = true })
	end
	drawLinks(row, "early", "Read before the last write", "warning", "A later step still changes these. Check whether this step should see the final value.")
	drawLinks(row, "uses", "Uses values from", "gives")
	drawLinks(row, "gives", "Gives values to", "uses")
end

local function drawIssue(index, issue)
	local id = "issue " .. index
	local before, after = issue.before and issue.before.label, issue.after and issue.after.label
	ui.column({ gap = "xs" }, function()
		if issue.reader then
			drawStepLink(id, view.model.byId[issue.reader.id], countValues(#issue.keys))
		else
			ui.row({ padding = "sm", gap = "md", background = "row" }, function()
				ui.text("Result of the calculation", { min = 80, grow = 1 })
				ui.text(countValues(#issue.keys), { colour = "quiet" })
			end)
		end
		ui.text(not after and "No longer set by " .. before .. " before this" or not before and "Now set before this, by " .. after or "Now from " .. after .. ", instead of " .. before, { style = "small", colour = "warning", wrap = true })
		drawKeys(id, issue.keys)
	end)
end

local function drawChanges()
	local changes = view.editor.getChanges()
	if #changes == 0 then
		ui.text("The order is the one from Steps.lua.", { colour = "quiet", wrap = true })
		ui.text("Drag a step to move it, or use ALT+UP and ALT+DOWN. The box in front of a step turns it off.", { colour = "quiet", wrap = true })
		return
	end
	ui.column({ gap = "sm" }, function()
		ui.text("Changed steps", { style = "strong" })
		for _, change in ipairs(changes) do
			local id = change.step.id
			ui.row({ gap = "sm" }, function()
				ui.column({ grow = 1, min = 100 }, function()
					drawStepLink("change " .. id, view.model.byId[id], change.isOff and "Off" or "Moved")
				end)
				if ui.button("restore " .. id, "Put back", { kind = "quiet", padding = "sm" }) then
					edit("restore", id)
				end
			end)
		end
	end)
	ui.column({ gap = "md" }, function()
		ui.text("Values that come from somewhere else", { style = "strong" })
		ui.text(#view.issues == 0 and "None, going by what the main skill read and wrote in the recording. The results tab shows what the calculation says." or
			"Going by what the main skill read and wrote in the recording. Not every one of these changes a result.", { style = "small", colour = "quiet", wrap = true })
		for index, issue in ipairs(view.issues) do
			drawIssue(index, issue)
		end
	end)
end

local function formatValue(value)
	if type(value) == "number" then
		return value % 1 == 0 and s_format("%d", value) or s_format("%.4g", value)
	end
	return value == nil and "-" or tostring(value)
end

local resultColumns = {
	{ id = "name", label = "Value", min = 100, grow = 3 },
	{ id = "before", label = "Before", min = 56, grow = 1, align = "right" },
	{ id = "after", label = "After", min = 56, grow = 1, align = "right" },
	{ id = "change", label = "Change", width = 68, align = "right", hideBelow = 380 },
}

local function getChange(difference)
	local before, after = difference.before, difference.after
	if type(before) == "number" and type(after) == "number" and before ~= 0 then
		local percent = (after / before - 1) * 100
		if math.abs(percent) < 10000 then
			return s_format("%+.1f%%", percent)
		end
	end
	return ""
end

local function drawResults()
	local comparison = view.comparison
	if not comparison or view.needsComparison() then
		ui.text("Calculating...", { colour = "quiet" })
		return
	elseif comparison.message then
		ui.text("The calculation stops with an error in this order", { style = "strong", colour = "warning", wrap = true })
		if comparison.step then
			drawStepLink("failed", view.model.byId[comparison.step.id], "stopped here")
		end
		ui.text(comparison.message, { style = "small", colour = "quiet", wrap = true })
		return
	elseif #comparison.differences == 0 then
		ui.text(view.editor.isChanged() and s_format("Same results: none of %d values is different in this build. Other builds may use what this one doesn't.", comparison.compared)
			or "Nothing is changed, so there is nothing to compare.", { colour = "quiet", wrap = true })
		return
	end
	ui.text(s_format("%d of %d values are different", #comparison.differences, comparison.compared), { style = "strong", colour = "warning", wrap = true })
	view.resultSearch = ui.textInput("result search", view.resultSearch or "", { placeholder = "Search values", canClear = true })
	local search, found = view.resultSearch:lower(), { }
	for _, difference in ipairs(comparison.differences) do
		local name = (difference.actor == "Player" and "" or difference.actor .. " ") .. (difference.label and difference.label .. " (" .. difference.key .. ")" or difference.key)
		if search == "" or name:lower():find(search, 1, true) then
			t_insert(found, { name = name, difference = difference })
		end
	end
	ui.table("results", resultColumns, #found, function(index, column)
		local difference = found[index].difference
		if column == "name" then
			return found[index].name, difference.label and "text" or "quiet"
		elseif column == "change" then
			return getChange(difference), "quiet"
		end
		return formatValue(difference[column])
	end, { fill = true })
end

local function getTabs(hasSteps)
	local changes, comparison = #view.editor.getChanges(), view.comparison
	local isCurrent = comparison and not view.needsComparison()
	local tabs = {
		{ id = "step", label = "Step" },
		{ id = "changes", label = changes > 0 and s_format("Changes (%d)", changes) or "Changes" },
		{ id = "results", label = isCurrent and (comparison.message and "Results (error)" or #comparison.differences > 0 and s_format("Results (%d)", #comparison.differences)) or "Results" },
	}
	if hasSteps then
		t_insert(tabs, 1, { id = "steps", label = "Steps" })
	end
	return tabs
end

-- drawList: draws the steps when they are one of the tabs
local function drawPanel(props, selected, drawList)
	props.gap, props.padding, props.background = "md", "md", "panel"
	ui.column(props, function()
		local tab = not drawList and view.tab == "steps" and "step" or view.tab
		tab = ui.tabs("tab", getTabs(drawList ~= nil), tab)
		view.tab = tab
		if tab == "steps" then
			drawList()
		elseif tab == "results" then
			ui.column({ fill = true, gap = "md", minHeight = 60 }, drawResults)
		else
			-- Each tab keeps its own position
			ui.scroll("detail " .. view.tab, { fill = true, gap = "lg", minHeight = 60 }, function()
				if view.tab == "step" then
					drawStepDetail(selected)
				else
					drawChanges()
				end
			end)
		end
	end)
end

-- Follows the step that is being dragged, and moves it when it is let go
local function updateDrag()
	local dropped = ui.getDropped()
	if dropped and view.dragged and dropped == view.dragged.id and view.target then
		view.selected = dropped
		edit("moveNextTo", dropped, view.target.id, view.target.isAfter)
	end
	local id = ui.getDragged()
	local row = id and view.model.byId[id]
	view.dragged = row and not row.isFixed and view.filter == "all" and view.search == "" and row or nil
	view.target = nil
end

---@param viewPort table
---@param inputEvents table[]
---@param actions { record: fun(), close: fun(), save: fun(), copy: fun() }
---@param revision number Changes when the build is calculated again
function view.draw(viewPort, inputEvents, actions, revision)
	ui.begin(inputEvents)
	if view.model then
		updateDrag()
		if view.modelVersion ~= view.editor.version then
			updateModel()
		end
	end
	if view.revealFrames > 0 then
		view.revealFrames = view.revealFrames - 1
		ui.reveal("steps", view.selected)
	end
	ui.column({ padding = "lg", gap = "md", background = "page" }, function()
		drawHeader(actions, revision)
		if not view.model then
			return
		end
		local selected = view.model.byId[view.selected]
		-- Side by side when both fit, otherwise the details go below the steps, or in the same place in a small window
		if viewPort.width >= 900 then
			ui.row({ id = "columns", fill = true }, function()
				local area = ui.getArea("columns")
				local width = math.floor((area and area.w or viewPort.width - 32) * view.share)
				ui.scroll("steps", { width = width, gap = "xs", stretch = true, minHeight = 100 }, function() drawSteps(selected, width) end)
				view.share = ui.splitter("share", "columns", view.share)
				drawPanel({ grow = 1, min = 100, stretch = true }, selected)
			end)
		else
			local function drawList()
				ui.scroll("steps", { fill = true, gap = "xs", minHeight = 100 }, function() drawSteps(selected, viewPort.width) end)
			end
			if viewPort.height < 640 then
				drawPanel({ fill = true, minHeight = 100 }, selected, drawList)
			else
				drawList()
				drawPanel({ height = math.floor(viewPort.height * 0.4) }, selected)
			end
		end
	end)
	if view.dragged then
		local isOutside = not view.target and not ui.isHovered(view.dragged.id)
		ui.popup("dragged", { isHint = true, atCursor = true, padding = "sm", max = 360 }, function()
			ui.text(view.dragged.label, { })
			if isOutside then
				ui.text("Only within " .. view.dragged.sequence.label, { style = "small", colour = "quiet" })
			end
		end)
	end
	if view.model then
		useKeys()
	end
	return ui.finish(viewPort)
end

return view
