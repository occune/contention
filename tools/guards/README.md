# lint guards

Worst-effort static checks that run before every commit. No luac or LuaJIT
dependency. All three print `OK <file>` per clean file (dead_code_scan is
silent when clean) and exit nonzero on any finding.

```
python3 tools/guards/lua_check.py      /path/to/repo   # or `.` from the repo root
python3 tools/guards/lua_balance.py    $(git ls-files '*.lua')
python3 tools/guards/dead_code_scan.py                 # defaults to the working tree
```

- `lua_balance.py` - char-level lexer (comments, long brackets, strings,
  numbers) checking bracket pairing and block-keyword stack
  (if/function/do/repeat vs end/until) per chunk.
- `lua_check.py` - prefers real `luac -p` when installed; otherwise shares
  `lua_balance`'s exact lexer (import) for identical coverage.
- `dead_code_scan.py` - file-scope `local` definitions never referenced
  again in their own file. gamemode/sv_vehicles.lua is exempt (user-authorized
  foreign zone).

The three guards also run in continuous integration (see
`.github/workflows/lua-regression.yml`).
