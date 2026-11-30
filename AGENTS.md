# Contention agent instructions

- Run `python3 tests/run.py` before you claim a change is verified. The suite includes the static guards.
- Bump `CON.BUILD` in `gamemode/sh_config.lua` for a client-visible change. The build-bump guard fails otherwise. Bump `CON.PROTOCOL_VERSION` only when a network message or networked-variable format changes.
- Do not touch or send input to a running Garry's Mod session. A headless `srcds` server is fine.
- Preserve unrelated uncommitted changes. Do not reset, check out, or discard files that you did not change.
- Read code and tests for behavior. `README.md` is the player manual, not an implementation specification.
