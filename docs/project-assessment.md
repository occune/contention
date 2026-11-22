# Contention Project Assessment

**Date:** 22 November 2026

**Build:** 156

**Repository:** `/home/zoothorns/Projects/contention`

**Scope:** Naming compliance, ASD-STE100 compliance, correctness, tests, and continuous integration.

## Summary

- The project is functional. All 24 tests pass.
- This review fixed four defects and added two regression tests. The feature work added five more test files.
- Four low-risk issue-register features are implemented: the Resistance antlion summon, the kill cam, Battle Points and elite classes, and bot vehicle use.
- The project has systematic naming and ASD-STE100 violations.
- The highest-risk changes are entity class names and network strings.
- The recommended order is documentation, comments, local identifiers, file names, class names, and network protocol.

## 1. Purpose

This report gives the results of a project review. The review has three parts:

1. A naming compliance audit.
2. An ASD-STE100 audit of the documentation and the comments.
3. A correctness and test audit.

The report also gives a staged remediation plan.

## 2. Definitions

| Term | Meaning |
|---|---|
| Capture point | A location that a team can capture. The current code also uses the word "flag" for this object. |
| Bot | A computer-controlled player. |
| HUD | Heads-up display. |
| NPC | Non-player character. |
| SENT | Scripted entity. |
| SWEP | Scripted weapon. |
| APC | Armored personnel carrier. |
| AR2 | Combine assault rifle. |
| RPG | Rocket-propelled grenade launcher. |
| Tau Cannon | An energy weapon from Half-Life 2. |
| STE | Simplified Technical English, ASD-STE100. |
| Round | One conquest game from start to end. |
| Ticket | A team resource. Each death costs one ticket. |
| Identifier | A file name, function name, variable name, class name, network string, or networked variable name. |
| Guard | A static check script in `tools/guards/`. |
| Mock | A test substitute for a part of the game engine. |

## 3. Scope and Method

The review covered these areas:

- 51 Lua files in `gamemode/`, with 12,769 lines.
- 17 test files in `tests/`, with 810 lines before this review.
- 2,767 comment-only lines in `gamemode/`.
- The feature work added five Lua modules and five test files. The current tree has 56 Lua modules and 24 tests.
- The documentation in `README.md` and `docs/`.
- The continuous integration workflow in `.github/workflows/`.
- The static checks in `tools/guards/`.

The review used these methods:

1. Read all modules, entities, weapons, tests, guards, and documents.
2. Extract file names, identifiers, network strings, and comments.
3. Compare each term with the naming rule.
4. Run the regression suite.
5. Run the three static checks.

The review did not run a live Garry's Mod server. Static analysis and mocks cannot replace a live test. Section 8.3 lists the items that need a live test.

`docs/quirks.txt` has uncommitted user changes. The review did not change this file.

## 4. Project Overview

Contention is a Garry's Mod gamemode. It implements a Battlefield-style conquest mode. Two teams fight: Combine and Resistance. The mode has four player classes per team, vehicles, abilities, bots, and an in-game map editor.

### 4.1 Architecture

| Area | Files | Function |
|---|---|---|
| Setup | `gamemode/init.lua`, `gamemode/shared.lua` | Load order and shared setup. |
| Shared | `gamemode/sh_*.lua` | Code that the server and the client use. |
| Server | `gamemode/sv_*.lua` | Round flow, capture, spawn, bots, vehicles, voice, and editor authority. |
| Client | `gamemode/cl_*.lua` | HUD, deploy menu, team selection, capture visuals, squads, and editor input. |
| Entities | `gamemode/entities/` | Capture points, spawn points, beacons, vehicles, and vehicle spawn markers. |
| Weapons | `gamemode/weapons/` | Scripted weapons and support items. |
| Tests | `tests/` | LuaJIT regression tests with engine mocks. |
| Guards | `tools/guards/` | Syntax, block balance, and dead-local checks. |
| Documents | `README.md`, `docs/` | User guide, bot assessment, performance notes, benchmark procedure, and known issues. |

### 4.2 Strengths

- The code has a clear separation between server, client, and shared modules.
- The tests call the real functions. They do not test copies.
- The static checks catch syntax defects and unused file-scope locals.
- The comments record design decisions and test evidence.
- The code uses consistent prefixes: `CON.`, `con_`, and `contention_`.
- The build number and the test suite give a clear starting point.

### 4.3 Weaknesses

- Informal vocabulary is common in names, comments, and documents.
- Several abbreviations have more than one meaning.
- The documentation has long sentences and some passive voice.
- The client and the server duplicate some protocol constants.
- Some defects have no regression test.
- The static checks do not run in continuous integration.

## 5. Naming Rule

The rule has three parts:

1. Every file, script, directory, function, variable, class, commit, and branch name must use precise professional vocabulary.
2. Do not use slang, casual shorthand, cute names, or chat-culture terms.
3. Use the word that a 1972 IBM engineer would write in a specification.

### 5.1 Assessment Method

The review marked each finding in one of three groups:

- **Violation:** The term is informal, ambiguous, or a casual abbreviation.
- **Ambiguous:** The term has more than one meaning in the project.
- **Accepted:** The term is an established game or engine term.

### 5.2 Preserved Terms

The review preserved these terms:

