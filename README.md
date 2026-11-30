# Contention

Contention is a conquest mode for Garry's Mod. Two teams fight: Combine and Resistance. Each team has four standard player classes. The mode also has one-life elite classes, vehicles, player class abilities, offline bots, and an in-game map editor. The editor places spawn points, capture points, and vehicle spawn points.

## Documentation

- [Glossary](docs/glossary.md)
- [Project assessment](docs/project-assessment.md)
- [Bot AI assessment](docs/bot-ai-assessment.md)
- [Bot performance profiling](docs/bot-performance.md)
- [30-bot benchmark: gm_bigcity](docs/gm-bigcity-30-bot-benchmark.md)

## Installation

1. Copy or link the complete `contention` folder into `garrysmod/gamemodes/contention`.
2. Make sure the folder name is `contention`. The name must match `contention.txt`.
3. Start Garry's Mod.
4. Select the Contention gamemode in the menu.
5. Start a game.

Or use this command:

```text
+gamemode contention +map gm_construct
```

## Offline Play and Bots

A bot is a computer-controlled player. The mode creates each bot as a `Player` entity with `player.CreateNextBot`. The gamemode controls the bot through `GM:StartCommand`. The command sets view angles, WASD input, and attack or reload buttons. When a navigation mesh is available, the bot uses navigation mesh waypoint paths. Without a navigation mesh, the bot uses direct steering.

Bots can board friendly or neutral live vehicles. A bot walks to a nearby vehicle when its goal is far away. The bot takes the first free seat. The driver or pilot steers toward the goal. A gunner fires the seat weapon. The bot leaves the vehicle when the vehicle is destroyed or stuck. It also leaves when the goal is close or the ride time limit expires. Bots do not board enemy vehicles or vehicles below 25 percent health. The bot walks to the vehicle by direct steering. It does not plan a navigation mesh route to the vehicle.

Bots use player slots. For offline play, use a listen server. In the Garry's Mod menu, select **Start New Game**. Select a player count greater than 1. Use offline LAN play.

**WARNING:** Bots do not spawn in singleplayer. The gamemode prints a warning if you try.

The mode does not create bots at round start. You must create them.

### Create Bots

- **Editor:** Run `con_edit`. Open the **Bot spawner** section. Select the team and the count. Press **SPAWN BOTS**. The queue adds that many bots to the selected team. Press **DELETE ALL BOTS** to remove all bots on the server.
- **Console:** `con_bots 3` creates three bots on each team. `con_bots 2 4` creates two Combine bots and four Resistance bots. `con_restart` restarts the round.

### Bot Movement

- When a bot climbs, it hops at the ledge face. If the bot fails to mount the ledge three times, it bypasses the ledge for 20 seconds. The bot then finds a new route.
- A bot that is stuck in front of a wall taller than its chest moves away. It does not jump in place. If the bot stays stuck, it plans a new route. It can avoid the unreachable capture point until the avoidance timer expires.
- A bot checks line of sight before it selects a target or fires. The bot steers toward its waypoint independently of its combat aim.
- A bot holds an owned capture point at a position in a dispersal ring. Each bot has one stable position in the ring. The position uses a fixed angular offset and a ground probe. The position is inside the capture zone. The squad does not stand on the exact center. If an enemy enters the capture zone, the bots return to the center.
- The final waypoint of a route is a stop point. The bot stops pressing movement when it arrives. It does not push against the capture point.
- Bots respawn after the respawn delay. You do not need to press F4.

## Round Flow

