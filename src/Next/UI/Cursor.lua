-- Path of Building
--
-- Module: UI Cursor
-- PoB can't change the shape of the cursor, so the UI draws one in its place and this hides the real one meanwhile.
-- All screens share it, and LaunchNext.lua ends each frame, so that the real one comes back when a screen is no longer drawn.
--
local cursor = { }

local isHidden = false

-- For this frame. The controls ask for it, not the screens.
---@param shape "resize"
function cursor.set(shape)
	cursor.shape = shape
end

function cursor.endFrame()
	local shouldHide = cursor.shape ~= nil
	if shouldHide ~= isHidden then
		isHidden = shouldHide
		ShowCursor(not shouldHide)
	end
	cursor.shape = nil
end

return cursor
