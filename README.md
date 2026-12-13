# Contention

Contention is a conquest mode for Garry's Mod. Two teams fight: Combine and Resistance. Each team has four standard player classes. The mode also has one-life elite classes, vehicles, player class abilities, offline bots, and an in-game map editor. The editor places spawn points, capture points, and vehicle spawn points.

## Documentation

- [Glossary](docs/glossary.md)
- [Bot performance profiling](docs/bot-performance.md)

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

Bots do not board or drive vehicles. Vehicle seats are player-only. The switch is `BotVehicles` in `gamemode/sh_config.lua`; it is off by default. Bots still attack enemy vehicles.

Bots use player slots. For offline play, use a listen server. In the Garry's Mod menu, select **Start New Game**. Select a player count greater than 1. Use offline LAN play.

**WARNING:** Bots do not spawn in singleplayer. The gamemode prints a warning if you try.

The mode does not create bots at round start. You must create them.

### Create Bots

- **Editor:** Run `con_edit`. Open the **Bot spawner** section. Select the team and the count. Press **SPAWN BOTS**. The queue adds that many bots to the selected team. Press **DELETE ALL BOTS** to remove all bots on the server.
- **Console:** `con_bots 3` creates three bots on each team. `con_bots 2 4` creates two Combine bots and four Resistance bots. `con_restart` restarts the round through the countdown once both teams meet `con_quota`.

### Bot Behavior

Bots select capture points and respawn automatically. They use navigation mesh routes when available and direct steering otherwise. When a squad holds an owned capture point, its bots spread around the capture zone instead of stacking on the center. A bot that cannot reach a point avoids it for a while, then tries again. Bots engage enemy players, enemy vehicles, deployed enemy turrets, and hostile support NPCs, including headcrabs released by a headcrab canister.

Bot-only squads follow a team plan. While enemy capture points remain, squads spread across those points instead of stacking on one. A threatened owned point draws one squad to counterattack while the rest keep pressing. An attacking squad splits into a support-by-fire element and a maneuver element; the elements swap roles every few seconds so each bounds under the other's fire. After a capture, bots leave the secured point and move to the next objective. If the team owns every capture point, part of the team garrisons and the rest patrols between owned points. Support and defending bots crouch only in short bursts when under fire at range; attacking bots stay on their feet.

Bots keep their distance from teammates and step out of a teammate's line of fire. One medic heals a wounded teammate at a time. The medic stands at the patient's side, not in front of him and not in a crowd around him. A badly hurt bot without a medical kit falls back to the nearest medic. Sniper bots spread out: each takes its own perch away from the other snipers on its team, and a sniper that takes a hit on its perch moves to a new one. Bots route around places where teammates died recently, run from live grenades, take a moment to react to a new enemy, look toward the last known threat, and scan the approaches while they hold a position.

## Round Flow

- `con_restart` ends the current round and returns to the waiting state. It does not bypass the player minimum: the ten-second countdown and start presentation run once both teams field `con_quota` players. Every round start respawns all dead players and resets the map (props, doors and debris) with `game.CleanUpMap()`.
- The round timer waits for both teams. Each team must have at least `con_quota` combat players (10 by default). Humans and bots count. Change the server setting at any time; the same count applies to both teams. The requirement is clamped on small servers.
- When both sides are full, the match resets: tickets and capture points are restored, and live combatants respawn with their primary weapon selected.
- A ten-second countdown then starts. The HUD shows the remaining seconds on a dark banner, and a short tick plays for each of the last five. Movement and weapon input are locked while the countdown runs but the camera still turns: players play a cosmetic reload gesture, one fighter per team calls a rally line, and the Overwatch dispatcher broadcasts an order line to both sides so every player hears it.
- If a team drops below the requirement during the countdown, the countdown is cancelled, movement unlocks, and the WAITING FOR PLAYERS banner returns.
- While the timer is held, the HUD shows a WAITING FOR PLAYERS banner with the current counts. Capture is idle. You can roam, select a player class, and deploy.
- Each team starts with 400 tickets. Each death costs one ticket. When a team drops to 50 tickets, Overwatch announces it and a nearby enemy jeers.
- The mode enables speed-scaled fall damage at map startup (`mp_falldamage 1`). An admin can change it after startup.
- When a team holds more capture points than the other team, the other team loses tickets.
- A team loses when its tickets reach 0. The team with the most tickets wins when the timer ends. If the teams have equal tickets, the round ends in a draw.
- **Joining and respawn:** Choose a team, then select a class and spawn point in the deploy menu. Press DEPLOY to enter the match. After death, the deploy menu opens after 10 seconds. Players do not respawn until they press DEPLOY.
- **Redeploy:** While alive, DEPLOY is a redeploy request. It costs one death (one ticket). Standing within 350 units of one of your own spawn points or beacons, DEPLOY applies the selected class on the spot instead, without a death, unless you picked a different spawn point. The player respawns at the selected point after the respawn delay. The editor session must end first.

