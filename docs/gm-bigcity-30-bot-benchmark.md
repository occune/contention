# 30-bot benchmark: gm_bigcity

This procedure measures Contention with 30 player-bots on gm_bigcity. It separates
server capacity, effective tick delivery, client rendering, bot Lua cost, A*
pathfinding and direct-steering fallbacks. Run it on the same machine, map setup,
GMod build and Contention commit when comparing revisions.

## 1. Test conditions

Use a Garry's Mod **listen server** with **32 player slots**. The host uses one
slot, leaving room for 30 bots and one spare slot. Keep the host idle and in the
same place for every run. If a second observer client joins, the 32 slots are
exactly filled by host + observer + 30 bots.

Record before the run:

- GMod branch/build and OS; CPU model, logical core count and RAM.
- Contention commit SHA/build number.
- Map name (must be gm_bigcity), max players, game mode and enabled addons.
- Whether the server is a listen server; host/observer arrangement.
- The saved Contention map setup used for capture and spawn markers.
- Whether the navmesh is loaded and the number/layout of capture objectives.
- Display resolution/settings and FPS cap for the client whose FPS is recorded.

Keep the map marker setup fixed between runs. Use several capture points spread
across the city rather than a single cluster, with valid spawn markers. This
gives bots meaningful long routes to traverse. Do not compare a run with no
capture points or a different marker layout against a valid baseline.

## 2. Load the map and validate the scenario

Start a clean listen server with 32 slots and load gm_bigcity. In the server
console, confirm the map, build, navmesh and current player counts:

