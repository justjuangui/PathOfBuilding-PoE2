-- Path of Building
--
-- Module: Engine Clock
-- Seconds for measuring short things.
--
-- os.clock only has millisecond steps on Windows, which is longer than most steps take
local clock = os.clock
if jit.os == "Windows" then
	local ffi = require("ffi")
	ffi.cdef("int QueryPerformanceCounter(int64_t *); int QueryPerformanceFrequency(int64_t *);")
	local value = ffi.new("int64_t[1]")
	ffi.C.QueryPerformanceFrequency(value)
	local frequency = tonumber(value[0])
	clock = function()
		ffi.C.QueryPerformanceCounter(value)
		return tonumber(value[0]) / frequency
	end
end

---@return number
return clock
