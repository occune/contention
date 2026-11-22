# Bot AI Assessment

Contention bots are player entities. The gamemode controls each bot through `GM:StartCommand`. The bots are not standard scripted NextBot NPCs.

Build 139 addressed four issues that the mock test harness reproduced. The fixes still need a live listen-server test.

Build 156 adds bot vehicle use. A bot boards a friendly or neutral live vehicle when its goal is far away. The bot drives toward the goal and fires the vehicle weapon as a gunner. It exits when the vehicle is stuck, the goal is close, or the ride time limit expires. The bot uses direct steering to the vehicle. It does not plan a navigation mesh route to the vehicle. This behavior also needs a live listen-server test.

## Fixed with Mocked Regression Coverage

1. **Stuck recovery:** The overall stall timer now survives changes to the break bearing and route rebuilds. The timer resets after meaningful displacement or a capture point change. A bot that stays stuck can plan a new route. The bot can then avoid the capture point.
2. **Combat movement:** The mode projects waypoint movement and wall-slide movement into the forward and right axes of the commanded view. Aiming and navigation are independent.
3. **Visibility:** Target selection checks each distance and selects the nearest visible eligible target. Firing checks the trace and target validity again.
4. **Stacked-floor routes:** Goal identity includes the capture point and the XYZ position. Cache keys include the destination navigation area. The mode isolates cached route arrays for each bot. A goal change bypasses stale retry delays.

`tests/test_bots.lua` contains the regression cases. Engine traces, movement physics, and real navigation meshes still need live verification.

## Further Improvements That Need Live Investigation

- **Traversal and navigation mesh reliability:** Use the actual ladder entry and exit geometry. Do not treat every ladder link as an ordinary hop-to-center waypoint. Validate the route cache lifetime when the navigation mesh state changes. Add a bounded A* work budget. The current fallback steers directly when no route is found.
- **Combat and target selection:** Score visible threats by distance, weapon range, health, and capture point context. Add target persistence and occlusion grace. Enforce the sniper and shotgun spacing requirements. Do not rely only on aim range. Verify the existing two-channel `SetEyeAngles` workaround in the game.
- **Capture points and teamwork:** Balance attackers among capture points. Allow a threatened friendly capture point to attract defenders without routing the entire team to the same location. Measure behavior with more than one capture point and with uneven teams before you change the scoring rules.
- **Gadgets and vehicles:** Bot special actions cover turret and beacon placement. The bot vehicle module boards friendly or neutral live vehicles. It drives toward the goal and fires vehicle weapons. It exits when the vehicle is stuck or the goal is close. Bots use direct steering to the vehicle and do not plan a navigation mesh route to it. Bots have no explicit decision logic for medical kits, repair, resupply, RPG, or air support. Add one bounded, testable behavior at a time. Validate ownership, safety, and player class loadouts on a live server.
- **Performance:** Each bot re-evaluates targets and routes on its 0.25-second behavior pass. A* scans an array for the lowest-cost node. Profile crowded servers and large maps before you add shared perception snapshots, a path budget, or a heap-based frontier.
