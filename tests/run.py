#!/usr/bin/env python3
"""Run isolated LuaJIT regression tests without requiring a GMod process.

The test files provide small engine mocks. They are not a substitute for a
listen-server test; actual GLua extensions and engine behavior require GMod.
"""
import ctypes
import ctypes.util
import os
from pathlib import Path
import sys

root = Path(__file__).resolve().parent.parent
os.chdir(root)
name = ctypes.util.find_library("luajit-5.1")
if not name:
    sys.exit("LuaJIT 5.1 shared library not found")
lua = ctypes.CDLL(name)
lua.luaL_newstate.restype = ctypes.c_void_p
lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
lua.luaL_loadfile.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
lua.luaL_loadfile.restype = ctypes.c_int
lua.lua_pcall.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int]
lua.lua_pcall.restype = ctypes.c_int
lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
lua.lua_tolstring.restype = ctypes.c_char_p
lua.lua_close.argtypes = [ctypes.c_void_p]

files = sorted((root / "tests").glob("test_*.lua"))
if not files:
    sys.exit("No Lua tests found")
for path in files:
    state = lua.luaL_newstate()
    if not state:
        sys.exit("Unable to create Lua state")
    try:
        lua.luaL_openlibs(state)
        result = lua.luaL_loadfile(state, os.fsencode(path))
        if result == 0:
            result = lua.lua_pcall(state, 0, 0, 0)
        if result:
            message = lua.lua_tolstring(state, -1, None)
            sys.exit(f"{path.name}: {message.decode(errors='replace') if message else 'unknown Lua error'}")
        print(f"PASS {path.name}", flush=True)
    finally:
        lua.lua_close(state)
