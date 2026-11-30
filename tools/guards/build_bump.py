#!/usr/bin/env python3
"""build_bump.py [base-ref]

Fails when a client-visible gamemode file changed without a CON.BUILD
increase relative to base-ref. The default base is HEAD, which makes a local
working-tree run catch an unbumped change before commit. CI passes the pull
request base or the pushed-from commit through CONTENTION_BASE.

The check is deliberately conservative: client modules, shared modules,
entities, weapons, and the gamemode entry point all ship to clients.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILD = re.compile(r"CON\.BUILD\s*=\s*(\d+)")
CLIENT_PREFIXES = (
    "gamemode/cl_",
    "gamemode/sh_",
    "gamemode/shared.lua",
    "gamemode/init.lua",
    "gamemode/entities/",
    "gamemode/weapons/",
)


def git(*args):
    return subprocess.run(
        ["git"] + list(args), cwd=ROOT, capture_output=True, text=True
    )


def read_build(text):
    match = BUILD.search(text or "")
    return int(match.group(1)) if match else None


def main(argv):
    base = argv[1] if len(argv) > 1 else os.environ.get("CONTENTION_BASE", "HEAD")
    if not base or set(base) == {"0"}:
        print("OK build bump (no base commit)")
        return 0

    changed = git("diff", "--name-only", base, "--")
    if changed.returncode != 0:
        print("NOTE: build bump check skipped; cannot diff against %r" % base)
        return 0
    files = set(line for line in changed.stdout.splitlines() if line)
    # A new client file is untracked until it is staged, so git diff alone
    # would let an unbumped addition through a local pre-commit run.
    status = git("status", "--porcelain")
    for line in status.stdout.splitlines():
        if line.startswith("?? "):
            files.add(line[3:])
    client = [path for path in sorted(files) if path.startswith(CLIENT_PREFIXES)]
    if not client:
        print("OK build bump (no client-visible changes)")
        return 0

    current = read_build(open(os.path.join(ROOT, "gamemode", "sh_config.lua"), encoding="utf-8").read())
    old_text = git("show", "%s:gamemode/sh_config.lua" % base)
    old = read_build(old_text.stdout) if old_text.returncode == 0 else None
    if current is None:
        print("FAIL build bump: CON.BUILD is missing")
        return 1
    if old is not None and current <= old:
        print("FAIL build bump: client-visible files changed but CON.BUILD stayed at %d" % current)
        for path in client[:10]:
            print("  " + path)
        if len(client) > 10:
            print("  ... and %d more" % (len(client) - 10))
        return 1
    print("OK build %s (base %s)" % (current, old if old is not None else "?"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
