# Contention Glossary

This glossary defines the terms that the Contention documentation uses. Use these terms consistently. Do not use a synonym for a defined term.

## Game Terms

| Term | Definition |
|---|---|
| Bot | A computer-controlled player. A bot uses a player slot. |
| Capture point | A location that a team can capture. A capture point adds to its team's ticket advantage. Do not use "flag" in new documentation. |
| Capture zone | The radius around a capture point. A team captures the point when its players occupy the zone. |
| Objective | The word in the capture status text. Use "capture point" in prose. |
| Dispersal ring | A set of bot hold positions inside a capture point that the bot team owns. The positions prevent the squad from stacking on the center. |
| Goal | The current destination of a bot. A goal can be a capture point or a hold position. |
| Ticket | A team resource. A normal death costs one ticket. A team loses when its tickets reach zero. |
| Round | One complete conquest game. A round starts after the population check and ends when a team loses, the timer expires, or the teams draw. |
| Player class | One of four standard roles: Assault, Support, Engineer, or Sniper. A player class defines a loadout and a role. |
| Standard class | One of the four permanent player classes. A standard class stays selected between lives. |
| Elite class | A one-life player class that a player selects with Battle Points. Elite classes are team-specific. |
| Battle Points | A per-round currency for elite classes. Battle Points reset at round start. Do not use "BP". |
| Loadout | The weapons and tools that a player class carries. |
| Gadget | A support item that is not a primary weapon. Examples: turret kit, respawn beacon kit, and welding tool. |
| Deploy menu | The F4 menu for standard class, elite class, and spawn point selection. |
| Deploy | The action that respawns a player at a selected spawn point. |
| Redeploy | A deploy request from a living player. A redeploy costs one ticket. |
| Respawn | The return of a dead player to the game. |
| Spawn point | A map entity that defines a player spawn location. |
| Spawn position | The exact location where a player appears. |
| Marker | The visible editor object for a map entity. A marker shows a base sphere and a team-colored beam. |
| Vehicle spawn point | A map entity that defines a vehicle spawn location. |
| Vehicle body | The visible physical vehicle entity. An APC body is an engine entity. The APC registry entity is a separate stub. |
| Vehicle seat | A seat entity that holds one player. A seat can be the vehicle body, an engine seat, or a pod. |
| Squad | A group of up to five players on one team. Each team has eight squads. |
| Ticket bleed | The ticket loss that a team receives when the other team holds more capture points. |
| Hit marker | A visual confirmation of damage that the server registers. |
| Kill cam | A death camera that shows the player who killed you. The camera is active while you are dead. |
| Kill feed | A short list of recent player deaths and player-attributed NPC kills. |
| Score | The points that a player earns during a session. |
| Session score | The score that persists between rounds and team changes until the player disconnects. |
| Beacon | A respawn beacon. A beacon gives a temporary team spawn point. |
| Turret | A deployable automatic weapon. |
| Gunship | A Combine aircraft that a player can call. |
| Headcrab | A hostile alien creature. A headcrab shell can deploy a headcrab swarm. |
| Headcrab swarm | A group of headcrabs from one shell. Use the full term. Do not use "swarm" alone. |
| Antlion | A hostile alien insect. The Resistance support class can summon a group of antlions. |
| Antlion group | The antlions from one antlion pheromone item. Use the full term. Do not use "swarm" alone. |
| Jeep | The Resistance vehicle with a Tau Cannon. The engine class is `prop_vehicle_jeep`. |
| APC | Armored personnel carrier. The Combine vehicle. |
| Helicopter | The two-seat combat helicopter. Do not use "heli". |
| Tau Cannon | The energy weapon on the jeep. |
| AR2 | The Combine assault rifle. |
| RPG | Rocket-propelled grenade launcher. |
| Combine | One of the two teams. |
| Resistance | One of the two teams. |

## Technical Terms

| Term | Definition |
|---|---|
| HUD | Heads-up display. The on-screen information layer. |
| NPC | Non-player character. An engine-controlled character. |
| SENT | Scripted entity. A Lua entity class. |
| SWEP | Scripted weapon. A Lua weapon class. |
| Navigation mesh | The engine data that describes walkable areas. The code uses the short form "navmesh". |
| Server update | One execution of the server think loop. The code uses "tick". |
| Free camera | The detached editor camera. Do not use "flycam". |
| Editor | The in-game map editor. |
| Network string | A named message that the client and server exchange. |
| Networked variable | A value that the server replicates to clients. The networked variables in this project use the `con_` prefix. |
| Protocol version | A number that identifies the network format. A client and server must use the same version. |
| Legacy alias | A second name that keeps old data or code compatible. |
| Guard | A static check script in `tools/guards/`. |
| Mock | A test substitute for a part of the game engine. |
| STE | Simplified Technical English, ASD-STE100. |

## Naming Rules

1. Use one term for one concept.
2. Use the full term in new code and new documentation.
3. Do not add abbreviations.
4. Keep engine API names and asset paths.
5. Keep old data keys only in one compatibility table.
6. Do not rename a network string without a protocol version.
7. Do not rename a class without a legacy alias.

## Terms to Avoid

| Avoid | Use |
|---|---|
| flag | capture point |
| heli | helicopter |
| veh | vehicle |
| ammo | ammunition |
| medkit | medical kit |
| stim | stimulant |
| slam | collision damage |
| swarm | headcrab swarm |
| quirk | known issue |
| receipt | evidence or source |
| book | registry |
| sweep | cleanup or scan |
| funnel | filter |
| gate | condition or check |
| flycam | free camera |
| jalopy | jeep (legacy alias only) |
| buggy | jeep (except `models/buggy.mdl`) |
| cap | capture point or limit |
| def | definition |
| gen | generation |
| st | state |
| util | utility (except the engine `util` library) |
| config | configuration |
| prim | primary |