~~~text
lua_run print("[BigCityBench] map", game.GetMap(), "build", CON.BUILD, "navmesh", navmesh.IsLoaded(), "slots", game.MaxPlayers(), "players", player.GetCount(), "bots", #player.GetBots(), "capturePoints", #CON.GetCapturePoints())
~~~

Do not proceed with a pathfinding benchmark unless the map is gm_bigcity and
navmesh.IsLoaded() is true. If the mesh is absent, label the run invalid for
A* evaluation; direct steering on a missing mesh is not evidence of A* speed.

Check that the saved map setup has capture points distributed across the
playable area and that bots can spawn. Then create the 15-vs-15 population:

~~~text
con_bots 15 15
~~~

Bot creation is staggered. Wait until it has finished, then force the round open:

~~~text
con_restart
~~~

The restart command is an admin override for the normal minimum-team
population gate. Confirm the exact population:

~~~text
lua_run print("[BigCityBench] players", player.GetCount(), "bots", #player.GetBots(), "combine", CON.Bots.CountTeamBots(CON.TEAM_COMBINE), "resistance", CON.Bots.CountTeamBots(CON.TEAM_RESISTANCE), "slots", game.MaxPlayers(), "capturePoints", #CON.GetCapturePoints())
~~~

Expected: 30 bots total, 15 Combine and 15 Resistance. The host is additional
to those bots. If the count is wrong, fix the population before timing anything.

Watch the bots for at least one minute. Confirm they spawn, choose objectives,
move through the city, engage the other team and capture/contest points. If
they stand still, all share one goal, or continually steer into geometry, stop
and record that as a functional/navigation issue rather than accepting a
low-cost performance result.

## 3. Measurements to collect

Collect these independently; one is not a substitute for another.

### Server performance and CPU

- Run `stats` in the **server** console at the start and then every 30 seconds.
  Save the server FPS, CPU, player and network figures it prints.
- Use the OS process monitor to record GMod process CPU and memory. On Linux,
  record per-thread CPU as well as total process CPU where possible; on Windows,
  record the GMod process CPU and system CPU load.
- Record background load and whether the listen-server host is rendering the
  game in the same process. A listen server combines server simulation and
  local client rendering, so total process CPU is not pure server CPU.
- Keep unrelated applications, downloads and other game servers idle.

### Effective server tick delivery

The configured tick interval is not the same thing as the number of ticks the
server actually delivers under load. The following server-console sampler
reports actual ticks per wall-clock second over rolling 10-second windows. Start
it after the warm-up and leave it running through the measurement:

~~~text
lua_run _G.CONBigCityBench = { wall = SysTime(), tick = engine.TickCount() }; timer.Create("CONBigCityBench.TickRate", 10, 0, function() local b = _G.CONBigCityBench; if not b then timer.Remove("CONBigCityBench.TickRate") return end; local now = SysTime(); local tick = engine.TickCount(); local elapsed = now - b.wall; local delta = tick - b.tick; local target = 1 / engine.TickInterval(); local actual = delta / math.max(elapsed, 0.001); print(string.format("[CONBigCityBench][Tick] actual=%.1f/s target=%.1f/s ratio=%.1f%%", actual, target, 100 * actual / math.max(target, 0.001))); b.wall = now; b.tick = tick end)
~~~

Stop the sampler after the run:

~~~text
lua_run timer.Remove("CONBigCityBench.TickRate"); _G.CONBigCityBench = nil
~~~

The reported target is 1 / engine.TickInterval(); actual is the change in
engine.TickCount() divided by elapsed SysTime(). Record every 10-second line.
The ratio is a useful delivery indicator, not a replacement for the server FPS
and CPU measurements. The GMod wiki documents the tick interval and tick count:
[engine.TickInterval](https://wiki.facepunch.com/gmod/engine.TickInterval),
[engine.TickCount](https://wiki.facepunch.com/gmod/engine.TickCount).

### Client FPS and network view

On the client being used for visual observation, enable:

~~~text
cl_showfps 1
net_graph 1
~~~

Record client FPS separately from server FPS. If net_graph exposes server
timing/variation (SV/var) on that build, record it as a cross-check. Do not
report the host's rendered FPS as the server tick rate. For a cleaner separation,
use a second observer client and include its extra player slot in the setup.

## 4. Run sequence

Use a 10-second bot-profiler interval. Each measured stage is **180 seconds**
(18 profiler/tick windows), after a **60-second warm-up**. Do not include the
spawn ramp or the first route-cache population in the measured interval.

### Stage A — no-bot baseline

1. With the map loaded and marker setup unchanged, run `con_bots 0 0`.
2. Run `con_restart` and verify zero bots.
3. Set `con_bot_profile 0`.
4. Warm up for 60 seconds.
5. Start the tick sampler. Record `stats`, OS CPU/memory and client FPS for
   180 seconds. Save the console output.
6. Stop the tick sampler.

This captures the map, gamemode and host baseline without bot AI.

### Stage B — 30 bots, profiler disabled

1. Create the 15-vs-15 population with `con_bots 15 15`; wait for all 30.
2. Run `con_restart`; re-check the counts and confirm the bots are active.
3. Set `con_bot_profile 0`. Keep the profiler off for this stage.
4. Warm up for 60 seconds.
5. Start the tick sampler. Record `stats`, OS CPU/memory and client FPS for
   180 seconds. Also note visible stalls, stuck bots, objective progress and
   any unusually busy game events.
6. Stop the tick sampler.

This is the primary 30-bot performance run without profiler timing overhead.

### Stage C — same 30 bots, profiler enabled

Keep the bot count, map, marker layout and activity pattern the same. Prefer a
fresh server restart and repeat the same spawn sequence for a paired run.

~~~text
con_bot_profile_interval 10
con_bot_profile 1
~~~

Wait 60 seconds after bot creation and round start, then run the tick sampler
and collect 180 seconds of data. Save all consecutive
[Contention][BotPerf] lines along with the tick sampler and `stats` output.
At the end:

~~~text
con_bot_profile 0
~~~

Compare Stage B and Stage C. The profiler uses SysTime() in the measured bot
paths while enabled, so the off/on comparison reveals its measurement overhead.

### Repetitions

Perform at least **two complete trials**. Restart the listen server between
trials, reload the same map and use the same saved marker setup. In each trial,
run Stage A, then Stage B and Stage C. If a trial has a map-load, bot-spawn,
navmesh or unrelated system problem, discard it with the reason documented;
do not silently omit an inconvenient result.

## 5. Bot pathfinding and fallback diagnostics

For each profiled 10-second window, preserve these fields from the
[Contention][BotPerf] output:

- **A* calls, found/failed, avg/max milliseconds**: search volume, outcomes and
  latency. The maximum is important because one synchronous long search can
  cause a visible hitch even when the average is small.
- **expansions avg/max**: nav areas expanded by each A* call. Compare high
  latency with expansion counts; high time and high expansions point toward
  graph-search work.
- **routeCacheHits**: route searches avoided by reusing a shared route. Interpret
  it together with bot movement and A* call count.
- **directFallbacks**: number of route refreshes in that window that switched
  to direct steering because no usable navmesh route was produced.
- **behavior** and **StartCommand** avg/max: total bot behavior-pass and
  per-command driving cost surrounding the route work.

Take an additional live state snapshot every 60 seconds during Stages B and C.
This one-line server command counts bots currently marked as fallback/stuck,
bots without a start nav area, bots without a goal nav area, and bots without
an active capture goal:

~~~text
lua_run if not navmesh.IsLoaded() then print("[BigCityDiag] navmesh unavailable") else local n,fb,stuck,noStart,noGoal,noObjective=0,0,0,0,0,0; for bot,state in pairs(CON.Bots.bots) do if IsValid(bot) then n=n+1; if state.pathFallback then fb=fb+1 end; if state.stuckSince then stuck=stuck+1 end; local pos=bot:GetPos()+Vector(0,0,2); local startArea=navmesh.GetNavArea(pos,120) or navmesh.GetNearestNavArea(pos,true); if not startArea then noStart=noStart+1 end; if not IsValid(state.goalEnt) then noObjective=noObjective+1 else local goal=state.goalEnt:GetPos(); local endArea=navmesh.GetNearestNavArea(goal+Vector(0,0,24)) or navmesh.GetNearestNavArea(goal,true); if not endArea then noGoal=noGoal+1 end end end end; print(string.format("[BigCityDiag] bots=%d fallbackActive=%d stuck=%d noStartArea=%d noGoalArea=%d noObjective=%d",n,fb,stuck,noStart,noGoal,noObjective)) end
~~~

If the snapshot identifies a problem, print only the affected bots for more detail:

~~~text
lua_run for bot,state in pairs(CON.Bots.bots) do if IsValid(bot) and (state.pathFallback or state.stuckSince or (state.stuckCount or 0)>0) then print(string.format("[BigCityBot] %s fallback=%s stuckCount=%d waypoints=%d",bot:Nick(),tostring(state.pathFallback),state.stuckCount or 0,state.path and #state.path or 0)) end end
~~~

### Important interpretation limits

- directFallbacks is an event count, not a count of unique bots or unique
  unreachable routes. A bot can contribute more than once as its route refreshes.
- A* failed only counts calls made to NavPath that return nil. It does not count
  missing start/goal nav areas, because those conditions can skip the A* call.
- NavPath treats start-area == goal-area as a non-nil empty route and records it
  as found. UpdatePath requires a non-empty route, so that case can still end in
  direct steering. Therefore found/failed is not a complete route-success rate.
- fallbackActive in the snapshot is the number of bots in fallback state *at
  that instant*. It is not the cumulative directFallbacks value.
- A* time is nested inside behavior time. Do not add A* milliseconds to
  behavior milliseconds when estimating total bot-script CPU cost.
- Zero A* calls are not automatically good. Check routeCacheHits, active goals,
  bot movement and the navmesh before deciding why no searches occurred.

The current profiler does not emit a historical reason breakdown for each
fallback event. Use the snapshot's noStartArea/noGoalArea and per-bot state to
narrow the cause. If directFallbacks continues increasing while those current
counts are zero, inspect individual bot output and reproduce the route/goal;
do not label the A* failure counter as the complete failure count.

## 6. Reading the results

For each 10-second window, calculate or record:

- Actual tick/s and percentage of the configured target tick rate.
- Server FPS and CPU from `stats`; process and system CPU/memory from the OS.
- Client FPS and any available net_graph server timing.
- Bot behavior and StartCommand call counts, average and maximum milliseconds.
- A* call count, found/failed, average/maximum milliseconds and expansion
  average/maximum.
- Route cache hits and direct fallback events.
- Snapshot fallbackActive, stuck, noStartArea, noGoalArea and noObjective.
- Any visible hitch, bots stationary/stuck, objective capture or exceptional
  combat event.

Compare Stage B (profiler off) against Stage A (no bots) to estimate the added
30-bot load. Compare Stage C against Stage B to estimate profiler overhead.
Use the same time windows and discard spawn/warm-up activity from calculations.
If estimating measured bot Lua time from the profiler, use
behaviorCalls × behaviorAvg + StartCommandCalls × StartCommandAvg. A* is
already included in behavior and must not be added again.

### Investigation triggers

These are triage signals, not universal Garry's Mod pass/fail limits:

- Actual tick delivery remains below 90% of the configured target for three
  consecutive 10-second windows.
- Server FPS/CPU shows sustained degradation from the no-bot baseline, or the
  GMod process pins one CPU thread while tick delivery falls.
- An A* maximum reaches or exceeds one configured tick interval
  (1000 × engine.TickInterval() milliseconds), or long A* searches recur.
- directFallbacks continues to rise across windows, fallbackActive persists,
  noStartArea/noGoalArea is non-zero, or the same bots repeatedly become stuck.
- Bots stop traversing objectives while A* reports zero failures. Verify navmesh
  coverage, goal areas, route cache behaviour and the fallback snapshot.

A healthy result requires both performance and function: 30 active bots with
15 per side, stable server tick delivery, acceptable server/client FPS for the
test hardware, bots traversing the map and taking objectives, and no unexplained
persistent fallback/stuck population. Record hardware-specific baselines rather
than treating one FPS or millisecond value as universal.

## 7. Results sheet

Fill one row per stage and trial. Attach the raw console output and OS-monitor
capture to the same benchmark record.

| Field | Value |
|---|---|
| Trial / stage | |
| Date and local time | |
| Contention commit / build | |
| GMod build / branch | |
| OS / CPU / RAM | |
| Map / navmesh loaded | gm_bigcity / |
| Capture-point layout identifier | |
| Max players / live bots | 32 / 30 |
| Team split | 15 / 15 |
| Profiler | off / on |
| Warm-up / measured duration | 60s / 180s |
| Server FPS / CPU | |
| Effective tick/s / target / ratio | |
| GMod process CPU / memory | |
| Client FPS | |
| behavior avg/max ms | |
| StartCommand avg/max ms | |
| A* calls / found / failed | |
| A* avg/max ms | |
| Expansions avg/max | |
| routeCacheHits / directFallbacks | |
| fallbackActive / stuck | |
| noStartArea / noGoalArea / noObjective | |
| Visible hitches / navigation notes | |

## References

- [Garry's Mod engine.TickInterval](https://wiki.facepunch.com/gmod/engine.TickInterval)
- [Garry's Mod engine.TickCount](https://wiki.facepunch.com/gmod/engine.TickCount)
- [Garry's Mod GM:Tick](https://wiki.facepunch.com/gmod/GM:Tick)
- Existing Contention profiler guide: [bot-performance.md](bot-performance.md)
