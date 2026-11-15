# Bot performance profiling

Contention includes an opt-in server-side profiler for measuring player-bot AI on
real Garry's Mod listen servers. It is deliberately disabled by default and
does not change bot decisions.

## Enable and read the profiler

Run these commands in the **server** console:

```text
con_bot_profile 1
con_bot_profile_interval 10
```

Every reporting window, the server prints one `[Contention][BotPerf]` line.
Disable profiling when finished:

```text
con_bot_profile 0
```

The report fields are:

- **behavior**: `CON.Bots.UpdateBehavior` calls, average and maximum milliseconds.
  Includes objective choice, path refresh, target scans and gadget decisions.
- **StartCommand**: per-command `CON.Bots.Drive` calls, average and maximum
  milliseconds. This is the movement, aim and weapon-input path.
- **A***: actual navmesh path searches, successful and failed searches, average
  and maximum milliseconds, and average/maximum expanded nav areas.
- **routeCacheHits**: searches avoided by reusing a shared route.
- **directFallbacks**: route refreshes that fell back to direct steering because
  no usable navmesh route was produced.

The profiler uses `SysTime()` around those code paths only while
`con_bot_profile` is enabled. Compare runs with profiling off and on to
estimate the measurement overhead as well as the AI cost.

## Repeatable listen-server test

Use a map with a loaded navmesh and enough player slots. `gm_bigcity` is a
useful large-map candidate when installed and navmeshed; always record the
actual map and whether `navmesh.IsLoaded()` is true.

1. Start a listen server with **32 player slots** and load the chosen map.
2. Confirm the build and navmesh state:

   ```text
   lua_run print("Contention build", CON.BUILD, "navmesh", navmesh.IsLoaded())
   ```

3. Set a scenario, then force the round open (the admin `con_restart` command
   intentionally bypasses the normal minimum-team population gate):

   | Scenario | Server command |
   |---|---|
   | 10 bots | `con_bots 5 5` |
   | 20 bots | `con_bots 10 10` |
   | 30 bots | `con_bots 15 15` |

   The listen-server host also occupies a player slot, so 30 bots plus the host
   fit within 32 slots. Let the staggered bot creation finish before measuring.

4. Enable the profiler and let each scenario run for at least two minutes.
   Capture several consecutive profiler lines, not just one unusually busy
   window. Repeat each scenario at least twice after a clean server restart.
5. Repeat the scenarios with profiling disabled. Record server frame rate or
   tick behavior alongside the profiler output; the profiler alone is not a
   full server-performance benchmark.

For reproducibility, record the GMod build, Contention build, map, navmesh
availability, max-player setting, bot counts per team, run duration, and
whether the server was otherwise idle. Keep map layout and bot count constant
when comparing code revisions.

## Interpreting results

- A high **behavior** maximum suggests occasional expensive target scans or
  route refreshes; compare it with the average before optimizing.
- A high **StartCommand** cost points toward per-command movement/aim logic.
  It is called more frequently than the 0.25-second behavior pass.
- High **A*** time together with high expansion counts supports investigating
  the open-set implementation or bounding search work. High A* time with low
  expansions points more toward expensive navmesh calls.
- Many **routeCacheHits** with few A* calls means route sharing is helping.
- Repeated **directFallbacks** indicate that bots are navigating by direct
  steering rather than following a navmesh route; a low A* cost is not useful
  if pathfinding is failing.
- Do not infer a universal pass/fail threshold from one map. Establish a
  baseline on the target server hardware and compare equivalent runs.

## What CI does and does not prove

The GitHub Actions workflow runs `python tests/run.py` on pushes and pull
requests. These are isolated LuaJIT tests with mocked engine APIs. They catch
regressions in the logic covered by the harness, but they do not replace the
live listen-server measurements above: Source movement, real navmeshes,
physics, fake-client command timing and Garry's Mod networking still need
in-engine verification.
