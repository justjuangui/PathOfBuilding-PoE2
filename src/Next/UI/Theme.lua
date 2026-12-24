-- Path of Building
--
-- Module: UI Theme
-- Sizes and colours used by every screen. Screens refer to these by name and never use numbers of their own.
--
local frame = 4 -- the line between the parts of the window

return {
	space = { none = 0, xs = 2, sm = 4, md = 8, lg = 16 },
	text = {
		small = { size = 14, font = "VAR" },
		body = { size = 16, font = "VAR" },
		strong = { size = 16, font = "VAR BOLD" },
		heading = { size = 20, font = "VAR BOLD" },
		title = { size = 24, font = "VAR BOLD" },
	},
	lineHeight = 1.2,
	colour = {
		page = { 0.06, 0.07, 0.08 },
		panel = { 0.11, 0.12, 0.14 },
		row = { 0.15, 0.16, 0.19 },
		button = { 0.20, 0.22, 0.26 },
		hover = { 0.27, 0.30, 0.35 },
		selected = { 0.16, 0.30, 0.42 },
		details = { 0.50, 0.50, 0.50 }, -- below a value that has more to show
		track = { 0.22, 0.24, 0.28 },
		bar = { 0.45, 0.70, 0.90 },
		text = { 0.92, 0.93, 0.95 },
		quiet = { 0.66, 0.70, 0.75 },
		gives = { 0.55, 0.85, 0.60 },
		uses = { 0.95, 0.75, 0.40 },
		warning = { 1.00, 0.52, 0.45 },
		disabled = { 0.42, 0.45, 0.49 },
		field = { 0.04, 0.05, 0.06 },
		border = { 0.34, 0.37, 0.42 },
		popup = { 0.14, 0.15, 0.18 },
		outline = { 0, 0, 0 },
		shade = { 0, 0, 0, 0.55 },
		focus = { 0.60, 0.80, 1.00 },
		frame = { 0.85, 0.85, 0.85 }, -- the lines between the parts of the window
		primary = { 0.14, 0.40, 0.60 },
		primaryHover = { 0.18, 0.48, 0.72 },
		accent = { 0.45, 0.70, 0.90 },
	},
	-- How each kind of button looks. text: when it isn't disabled
	buttons = {
		normal = { background = "button", hover = "hover", text = "text" },
		primary = { background = "primary", hover = "primaryHover", text = "text" },
		quiet = { hover = "hover", text = "quiet" },
	},
	-- group: between values that belong together. frame: between the parts of the window
	separators = {
		line = { size = 1, space = "none", colour = "border" },
		group = { size = 1, space = "sm", colour = "track" },
		frame = { size = frame, space = "none", colour = "frame" },
	},
	stripe = 3, -- next to a notice
	icon = 14,
	checkbox = 16,
	-- Pixels that the mouse moves before a press becomes a drag, and milliseconds until a hint shows
	dragDistance = 6,
	hintDelay = 450,
	scrollBar = 8,
	-- The edge between two parts of the window, and how much next to it can be grabbed as well
	frame = frame,
	reach = 4,
	dot = 2, -- of a dotted line, and the space after it
	scrollStep = 60,
}
