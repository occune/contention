-- Class definitions. Each class is available to both sides with per-team loadout tweaks.

CON.Classes = {
	assault = {
		id = "assault",
		name = "Assault",
		desc = "Front line fighter. SMG, stimulant boost, and a medical kit.",
		speeds = { walk = 160, run = 290 },
		health = 100,
		-- Resistance classes wear the REBEL citizen family (models/player/
		-- group03, HL2's "Rebel" type; known issue list 21. The old group01
		-- selection was the plain City 17 citizen look. Assault also
		-- carries the medical kit, so it uses group03m (the rebel medic
		-- variant: the cross is present in HL2's retail palette).
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group03m/male_07.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_smg", "weapon_pistol", "weapon_medkit", "contention_stim", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_smg", "weapon_pistol", "weapon_medkit", "contention_stim", "weapon_frag" },
		},
	},

	support = {
		id = "support",
		name = "Support",
		desc = "AR2, an ammunition pack, and faction support equipment.",
		-- Optional team gear. Two or more choices add a picker in the deploy
		-- menu; with one option the picker stays hidden and the item is
		-- always carried. The base loadout lists every candidate and
		-- OrderLoadout keeps only the chosen one. The turret kit belongs to
		-- the Engineer class, not Support.
		gadgets = {
			[CON.TEAM_COMBINE] = { "contention_gunship_smoke", "contention_headcrab_shell" },
			[CON.TEAM_RESISTANCE] = { "contention_antlion_pheromone" },
		},
		speeds = { walk = 155, run = 275 },
		health = 100,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group03/male_02.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_ar2", "weapon_pistol", "contention_ammo_kit", "contention_gunship_smoke", "contention_headcrab_shell", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_ar2", "weapon_pistol", "contention_ammo_kit", "contention_antlion_pheromone", "weapon_frag" },
		},
	},

	engineer = {
		id = "engineer",
		name = "Engineer",
		desc = "Pick an SMG or a shotgun; the welding tool keeps vehicles alive, rockets answer armor, and the turret kit holds ground.",
		-- BF4-style single primary: the F4 "PRIMARY" row picks which
		-- gun the kit carries; the pick replaces the other primaries
		primaries = { "contention_smg", "contention_shotgun" },
		speeds = { walk = 165, run = 300 },
		health = 100,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group03/male_03.mdl",
		},
		-- The Combine player model's skin 1 is the shotgunner material set
		-- (the same skin the sandbox "ShotgunSoldier" NPC uses). The
		-- Resistance model has no alternate skin.
		skin = {
			[CON.TEAM_COMBINE] = 1,
			[CON.TEAM_RESISTANCE] = 0,
		},
		-- Launcher choice (build 243): the Contention dumb-fire RPG or Half-Life
		-- 2's own laser-guided RPG (`weapon_rpg`, homing on its laser dot). Both
		-- carry four rockets (sv_gamemode HL2_RESERVES).
		gadgets = {
			[CON.TEAM_COMBINE] = { "contention_rpg", "weapon_rpg" },
			[CON.TEAM_RESISTANCE] = { "contention_rpg", "weapon_rpg" },
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_smg", "contention_shotgun", "weapon_pistol", "contention_turret_kit", "contention_welder", "contention_rpg", "weapon_rpg", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_smg", "contention_shotgun", "weapon_pistol", "contention_turret_kit", "contention_welder", "contention_rpg", "weapon_rpg", "weapon_frag" },
		},
	},

	sniper = {
		id = "sniper",
		name = "Sniper",
		desc = "Scoped rifle or crossbow, a deployable respawn beacon for your team, and SLAM explosives.",
		speeds = { walk = 150, run = 260 },
		health = 90,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier_prisonguard.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group03/male_06.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_sniper", "weapon_pistol", "contention_beacon_kit", "weapon_slam", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "weapon_crossbow", "weapon_pistol", "contention_beacon_kit", "weapon_slam", "weapon_frag" },
		},
	},
}

CON.ClassOrder = { "assault", "support", "engineer", "sniper" }

-- Elite classes are one-life rewards. A player spends Battle Points to select
-- one in the deploy menu. The class applies on the next respawn. The server
-- checks the team and the cost again when the player spawns.
CON.Classes.elite_soldier = {
	id = "elite_soldier",
	name = "Elite Soldier",
	desc = "Combine elite. Extra health and an AR2. One life.",
	elite = true,
	team = CON.TEAM_COMBINE,
	cost = 5,
	speeds = { walk = 165, run = 300 },
	health = 125,
	model = {
		[CON.TEAM_COMBINE] = "models/player/combine_super_soldier.mdl",
		[CON.TEAM_RESISTANCE] = "models/player/combine_super_soldier.mdl",
	},
	loadout = {
		[CON.TEAM_COMBINE] = { "contention_ar2", "weapon_pistol", "contention_stim", "weapon_frag" },
		[CON.TEAM_RESISTANCE] = { "contention_ar2", "weapon_pistol", "contention_stim", "weapon_frag" },
	},
}