- `con_restart` is an admin override. It bypasses the player minimum and starts the round immediately.
- The round timer waits for both teams. Each team must have at least 10 combat players. Humans and bots count. The requirement is clamped on small servers.
- While the timer is held, the HUD shows a WAITING FOR PLAYERS banner with the current counts. Capture is idle. You can roam, select a player class, and deploy.
- Each team starts with tickets. Each death costs one ticket.
- The mode enables speed-scaled fall damage at map startup (`mp_falldamage 1`). An admin can change it after startup.
- When a team holds more capture points than the other team, the other team loses tickets.
- A team loses when its tickets reach 0. The team with the most tickets wins when the timer ends. If the teams have equal tickets, the round ends in a draw.
- **Joining and respawn:** Choose a team, then select a class and spawn point in the deploy menu. Press DEPLOY to enter the match. After death, the deploy menu opens after 10 seconds. Players do not respawn until they press DEPLOY.
- **Redeploy:** While alive, DEPLOY is a redeploy request. It costs one death (one ticket). The player respawns at the selected point after the respawn delay. The editor session must end first.

### Combat Feedback

- A short kill feed shows player deaths and hostile NPC kills by players.
- A center hit marker confirms damage that the server registers against enemies and enemy vehicles. A white marker is a hit. A red marker is an elimination or a vehicle destruction.
- The sound uses an existing game asset. The mode does not include audio from another game.
- Set `con_hitmarker 0` in the client console to hide the marker. Set `con_hitmarker_sound 0` to mute the sound. Set either value to `1` to enable it.
- Friendly damage, blocked damage, and self-damage do not generate hit markers.
- When an enemy player kills you, the kill cam shows that player during the 10-second wait. The camera stops if the killer dies or the deploy menu opens. Set `con_killcam 0` in the client console to disable it.

### Contextual Voices

- During active rounds, players and bots can use nearby faction voice lines. The lines are positional. The mode plays them for enemy damage, low health, kills, captures, visible enemies, and hostile grenades.
- Dialogue also supports teammate healing from stock medical kits and Contention medical kits.
- These are existing mounted Half-Life 2 voice assets. The mode does not bundle new sounds. The mode skips missing assets.
- Server controls: `con_voice_enabled` (default 1), `con_voice_frequency` (default 1, range 0-2), and `con_voice_volume` (default 0.8, range 0-1). Each control is server-side and saved.
- Nearby players on either team can hear the spatial lines. The mode does not change microphone or voice-chat settings.

### Squads

- Each team has eight squads with NATO designations (Alpha through Hotel). Each squad has a capacity of five players.
- The mode places a player into the least-populated available squad when the player joins a combat team.
- Squad membership is specific to one team. When a player changes teams, the mode removes the player from the old squad. It then assigns the player to a squad on the new team.
- Press F3 or run `con_squad` to open squad management.
- Join another available squad or leave your current squad.
- The first member becomes the squad leader. If the leader leaves, leadership passes to the next member. A leader can also promote another squad member.
- The HUD roster shows squad members, leader status, alive or out status, and approximate distance. The roster uses the team color. It sits at the lower right. It does not cover the ticket, capture point, and health display.
- This is the first squad implementation. Persistent orders, spawn on squad, squad deploy beacons, and squad voice bonuses are not implemented.

### Scoreboard

- Hold TAB or your bound scoreboard key. The scoreboard shows each team's roster and tickets.
- Rows show score, player class, kills, deaths, and ping. Bots show `BOT` in place of ping.
- Use the mouse wheel to scroll a long roster.
- The mode awards session score for three actions. An enemy player kill gives 100 points. Teammate healing gives 1 point per health point restored. A teammate spawn at your beacon gives 50 points. Self-heals and self-spawns do not count.
- The mode records points, kills, and deaths only during active rounds. They persist between rounds and team changes until the player disconnects. Session score does not unlock elite classes. Battle Points are a separate per-round currency.

### Capture Point Display

- **In-world icons:** Each capture point shows a diamond outline with a letter (A, B, C, and so on). The color shows the owner from your team's view: blue for your team, red for the enemy, white for neutral. A distance counter in meters is below the letter. If you aim directly at a capture point, the text fades. The text does not block your target.
- **Capture bar:** When you stand inside a capture zone, a segmented bar appears at the top center. CAPTURING OBJECTIVE B fills the bar with your team color over the owner color. NEUTRALIZING OBJECTIVE A uses the enemy color. CONTESTED freezes the fill and pauses the capture sound until the zone is clear.

## Player Classes

Both teams use the same four player classes.