### Combat Feedback

- A short kill feed shows player deaths and hostile NPC kills by players.
- A center hit marker confirms damage that the server registers against enemies and enemy vehicles. A white marker is a hit. A red marker is an elimination or a vehicle destruction.
- The sound uses an existing game asset. The mode does not include audio from another game.
- Set `con_hitmarker 0` in the client console to hide the marker. Set `con_hitmarker_sound 0` to mute the sound. Set either value to `1` to enable it.
- Friendly damage, blocked damage, and self-damage do not generate hit markers.
- When an enemy player kills you, the kill cam shows that player during the 10-second wait. The camera stops if the killer dies or the deploy menu opens. Set `con_killcam 0` in the client console to disable it.

### Contextual Voices

- During active rounds, players and bots use nearby faction voice lines. The lines are positional. They cover combat, danger, support deployment, and capture events. Some events also play during the warmup hold.
- Dialogue also supports teammate healing from stock medical kits and Contention medical kits.
- When the round countdown starts, the Combine Overwatch dispatcher broadcasts an order line to both sides. One random fighter on each team answers with a nearby faction rally line.
- These are existing mounted Half-Life 2 voice assets. The mode does not bundle new sounds. The mode skips missing assets.
- Server controls: `con_voice_enabled` (default 1), `con_voice_frequency` (default 1, range 0-2), and `con_voice_volume` (default 0.8, range 0-1). Each control is server-side and saved. Set `con_voice_debug 1` to print why a line was refused.
- Nearby players on either team can hear the spatial lines. The mode does not change microphone or voice-chat settings.

### Squads

- Each team has eight squads with NATO designations (Alpha through Hotel). Each squad has a capacity of five players.
- The mode places a player into the least-populated available squad when the player joins a combat team.
- Squad membership is specific to one team. When a player changes teams, the mode removes the player from the old squad. It then assigns the player to a squad on the new team.
- Press F3 or run `con_squad` to open squad management.
- Join another available squad or leave your current squad.
- The first member becomes the squad leader. If the leader leaves, leadership passes to the next member. A leader can also promote another squad member.
- Name and health labels appear only over teammates. Enemies show no label.
- Support summons (gunship smoke, headcrab shell, antlion pheromone) unlock 5 minutes after the round starts. Gunship and shell calls need open sky and are cancelled and refunded under a roof.
- Vehicles spawn as soon as the round starts.
- The HUD roster shows squad members, leader status, alive or out status, and approximate distance. The roster uses the team color. It sits at the lower right. It does not cover the ticket, capture point, and health display.
- This is the first squad implementation. Squad orders, spawning on a squadmate, and squad deploy beacons are implemented. Squad voice bonuses are not implemented.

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
| Support | Contention AR2 and ammunition pack. Resistance adds bugbait; Combine picks a gunship call or a headcrab shell. | Resupply, air support, or antlion support. |
| Engineer | Contention submachine gun or Contention shotgun, welding tool, RPG or laser-guided RPG, turret kit | Repairs vehicles and turrets. Fires rockets at vehicles and gunships. Deploys a turret. |
| Sniper | Combine: Contention sniper rifle (circular scope, blue laser sight). Resistance: crossbow with the same 42 shots as the sniper rifle. Respawn beacon kit and HL2 SLAM (5 charges). | Long-range fire, a temporary team spawn point and explosive traps. |

All player classes also carry a pistol and a fragmentation grenade. The Combine Engineer uses the Combine shotgunner player skin.

