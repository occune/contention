# 30-Bot Benchmark: gm_bigcity

This procedure measures Contention with 30 bots on gm_bigcity. It separates server capacity, effective tick delivery, client rendering, bot Lua cost, A* pathfinding, and direct-steering fallbacks. Use the same machine, map setup, Garry's Mod build, and Contention commit when you compare revisions.

## 1. Test Conditions

Use a Garry's Mod **listen server** with **32 player slots**. The host uses one slot. This leaves room for 30 bots and one spare slot. Keep the host idle and in the same position for each run. If a second observer client joins, the host, the observer, and the 30 bots fill all 32 slots.

Record these values before the run:

- Garry's Mod branch and build, and the operating system.
- CPU model, logical core count, and RAM.
- Contention commit SHA and build number.
- Map name (must be gm_bigcity), maximum players, gamemode, and enabled addons.
- Whether the server is a listen server, and the host and observer arrangement.
- The saved Contention map setup (capture points, spawn points, and vehicle spawn points).
- Whether the navigation mesh is loaded, and the number and layout of capture points.
- Display resolution and settings, and the FPS limit for the client whose FPS you record.

Keep the map setup fixed between runs. Use several capture points across the city. Do not use one cluster. Use valid spawn points. This gives bots long routes to traverse. Do not compare a run with no capture points or a different point layout against a valid baseline.

## 2. Load the Map and Validate the Scenario

Start a clean listen server with 32 slots. Load gm_bigcity. Confirm the map, build, navigation mesh, and player counts:

```text
lua_run print("[BigCityBench] map", game.GetMap(), "build", CON.BUILD, "navmesh", navmesh.IsLoaded(), "slots", game.MaxPlayers(), "players", player.GetCount(), "bots", #player.GetBots(), "capturePoints", #CON.GetCapturePoints())
```

Do not continue with a pathfinding benchmark unless the map is gm_bigcity. The navigation mesh must be loaded. If the navigation mesh is absent, mark the run invalid for A* evaluation. Direct steering on a missing navigation mesh is not evidence of A* speed.

Check that the saved map setup has capture points across the playable area. Check that bots can spawn. Then create the 15-versus-15 population:

```text
con_bots 15 15
```

Bot creation is staggered. Wait until it is complete. Then force the round to start:

```text
con_restart
```

The restart command is an admin override for the normal minimum-team population check. Confirm the exact population:

```text
lua_run print("[BigCityBench] players", player.GetCount(), "bots", #player.GetBots(), "combine", CON.Bots.CountTeamBots(CON.TEAM_COMBINE), "resistance", CON.Bots.CountTeamBots(CON.TEAM_RESISTANCE), "slots", game.MaxPlayers(), "capturePoints", #CON.GetCapturePoints())
```

Expected: 30 bots in total, 15 Combine and 15 Resistance. The host is in addition to these bots. If the count is incorrect, correct the population before you measure.

Watch the bots for at least one minute. Confirm that they spawn and select capture points. Confirm that they move through the city, engage the other team, and capture or contest points. Confirm that bots board available vehicles and leave them at the goal. If they stand still, all select one goal, or continually steer into geometry, stop. Record a functional or navigation issue. Do not accept a low-cost performance result.

## 3. Measurements to Collect

Collect these measurements independently. One measurement is not a substitute for another.

### Server Performance and CPU

- Run `stats` in the **server** console at the start and then every 30 seconds. Save the server FPS, CPU, player, and network values that it prints.
- Use the operating system process monitor to record the Garry's Mod process CPU and memory. On Linux, record per-thread CPU and total process CPU when possible. On Windows, record the Garry's Mod process CPU and the system CPU load.
- Record the background load. Record whether the listen-server host renders the game in the same process. A listen server combines server simulation and local client rendering. Thus the total process CPU is not pure server CPU.
- Keep unrelated applications, downloads, and other game servers idle.

### Effective Server Tick Delivery