| Player class | Player class weapons and items | Role |
|---|---|---|
| Assault | Contention submachine gun, stock medical kit, stimulant | Heals teammates. |
| Support | Contention AR2. Resistance: turret kit or bugbait, plus ammunition pack. Combine: turret kit or headcrab shell, plus gunship call. | Resupply, air support, or antlion support. |
| Engineer | Contention submachine gun or Contention shotgun, welding tool, RPG | Repairs vehicles and turrets. Fires rockets at vehicles. |
| Sniper | Contention sniper rifle (zoom), respawn beacon kit | Long-range fire and a temporary team spawn point. |

All player classes also carry a pistol and a fragmentation grenade.

### Battle Points and Elite Classes

Battle Points are a per-round currency. The mode resets them at round start. A player earns one Battle Point for an enemy player kill. A teammate spawn at the player's beacon earns one Battle Point. Teammate healing earns one Battle Point per 50 health points restored. Battle Points are separate from session score.

Each team has elite classes. The Combine can select Elite Soldier. The Resistance can select Barney or Alyx. The deploy menu lists the elite classes for your team and the current Battle Point total. Select an elite class to queue it for your next respawn. The server deducts the cost when you spawn. The elite class covers one life. After you die, the standard class returns.

| Elite class | Team | Cost | Weapons and items |
|---|---|---|---|
| Elite Soldier | Combine | 5 Battle Points | Contention AR2, pistol, stimulant, fragmentation grenade. Heavy armor. |
| Barney | Resistance | 5 Battle Points | Contention shotgun, pistol, medical kit, fragmentation grenade. |
| Alyx | Resistance | 7 Battle Points | Contention submachine gun, pistol, stimulant, fragmentation grenade. |

Select a standard class to cancel a pending elite selection. A team switch also cancels it. Elite classes are not part of the four standard class rows.

Support selects a turret or faction gadget in the F4 deploy menu. Resistance can choose bugbait. Combine can choose a headcrab shell. The turret is the default. Changes apply on the next respawn.

Bugbait is a Resistance support item. Throw it to summon three antlions that emerge from the ground near its impact. The antlions are friendly to the Resistance and hostile to the Combine. They expire after 90 seconds. The team limit is 12 active antlions.

The Resistance ammunition pack resupplies nearby teammates when they need ammunition. Enemy damage can destroy it, while friendly damage is ignored.

F4 opens the deploy menu. The menu contains the standard class selection, the elite class selection, the Battle Point total, and the spawn point selection. If you change your player class while alive, the change applies on respawn. The menu also has a team-switch button. A team switch respawns you on the other team.

If no Contention spawn point is available, the engine spawn selection applies.

**Spawn availability:** A fixed-team spawn point belongs to that team. A neutral spawn point binds to the nearest capture point within range and belongs to that point's owner. An unclaimed neutral spawn point has no linked capture point, or its capture point has no owner. It is open ground. Either team can use it as a last resort. Editor test maps with only spawn points deploy there. The F4 deploy menu lists these spawn points as "Open ground spawn".

The F4 list is server-driven. The menu asks, and the server answers. A marker that you place in the editor appears immediately.

Rows use an entity index, not an entity reference. Markers stay listed and selectable even when they are outside your view distance. Before this change, the menu silently dropped these markers and showed "No available spawn points".

The mode separates spawn positions. The search spreads candidates up to 520 map units from the marker on nearby walkable floor. The search does not cross solid walls. The search tries positions around eligible markers and prefers 90 map units of space. It accepts tighter gaps only if standing hulls do not overlap. Recent spawns in the same server update also reserve their positions. If no safe candidate exists, the engine spawn is retained. The server logs a warning. The emergency fallback cannot guarantee separation.

Entities that overlap (a group of players and bots in combat) are rendered translucent until they separate. Overlapping bots get periodic pushes of about 220 map units per second. A pair that stays overlapped for more than 1.2 seconds is moved apart.

The `con_deploy` console command opens the same menu if you rebound F4.

## Vehicles