- Game terms: Combine, Resistance, APC, RPG, AR2, Tau Cannon, Headcrab, Gunship, HUD, NPC, SENT, SWEP, bot, jeep.
- Engine names: `prop_vehicle_jeep`, `models/buggy.mdl`, `util`, `net`, `hook`, `timer`.
- Asset paths and console variables that the engine defines.

The rule does not apply to engine APIs or asset paths. It applies to project names.

### 5.3 Result Summary

The project has a consistent prefix system. This system is a good base for a rename.

The project also has many informal shortenings. The most frequent are:

- `veh` for vehicle.
- `st` for state.
- `heli` for helicopter.
- `ammo` for ammunition.
- `medkit` for medical kit.
- `stim` for stimulant.
- `swarm` for headcrab swarm.
- `slam` for collision damage.
- `quirk` for known issue.
- `receipt` for evidence.
- `book` for registry.
- `sweep` for cleanup.
- `funnel` for filter.
- `gate` for condition.
- `flycam` for free camera.

The defects are systematic. A staged rename is safer than a mass rename.

## 6. Naming Findings

### 6.1 File Names

| Current name | Proposed name | Reason | Risk |
|---|---|---|---|
| `cl_flags.lua` | `cl_capture_points.lua` | "Flags" is ambiguous. Use the domain term. | Low. Update the load order and the references. |
| `cl_teamselect.lua` | `cl_team_selection.lua` | "Select" is a verb. The module is a selection screen. | Low. |
| `sh_config.lua` | `sh_configuration.lua` | "Config" is shorthand. | Medium. The table name also changes. |
| `sh_util.lua` | `sh_utilities.lua` | "Util" is shorthand. | Low. Do not rename the engine `util` library. |
| `sv_voice.lua` | `sv_contextual_voice.lua` | "Voice" is broad. The module controls contextual dialogue. | Low. |
| `sv_swarm.lua` | `sv_headcrab_swarm.lua` | "Swarm" alone is not precise. | Low. |
| `sv_vehicles_slam.lua` | `sv_vehicle_collision_damage.lua` | "Slam" is slang. | Low. |
| `sv_vehicles_tau_mount.lua` | `sv_vehicle_tau_cannon.lua` | "Mount" is ambiguous. The module controls the Tau Cannon. | Low. |
| `entities/contention_veh_apc.lua` | `entities/contention_vehicle_apc.lua` | "Veh" is shorthand. | High. The class name is in saved maps and network data. |
| `entities/contention_veh_heli.lua` | `entities/contention_vehicle_helicopter.lua` | "Veh" and "heli" are shorthand. | High. Same reason. |
| `weapons/contention_ammo_crate.lua` | `weapons/contention_ammunition_crate.lua` | "Ammo" is shorthand. | High. The class name is in loadouts and maps. |
| `weapons/contention_ammo_kit.lua` | `weapons/contention_ammunition_kit.lua` | "Ammo" is shorthand. | High. |
| `weapons/contention_medkit.lua` | `weapons/contention_medical_kit.lua` | "Medkit" is a casual compound. | High. |
| `weapons/contention_smg.lua` | `weapons/contention_submachine_gun.lua` | "SMG" is an abbreviation. | High. |
| `weapons/contention_stim.lua` | `weapons/contention_stimulant.lua` | "Stim" is shorthand. | High. |
| `weapons/contention_welder.lua` | `weapons/contention_welding_tool.lua` | "Welder" names a person, not the tool. | High. |
| `weapons/contention_sniper.lua` | `weapons/contention_sniper_rifle.lua` | "Sniper" names a person, not the weapon. | High. |
| `tests/test_heli_*.lua` | `tests/test_helicopter_*.lua` | "Heli" is shorthand. | Low. |
| `tools/guards/deadscan.py` | `tools/guards/dead_code_scan.py` | "Deadscan" is a cute compound. | Low. |

The review accepts these names:

- `sv_bots.lua`: "Bot" is an established term.
- `contention_ar2.lua`: AR2 is an established game term.
- `contention_rpg.lua`: RPG is an established military term.
- `contention_headcrab_shell.lua`: Headcrab shell is the established entity name.
- `contention_gunship_smoke.lua`: Gunship is an established game term.
- `contention_beacon_kit.lua` and `contention_turret_kit.lua`: "Kit" is precise.
- `cl_hud.lua`: HUD is an established abbreviation. Define it in the glossary.
- `sv_air_support.lua`, `sv_spawn.lua`, `sv_score.lua`, and `sv_squads.lua`: These are precise domain terms.

**WARNING:** A file rename that changes a class name can break saved maps and saved loadouts. Do not rename these files in one step. Use the compatibility plan in section 10.

### 6.2 Entity and Weapon Class Names