The configured tick interval is not the number of ticks that the server delivers under load. The following server-console sampler reports the actual ticks for each second of elapsed time in 10-second windows. Start it after the warm-up. Leave it running during the measurement:

```text
lua_run _G.CONBigCityBench = { wall = SysTime(), tick = engine.TickCount() }; timer.Create("CONBigCityBench.TickRate", 10, 0, function() local b = _G.CONBigCityBench; if not b then timer.Remove("CONBigCityBench.TickRate") return end; local now = SysTime(); local tick = engine.TickCount(); local elapsed = now - b.wall; local delta = tick - b.tick; local target = 1 / engine.TickInterval(); local actual = delta / math.max(elapsed, 0.001); print(string.format("[CONBigCityBench][Tick] actual=%.1f/s target=%.1f/s ratio=%.1f%%", actual, target, 100 * actual / math.max(target, 0.001))); b.wall = now; b.tick = tick end)
```

Stop the sampler after the run:

```text
lua_run timer.Remove("CONBigCityBench.TickRate"); _G.CONBigCityBench = nil
```

The reported target is `1 / engine.TickInterval()`. The actual value is the change in `engine.TickCount()` divided by the elapsed `SysTime()`. Record each 10-second line. The ratio shows tick delivery. It does not replace the server FPS and CPU measurements. The Garry's Mod wiki documents the tick interval and tick count. See [engine.TickInterval](https://wiki.facepunch.com/gmod/engine.TickInterval) and [engine.TickCount](https://wiki.facepunch.com/gmod/engine.TickCount).

### Client FPS and Network View

On the client that you use for visual observation, enable:

```text
cl_showfps 1
net_graph 1
```

Record client FPS separately from server FPS. If net_graph shows server timing or variation (SV/var) on that build, record it as a cross-check. Do not report the host's rendered FPS as the server tick rate. For a cleaner separation, use a second observer client. Include its player slot in the setup.

## 4. Run Sequence

Use a 10-second bot-profiler interval. Each measured stage is **180 seconds** (18 profiler and tick windows). Use a **60-second warm-up** before each stage. Do not include the spawn ramp or the first route-cache population in the measured interval.

### Stage A: No-Bot Baseline

1. With the map loaded and the map setup unchanged, run `con_bots 0 0`.
2. Run `con_restart`. Verify that there are zero bots.
3. Set `con_bot_profile 0`.
4. Warm up for 60 seconds.
5. Start the tick sampler. Record `stats`, operating system CPU and memory, and client FPS for 180 seconds. Save the console output.
6. Stop the tick sampler.

This stage records the map, gamemode, and host baseline without bot AI.

### Stage B: 30 Bots, Profiler Disabled

1. Create the 15-versus-15 population with `con_bots 15 15`. Wait for all 30 bots.
2. Run `con_restart`. Check the counts again. Confirm that the bots are active.
3. Set `con_bot_profile 0`. Keep the profiler off for this stage.
4. Warm up for 60 seconds.
5. Start the tick sampler. Record `stats`, operating system CPU and memory, and client FPS for 180 seconds. Also record visible stalls, stuck bots, capture point progress, and unusually busy game events.
6. Stop the tick sampler.

This is the primary 30-bot performance run without profiler timing overhead.

### Stage C: Same 30 Bots, Profiler Enabled

Keep the bot count, map, map setup, and activity pattern the same. Prefer a fresh server restart. Repeat the same spawn sequence for a paired run.

```text
con_bot_profile_interval 10
con_bot_profile 1
```

Wait 60 seconds after bot creation and round start. Start the tick sampler. Collect 180 seconds of data. Save all consecutive `[Contention][BotPerf]` lines with the tick sampler and `stats` output. At the end:

```text
con_bot_profile 0
```

Compare Stage B and Stage C. The profiler calls `SysTime()` in the measured bot paths while it is enabled. The off and on comparison shows the measurement overhead.

### Repetitions