| Vehicle | Team | Seats | Notes |
|---|---|---|---|
| Jeep (Tau Cannon) | Resistance | 1 (driver) | Driver: left-click fires. Hold right-click to charge. Release to fire. |
| Combine APC | Combine | 5 (driver, gunner, 3 passengers) | Driver moves the vehicle. Gunner fires the top pulse turret and rockets. Press 1-5 to swap seats. |
| Combat helicopter | Both | 2 (pilot, gunner) | Pilot: WASD thrust, jump or duck for altitude, left-click rockets. Gunner: pulse cannon and belly bombs. A solo pilot can drop bombs. |

Place vehicle spawn points in the editor. A destroyed vehicle respawns after a delay.

An upright helicopter touchdown on the lower gear area tolerates faster vertical impacts than other hull contacts. Very hard landings, wall impacts, and tilted or inverted crashes can still cause significant damage.

**Ownership:** The team panel of the marker is the vehicle owner. A marker with no team raises a neutral vehicle. A neutral vehicle has a white beam overhead. Any team can enter it. Bots can board a neutral vehicle. Turrets and gunships ignore it. A team marker raises that team's vehicle. Bots will attack enemy vehicles.

On an install without Half-Life 2, Garry's Mod does not include `scripts/vehicles/jeep.txt`. The mode falls back to Garry's Mod's `jeep_test.txt` calibration for the jeep model. The mode prints the selected script at load. Without a script, the engine spawns a jeep with no seats and refuses entry.

**Entering:** Press E while you stand at the vehicle. The server routes the mount through Lua. E on the jeep seats you as the driver. E on an APC or helicopter body routes to the first free seat in order. The seats are inside the hull, so the body is the target. A full vehicle sends a chat message. The server console logs each vehicle press and confirms the mount with a `mounted` line. Copy those lines into a bug report.

**Seated:** APC occupants and the helicopter pilot get a third-person orbit camera with free mouse look. The helicopter gunner gets a first-person view from the cannon mount. The mode hides the helicopter hull only for that gunner's view. The hull cannot obstruct the sight.

The cannon and camera follow the visible turret traverse. The traverse limit is 40 degrees left or right, 20 degrees up, and 90 degrees down relative to the hull. The main and tail rotors animate as the rotor spools up and down.

Press the number key for a free seat. The APC uses keys 1-5. The helicopter uses keys 1-2. Press E to exit. The server moves you outside the hull. You do not reappear inside the physics mesh.

The helicopter gunner cannon has an APC-style heat gauge. Sustained fire can overheat the cannon and lock it while it vents. Bombs and pilot weapons remain available. A seat change does not reset the heat.

The vehicle HUD lists numbered seats as free, occupied, or unavailable. It marks your seat. Directional reticles for armed seats are off by default. Set the client console variable `con_vehicle_crosshair 1` to enable them. Set it to `0` to hide them. The reticles show the aim direction. They do not show the exact impact point of an offset muzzle, spread, or rockets.

A compass above the round timer shows the view heading. Map +X is east. Map +Y is north. The compass is available on foot and in vehicles.

Markers raise a vehicle only on solid ground. A solid floor must be close below, and a navigation mesh area must be within reach. The out-of-world limit comes from the lowest navigation mesh area. It does not use a fixed Z value. The gm_bigcity playfield is near Z -11100. A fixed limit of -6000 removed valid street vehicles. This defect caused vehicles to explode soon after spawn.

## Map Editor

Type `con_edit` in the console. In multiplayer, you must be the host or an admin. In singleplayer, everyone can edit.

**WARNING:** The editor despawns your body. You are invisible, unsolid, and out of play. The mode does not leave a frozen hull. A free camera takes control.

### Controls

| Input | Action |
|---|---|
| WASD | Fly. |
| SHIFT | Fly fast. |
| SPACE | Move up. |
| CTRL | Move down. |
| Mouse | Look. |
| LMB | Use the active tool at the crosshair. |
| LALT | Free the mouse for the tool panel. Press again to fly. Closing the panel does the same. |
| `con_edit` | Quit the editor. |

