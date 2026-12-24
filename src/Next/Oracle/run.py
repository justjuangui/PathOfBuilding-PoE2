"""Runs the oracle on Windows with the LuaJIT that ships in runtime/, so nothing has to be installed.

python src/Next/Oracle/run.py [the same arguments as run.lua]
python src/Next/Oracle/run.py --screens [the same arguments as Screens/run.lua]
"""
import ctypes
import os
import sys
from pathlib import Path

src = Path(__file__).resolve().parents[2]
runtime = src.parent / "runtime"


def quote(text):
    return "[==[" + str(text).replace("\\", "/") + "]==]"


runner = "Next/Screens/run.lua" if "--screens" in sys.argv else "Next/Oracle/run.lua"
# Build files are given relative to where the command was run, but PoB has to run from src
arguments = [f"--order={Path(a[8:]).resolve()}" if a.startswith("--order=") else a if a.startswith("--") else Path(a).resolve() for a in sys.argv[1:] if a != "--screens"]
os.chdir(src)
os.add_dll_directory(str(runtime))
lua = ctypes.CDLL(str(runtime / "lua51.dll"))
lua.luaL_newstate.restype = ctypes.c_void_p
lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
lua.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]

script = f"""
arg = {{ {", ".join(quote(a) for a in arguments)} }}
package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;./?.lua;" .. package.path
package.cpath = {quote(runtime)} .. "/?.dll;" .. package.cpath
local ok, err = xpcall(function() dofile("{runner}") end, debug.traceback)
if not ok then print(err) io.stdout:flush() os.exit(2) end
"""
state = lua.luaL_newstate()
lua.luaL_openlibs(state)
if lua.luaL_loadstring(state, script.encode()) or lua.lua_pcall(state, 0, 0, 0):
    sys.exit("Could not start the oracle")
