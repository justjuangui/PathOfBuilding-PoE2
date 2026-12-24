-- Path of Building
--
-- Module: Sidebar Model
-- What the side bar shows and what can be done with it, as data and functions. It draws nothing, and nothing outside of it knows a build.
-- For now it reads the controls of the current side bar and uses them for every change, so that both side bars do exactly the same.
--
local ipairs = ipairs
local type = type
local t_insert = table.insert

-- The current control behind each entry
local tabs = { "modeTree", "modeSkills", "modeItems", "modeCalcs", "modeConfig", "modeNotes", "modeParty", "modeCompare", "modeImport" }
-- hidesSingle: left out when there is nothing to choose. buttons: what else belongs to it.
local fields = {
	{ id = "mainSocketGroup", label = "Group" },
	{ id = "mainSkill", label = "Skill", hidesSingle = true },
	{ id = "statSet", label = "Stats of", hidesSingle = true },
	{ id = "mainSkillPart", label = "Part" },
	{ id = "mainSkillStageCount", label = "Stages", isNumber = true },
	{ id = "mainSkillMineCount", label = "Mines", isNumber = true },
	{ id = "mainSkillMinion", label = "Minion", buttons = { "mainSkillMinionLibrary", "mainSkillBeastLibrary" } },
	{ id = "mainSkillMinionSkill", label = "Its skill", hidesSingle = true },
	{ id = "mainSkillMinionSkillStatSet", label = "Stats of", hidesSingle = true },
}

local function isShown(control)
	return control:GetProperty("shown")
end

local function getTabs(controls)
	local result = { }
	for index, id in ipairs(tabs) do
		local control = controls[id]
		result[index] = { id = id, label = control.label, isSelected = control:GetProperty("locked"), select = control.onClick }
	end
	return result
end

local function getField(controls, rule)
	local control = controls[rule.id]
	local field = { id = rule.id, label = rule.label, isDisabled = not control:GetProperty("enabled"), buttons = { } }
	if rule.isNumber then
		field.number = tonumber(control.buf) or 0
		field.set = function(value) control:SetText(tostring(value), true) end
	else
		field.options, field.selected = { }, control.selIndex
		for index, entry in ipairs(control.list) do
			field.options[index] = {
				id = tostring(index), label = type(entry) == "table" and entry.label or tostring(entry),
				tooltip = control.tooltipFunc and function(target) control.tooltipFunc(target, "HOVER", index, entry) end or nil,
			}
		end
		field.set = function(index) control:SetSel(index) end
	end
	for _, id in ipairs(rule.buttons or { }) do
		if isShown(controls[id]) then
			t_insert(field.buttons, { id = id, label = controls[id].label, click = controls[id].onClick })
		end
	end
	return field
end

local function getFields(controls)
	local result = { }
	for _, rule in ipairs(fields) do
		local control = controls[rule.id]
		if isShown(control) and (rule.isNumber or #control.list > (rule.hidesSingle and 1 or 0)) then
			t_insert(result, getField(controls, rule))
		end
	end
	return result
end

local function getStats(statBox)
	local result = { }
	for index, line in ipairs(statBox.list) do
		local kind = not line[1] and "space" or line[2] and "stat" or line.align and "note" or "heading"
		result[index] = { kind = kind, label = line[1], value = line[2], hasBreakdown = line.breakdown ~= nil, source = line }
	end
	return result
end

---@class SidebarModel
---@field tabs { id: string, label: string, isSelected: boolean, select: fun() }[]
---@field skillLabel string
---@field fields table[] id, label, isDisabled, set and buttons. A list has options, as for ui.dropdown, and the number of the selected one. The others have a number.
---@field stats { kind: "stat"|"note"|"heading"|"space", label: string?, value: string?, hasBreakdown: boolean, source: table }[]
---@field warnings string[]

---@param build Build
---@return SidebarModel
return function(build)
	local controls = build.controls
	return {
		tabs = getTabs(controls),
		skillLabel = controls.mainSkillLabel:GetProperty("label"),
		fields = getFields(controls),
		stats = getStats(controls.statBox),
		warnings = controls.warnings.lines,
	}
end