The status block is at the top right. It does not cover the ticket bar or the timer and capture point strip.

### Tools

- Place capture points, spawn points, and vehicle spawn points.
- Delete or move a marker.
- Adjust the radius and capture time of the capture point at the crosshair.
- Tool markers are always visible in the editor. Each marker shows a solid base sphere and a tall team-colored beam. This applies to spawn points, vehicle spawn points, and capture points. The marker is drawn through walls at any distance. The sphere makes placement readable from the downward-looking free camera. A vertical beam is only a dot from that view.
- **Capture points:** Place a capture point where the crosshair ray hits the ground.
- **Spawn points:** Neutral: The spawn point binds to the nearest capture point. The spawn point becomes available when a team owns the capture point. Team-fixed: The spawn point is a base spawn. It does not depend on capture point ownership.
- **Vehicle spawn points:** Jeep (Tau Cannon), APC, or helicopter. Select a team or both teams.
- Editor marker spheres draw from a server-streamed list. The list uses indexes. Capture, spawn, and vehicle markers stay visible, selectable, and movable from the free camera. This is true even when they are outside your body's network range.
- **File panel:** SAVE (`data/contention/maps/<map>.json`), LOAD, WIPE, and reassign letters.
- **Bot spawner:** Select the team and the count. SPAWN BOTS adds that many bots to that team. The mode does not split the count. Nothing spawns at round start. DELETE ALL BOTS removes every bot.
- **Selection:** Aim the crosshair at a marker. A green sphere shows the selected marker.
- Round start releases any editor session that is still open.

## Architecture

- `gamemode/`: Core modules for rounds, tickets, player classes, Battle Points, bots, vehicles, and the editor. `sv_spawn` handles player placement. `sv_conquest` handles capture. `sv_air_support`, `sv_swarm`, and `sv_antlion_support` contain their own hooks. `sv_battle_points` owns the per-round currency and elite selection. `sv_bot_vehicles` owns bot boarding, driving, gunnery, and exit. `entities/` and `weapons/` contain the SENT and SWEP classes. `sh_register.lua` registers them by hand. The engine auto-loads only `lua/entities` and `lua/weapons`. The gamemode file system maps only `<name>/gamemode/**`.
- `gamemode/entities/`: Capture points, spawn points, vehicle spawn points, ammunition crate, beacon, APC, and helicopter.
- `gamemode/weapons/`: `contention_base`, four primary weapons, and ten support weapons.

**Known issues:** Bot vehicle use is an initial implementation. Bots walk to the vehicle by direct steering and do not plan a navigation mesh route to it. Helicopter movement uses custom movement code. The APC uses Garry's Mod APC vehicle physics. Both vehicles have numbered seats and outside-hull exits. Balance numbers are in `gamemode/sh_config.lua`.

## Regression Tests

Install Python 3 and the LuaJIT 5.1 shared library. Run:

```bash
python3 tests/run.py
```

The tests use mocked engine APIs. They cover the core lifecycle, spawn placement, vehicle seats, weapon reloads, combat feedback, and registration. They also cover Battle Point awards, elite selection, bot vehicle boarding, gunnery, and selected bot behavior. They do not replace a Garry's Mod listen-server test.

The bot AI assessment and the known reproduced issues are in `docs/bot-ai-assessment.md`. The project assessment is in `docs/project-assessment.md`.

## Continuous Integration and Bot Profiling

GitHub Actions runs the isolated LuaJIT regression suite on pushes and pull requests. These mocked tests catch regressions in covered logic. They do not replace a live Garry's Mod listen-server test.

For repeatable large-map bot measurements, enable the server-side profiler with `con_bot_profile 1`. Read the `[Contention][BotPerf]` reports. The profiler measures the bot behavior pass, per-command driving, and A* search duration. It also measures expanded navigation mesh areas, shared route cache hits, and direct steering fallbacks. It is off by default. See [Bot performance profiling](docs/bot-performance.md) for the 10, 20, and 30 bot test procedure and the interpretation guide.