| Current class | Proposed class | Note |
|---|---|---|
| `contention_veh_apc` | `contention_vehicle_apc` | Keep a legacy alias. |
| `contention_veh_heli` | `contention_vehicle_helicopter` | Keep a legacy alias. |
| `contention_ammo_crate` | `contention_ammunition_crate` | Keep a legacy alias. |
| `contention_ammo_kit` | `contention_ammunition_kit` | Keep a legacy alias. |
| `contention_medkit` | `contention_medical_kit` | Keep a legacy alias. |
| `contention_smg` | `contention_submachine_gun` | Keep a legacy alias. |
| `contention_stim` | `contention_stimulant` | Keep a legacy alias. |
| `contention_welder` | `contention_welding_tool` | Keep a legacy alias. |
| `contention_sniper` | `contention_sniper_rifle` | Keep a legacy alias. |
| `contention_ar2` | No change | AR2 is an established game term. |
| `contention_rpg` | No change | RPG is an established military term. |
| `contention_headcrab_shell` | No change | Established entity name. |
| `contention_gunship_smoke` | No change | Established game term. |
| `contention_beacon_kit` | No change | "Kit" is precise. |
| `contention_turret_kit` | No change | "Kit" is precise. |

**Compatibility rule:** Garry's Mod saves entity class names in map data and in duplication data. Weapon class names appear in loadout tables, console commands, and saved data. Add a legacy alias table. Register the old class as a hidden alias for one release. Remove the alias after the migration.

### 6.3 Network Strings

| Current string | Proposed string | Direction | Risk |
|---|---|---|---|
| `con_prim` | `con_primary` | Client to server | Medium. Update both sides. |
| `con_spawn_sel` | `con_spawn_selection` | Client to server | Medium. |
| `con_spawnlist` | `con_spawn_list` | Both | Medium. |
| `con_caphud` | `con_capture_hud` | Server to client | Medium. |
| `con_fx_beam` | `con_beam_effect` | Server to client | Medium. |
| `contention_setvehaim` | `contention_set_vehicle_aim` | Client to server | Medium. |
| `con_editor_perm` | `con_editor_permission` | Both | Medium. |
| `con_editor_perm_res` | `con_editor_permission_result` | Both | Medium. |
| `con_editor` | No change | Both | None. "Editor" is precise. |
| `con_markers` | No change | Server to client | None. "Markers" is precise. |
| `con_squad` | No change | Both | None. |
| `con_team` | No change | Client to server | None. |

**Protocol rule:** Add `CON.PROTOCOL_VERSION`. Send the version when a client joins. Refuse a mismatch. Rename a network string only with a version increment. Keep a compatibility reader for one release.

### 6.4 Networked Variables

| Current name | Proposed name | Note |
|---|---|---|
| `con_prim` | `con_primary` | Primary ability selection. |
| `con_vehtype` | `con_vehicle_type` | Vehicle definition key. |
| `con_vhp` | `con_vehicle_health` | Current vehicle health. |
| `con_vhpmax` | `con_vehicle_health_max` | Maximum vehicle health. |
| `con_seatnum` | `con_seat_number` | Seat index. |
| `CombineVehicleParent` | `con_vehicle_parent` | Parent hull for a seat. |
| `con_capturespeed` | `con_capture_speed` | Capture rate. |
| `con_decayscale` | `con_decay_rate` | Progress decay rate. |
| `con_heli_aimvalid` | `con_helicopter_aim_valid` | Aim validity flag. |
| `con_heli_gunaim` | `con_helicopter_gun_aim` | Gun aim angle. |
| `con_heli_gunoccupied` | `con_helicopter_gun_occupied` | Gun seat occupancy. |
| `con_stim` | `con_stimulant` | Active stimulant state. |
| `con_stimends` | `con_stimulant_end` | Stimulant end time. |
| `con_stimready` | `con_stimulant_ready` | Stimulant cooldown state. |
| `con_med` | `con_medical_kit` | Medical kit state. |
| `con_tau` | `con_tau_cannon` | Tau Cannon state. |
| `con_taucharge` | `con_tau_charge` | Tau Cannon charge. |
| `con_veheat` | `con_vehicle_heat` | Vehicle weapon heat. |
| `con_veheatlocked` | `con_vehicle_heat_locked` | Overheat lock state. |
| `con_weld*` | `con_welding_*` | Welding tool state. |
| `con_cap*` | `con_capture_*` | Capture state. |
| `con_spawnedat` | `con_spawned_at` | Spawn time. |
| `con_diedat` | `con_died_at` | Death time. |
| `con_editor_flycam` | `con_editor_free_camera` | Editor camera state. |
| `con_editor_perm` | `con_editor_permission` | Editor permission state. |
| `con_board` | `con_boarding` | Boarding state. |
| `con_gunaim` | `con_gun_aim` | Gun aim angle. |
| `con_gunoccupied` | `con_gun_occupied` | Gun seat occupancy. |

The review accepts these names:

- `con_owner`, `con_name`, `con_radius`, `con_progress`, `con_contested`, `con_capturing`.
- `con_team`, `con_role`, `con_class`, `con_score`, `con_kills`, `con_deaths`, `con_tickets`.
- `con_cooldown`, `con_uses`, `con_notify`, `con_editing`, `con_deploy_refresh`.
- `con_squad_*` and `con_bot_profile*`.

### 6.5 Functions and Tables

