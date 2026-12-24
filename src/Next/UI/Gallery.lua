-- Path of Building
--
-- Module: UI Gallery
-- Every control in every state, to look at them and to check them. Press CTRL+F9 in a build to open it.
--
local ui = LoadModule("Next/UI/Ui")

local gallery = { }
local values = { name = "", search = "Spark", level = 20, quality = 35, tab = "one", skill = "fireball", isOn = true, isOff = false, isOpen = true, split = 0.5, width = 200 }
gallery.values = values

local tabs = { { id = "one", label = "First" }, { id = "two", label = "Second" }, { id = "three", label = "Third", disabled = true } }
local skills = { }
for _, name in ipairs({ "Arc", "Comet", "Despair", "Fireball", "Flame Wall", "Frost Bomb", "Ice Nova", "Spark" }) do
	table.insert(skills, { id = name:lower(), label = name })
end
local columns = {
	{ id = "name", label = "Name", min = 80, grow = 2 },
	{ id = "level", label = "Level", width = 60, align = "right" },
	{ id = "note", label = "Left out when narrow", min = 120, grow = 1, hideBelow = 420 },
}

local function group(title, content)
	ui.column({ gap = "md", padding = "md", background = "panel", min = 300, grow = 1 }, function()
		ui.text(title, { style = "strong", colour = "quiet" })
		content()
	end)
end

local stats = { { "Life", "2,450" }, { "Mana", "1,120" }, { }, { "Armour", "8,300" }, { "Evasion", "640" } }
local function drawSeparators()
	ui.notice("A notice has a stripe next to all of its lines, so that it is clear where it ends and where the next one starts, also when it is a long one.")
	ui.notice("This is another one.", { colour = "warning" })
	ui.row({ stretch = true }, function()
		ui.column({ width = values.width, padding = "sm", background = "page" }, function()
			for _, stat in ipairs(stats) do
				if stat[1] then
					ui.row({ gap = "md" }, function()
						ui.text(stat[1], { grow = 1, min = 40 })
						ui.text(stat[2], { align = "right", hasDetails = stat[1] == "Life" })
					end)
				else
					ui.separator("group")
				end
			end
		end)
		values.width = ui.resizer("resizer", values.width, { min = 160, max = 260 })
	end)
end

-- A label with a control next to it, or above it when there is no space
local function field(label, content)
	ui.row({ gap = "md", wrap = true }, function()
		ui.text(label, { width = 96, centre = true, colour = "quiet" })
		ui.row({ min = 160, grow = 1, gap = "md" }, content)
	end)
end

local function drawButtons()
	ui.row({ gap = "md", wrap = true }, function()
		if ui.button("primary", "Primary", { kind = "primary" }) then
			values.isAsking = true
		end
		ui.button("normal", "Normal", { hint = "A hint appears when the cursor stays on a control for a moment." })
		ui.button("quiet", "Quiet", { kind = "quiet" })
		ui.separator("group")
		ui.button("tooltip", "Tooltip", { tooltip = function(target)
			target:Clear()
			target:AddLine(16, "The same box as everywhere else in PoB,")
			target:AddLine(16, "for what needs more than a hint.")
		end })
		ui.button("icon", "With icon", { icon = "plus" })
		ui.button("off", "Disabled", { disabled = true })
	end)
	values.tab = ui.tabs("tabs", tabs, values.tab)
	ui.row({ gap = "lg", wrap = true }, function()
		values.isOn = ui.checkbox("on", values.isOn, "Checkbox")
		values.isOff = ui.checkbox("off box", values.isOff, "Another one")
		ui.checkbox("disabled box", true, "Disabled", { disabled = true })
	end)
end

local function drawFields()
	field("Text", function()
		values.name = ui.textInput("name", values.name, { grow = 1, min = 100, placeholder = "Name of the build" })
	end)
	field("Search", function()
		values.search = ui.textInput("search", values.search, { grow = 1, min = 100, canClear = true })
	end)
	field("List", function()
		values.skill = ui.dropdown("skill", skills, values.skill, { grow = 1, min = 100 })
	end)
	field("Number", function()
		values.level = ui.numberInput("level", values.level, { min = 1, max = 40 })
	end)
	field("Slider", function()
		values.quality = ui.slider("quality", values.quality, { min = 0, max = 100, step = 5 })
		ui.text(tostring(values.quality), { width = 32, align = "right", centre = true })
	end)
end

---@param viewPort table
---@param inputEvents table[]
---@param actions { close: fun() }
function gallery.draw(viewPort, inputEvents, actions)
	ui.begin(inputEvents)
	ui.column({ padding = "lg", gap = "md", background = "page" }, function()
		ui.row({ gap = "md" }, function()
			ui.text("Controls", { style = "title", grow = 1, min = 80 })
			if ui.button("close", "Close") then
				actions.close()
			end
		end)
		ui.scroll("gallery", { fill = true, gap = "md", minHeight = 100 }, function()
			ui.row({ gap = "md", wrap = true }, function()
				group("Buttons and choices", drawButtons)
				group("Fields", drawFields)
				group("Notices, separators and an edge that can be moved", drawSeparators)
			end)
			values.isOpen = ui.section("section", "Section with a table of 1000 rows", values.isOpen, { note = "of which only the visible ones are drawn" })
			if values.isOpen then
				ui.table("table", columns, 1000, function(index, column)
					if column == "level" then
						return tostring(index % 40 + 1)
					end
					return column == "name" and "Row " .. index or "Note " .. index, column == "note" and "quiet" or nil
				end, { height = 240 })
			end
			ui.row({ id = "split", height = 80 }, function()
				local area = ui.getArea("split")
				local width = area and area.w or 400
				ui.column({ width = math.floor(width * values.split), padding = "md", background = "panel", stretch = true }, function()
					ui.text("Drag the line next to this", { wrap = true })
				end)
				values.split = ui.splitter("splitter", "split", values.split)
				ui.column({ grow = 1, padding = "md", background = "panel", stretch = true }, function()
					ui.text("to share the space", { wrap = true })
				end)
			end)
		end)
	end)
	if values.isAsking then
		local isDismissed = ui.dialog("question", "Close the gallery?", { max = 400 }, function()
			ui.text("A question can be answered with the keyboard as well. ESCAPE or a click next to it cancels.", { wrap = true })
			ui.row({ gap = "md" }, function()
				if ui.button("question yes", "Close", { kind = "primary" }) then
					values.isAsking = false
					actions.close()
				end
				if ui.button("question no", "Cancel") then
					values.isAsking = false
				end
			end)
		end)
		if isDismissed then
			values.isAsking = false
		end
	end
	return ui.finish(viewPort)
end

gallery.ui = ui
gallery.usesEscape = ui.usesEscape

return gallery
