-- Class definitions. Each class is available to both sides with per-team loadout tweaks.

CON.Classes = {
	assault = {
		id = "assault",
		name = "Assault",
		desc = "Front line fighter. SMG, stim boost and a medkit.",
		speeds = { walk = 160, run = 290 },
		health = 100,
		armor = 25,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group01/male_07.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_smg", "weapon_pistol", "weapon_medkit", "contention_stim", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_smg", "weapon_pistol", "weapon_medkit", "contention_stim", "weapon_frag" },
		},
	},

	support = {
		id = "support",
		name = "Support",
		desc = "AR2 with a deployable turret. Squads bulk ammo; Combine can call a gunship air strike and Resistance carries an RPG.",
		speeds = { walk = 155, run = 275 },
		health = 100,
		armor = 50,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group01/male_02.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_ar2", "weapon_pistol", "contention_turret_kit", "contention_gunship_smoke", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_ar2", "weapon_pistol", "contention_turret_kit", "contention_ammo_kit", "contention_rpg", "weapon_frag" },
		},
	},

	engineer = {
		id = "engineer",
		name = "Engineer",
		desc = "SMG and shotgun with a welding tool to keep vehicles alive.",
		-- combat double primary (row 1): the F4 deploy menu opens a
		-- "PRIMARY" pick for which gun leads the spawn, BF4-style
		primaries = { "contention_smg", "contention_shotgun" },
		speeds = { walk = 165, run = 300 },
		health = 100,
		armor = 25,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group01/male_03.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_smg", "contention_shotgun", "weapon_pistol", "contention_welder", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_smg", "contention_shotgun", "weapon_pistol", "contention_welder", "weapon_frag" },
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
			[CON.TEAM_RESISTANCE] = "models/player/group01/male_06.mdl",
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

-- Spawn-order copy: a player's F4 "PRIMARY" pick that is one of the class
-- primaries swaps into slot 1 (loadout[1] is what SelectWeapon opens);
-- any other pick keeps the array as authored.
function CON.OrderLoadout( id, teamId, chosen )
	local list = {}
	for _, w in ipairs( CON.GetLoadout( id, teamId ) ) do
		table.insert( list, w )
	end
	local c = CON.GetClassOrDefault( id )
	if c.primaries and table.HasValue( c.primaries, chosen ) and list[ 1 ] ~= chosen then
		for i, w in ipairs( list ) do
			if w == chosen then
				list[ i ] = list[ 1 ]
				list[ 1 ] = w
				break
			end
		end
	end
	return list
end

function CON.GetClassModel( id, teamId )
	local c = CON.GetClassOrDefault( id )
	return c.model[ teamId ] or c.model[ CON.TEAM_COMBINE ]
end
