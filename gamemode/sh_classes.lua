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
			[CON.TEAM_COMBINE] = { "contention_smg", "contention_stim", "contention_medkit", "weapon_pistol", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_smg", "contention_stim", "contention_medkit", "weapon_pistol", "weapon_frag" },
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
			[CON.TEAM_COMBINE] = { "contention_ar2", "contention_turret_kit", "contention_gunship_smoke", "weapon_pistol", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_ar2", "contention_turret_kit", "contention_ammo_kit", "contention_rpg", "weapon_pistol", "weapon_frag" },
		},
	},

	engineer = {
		id = "engineer",
		name = "Engineer",
		desc = "SMG and shotgun with a welding tool to keep vehicles alive.",
		speeds = { walk = 165, run = 300 },
		health = 100,
		armor = 25,
		model = {
			[CON.TEAM_COMBINE] = "models/player/combine_soldier.mdl",
			[CON.TEAM_RESISTANCE] = "models/player/group01/male_03.mdl",
		},
		loadout = {
			[CON.TEAM_COMBINE] = { "contention_smg", "contention_shotgun", "contention_welder", "weapon_pistol", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_smg", "contention_shotgun", "contention_welder", "weapon_pistol", "weapon_frag" },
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
			[CON.TEAM_COMBINE] = { "contention_sniper", "contention_beacon_kit", "weapon_pistol", "weapon_frag" },
			[CON.TEAM_RESISTANCE] = { "contention_sniper", "contention_beacon_kit", "weapon_pistol", "weapon_frag" },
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

function CON.GetClassModel( id, teamId )
	local c = CON.GetClassOrDefault( id )
	return c.model[ teamId ] or c.model[ CON.TEAM_COMBINE ]
end