| Current name | Proposed name | Reason |
|---|---|---|
| `CON.ResetFlags` | `CON.ResetCapturePoints` | "Flags" is ambiguous. |
| `CON.CountFlags` | `CON.CountOwnedCapturePoints` | "Flags" is ambiguous. |
| `CON.CleanupDynamic` | `CON.RemoveRoundObjects` | "Dynamic" is vague. |
| `CON.BotsTakePending` | `CON.AssignPendingBot` | Use a verb and a clear object. |
| `CON.Bots.NavPath` | `CON.Bots.FindNavigationPath` | "Nav" is shorthand. |
| `CON.Bots.BuildLadders` | `CON.Bots.BuildLadderLinks` | The function builds graph links, not ladders. |
| `CON.Vehicles.GetDef` | `CON.Vehicles.GetDefinition` | "Def" is shorthand. |
| `CON.Vehicles.IsLive` | `CON.Vehicles.IsRegistered` | "Live" is ambiguous. |
| `CON.Vehicles.Defs` | `CON.Vehicles.Definitions` | "Defs" is shorthand. |
| `CON.Vehicles.Live` | `CON.Vehicles.Registry` | "Live" is ambiguous. |
| `CON.Vehicles.Tau` | `CON.Vehicles.TauCannonState` | "Tau" alone is not precise. |
| `CON.Config` | `CON.Configuration` | "Config" is shorthand. |
| `CON.GetConfig` | `CON.GetConfigurationValue` | "Config" is shorthand. |
| `CON.FlagNames` | `CON.CapturePointNames` | "Flags" is ambiguous. |
| `CON.DeployListBuild` | `CON.BuildDeployList` | Use a verb first. |
| `CON.Swarm` | `CON.HeadcrabSwarm` | "Swarm" alone is not precise. |
| `CON.Voice` | `CON.ContextualVoice` | "Voice" is broad. |
| `CON.Voice.Try` | `CON.ContextualVoice.Try` | Same reason. |

The review accepts these names:

- `CON.Editor`, `CON.Round`, `CON.Tickets`, `CON.Register`.
- `CON.GetCapturePoints`, `CON.IsCombatTeam`, `CON.TeamName`, `CON.Clamp01`.
- `CON.ChatAll`, `CON.EndRound`, `CON.TeamsReadyForRound`.
- `CON.SendSpawnList`, `CON.GetSpawnablesForPlayer`.

### 6.6 Local Identifiers and Comment Terms

| Current term | Proposed term | Context | Approximate count |
|---|---|---|---|
| `st` | `state` | Vehicle and bot state tables. | 134 |
| `veh` | `vehicle` | Vehicle loops and parameters. | 143 |
| `def` | `definition` | Vehicle definitions. | 23 |
| `gen` | `generation` | Bot synchronization counter. | 2 |
| `cap` | `capturePoint` or `limit` | Context-dependent. | 3 code, 12 comments |
| `prim` | `primary` | Primary ability selection. | In `con_prim` |
| `cfg` | `configuration` | Local configuration alias. | Several |
| `heli` | `helicopter` | Vehicle, hooks, and comments. | 8 code, 38 comments |
| `ammo` | `ammunition` | Items and comments. | 6 code, 12 comments |
| `medkit` | `medicalKit` | Weapon and comments. | 8 code, 7 comments |
| `stim` | `stimulant` | Weapon and comments. | 5 code, 10 comments |
| `slam` | `collisionDamage` | Vehicle impact module. | 1 code, 2 comments |
| `swarm` | `headcrabSwarm` | Headcrab module. | 4 code, 6 comments |
| `receipt` | `evidence` or `sourceReference` | Comments. | 21 comments |
| `book` | `registry` | Seat occupancy. | 22 comments |
| `sweep` | `cleanup` or `scan` | Comments. | 19 comments |
| `funnel` | `filter` | Comments. | 20 comments |
| `gate` | `condition` or `check` | Comments. | 59 comments |
| `flycam` | `freeCamera` | Editor camera. | 1 code, 13 comments |
| `quirk` | `knownIssue` or `defect` | Comments and documents. | 33 comments, 8 documents |
| `jalopy` | `jeep` | Legacy alias only. | 2 code, 6 comments |
| `buggy` | `jeep` | Prose only. Keep `models/buggy.mdl`. | 1 code, 6 comments |

The counts are approximate. They come from a token scan. Inline comments and strings can affect the count.

Rename rules:

1. Use one term for one concept.
2. Use the full word in new code.
3. Do not add new abbreviations.
4. Keep engine API names and asset paths.
5. Keep old data keys only in one compatibility table.
6. Do not rename a network string without a protocol version.
7. Do not rename a class without a legacy alias.

### 6.7 Commits and Branches

Good examples:

- `1f316a3 Run LuaJIT regression suite in GitHub Actions`
- `90f40fa Refactor capture presence scan to per-tick snapshot`
- `e9d78ae Add squad membership regression tests`
- `71c7a3c Add server-authoritative NATO squad system`

Violations:

| Item | Problem | Proposed text |
|---|---|---|
| Branch `feature/bf4-squads` | "bf4" is an abbreviation and a game title. | `feature/battlefield-4-squads` or `feature/squad-system` |
| Branch `refactor/sweep-2026-11` | "Sweep" is informal. | `refactor/cleanup-2026-11` or `refactor/naming-2026-11` |
| Commit `d6f4796 Polish squad roster ordering and labels` | "Polish" is informal. | Improve squad roster ordering and labels |
| Commit `1cc08c4 Bump build for squad system` | "Bump" is informal. | Increment build number for squad system |
| Commit `b31607d Load squad module on server and ship client UI` | "Ship" is informal. | Load squad module on server and client |
| Commit `5923219 Harden squad membership across team changes` | "Harden" is a metaphor. | Validate squad membership across team changes |
| Commit `623a7bf feat(voice): enemy-frag sighting now attributes through the throw-pose pass` | "Frag" is slang. | feat(voice): attribute enemy grenade sighting |
| Commit `5b816aa fix(voice): guaranteed thrower callout - the roll confused the floor` | "The roll confused the floor" is a metaphor. | fix(voice): correct thrower callout selection |
| Commit `fc95acb chore: build 152` | Terse. | chore: increment build number to 152 |

Policy:

- Do not rewrite published history. Apply the rule to new commits.
- Use the imperative mood.
- Use the conventional commit prefix.
- Name the changed behavior, not the effort.
- Avoid "polish", "tighten", "harden", "ship", "bump", "sweep", "frag", and similar terms.

## 7. ASD-STE100 Findings

### 7.1 Baseline Metrics (Before Phase 1)

| Document | Sentences | Words | Sentences over 25 words | Longest passage | Contractions |
|---|---:|---:|---:|---:|---:|
| `README.md` | 111 | 2,279 | 24 | 192 | 1 (`you've`) |
| `docs/bot-ai-assessment.md` | 20 | 367 | 3 | 39 | 0 |
| `docs/bot-performance.md` | 37 | 547 | 4 | 36 | 0 |
| `docs/gm-bigcity-30-bot-benchmark.md` | 129 | 1,828 | 9 | 61 | 0 |
| `docs/quirks.txt` | 34 | 920 | 20 | 61 | 0 |

The counts exclude code blocks and tables. A list without terminal punctuation can count as one long passage. The counts show the trend. They are not an exact grammar analysis.

Phase 1 result:

| Document | Sentences | Words | Sentences over 25 words | Contractions |
|---|---:|---:|---:|---:|
| `README.md` | 311 | 2,888 | 0 | 0 |
| `docs/glossary.md` | 10 | 78 | 0 | 0 |
| `docs/bot-ai-assessment.md` | 40 | 417 | 0 | 0 |
| `docs/bot-performance.md` | 61 | 648 | 0 | 0 |
| `docs/gm-bigcity-30-bot-benchmark.md` | 200 | 1,914 | 0 | 0 |

The rewritten documents have no contraction and no sentence over 25 words. The counts use a paragraph-based sentence split. They exclude code blocks, tables, and headings. The counts show the trend. They are not an exact grammar analysis. The table is the Phase 1 snapshot. The feature work later added sections to `README.md` and `docs/bot-ai-assessment.md`. It also updated the status lines for items 19, 26, 28, and 29. The current documents still meet the contraction and sentence limits. `docs/quirks.txt` is not part of the Phase 1 rewrite.

STE targets for this project:

- Maximum 20 words per sentence in a procedure.
- Maximum 25 words per sentence in descriptive text.
- One instruction per sentence.
- Active voice.
- No contractions.
- One term for one concept.

### 7.2 Main Findings

**Finding 1: Long sentences.**

- `README.md` has 24 sentences over 25 words.
- The benchmark document has 9.
- The issue register has 20.
- Long sentences combine several instructions or conditions.

**Finding 2: Passive voice.**

Examples include "is driven", "are rendered", "is retained", and "was produced". Passive voice is acceptable when the actor is unknown. Use active voice when the actor is known.

**Finding 3: Metaphors and casual terms.**

The documents use "polish", "tighten", "harden", "ship", "bump", "sweep", "funnel", "gate", "book", "receipt", "quirk", and "flycam". These terms are not precise. They also make translation difficult.

**Finding 4: Inconsistent terms.**

The documents use these pairs for the same concept:

- "flag" and "capture point".
- "heli" and "helicopter".
- "medkit" and "medical kit".
- "ammo" and "ammunition".
- "side" and "team".
- "match" and "round".
- "class" and "kit".

**Finding 5: Instructions in prose.**

Some procedures are paragraphs. A reader can miss a step. Use numbered steps for procedures.

**Finding 6: Missing warnings.**

- The editor despawns the player body. This is a significant effect. Add a warning.
- `con_restart` bypasses the minimum team rule. Add a warning.
- Vehicle seat changes can move the player. Add a note.

**Finding 7: Notes and warnings are not labeled.**

Use "NOTE:" for information. Use "WARNING:" for risk of injury, data loss, or game breakage.

### 7.3 Rewrite Examples

**Example 1: Bot movement.**

Before:

> climb legs hop at the ledge face; an edge that fails to mount 3 times is bypassed for 20 seconds and the route reroutes around it

After:

> A bot hops at the ledge face when it climbs. If the bot fails to mount the ledge three times, the bot bypasses the ledge for 20 seconds. The bot then finds a new route.

**Example 2: Out-of-world limit.**

Before:

> The out-of-world line (marker placement refusals and the vehicle scrap sweep) is derived from the lowest navmesh area rather than a fixed z: gm_bigcity's whole playfield sits near z -11100, so absolute thresholds like "below -6000" wrongly scrapping legitimate street vehicles is exactly how "vehicles exploding seconds after spawn" started.

After:

