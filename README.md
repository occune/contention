# Contention

Battlefield-style Conquest for Garry's Mod: Combine vs Resistance, four classes per
side, vehicles, abilities, offline bot support driven by `player.CreateNextBot`, and a
built-in map editor for spawn points, capture points and vehicle respawn points.

**Install:** copy or symlink this whole folder into `garrysmod/gamemodes/contention`
(the folder name must be exactly `contention` to match `contention.txt`). Start a game
with the Contention gamemode selected in the menu, or:

```
+gamemode contention +map gm_construct
```

## Offline play / bots

Bots are real `Player` entities created with `player.CreateNextBot` and driven by the
gamemode through `GM:StartCommand` (view angles, WASD inputs, attack/reload buttons),
with navmesh-based waypoint paths when a navmesh exists and direct steering otherwise.

Bots consume player slots, so they need a **listen server** — in the GMod menu use
*Start New Game* and pick a player count above 1 (offline LAN play). They will not
spawn in singleplayer; the gamemode prints a warning if you try. **No bots spawn
at round start** — you build your own army:

- Editor (`con_edit`): **Bot spawner** section — pick the team + count and
  press SPAWN BOTS (queueing adds that many bots to that one team);
  DELETE ALL BOTS removes every bot on the server.
- Console:
  - `con_bots 3` — 3 bots on each team (`con_bots 2 4` for uneven)
  - `con_restart` — restart the round

Bot movement facts:
- climb legs hop at the ledge face; an edge that fails to mount 3 times is
  bypassed for 20 seconds and the route reroutes around it
- a stuck bot in front of a wall taller than chest height breaks away instead
  of bunny-hopping in place
- a captured objective is HELD from a dispersal ring (one stable golden-angle
  slot per bot, ground-probed, inside the zone) instead of the whole squad
  stacking on the exact centre; an enemy working the point pulls everyone
  back onto the centre again
- a route's final waypoint is a stand-down: the bot stops pressing movement
  when it has arrived, so no more grinding or hopping on the flag itself
- bots respawn on their own after the respawn delay (no F4 needed)

## Round flow (Conquest)

- `con_restart` is an admin override: it bypasses the player minimum and opens
  the round right away.
- **The round timer waits for the armies**: both teams must field at least
  10 combat players (humans and bots both count, clamped down on small-slot
  servers) before the countdown starts. While held, the HUD shows a
  WAITING FOR PLAYERS banner with the current counts, capture stays idle and
  you may roam, pick classes and deploy.
- Both teams start with tickets. Each death costs a ticket.
- Holding MORE capture points bleeds the losing team's tickets.
- A team loses when its tickets hit 0; most tickets wins when the timer ends.
- Respawns: dead players pick a friendly-held point or base spawn in the F4 menu, then DEPLOY respawns there after the delay.
- While alive, DEPLOY is a **redeploy** request: it costs a normal death (ticket) and you respawn at the chosen point after the respawn delay. Zeus editing must end first.

### Objective UI (Battlefield-style)

- **In-world icons**: every capture point shows a diamond outline with its
  letter (A, B, C...) — blue = your team, red = enemy, white = neutral, seen
  from each side's own perspective — with a distance counter underneath
  (meters). Aim straight at a flag and the text fades so it never blocks
  your target.
- **Capture "burn" bar**: standing inside a zone raises a segmented center-top
  bar. CAPTURING OBJECTIVE B fills your color over the owner's; NEUTRALIZING
  OBJECTIVE A reads the same in the defender's colors; CONTESTED freezes the
  fill and pauses the capture tick sound until the zone clears.

## Classes (both teams, mirrored)

| Class      | Loadout                                            | Gadget |
|------------|----------------------------------------------------|--------|
| Assault    | Contention SMG + Stim + Medkit                      | heal teammates |
| Support    | Contention AR2 + Turret Kit + Ammo Pack (R) + RPG (Resistance) | Combine Support carries a Gunship Call instead of the ammo pack |
| Engineer   | Contention SMG + Contention Shotgun + Welding Tool  | repair vehicles & turrets |
| Sniper     | Contention Sniper (zoom) + Respawn Beacon Kit       | temporary team spawn point |

F4 opens the deploy menu (class + spawn). Changing class while alive applies on respawn.
The menu also has a team-switch button (switching respawns you on the other side).
With no Contention spawn point available, the engine's own spawn selection applies.
Spawn availability: fixed-team markers belong to that team; neutral markers belong
to whoever owns their nearest capture point. An **unclaimed** neutral marker (no
capture point linked, or its point not owned by anyone yet) is open ground used
by either team as a last resort — editor test maps holding only spawn markers
deploy there, and the F4 deploy menu lists these as "Open ground spawn".
The F4 list is server-driven (the menu asks, the server answers), so markers
placed in Zeus a moment ago appear immediately. Rows are addressed by entity
index rather than an entity reference, so markers stay listed and selectable
even when they sit outside the player's view distance (they were silently
dropped before, reading as "No available spawn points").
Spawn spots are de-crowded: candidates fan out in expanding rings up to ~320u
(plus a wide outer fan as a last resort before any stacked centre) and spots
inside geometry or within 90u of a living player/bot are rejected; auto-spawns
also rotate across markers instead of funneling into the first one. Entities
that DO end up overlapping each other (a live-fire knot of players and bots)
are rendered translucent until they separate — overlapping bots get periodic
shoves (~220u/s) and pairs that stay fused for over a second get hard
positionally untangled.
The `con_deploy` console command opens the same menu if you've rebound F4.