CON.Classes.barney = {
	id = "barney",
	name = "Barney",
	desc = "Resistance security hero. Shotgun and medical kit. One life.",
	elite = true,
	team = CON.TEAM_RESISTANCE,
	cost = 5,
	speeds = { walk = 160, run = 290 },
	health = 110,
	model = {
		[CON.TEAM_COMBINE] = "models/player/barney.mdl",
		[CON.TEAM_RESISTANCE] = "models/player/barney.mdl",
	},
	loadout = {
		[CON.TEAM_COMBINE] = { "contention_shotgun", "weapon_pistol", "weapon_medkit", "weapon_frag" },
		[CON.TEAM_RESISTANCE] = { "contention_shotgun", "weapon_pistol", "weapon_medkit", "weapon_frag" },
	},
}

CON.Classes.alyx = {
	id = "alyx",
	name = "Alyx",
	desc = "Resistance hero. Submachine gun and stimulant. One life.",
	elite = true,
	team = CON.TEAM_RESISTANCE,
	cost = 7,
	speeds = { walk = 165, run = 305 },
	health = 100,
	model = {
		[CON.TEAM_COMBINE] = "models/player/alyx.mdl",
		[CON.TEAM_RESISTANCE] = "models/player/alyx.mdl",
	},
	loadout = {
		[CON.TEAM_COMBINE] = { "contention_smg", "weapon_pistol", "contention_stim", "weapon_frag" },
		[CON.TEAM_RESISTANCE] = { "contention_smg", "weapon_pistol", "contention_stim", "weapon_frag" },
	},
}

CON.EliteOrder = { "elite_soldier", "barney", "alyx" }

local eliteClassesEnabled = CreateConVar and CreateConVar(
	"con_elite_classes",
	"0",
	bit and bit.bor( FCVAR_ARCHIVE or 0, FCVAR_REPLICATED or 0 ) or 0,
	"Enable Battle Point elite classes",
	0,
	1
) or nil

function CON.AreEliteClassesEnabled()
	if not eliteClassesEnabled then return true end
	return eliteClassesEnabled:GetBool()
end

function CON.GetEliteClass( classId )
	local eliteClass = CON.Classes[ classId ]
	if eliteClass and eliteClass.elite then return eliteClass end
	return nil
end

function CON.GetEliteClassesForTeam( teamId )
	local classes = {}
	for _, classId in ipairs( CON.EliteOrder ) do
		local eliteClass = CON.GetEliteClass( classId )
		if eliteClass and eliteClass.team == teamId then table.insert( classes, eliteClass ) end
	end
	return classes
end

-- The class that governs this life. An active elite class overrides the
-- selected standard class until the player dies.
function CON.GetEffectiveClassId( combatant )
	if CON.AreEliteClassesEnabled() and combatant and combatant.conEliteActive and CON.GetEliteClass( combatant.conEliteActive ) then
		return combatant.conEliteActive
	end
	return ( combatant and combatant.conClass ) or "assault"
end

function CON.GetClass( id )
	return CON.Classes[ id ]
end

function CON.GetClassOrDefault( id )
	return CON.Classes[ id ] or CON.Classes.assault
end

function CON.GetLoadout( id, teamId )
	local c = CON.Classes[ id ]
	if not c then return {} end
	return c.loadout[ teamId ] or c.loadout[ CON.TEAM_COMBINE ] or {}
end

function CON.GetPrimaries( id )
	local c = CON.GetClassOrDefault( id )
	return c.primaries
end

-- Optional per-team gadget choice. The first option is the default.
function CON.GetGadgets( id, teamId )
	local c = CON.GetClassOrDefault( id )
	return c.gadgets and c.gadgets[ teamId ] or nil
end

-- Keep the selected primary first and include only the selected team gadget.
-- Invalid or missing choices use the first listed option. Other equipment
-- retains its authored order, and classes without choices remain unchanged.
function CON.OrderLoadout( id, teamId, chosen, gadget )
	local base = CON.GetLoadout( id, teamId )
	local c = CON.GetClassOrDefault( id )
	local choices = CON.GetGadgets( id, teamId )
	local selectedGadget = choices and ( table.HasValue( choices, gadget ) and gadget or choices[ 1 ] )
	local selectedPrimary = c.primaries and ( table.HasValue( c.primaries, chosen ) and chosen or c.primaries[ 1 ] )
	if not selectedPrimary and not selectedGadget then return base end
	local list = {}
	if selectedPrimary then table.insert( list, selectedPrimary ) end
	for _, w in ipairs( base ) do
		if not ( c.primaries and table.HasValue( c.primaries, w ) )
			and ( not choices or not table.HasValue( choices, w ) or w == selectedGadget ) then
			table.insert( list, w )
		end
	end
	return list
end

function CON.GetClassModel( id, teamId )
	local c = CON.GetClassOrDefault( id )
	return c.model[ teamId ] or c.model[ CON.TEAM_COMBINE ]
end

-- Optional per-team model skin. Classes without a skin table use skin 0, and
-- this runs on every spawn so a previous class's skin cannot stick.
function CON.GetClassSkin( id, teamId )
	local c = CON.GetClassOrDefault( id )
	if not c.skin then return 0 end
	return c.skin[ teamId ] or c.skin[ CON.TEAM_COMBINE ] or 0
end
