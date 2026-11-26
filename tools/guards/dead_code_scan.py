#!/usr/bin/env python3
"""dead_code_scan.py - silent-when-clean guard for dead file-scope locals.

Scans the gamemode's server/shared trees for file-scope `local` definitions
(`local name` / `local function name` at column 0) that are never referenced
again by name in the same file. Lexically forgiving on purpose: same-text
shadowings only ever overcount references, so it errs against false positives.
gamemode/sv_vehicles.lua is exempt - user-authorized foreign work zone.
Prints `DEAD <file>: ...` lines and exits 1 when it finds anything.
"""
import os
import re
import sys

DECL = re.compile(r"^local(?:\s+function)?\s+([A-Za-z_][A-Za-z0-9_]*)")


def scan(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        lines = fh.readlines()
    dead = []
    for number, line in enumerate(lines, 1):
        m = DECL.match(line)
        if not m:
            continue
        name = m.group(1)
        # Count references strictly AFTER the declaring line (declaration
        # itself holds the name once). Same-text shadowings only ever
        # overcount, so the scan errs against false positives.
        pattern = re.compile(r"\b%s\b" % re.escape(name))
        uses = sum(len(pattern.findall(later)) for later in lines[number:])
        if uses == 0:
            dead.append((number, name))
    return ["%s: unused file-scope local '%s' (line %d)" % (path, name, number)
            for number, name in dead]


def main(argv):
    root = argv[1] if len(argv) > 1 else os.getcwd()
    skip = {"sv_vehicles.lua"}
    bad = 0
    for dp, _, names in os.walk(root):
        if os.sep + "tests" + os.sep in dp + os.sep:
            continue
        for name in sorted(names):
            if not name.endswith(".lua") or name in skip:
                continue
            path = os.path.join(dp, name)
            for message in scan(path):
                print("DEAD", message)
                bad += 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