> The out-of-world limit comes from the lowest navigation mesh area. It does not use a fixed Z value. The gm_bigcity playfield is near Z -11100. A fixed limit of -6000 therefore removed valid street vehicles. This defect caused vehicles to explode soon after spawn.

**Example 3: Listen server.**

Before:

> Bots consume player slots, so they need a listen server — in the GMod menu use Start New Game and pick a player count above 1 (offline LAN play).

After:

> Bots use player slots. You must start a listen server. In the Garry's Mod menu, select Start New Game. Select a player count greater than 1.

**Example 4: Benchmark result.**

Before:

> A healthy result requires both performance and function: 30 active bots with 15 per side, stable server tick delivery, acceptable server/client FPS for the test hardware, bots traversing the map and taking objectives, and no sustained error output.

After:

> A healthy result has two parts: performance and function. The server must have 30 active bots, with 15 bots per team. The server update rate must be stable. The server and client frame rate must be acceptable for the test hardware. The bots must move across the map and capture points. The console must not show continuous errors.

**Example 5: Known issue 13.**

Before:

> Quirk 13, take three. 06310f7 pinned the points into every player's PVS through Entity:AddOriginToPVS and this build does NOT ship that method...

After:

> Known issue 13. Commit `06310f7` used `Entity:AddOriginToPVS` to add the capture points to each player's view. This build does not have that method. The call failed on each frame.

## 8. Correctness Findings

### 8.1 Fixed in This Review

**C-1: Draw message. Severity: High. Status: Fixed.**

- Before: `CON.EndRound(0)` called `CON.TeamName(0)` and printed "Neutral has won the round!".
- Impact: A draw gave a false winner message.
- Fix: Print "The round ended in a draw." when the winner is 0.
- Test: `tests/test_round_end.lua`.

**C-2: Minimum team formula. Severity: High. Status: Fixed.**

- Before: `math.max(2, ...)` required two players per team on small servers.
- Impact: A 2-slot or 3-slot server could not start a round.
- Fix: `math.max(1, ...)`.
- Test: `tests/test_round_end.lua` covers 2-slot, 3-slot, and 22-slot servers.

**C-3: Spawn-list count. Severity: High. Status: Fixed.**

- Before: `net.WriteUInt(#entries, 5)` limited the list to 31 entries.
- Impact: Entry 32 and later were lost or caused a protocol error.
- Fix: Use 8 bits on the server and the client. The limit is now 255.
- Test: `tests/test_spawn_list.lua` sends 40 entries.

**C-4: Shadowed variable. Severity: Medium. Status: Fixed.**

- Before: `processCapture(cp, present)` declared a local `present` with a different meaning.
- Impact: The code was hard to read and easy to break.
- Fix: Rename the parameter to `presence` and the local to `capturingTeam`.
- Test: The existing capture tests pass.

### 8.2 Open Findings

**C-5: Ladder index can stay disabled. Severity: High. Status: Open.**

- `CON.Bots.BuildLadders` sets `LADDER = {}` before it checks `navmesh.IsLoaded()`.
- If the first call occurs before the navigation mesh loads, `LADDER` is not nil. Later calls do not rebuild it.
- `LADDER_FAILED` is never reset.
- Impact: Bots cannot use ladder links for the rest of the session.
- Recommendation:
  1. Set `LADDER = nil` when the navigation mesh is not loaded.
  2. Reset `LADDER_FAILED = false` at the start of the function.
  3. Rebuild the links on `OnNavMeshLoad`.
  4. Add a test with a mock navigation mesh.

**C-6: Unused `BotAllowed` configuration. Severity: Medium. Status: Open.**

- `sh_config.lua` defines `BotAllowed = true`.
- No code reads this value.
- Impact: An administrator can change a setting that has no effect.
- Recommendation: Remove the setting, or enforce it in the bot spawner and the `con_bots` command.

**C-7: Legacy `jalopy` alias is spread across modules. Severity: Medium. Status: Open.**

- `sv_vehicles.lua` adds `DEF_LOOKUP.jalopy = DEF_LOOKUP.jeep`.
- `cl_hud.lua` maps `jalopy` to `jeep`.
- Impact: The informal name appears in new code paths. A future rename can miss one path.
- Recommendation:
  1. Put old keys in one table: `CON.Vehicles.LegacyKeys`.
  2. Normalize the key on the server before the network send.
  3. Remove the client special case.
  4. Do not use "jalopy" in new code or documentation.

**C-8: The client and server duplicate the editor operation numbers. Severity: High. Status: Open.**

- The server defines `OP` with numbers 1 to 14.
- The client sends hard-coded numbers such as `12`, `13`, and `14`.
- Impact: A change to `OP` can silently call the wrong operation.
- Recommendation:
  1. Move the operation table to a shared module.
  2. Use string names or a protocol version.
  3. Replace hard-coded client numbers with the shared table.
  4. Rename `OP` to `EditorOperation`.

**C-9: No protocol version. Severity: Medium. Status: Open.**

- Network strings and networked variables have no version.
- The spawn-list count field changed from 5 bits to 8 bits. This change alters the `con_spawnlist` format.
- Build 156 identifies the build, but it does not refuse a mixed build.
- Impact: A client and a server from different builds can connect and fail in unexpected ways.
- Recommendation:
  1. Add `CON.PROTOCOL_VERSION`.
  2. Check it when a client joins.
  3. Refuse a mismatch with a clear message.