The turret kit, ammunition pack, and respawn beacon kit use the stock Half-Life 2 SLAM holding pose. The beacon is carried as a citizen radio and the ammunition pack as a supply crate. The placed ammunition pack is the breakable HL2 ammunition crate, and teammates walk through it. The deployed beacon also uses the citizen radio model and plays looping radio chatter that both teams can hear. The first-person Combine sniper rifle is held by your team's c_ hands. The Combine Sniper uses the HL2 Combine sniper world model in both the world and first person, and projects HL2's blue sniper laser from the blue targeting lens on the rifle to the aim point, and every player sees it in first and third person. The first-person beam is replaced by a fixed-size 32 px laser dot while scoped, and the dot stays visible while the FOV returns after a zoom-out, reload or deploy, so the lens never flashes and the zoom never magnifies the beam. The Resistance Sniper carries HL2's stock crossbow, and the HUD lists it as weapon key 1.

The HUD orders carried weapons as primary, pistol, gadgets, then grenade, so the stock crossbow keeps the primary key even though the engine files it under the launcher bucket. Number keys and the mouse wheel switch directly; the HUD does not open a weapon selection menu and ignores the engine's `hud_fastswitch` setting.

### Battle Points and Elite Classes

Battle Points are a per-round currency. The mode resets them at round start. A player earns one Battle Point for an enemy player kill. A teammate spawn at the player's beacon earns one Battle Point. Teammate healing earns one Battle Point per 50 health points restored. Battle Points are separate from session score.

Each team has elite classes. The Combine can select Elite Soldier. The Resistance can select Barney or Alyx. The deploy menu lists the elite classes for your team and the current Battle Point total. Select an elite class to queue it for your next respawn. The server deducts the cost when you spawn. The elite class covers one life. After you die, the standard class returns.

| Elite class | Team | Cost | Weapons and items |
|---|---|---|---|
| Elite Soldier | Combine | 5 Battle Points | Contention AR2, pistol, stimulant, fragmentation grenade. Extra health. |
| Barney | Resistance | 5 Battle Points | Contention shotgun, pistol, medical kit, fragmentation grenade. |
| Alyx | Resistance | 7 Battle Points | Contention submachine gun, pistol, stimulant, fragmentation grenade. |

Select a standard class to cancel a pending elite selection. A team switch also cancels it. Elite classes are not part of the four standard class rows.

Support always carries an ammunition pack. Combine Support picks either a gunship smoke call or a headcrab shell in the deploy menu EQUIPMENT row; Resistance carries bugbait. The turret kit belongs to the Engineer class. Engineers pick the Contention RPG or the stock Half-Life 2 laser-guided RPG in the same row. Both carry the same rocket count. The laser-guided rocket follows the laser dot while you hold the aim on the target.

Headcrab shell is a Combine support item. Throw the smoke grenade at the target. The shell lands on the smoke six seconds after it pops. Headcrabs climb out of the shell one by one, and each crab is a random normal, fast or poison headcrab. The item is consumed when thrown.

Bugbait is a Resistance support item. Throw it to summon three antlions that emerge from the ground near its impact. The antlions are friendly to the Resistance and hostile to the Combine. They expire after 90 seconds. The team limit is 12 active antlions.

Gunship call is a Combine support item. Throw the smoke grenade at the target. It lands, emits a rising grey marker plume with a small orange flare at the canister. The gunship arrives ten seconds after the smoke starts. It stays within 1500 units of the call point and flies back if it is dragged farther. When its time is up, it flies away and despawns. A team can have one called gunship at a time. The item is consumed when thrown.

The ammunition pack resupplies nearby teammates when they need ammunition.

A deployed turret that is knocked over must be set back on its legs within 45 seconds, or it is destroyed. Bots do not shoot knocked-over turrets. Enemy damage can destroy it, while friendly damage is ignored.

F4 opens the deploy menu. The menu contains the standard class selection, the elite class selection, the Battle Point total, and the spawn point selection. Hover or select a spawn row to see a live preview of its surroundings. If you change your player class while alive, the change applies on respawn. The menu also has a team-switch button. A team switch respawns you on the other team.

**Spawn availability:** A fixed-team spawn point belongs to that team. A neutral spawn point binds to the nearest capture point within range and belongs to that point's owner. An unclaimed neutral spawn point is open ground, and either team can use it as a last resort. Editor test maps with only spawn points deploy there. The F4 deploy menu lists these spawn points as "Open ground spawn".

