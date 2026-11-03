-- Class definitions. Each class is available to both sides with per-team loadout tweaks.

CON.Classes = {
	assault = {
		id = "assault",
		name = "Assault",
		desc = "Front line fighter. SMG, stim boost and a medkit.",
		speeds = { walk = 160, run = 290 },
		health = 100,
		armor = 25,
		-- Resistance classes wear the REBEL citizen family (models/player/
		-- group03, HL2's "Rebel" type; quirk list #21 - the old group01
		-- selection was the plain City 17 citizen look). Assault also
		-- carries the medkit, so it takes group03m (the rebel-MEDIC
		-- variant: cross present in HL2's retail palette).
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
		desc = "AR2 with a deployable turret. Squads bulk ammo; Combine can call an air strike or a headcrab shell swarm, and Resistance carries an RPG.",
		speeds = { walk = 155, run = 275 },
		health = 100,
		armor = 50,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group03/male_02.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_ar2", "weapon_pistol", "contention_turret_kit", "contention_gunship_smoke", "contention_headcrab_shell", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_ar2", "weapon_pistol", "contention_turret_kit", "contention_ammo_kit", "contention_rpg", "weapon_frag" },
		},
	},

	engineer = {
		id = "engineer",
		name = "Engineer",
		desc = "Pick an SMG or a shotgun; the welding tool keeps vehicles alive and rockets answer armor.",
		-- BF4-style single primary: the F4 "PRIMARY" row picks which
		-- gun the kit carries; the pick replaces the other primaries
		primaries = { "contention_smg", "contention_shotgun" },
		speeds = { walk = 165, run = 300 },
		health = 100,
		armor = 25,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group03/male_03.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_smg", "contention_shotgun", "weapon_pistol", "contention_welder", "contention_rpg", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_smg", "contention_shotgun", "weapon_pistol", "contention_welder", "contention_rpg", "weapon_frag" },
		},
	},

	sniper = {
		id = "sniper",
		name = "Sniper",
		desc = "Scoped rifle plus a deployable respawn beacon for your team.",
		speeds = { walk = 150, run = 260 },
		health = 90,
		armor = 0,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier_prisonguard.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group03/male_06.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_sniper", "weapon_pistol", "contention_beacon_kit", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_sniper", "weapon_pistol", "contention_beacon_kit", "weapon_frag" },
		},
	},
}

CON.ClassOrder = { "assault", "support", "engineer", "sniper" }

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

-- Spawn-order copy honouring the BF4 primary pick: the kit carries
-- EXACTLY ONE primary - the F4-validated pick, or the first listed
-- primary by default - and every other class primary is dropped. Classes
-- without a primaries list pass the authored array back untouched.
function CON.OrderLoadout( id, teamId, chosen )
	local base = CON.GetLoadout( id, teamId )
	local c = CON.GetClassOrDefault( id )
	if not c.primaries then return base end
	local pick = ( table.HasValue( c.primaries, chosen ) and chosen ) or c.primaries[ 1 ]
	local list = { pick }
	for _, w in ipairs( base ) do
		if not table.HasValue( c.primaries, w ) then
			table.insert( list, w )
		end
	end
	return list
end

function CON.GetClassModel( id, teamId )
	local c = CON.GetClassOrDefault( id )
	return c.model[ teamId ] or c.model[ CON.TEAM_COMBINE ]
end
