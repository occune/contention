# Player-bot AI assessment

Contention bots are player entities driven by `GM:StartCommand`, rather than
standard scripted NextBot NPCs. Four issues reproduced in the mock harness
were addressed in build 139; the fixes still require a live listen-server test.

## Fixed, with mocked regression coverage

1. **Stuck recovery:** the overall stall clock now survives break-bearing
   changes and route rebuilds, resetting after meaningful displacement or an
   objective change. Persistent stalls can replan and then avoid the objective.
2. **Combat movement:** waypoint and wall-slide movement are projected into the
   commanded view's forward/right axes, so aiming and navigation are independent.
3. **Visibility:** target selection checks every distance and chooses the nearest
   visible eligible target; firing rechecks the trace and target validity.
4. **Stacked-floor routes:** goal identity includes the objective and XYZ;
   cache keys include the destination nav area, and cached route arrays are
   isolated per bot. Goal changes bypass stale retry delays.

Regression cases are executable in `tests/test_bots.lua`; engine traces,
movement physics and real navmeshes still need live verification.

## Further improvements requiring live investigation

- **Traversal and navmesh reliability:** use actual ladder entry/exit geometry
  rather than treating all ladder links like ordinary hop-to-center waypoints;
  validate route cache lifetime when navmesh state changes and add a bounded A*
  work budget. The existing fallback steers directly when no route is found.
- **Combat and target selection:** score visible threats by distance, weapon
  range, health and objective context; add target persistence/occlusion grace,
  and make sniper/shotgun spacing real rather than relying solely on aim range.
  Verify the existing two-channel `SetEyeAngles` workaround in-game.
- **Objectives and teamwork:** balance attackers among objectives and allow
  threatened friendly points to attract defenders without routing the entire
  team to the same location. Measure behavior with more than one flag and with
  uneven teams before changing the scoring rules.
- **Gadgets and vehicles:** currently bot special actions cover only turret and
  beacon placement; there is no vehicle boarding/driving and no explicit
  medkit, repair, resupply, RPG or air-support decision logic. Add one bounded,
  testable behavior at a time and validate ownership, safety and class loadouts.
- **Performance:** each bot re-evaluates targets and routes on its 0.25-second
  behavior pass; A* scans an array for the lowest-cost node. Profile crowded
  servers and large maps before adding shared perception snapshots, a path
  budget, or a heap-based frontier.
