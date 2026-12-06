#!/usr/bin/env python3
"""docs_check.py - executable documentation contracts.

Checks every Markdown file for broken relative links and for the informal
terms that the glossary used to list as prose. Code spans and fenced blocks
are exempt because engine paths and class names are identifiers, not prose.
docs/quirks.txt is an append-only evidence log, not current documentation.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# One concept, one word. The linter owns the list that used to live in
# docs/glossary.md as a "Terms to Avoid" table.
FORBIDDEN = {
    "heli": "helicopter",
    "veh": "vehicle",
    "ammo": "ammunition",
    "medkit": "medical kit",
    "stim": "stimulant",
    "quirk": "known issue",
    "receipt": "evidence or source",
    "book": "registry",
    "sweep": "cleanup or scan",
    "funnel": "filter",
    "flycam": "free camera",
    "jalopy": "jeep",
    "buggy": "jeep, except models/buggy.mdl",
}
# "flag" and "swarm" are context-dependent; the current docs do not use them
# as synonyms, so the words remain available in ordinary English.
FORBIDDEN_PHRASES = {
    r"\bflag(?:s)?\b": "capture point",
    r"(?<!headcrab )\bswarm\b": "headcrab swarm",
}

LINK = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
FENCE = re.compile(r"```.*?```", re.S)
INLINE = re.compile(r"`[^`]*`")

# Root instructions are the most expensive context an agent reads. Keep them
# short enough to stay a routing layer, not a second manual.
ROOT_BUDGET_BYTES = 2000


def markdown_files():
    paths = []
    for name in ("README.md", "AGENTS.md"):
        path = os.path.join(ROOT, name)
        if os.path.isfile(path):
            paths.append(path)
    docs = os.path.join(ROOT, "docs")
    if os.path.isdir(docs):
        for name in sorted(os.listdir(docs)):
            if name.endswith(".md"):
                paths.append(os.path.join(docs, name))
    tools = os.path.join(ROOT, "tools")
    if os.path.isdir(tools):
        for dirpath, _, names in os.walk(tools):
            for name in sorted(names):
                if name.endswith(".md"):
                    paths.append(os.path.join(dirpath, name))
    return paths


def strip_code(text):
    return INLINE.sub("", FENCE.sub("", text))


def check_links(path, text):
    problems = []
    for target in LINK.findall(text):
        target = target.strip()
        if not target or target.startswith(("#", "http://", "https://", "mailto:")):
            continue
        target = target.split("#", 1)[0]
        if not target:
            continue
        resolved = os.path.normpath(os.path.join(os.path.dirname(path), target))
        if not os.path.exists(resolved):
            problems.append("broken link %r" % target)
    return problems


def check_terms(path, text):
    problems = []
    prose = strip_code(text)
    for term, replacement in FORBIDDEN.items():
        for match in re.finditer(r"\b%s\b" % re.escape(term), prose, re.I):
            line = prose.count("\n", 0, match.start()) + 1
            problems.append("%s:%d: use %r, not %r" % (path, line, replacement, term))
    for pattern, replacement in FORBIDDEN_PHRASES.items():
        for match in re.finditer(pattern, prose, re.I):
            line = prose.count("\n", 0, match.start()) + 1
            problems.append("%s:%d: use %r, not %r" % (path, line, replacement, match.group(0)))
    return problems


def main():
    problems = []
    checked = 0
    for path in markdown_files():
        with open(path, encoding="utf-8", errors="replace") as fh:
            text = fh.read()
        problems.extend(check_links(path, text))
        problems.extend(check_terms(path, text))
        if os.path.relpath(path, ROOT) == "AGENTS.md" and len(text.encode("utf-8")) > ROOT_BUDGET_BYTES:
            problems.append("%s: root instructions exceed %d bytes" % (path, ROOT_BUDGET_BYTES))
        checked += 1
    for problem in problems:
        print("DOCS", problem)
    if problems:
        return 1
    print("OK docs (%d files)" % checked)
    return 0


if __name__ == "__main__":
    sys.exit(main())
