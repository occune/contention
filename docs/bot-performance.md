# Bot Performance Profiling

Contention includes an optional server-side profiler. The profiler measures player-bot AI on a Garry's Mod listen server. It is disabled by default. It does not change bot decisions.

## Enable and Read the Profiler

Run these commands in the **server** console:

```text
con_bot_profile 1
con_bot_profile_interval 10
```

The server prints one `[Contention][BotPerf]` line for each reporting interval. To stop profiling, run:

```text
con_bot_profile 0
```

The report has these fields:

- **behavior**: The number of `CON.Bots.UpdateBehavior` calls, and the average and maximum time in milliseconds. This field includes capture point selection, path refresh, target scans, and gadget decisions.
- **StartCommand**: The number of `CON.Bots.Drive` calls per command, and the average and maximum time in milliseconds. This field covers movement, aim, and weapon input.
- **A***: The number of navigation mesh path searches, and the number of successful and failed searches. This field also gives the average and maximum time in milliseconds. It gives the average and maximum number of expanded navigation areas.
- **routeCacheHits**: The number of searches that the mode avoided by reusing a shared route.
- **directFallbacks**: The number of route refreshes that used direct steering because no usable navigation mesh route was available.

The profiler calls `SysTime()` around these code paths only while `con_bot_profile` is enabled. Compare a run with profiling off and a run with profiling on to estimate the measurement overhead. The report values estimate the AI cost.

## Repeatable Listen-Server Test

Use a map with a loaded navigation mesh and sufficient player slots. `gm_bigcity` is a useful large-map candidate when it is installed and has a navigation mesh. Always record the actual map and the result of `navmesh.IsLoaded()`.

1. Start a listen server with **32 player slots**. Load the selected map.
2. Confirm the build and the navigation mesh state:

   ```text
   lua_run print("Contention build", CON.BUILD, "navmesh", navmesh.IsLoaded())
   ```

3. Select a scenario. Then force the round to start. The admin command `con_restart` bypasses the normal minimum-team population check:

   | Scenario | Server command |
   |---|---|
   | 10 bots | `con_bots 5 5` |
   | 20 bots | `con_bots 10 10` |
   | 30 bots | `con_bots 15 15` |

   The listen-server host also uses one player slot. Thus 30 bots and the host fit in 32 slots. Wait until the staggered bot creation is complete before you measure.

4. Enable the profiler. Let each scenario run for at least two minutes. Capture several consecutive profiler lines. Do not use one unusually busy interval. Repeat each scenario at least two times after a clean server restart.
5. Repeat the scenarios with profiling disabled. Record the server frame rate or tick behavior together with the profiler output. The profiler alone is not a complete server performance benchmark.

For reproducibility, record these values: the Garry's Mod build, the Contention build, the map, and the navigation mesh availability. Also record the maximum player setting and the bot count for each team. Record the run duration and whether the server was otherwise idle. Keep the map layout and the bot count constant when you compare code revisions.

## Interpret the Results

- A high **behavior** maximum indicates occasional expensive target scans or route refreshes. Compare it with the average before you optimize.
- A high **StartCommand** cost indicates expensive movement or aim logic for each command. The mode calls this path more frequently than the behavior pass, which runs every 0.25 seconds for a bot in contact and every 0.33 seconds for a calm bot.
- High **A*** time with a high expansion count supports an investigation of the open-set implementation or the search work limit. A search stops after 6000 expanded areas and the bot uses direct steering for a moment; such a search counts as failed. High A* time with a low expansion count indicates expensive navigation mesh calls.
- Many **routeCacheHits** and few A* calls show that route sharing is effective.
- Repeated **directFallbacks** mean that bots navigate by direct steering and do not follow a navigation mesh route. A low A* cost is not useful when pathfinding fails.
- Do not infer a universal pass or fail threshold from one map. Establish a baseline on the target server hardware. Compare equivalent runs.

## What Continuous Integration Does and Does Not Prove

The GitHub Actions workflow runs `python3 tests/run.py` on pushes and pull requests. These are isolated LuaJIT tests with mocked engine APIs. The tests catch regressions in the logic that the harness covers. They do not replace the live listen-server measurements above. Source engine movement, real navigation meshes, physics, simulated client command timing, and Garry's Mod networking still need in-engine verification.