Perform at least **two complete trials**. Restart the listen server between trials. Reload the same map. Use the same saved map setup. In each trial, run Stage A, Stage B, and Stage C. If a trial has a map-load, bot-spawn, navigation mesh, or unrelated system problem, discard it. Document the reason. Do not omit an inconvenient result without a record.

## 5. Bot Pathfinding and Fallback Diagnostics

For each profiled 10-second window, preserve these fields from the `[Contention][BotPerf]` output:

- **A* calls, found and failed, average and maximum milliseconds**: Search volume, outcomes, and latency. The maximum is important. One long synchronous search can cause a visible frame stall even when the average is small.
- **expansions average and maximum**: Navigation areas that each A* call expands. Compare high latency with expansion counts. High time and high expansions indicate graph-search work.
- **routeCacheHits**: Route searches that the mode avoided by reusing a shared route. Interpret this field with bot movement and the A* call count.
- **directFallbacks**: The number of route refreshes in the window that used direct steering. These refreshes had no usable navigation mesh route.
- **behavior** and **StartCommand** average and maximum: The total bot behavior-pass cost and the per-command driving cost around the route work.

Take a live state snapshot every 60 seconds during Stage B and Stage C. This one-line server command counts five groups. It counts bots in fallback or stuck state. It also counts bots without a start navigation area or a goal navigation area. It counts bots without an active capture goal:

```text
lua_run if not navmesh.IsLoaded() then print("[BigCityDiag] navmesh unavailable") else local n,fb,stuck,noStart,noGoal,noObjective=0,0,0,0,0,0; for bot,state in pairs(CON.Bots.bots) do if IsValid(bot) then n=n+1; if state.pathFallback then fb=fb+1 end; if state.stuckSince then stuck=stuck+1 end; local pos=bot:GetPos()+Vector(0,0,2); local startArea=navmesh.GetNavArea(pos,120) or navmesh.GetNearestNavArea(pos,true); if not startArea then noStart=noStart+1 end; if not IsValid(state.goalEnt) then noObjective=noObjective+1 else local goal=state.goalEnt:GetPos(); local endArea=navmesh.GetNearestNavArea(goal+Vector(0,0,24)) or navmesh.GetNearestNavArea(goal,true); if not endArea then noGoal=noGoal+1 end end end end; print(string.format("[BigCityDiag] bots=%d fallbackActive=%d stuck=%d noStartArea=%d noGoalArea=%d noObjective=%d",n,fb,stuck,noStart,noGoal,noObjective)) end
```

If the snapshot identifies a problem, print only the affected bots for more detail:

```text
lua_run for bot,state in pairs(CON.Bots.bots) do if IsValid(bot) and (state.pathFallback or state.stuckSince or (state.stuckCount or 0)>0) then print(string.format("[BigCityBot] %s fallback=%s stuckCount=%d waypoints=%d",bot:Nick(),tostring(state.pathFallback),state.stuckCount or 0,state.path and #state.path or 0)) end end
```

### Important Interpretation Limits

- `directFallbacks` is an event count. It is not a count of unique bots or unique unreachable routes. One bot can add more than one event when its route refreshes.
- `A* failed` counts only calls to NavPath that return nil. It does not count missing start or goal navigation areas, because those conditions can skip the A* call.
- NavPath treats a start area that is also the goal area as a non-nil empty route. It records this route as found. UpdatePath requires a non-empty route, so this case can still use direct steering. Thus the found and failed counts are not a complete route success rate.
- `fallbackActive` in the snapshot is the number of bots in fallback state at that instant. It is not the cumulative `directFallbacks` value.
- A* time is included in behavior time. Do not add A* milliseconds to behavior milliseconds when you estimate the total bot-script CPU cost.
- Zero A* calls are not automatically good. Check `routeCacheHits`, active goals, bot movement, and the navigation mesh before you decide why no searches occurred.