**Spawn safety:** A squad mate who took damage in the last six seconds is listed as "under fire" and you cannot spawn on them. An owned point that the enemy is retaking is listed as "contested". You spawn near it, outside the capture radius on open floor, not on the point itself.

The F4 list is server-driven, so a marker that you place in the editor appears immediately. If no Contention spawn is available, the engine spawn applies. The server separates nearby spawn positions and logs a warning if it cannot guarantee separation.

The `con_deploy` console command opens the same menu if you rebound F4.

## Vehicles

| Vehicle | Team | Seats | Notes |
|---|---|---|---|
| Jeep (Tau Cannon) | Resistance | 1 (driver) | Driver: left-click fires. Hold right-click to charge. Release to fire. |
| Combine APC | Combine | 5 (driver, gunner, 3 passengers) | Driver moves the vehicle. Gunner fires the top pulse turret and rockets. Driver and gunner see from first person. Press 1-5 to swap seats. |
| Combat helicopter | Both | 2 (pilot, gunner) | Pilot: WASD thrust, jump or duck for altitude, left-click rockets. Gunner: pulse cannon and a TV-guided missile. |

Place vehicle spawn points in the editor. A destroyed vehicle respawns after a delay.

An upright helicopter touchdown on the lower gear area tolerates faster vertical impacts than other hull contacts. Very hard landings, wall impacts, and tilted or inverted crashes can still cause significant damage.

**Ownership:** The team panel of the marker is the vehicle owner. A marker with no team raises a neutral vehicle. A neutral vehicle has a white beam overhead. Any team can enter it. Turrets and gunships ignore it. A team marker raises that team's vehicle. Bots attack enemy vehicles. A vehicle cannot run over and kill players on its driver's team.

The jeep uses `scripts/vehicles/jeep.txt` when it is available and Garry's Mod's `jeep_test.txt` otherwise. The mode prints the selected script at load.

**Entering:** Press E while you stand at the vehicle. E on the jeep seats you as the driver. E on an APC or helicopter body routes to the first free seat in order. A full vehicle sends a chat message.

**Seated:** APC passengers and the helicopter pilot get a third-person orbit camera with free mouse look. The APC driver sees from the cab. The APC gunner sees from the turret with a simple reticle HUD. The helicopter gunner gets a first-person view from the cannon mount. The mode hides the helicopter hull only for that gunner's view. The hull cannot obstruct the sight.

The cannon and camera follow the visible turret traverse. The traverse limit is 40 degrees left or right, 20 degrees up, and 90 degrees down relative to the hull. The main and tail rotors animate as the rotor spools up and down.

Press the number key for a free seat. The APC uses keys 1-5. The helicopter uses keys 1-2. Press E to exit. The server moves you outside the hull. You do not reappear inside the physics mesh.

The helicopter gunner cannon has an APC-style heat gauge. Sustained fire can overheat the cannon and lock it while it vents. The TV missile and pilot weapons remain available. A seat change does not reset the heat.

The helicopter gunner fires a TV-guided missile with right-click. The view switches to the missile camera, and the mouse steers the missile until it hits or runs out of fuel after 12 seconds. The cannon cannot fire while the missile flies. The next missile is ready 8 seconds after the last one ends.

A helicopter that takes no damage for 45 seconds repairs itself slowly while it is not on fire.

The vehicle HUD lists numbered seats as free, occupied, or unavailable. It marks your seat. Directional reticles for armed seats are off by default. Set the client console variable `con_vehicle_crosshair 1` to enable them. Set it to `0` to hide them. The reticles show the aim direction. They do not show the exact impact point of an offset muzzle, spread, or rockets.

A compass above the round timer shows the view heading. Map +X is east. Map +Y is north. The compass is available on foot and in vehicles.

Vehicle markers need solid ground below and a navigation mesh area within reach.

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

## Development

Install Python 3 and the LuaJIT 5.1 shared library. Run:

```bash
python3 tests/run.py
```

The command runs the LuaJIT regression suite and the static guards, including documentation links, terminology, and the build-bump check. The tests use mocked engine APIs. They do not replace a live Garry's Mod listen-server test. GitHub Actions runs the same command on pushes and pull requests.

For repeatable bot measurements, enable the server-side profiler with `con_bot_profile 1` and read the `[Contention][BotPerf]` reports. See [Bot performance profiling](docs/bot-performance.md). Balance values are in `gamemode/sh_config.lua`.