## Vehicles

| Vehicle            | Team       | Seats       | Notes |
|--------------------|------------|-------------|-------|
| Jeep (Tau Cannon)  | Resistance | 1 + driver  | press `R` in the driver seat to toggle the **Tau Cannon**; hold right-click to charge, release to fire |
| Combine APC        | Combine    | 5 (driver+gunner, 4 passengers) | forward/reverse drive with steering + suspension; driver fires the top pulse turret and dumb-fire rockets; `1`–`5` swap seats |
| Combat Helicopter  | both       | 2 (pilot / gunner) | pilot: WASD thrust, jump/duck for altitude; free-aim pulse cannon (+ belly bombs if the gunner seat is empty) |

Vehicle spawns are placed in the editor; destroyed vehicles respawn after a delay.
**Ownership**: the marker's team panel is the vehicle's owner. A marker placed
with **no team** raises a *neutral* vehicle (white beam overhead): any team may
climb in, and bots, turrets and gunships leave it alone. Team-picked markers
raise that team's vehicle, and bots will legitimately hunt enemy vehicles.
On installs with no Half-Life 2, GMod does not carry the canonical
`scripts/vehicles/jeep.txt` — the mode auto-falls back to GMod's own
`jeep_test.txt` buggy calibration and prints which one it picked at load
(an unfound script would spawn a seat-less jeep the engine refuses to
enter).
**Entering**: press E while standing at the vehicle. Mounts are Lua-routed by
the server: E on the jeep seats you as driver; E on an APC/helicopter body
routes to the first free seat in order (their seats sit buried inside the
hull, so the body itself is the target); a full vehicle says so in chat. The
server console logs each vehicle press and confirms the mount with a
`mounted` line — copy those lines in a bug report.

**Seated**: every occupant gets a third-person orbit camera around the hull
with free mouse look. Press `1`–`5` to hop to any seat that is not taken
without exiting; E exits and the server repositions you outside the hull so
you never rematerialize inside the physics mesh.
Markers only raise a vehicle on *real* ground — a solid floor close below AND a
navmesh area within reach. The out-of-world line (marker placement refusals and
the vehicle scrap sweep) is derived from the lowest navmesh area rather than a
fixed z: gm_bigcity's whole playfield sits near z -11100, so absolute thresholds
like "below -6000" wrongly scrapping legitimate street vehicles is exactly how
"vehicles exploding seconds after spawn" started.

## Map editor (Zeus-style)

Type `con_edit` in console (host/admin in multiplayer — everyone in singleplayer).
Your body is fully despawned while editing — invisible, unsolid, out of play
(not even a frozen hull left standing) — while a detached flycam takes over:

- **Controls**: WASD fly, SHIFT fast, SPACE up / CTRL down, mouse freelook,
  **LMB** uses the active tool at the crosshair, **LALT** frees the mouse for
  the tool panel (press again to fly; closing the panel window does the same),
  `con_edit` again to quit. The status block anchors to the top-right corner
  so it never covers the ticket bar or the timer/flag strip.
- **Tools**: capture / spawn / vehicle placement, delete, move; radius and
  capture-time adjust apply to the crosshair-selected capture point.
- **Tool markers are always visible in Zeus**: every spawn, vehicle and
  capture marker shows a solid base sphere plus a tall team-colored beam,
  drawn through walls at any distance. The sphere makes placement readable
  from the downward-looking flycam, where a vertical beam is just a dot.
- **Capture points**: place where the crosshair ray hits the ground.
- **Spawn points**: Neutral (binds to the nearest capture point — flag becomes spawnable
  when owned) or Team-fixed (base spawn usable anywhere).
- **Vehicle spawns**: jeep (Tau Cannon) / APC / helicopter, team or both.
- **Zeus marker spheres** draw from a server-streamed list (index-addressed),
  so capture/spawn markers stay visible, selectable and movable from the
  flycam even when they sit outside your body's network range.
- **File panel**: SAVE (data/contention/maps/<map>.json), LOAD, WIPE, re-letter.
- **Bot spawner**: pick the team + count; SPAWN BOTS adds that many bots to
  that team (no split, nothing spawns at round start). DELETE ALL BOTS
  wipes every bot.
- Selection: aim the crosshair at a marker; green sphere = selected.
- Round start releases any editor session still open.

## Architecture

```
gamemode/            gamemode core (rounds, tickets, classes, bots, vehicles, editor);
                     contains entities/ and weapons/ subfolders with the SENT/SWEP
                     classes, hand-registered by sh_register.lua (the engine only
                     auto-loads the lua/entities and lua/weapons workloads, and the
                     gamemode file system only maps <name>/gamemode/**)
gamemode/entities/    capture/spawn/vehicle points, ammo crate, beacon, APC, helicopter
gamemode/weapons/     contention_base + 4 class guns + 7 gadgets
```

Known WIP: bots do not currently board vehicles; helicopter/APC movement is arcade-style
(both are standalone multi-seat SENTs — pod seats, `1`–`5` seat swaps, outside-hull exits);
balance numbers live in `gamemode/sh_config.lua`.
