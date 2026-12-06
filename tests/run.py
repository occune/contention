#!/usr/bin/env python3
"""Run isolated LuaJIT regression tests without requiring a GMod process.

The test files provide small engine mocks. They are not a substitute for a
listen-server test; actual GLua extensions and engine behavior require GMod.

After the suite, the static guards run: a guard failure fails the whole run,
so continuous integration covers them through this same entry point.
"""
import ctypes
import ctypes.util
import os
from pathlib import Path
import subprocess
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
test_failures = []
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
            detail = message.decode(errors="replace") if message else "unknown Lua error"
            test_failures.append((path.name, detail))
            print(f"FAIL {path.name}: {detail}", flush=True)
        else:
            print(f"PASS {path.name}", flush=True)
    finally:
        lua.lua_close(state)


def git_tracked_lua_files():
    """The file list lua_balance scans: git-tracked *.lua files, falling back
    to a tree walk when git is unavailable (a checkout without metadata)."""
    try:
        result = subprocess.run(
            ["git", "ls-files", "*.lua"],
            capture_output=True, text=True, check=True,
        )
        tracked = [line for line in result.stdout.splitlines() if line.strip()]
        if tracked:
            return tracked
    except (OSError, subprocess.CalledProcessError):
        pass
    return [str(path) for path in sorted(root.rglob("*.lua"))]


# Static guards: run the same checks the developers run, so a defect the
# guards catch cannot reach main through an unnoticed local run. These are
# executable contracts, not a prose checklist.
guard_commands = [
    ("lua_check", ["tools/guards/lua_check.py", "."]),
    ("lua_balance", ["tools/guards/lua_balance.py"] + git_tracked_lua_files()),
    ("dead_code_scan", ["tools/guards/dead_code_scan.py", "."]),
    ("docs_check", ["tools/guards/docs_check.py"]),
    ("build_bump", ["tools/guards/build_bump.py"]),
]
failed = False
for guard_name, command in guard_commands:
    print(f"GUARD {guard_name}", flush=True)
    result = subprocess.run([sys.executable] + command)
    if result.returncode != 0:
        print(f"GUARD FAILED: {guard_name}", flush=True)
        failed = True

if test_failures or failed:
    sys.exit(f"{len(test_failures)} regression test(s) failed; "
             f"static guards {'failed' if failed else 'passed'}")
