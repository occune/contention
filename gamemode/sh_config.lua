-- Central config for the Contention gamemode.

CONTENTION = CONTENTION or {}
CON = CONTENTION

CON.TEAM_NONE = 0
CON.TEAM_COMBINE = 1
CON.TEAM_RESISTANCE = 2

CON.Colors = {
	[CON.TEAM_COMBINE] = Color( 90, 150, 255, 255 ),
	[CON.TEAM_RESISTANCE] = Color( 255, 150, 50, 255 ),
	neutral = Color( 200, 200, 200, 255 ),
}

CON.TeamNames = {
	[CON.TEAM_COMBINE] = "Combine",
	[CON.TEAM_RESISTANCE] = "Resistance",
}

CON.BUILD = 5 -- bumped with client/HUD-visible changes; load lines print it so testers verify their build at a glance

CON.Config = {
	-- Round / tickets
	RoundTime = 1500, -- seconds; team with most tickets wins on expiry
	MinPlayersPerTeam = 10, -- the round countdown waits until BOTH sides have this many players (humans + bots)
	StartTickets = 250,
	TicketsPerDeath = 1,
	BleedInterval = 6, -- every N seconds while in the cap-losing position…
	TicketsPerFlagAdvantage = 2, -- …lose this many tickets per flag behind

	-- Capture points
	CaptureRadius = 300,
	CaptureTime = 14, -- seconds for a single player to flip
	CaptureMaxCappers = 3, -- extra cappers speed it up at half rate
	CaptureDecayTime = 28, -- seconds for progress to drain away
	CaptureLinkDist = 1400, -- spawn points bind to capture points within this distance

	-- Respawns
	RespawnDelay = 4,
	AutoDeployExtra = 8, -- auto-pick a point this long after the initial delay expires

	-- Vehicles
	VehicleRespawnTime = 40,
	VoidZ = -6000, -- out-of-world line: marker placements below are refused and vehicles below are scrapped (gm_bigcity's sealed void basins sit at z -11128)

	-- Abilities / gadgets
	MaxTurretsPerPlayer = 2,
	TurretLifetime = 240, -- 0 = lasts until destroyed
	BeaconLifetime = 180,
	BeaconHealth = 120,
	AmmoCrateUses = 6,
	GunshipDuration = 90,

	-- Assault stim
	StimDuration = 8,
	StimCooldown = 22,

	-- Editor
	EditorAllowed = "host_or_admin", -- "host_or_admin" or "everyone"

	-- Offline play / bots (need a listen server with >1 player slot, not
	-- singleplayer). Bot armies are only created from the editor bot spawner
	-- or the con_bots command - nothing spawns at game start.
	BotAllowed = true,
}

CON.FlagNames = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett", "Kilo", "Lima" }

function CON.GetConfig( key, fallback )
	local val = CON.Config[ key ]
	if val == nil then return fallback end
	return val
end

function CON.TeamColor( teamId, alpha )
	local c = CON.Colors[ teamId ] or CON.Colors.neutral
	return Color( c.r, c.g, c.b, alpha or c.a )
end

function CON.IsCombatTeam( teamId )
	return teamId == CON.TEAM_COMBINE or teamId == CON.TEAM_RESISTANCE
end

function CON.TeamName( teamId )
	return CON.TeamNames[ teamId ] or "Neutral"
end