**C-10: Draw and small-server paths had no tests. Severity: Medium. Status: Fixed by this review.**

- The review added `tests/test_round_end.lua` and `tests/test_spawn_list.lua`.
- The ladder and protocol paths still have no tests.

**C-11: Guard coverage. Severity: Low. Status: Open.**

- Continuous integration runs the Lua tests but not the three guards.
- `lua_check.py` uses `luac` when it is available. Continuous integration does not install `luac`, so the fallback scan runs.
- `deadscan.py` exempts `sv_vehicles.lua`.
- Recommendation:
  1. Add the guards to continuous integration.
  2. Install `luac` or a Lua parser.
  3. Remove the `sv_vehicles.lua` exemption after review.

**C-12: Issue register is informal. Severity: Low. Status: Open.**

- `docs/quirks.txt` uses "quirk" and has long, informal entries.
- The file has uncommitted user changes. Do not overwrite it.
- Recommendation: Convert it to `docs/known-issues.md` with a table: ID, status, severity, description, evidence, and fix. Ask the user before the migration.

### 8.3 Items That Need a Live Server Test

1. A vehicle class rename with saved map compatibility.
2. A network string rename with mixed-build clients.
3. A ladder rebuild after a late navigation mesh load.
4. An editor operation mismatch.
5. A spawn list with more than 31 entries.
6. The draw message in the HUD and the end-round hook.
7. Battle Point awards and elite class selection.
8. Bot vehicle boarding, driving, gunnery, and exit.

## 9. Test and CI Gaps

### 9.1 Current Coverage

The suite has 24 tests. All tests pass. The tests cover:

- Antlion support and the antlion pheromone weapon.
- Battle Points, elite selection, and the one-life cost.
- Bot behavior.
- Bot vehicle boarding, driving, gunnery, and exit.
- Capture letters.
- Client feedback.
- Combat.
- Conquest.
- Helicopter animation, camera, heat, and impact.
- Kill cam.
- Module registration.
- Round start.
- Round end and minimum team population.
- Score.
- Client score.
- Spawn.
- Spawn list.
- Squads.
- Vehicle seats.
- Weapon reload.

The three guards pass:

- `lua_check.py`
- `lua_balance.py`
- `deadscan.py`

### 9.2 Gaps

1. No live Garry's Mod server test. Mocks cannot test engine behavior, physics, navigation meshes, or network timing. The Battle Points and bot vehicle features need a live server test.
2. No test for the ladder rebuild path.
3. No test for a protocol version mismatch.
4. No test for `BotAllowed`.
5. No test for the editor operation table.
6. No test for class-name compatibility with saved maps.
7. Continuous integration does not run the guards.
8. Continuous integration does not install `luac`.
9. `deadscan.py` skips `sv_vehicles.lua`.
10. No performance threshold in continuous integration.

### 9.3 Recommendations

1. Add a smoke test on a listen server. Use a fixed map and a fixed bot count.
2. Add a protocol version test.
3. Add a test for the ladder rebuild.
4. Add the guards to continuous integration.
5. Add a naming static check. It can scan for a blocklist of terms.
6. Add an STE static check. It can test sentence length and contractions.
7. Add a benchmark threshold for the server update rate and bot path success.

## 10. Remediation Plan

### Phase 0: Correctness and Tests

Status: Done in this review.

- Fix the draw message.
- Fix the minimum team formula.
- Fix the spawn-list count.
- Remove the shadowed variable.
- Add two regression tests.
- Run all tests and guards.

Acceptance: All tests pass. The guards pass. No behavior change occurs outside the fixes.

### Phase 1: Documentation

Risk: Low.

Status: Partially done. The glossary, README, and three assessment documents are rewritten. The issue-register conversion waits for user approval.

- Create `docs/glossary.md`.
- Rewrite `README.md` in ASD-STE100.
- Rewrite `docs/bot-ai-assessment.md`, `docs/bot-performance.md`, and `docs/gm-bigcity-30-bot-benchmark.md`.
- Convert `docs/quirks.txt` to `docs/known-issues.md` after user approval.
- Add "NOTE:" and "WARNING:" labels.

Acceptance: No contractions. No sentence over 25 words. One term for one concept. The main procedures use numbered steps or tables.

### Phase 2: Comments

Risk: Low.

Status: Not started. The comment rewrite waits for Phase 1 acceptance.

- Rewrite the comments in the modules with the most violations:
  - `sv_bots.lua`
  - `sv_vehicles.lua`
  - `sv_vehicles_slam.lua`
  - `sv_vehicles_tau_mount.lua`
  - `sv_swarm.lua`
  - `sv_voice.lua`
  - `sv_conquest.lua`
  - `sv_editor.lua`
  - `sh_util.lua`
- Replace "receipt" with "evidence" or "source".
- Replace "book" with "registry".
- Replace "sweep" with "cleanup" or "scan".
- Replace "funnel" with "filter".
- Replace "gate" with "condition" or "check".
- Replace "flycam" with "free camera".
- Replace "quirk" with "known issue".
- Do not change code behavior.

Acceptance: No blocklist term remains in a comment. All tests pass.

