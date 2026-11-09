#!/usr/bin/env python3
""" lua_check.py <root>
Checks every *.lua under <root>. Prefers real luac -p when available; when the
binary is missing shares lua_balance.py's char-level lexer (same contract,
same false-positive immunity) as the worst-effort scan.
Prints `OK <file>` per clean file, `NOTE:` when falling back, `FAIL <file>:`.
"""
import os
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lua_balance


def main(argv):
    if len(argv) < 2:
        print("usage: lua_check.py <root>")
        return 2
    root = sys.argv[1]
    files = sorted(os.path.join(dp, name) for dp, _, names in os.walk(root)
                   for name in names if name.endswith(".lua"))
    luac = shutil.which("luac")
    if not luac:
        print("NOTE: no luac found - ran worst-effort scans only")
    bad = 0
    for path in files:
        result, message = True, ""
        if luac:
            run = subprocess.run([luac, "-p", path], capture_output=True, text=True)
            if run.returncode != 0:
                lines = run.stderr.strip().splitlines()
                result, message = False, (lines[-1] if lines else "luac failed")
        if result and not luac:
            try:
                messages = lua_balance.proc_file(path)
            except OSError as exc:
                messages = ["unreadable: %s" % exc]
            if messages:
                result, message = False, messages[0].split(": ", 1)[-1]
        print(("OK " + path) if result else ("FAIL " + path + ": " + message))
        bad += 0 if result else 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