The current profiler does not record a historical reason for each fallback event. Use the `noStartArea` and `noGoalArea` values in the snapshot and the per-bot state to find the cause. If `directFallbacks` increases while those current counts are zero, inspect the output for each bot. Reproduce the route or goal. Do not treat the A* failure counter as the complete failure count.

## 6. Read the Results

For each 10-second window, calculate or record:

- Actual ticks per second and the percentage of the configured target tick rate.
- Server FPS and CPU from `stats`; process and system CPU and memory from the operating system.
- Client FPS and any available net_graph server timing.
- Bot behavior and StartCommand call counts, and the average and maximum milliseconds.
- A* call count, found and failed counts, average and maximum milliseconds, and expansion average and maximum.
- Route cache hits and direct fallback events.
- Snapshot values for `fallbackActive`, `stuck`, `noStartArea`, `noGoalArea`, and `noObjective`.
- Any visible frame stall, stationary or stuck bot, capture point ownership change, or exceptional combat event.

Compare Stage B (profiler off) with Stage A (no bots) to estimate the added 30-bot load. Compare Stage C with Stage B to estimate profiler overhead. Use the same time windows. Discard spawn and warm-up activity from the calculations. To estimate the measured bot Lua time from the profiler, use `behaviorCalls × behaviorAvg + StartCommandCalls × StartCommandAvg`. A* time is already included in behavior time. Do not add it again.

### Investigation Triggers

These are investigation signals. They are not universal Garry's Mod pass or fail limits:

- Actual tick delivery stays below 90% of the configured target for three consecutive 10-second windows.
- Server FPS or CPU shows sustained degradation from the no-bot baseline. Alternatively, the Garry's Mod process uses 100% of one CPU thread while tick delivery falls.
- An A* maximum reaches or exceeds one configured tick interval (`1000 × engine.TickInterval()` milliseconds). Alternatively, long A* searches occur repeatedly.
- `directFallbacks` continues to increase across windows. `fallbackActive` persists. `noStartArea` or `noGoalArea` is not zero. The same bots become stuck repeatedly.
- Bots stop moving to capture points while A* reports zero failures. Verify navigation mesh coverage, goal areas, route cache behavior, and the fallback snapshot.

A healthy result requires both performance and function. The result must have 30 active bots with 15 on each team. Server tick delivery must be stable. Server and client FPS must be acceptable for the test hardware. Bots must traverse the map and capture points. No unexplained persistent fallback or stuck population may remain. Record hardware-specific baselines. Do not treat one FPS or millisecond value as universal.

## 7. Results Sheet

Fill one row for each stage and trial. Attach the raw console output and the operating system monitor capture to the same benchmark record.

| Field | Value |
|---|---|
| Trial / stage | |
| Date and local time | |
| Contention commit / build | |
| Garry's Mod build / branch | |
| Operating system / CPU / RAM | |
| Map / navigation mesh loaded | gm_bigcity / |
| Capture point layout identifier | |
| Maximum players / live bots | 32 / 30 |
| Team split | 15 / 15 |
| Profiler | off / on |
| Warm-up / measured duration | 60s / 180s |
| Server FPS / CPU | |
| Effective ticks/s / target / ratio | |
| Garry's Mod process CPU / memory | |
| Client FPS | |
| behavior average/maximum ms | |
| StartCommand average/maximum ms | |
| A* calls / found / failed | |
| A* average/maximum ms | |
| Expansions average/maximum | |
| routeCacheHits / directFallbacks | |
| fallbackActive / stuck | |
| noStartArea / noGoalArea / noObjective | |
| Visible frame stalls / navigation notes | |

## References

- [Garry's Mod engine.TickInterval](https://wiki.facepunch.com/gmod/engine.TickInterval)
- [Garry's Mod engine.TickCount](https://wiki.facepunch.com/gmod/engine.TickCount)
- [Garry's Mod GM:Tick](https://wiki.facepunch.com/gmod/GM:Tick)
- Existing Contention profiler guide: [bot-performance.md](bot-performance.md)