### Phase 3: Local Identifiers and File Names

Risk: Medium.

- Rename local variables and helper functions in one module per change.
- Rename the files that do not change class names:
  - `cl_flags.lua`
  - `cl_teamselect.lua`
  - `sh_config.lua`
  - `sh_util.lua`
  - `sv_voice.lua`
  - `sv_swarm.lua`
  - `sv_vehicles_slam.lua`
  - `sv_vehicles_tau_mount.lua`
  - `deadscan.py`
  - The four `test_heli_*.lua` files.
- Update the load order and the references.
- Run the tests and guards after each change.

Acceptance: No old file name remains in the repository. All tests pass.

### Phase 4: Classes and Weapons

Risk: High.

- Add legacy aliases for the old class names.
- Rename the entity and weapon files and classes.
- Update loadouts, editor data, and map data.
- Keep the aliases for one release.
- Run a live-server migration test.

Acceptance: Old maps load. New maps use the new names. No console errors occur.

### Phase 5: Network Protocol

Risk: High.

- Add `CON.PROTOCOL_VERSION`.
- Move network strings and networked variable names to the new vocabulary.
- Update the client and the server in the same release.
- Refuse a version mismatch.
- Keep a compatibility reader for one release.

Acceptance: Mixed builds fail with a clear message. Same-build clients work. No packet errors occur.

### Phase 6: Enforcement

Risk: Low.

- Add a naming static check with a blocklist:
  - `heli`, `veh`, `ammo`, `medkit`, `stim`, `slam`, `swarm` (unless "headcrab swarm").
  - `quirk`, `receipt`, `book`, `sweep`, `funnel`, `gate`, `flycam`.
  - `jalopy`, `buggy` (except asset paths).
  - `prim`, `cap`, `def`, `gen`, `st`, `util` (except the engine library), `config`.
- Add an STE static check for contractions and sentence length.
- Add the guards and the static checks to continuous integration.
- Add a commit message check.
- Add a branch name check.

Acceptance: Continuous integration fails on a new violation.

## 11. Priority Order

Use this order to reduce risk:

1. Documentation terms.
2. Comments.
3. Local identifiers.
4. File names without class changes.
5. Class names with aliases.
6. Network protocol with versioning.

Do not start a later step before the earlier step passes its acceptance test.

## 12. Conclusion

The project is functional. All 24 tests pass. The four fixes remove real defects:

- A draw no longer reports a false winner.
- A small server can start a round.
- The spawn list can hold more than 31 entries.
- The capture function no longer hides a variable.

The naming and documentation defects are systematic, but they are manageable. The highest-risk items are class names and network strings. Do not rename them without legacy aliases and a protocol version.

The recommended order is documentation, comments, local identifiers, files, classes, and network protocol. The project can reach compliance without a rewrite.

## Appendix A: Verification Commands

Run these commands from the repository root:

```sh
python3 tests/run.py
python3 tools/guards/lua_check.py .
python3 tools/guards/lua_balance.py $(git ls-files '*.lua')
python3 tools/guards/deadscan.py .
```

`lua_check.py` prints a note when `luac` is absent. Install `luac` for a full syntax check.

## Appendix B: Files Changed in This Review

- `gamemode/sv_gamemode.lua`: draw message, minimum team formula, and spawn-list count.
- `gamemode/cl_deploy.lua`: spawn-list count.
- `gamemode/sv_conquest.lua`: variable names.
- `tests/test_round_end.lua`: new test.
- `tests/test_spawn_list.lua`: new test.
- `README.md`: Phase 1 documentation rewrite.
- `docs/glossary.md`: new terminology and naming rules.
- `docs/bot-ai-assessment.md`: Phase 1 documentation rewrite.
- `docs/bot-performance.md`: Phase 1 documentation rewrite.
- `docs/gm-bigcity-30-bot-benchmark.md`: Phase 1 documentation rewrite.
- `docs/project-assessment.md`: this report.

`docs/quirks.txt` was unchanged by this review. The feature work later updated the status lines for items 19, 26, 28, and 29.

## Appendix C: Feature Work After the Review

- `gamemode/sv_antlion_support.lua`: antlion summon behavior and cleanup.
- `gamemode/weapons/contention_antlion_pheromone.lua`: antlion pheromone weapon.
- `gamemode/cl_kill_cam.lua`: kill cam.
- `gamemode/sv_battle_points.lua`: Battle Point awards, elite selection, spawn cost, and round reset.
- `gamemode/sv_bot_vehicles.lua`: bot vehicle boarding, driving, gunnery, and exit.
- `gamemode/sh_classes.lua`: elite class definitions.
- `gamemode/cl_deploy.lua`: Battle Point display and elite class selection.
- `gamemode/cl_hud.lua`: active elite class display.
- `gamemode/cl_scoreboard.lua`: active elite class display.
- `gamemode/sv_gamemode.lua`: Battle Point and elite spawn integration.
- `gamemode/sv_score.lua`: score award hook.
- `gamemode/sv_bots.lua`: bot vehicle behavior integration.
- `tests/test_antlion_support.lua`, `tests/test_antlion_weapon.lua`, `tests/test_kill_cam.lua`, `tests/test_battle_points.lua`, and `tests/test_bot_vehicles.lua`: feature tests.
