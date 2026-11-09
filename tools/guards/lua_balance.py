#!/usr/bin/env python3
"""Lua balance checker over a char-level lexer (no luac dependency).

Handles comments (-- to EOL, --[[ ]=] long), strings ("..", '..', [=[ ]=]),
numbers (hex, exponents) and the block-keyword stack (function/then/do/repeat
vs end/until), so `if x elseif y then` chains and quoted '-- Pilot rocket
audio' payloads never fool the counting. Prints `OK <file>` per clean file
and `FAIL <file>: <detail>` otherwise. lua_check.py imports lex()/proc()
below to share the exact same lexer.
"""
import re
import sys

PAIR = {")": "(", "]": "[", "}": "{"}


def _long_close(text, i):
    """text[i] == '[' opening a long bracket; return index past its close, or None."""
    m = re.match(r"\[=*\[", text[i:])
    if not m:
        return None
    tag = m.group(0)
    close = "]" + "=" * (len(tag) - 2) + "]"
    j = text.find(close, i + len(tag))
    return (j + len(close)) if j != -1 else len(text)


def lex(text):
    """Yield (kind, value, line); kind is 'op' for brackets, 'word' for identifiers."""
    i, n, line = 0, len(text), 1
    while i < n:
        c = text[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        if c in " \t\r":
            i += 1
            continue
        if c == "-" and text.startswith("--", i):
            m = re.match(r"--\[=*\[", text[i:])
            if m:
                nxt = _long_close(text, i + 2)
                line += text.count("\n", i, nxt if nxt is not None else n)
                i = nxt if nxt is not None else n
            else:
                j = text.find("\n", i)
                i = n if j == -1 else j
            continue
        if c == "[":
            nxt = _long_close(text, i)
            if nxt is not None:
                line += text.count("\n", i, nxt)
                i = nxt
                continue
            yield ("op", c, line)
            i += 1
            continue
        if c in "\"'":
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == "\n":
                    break  # unterminated; worst-effort bail, next tokens decide
                if text[i] == c:
                    i += 1
                    break
                i += 1
            continue
        if c.isdigit():
            m = re.match(r"0[xX][0-9a-fA-F]+|[0-9]*\.?[0-9]+(?:[eE][+-]?[0-9]+)?", text[i:])
            step = m.group(0) if m else c
            line += step.count("\n")
            i += len(step)
            continue
        m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", text[i:])
        if m:
            yield ("word", m.group(0), line)
            i += len(m.group(0))
            continue
        if c in "([{)]}":
            yield ("op", c, line)
            i += 1
            continue
        i += 1  # . , : etc - nothing to balance


def proc(text, label):
    """Balance one chunk; return a list of human-readable problems."""
    problems = []
    stack = []  # ('p', open) for parens/braces; ('b', kw, line) for blocks
    last_word = ""
    for kind, value, line in lex(text):
        if kind == "op":
            if value in "([{":
                stack.append(("p", value, line))
            else:
                want = ("p", PAIR[value])
                if not stack or (stack[-1][0], stack[-1][1]) != want:
                    got = stack[-1] if stack else ("e", "none", 0)
                    problems.append("line %d: unbalanced '%s' (open stack holds '%s' from line %d)"
                                    % (line, value, got[1] if got[0] != "e" else "nothing", got[2]))
                    stack = []
                else:
                    stack.pop()
            continue
        if value in ("and", "or", "not", "in", "local", "return", "break",
                     "true", "false", "nil", "for", "while"):
            last_word = value
            continue
        if value == "if":
            # The if opens its block here; elseif/else/then below are links
            # inside the SAME block (a naive then-push miscounts the chain
            # and overflows every file using `elseif cond then` with a
            # condition between the keywords - the receipt this guard was
            # patched for at build 152).
            stack.append(("b", "if", line))
            last_word = value
            continue
        if value in ("elseif", "else", "then"):
            last_word = value
            continue
        if value in ("function", "do", "repeat"):
            stack.append(("b", value, line))
            last_word = value
            continue
        if value == "elseif" or value == "else":
            last_word = value
            continue
        if value == "until":
            if stack and stack[-1][0] == "b" and stack[-1][1] == "repeat":
                stack.pop()
            else:
                got = stack[-1] if stack else ("e", "none", 0)
                problems.append("line %d: 'until' closes a '%s' block (opened line %d)"
                                % (line, got[1] if got[0] == "b" else "nothing", got[2] if got[0] == "b" else 0))
                stack = []
            last_word = value
            continue
        if value == "end":
            if stack and stack[-1][0] == "b" and stack[-1][1] != "repeat":
                stack.pop()
            else:
                got = stack[-1] if stack else ("e", "none", 0)
                problems.append("line %d: 'end' closes a '%s' block (opened line %d)"
                                % (line, got[1] if got[0] == "b" else "nothing", got[2] if got[0] == "b" else 0))
                stack = []
            last_word = value
            continue
        last_word = value
    for kind, value, line in stack:
        problems.append("unclosed '%s' %s from line %d" % (value, "(bracket)" if kind == "p" else "(block)", line))
    return ["%s: %s" % (label, p) for p in problems]


def proc_file(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        return proc(fh.read(), path)


def main(argv):
    bad = 0
    for path in argv[1:]:
        try:
            messages = proc_file(path)
        except OSError as exc:
            messages = ["%s: unreadable: %s" % (path, exc)]
        if messages:
            bad += len(messages)
            for message in messages:
                print("FAIL", message)
        else:
            print("OK", path)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
