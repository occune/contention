-- Central configuration for the Contention gamemode.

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

CON.BUILD = 248 -- bumped with client-visible changes; load lines print it so testers verify their build at a glance

CON.Config = {
	-- Round / tickets
	RoundTime = 1500, -- seconds; team with most tickets wins on expiry
	MinPlayersPerTeam = 10, -- the round countdown waits until BOTH sides have this many players (humans + bots)
	RoundStartCountdown = 10, -- seconds both sides stay full before the round opens
	RoundTickFrom = 5, -- ticking starts this many seconds before the round opens
	StartTickets = 400,
	TicketWarning = 50, -- Overwatch announces the losing side and the winners jeer when a team drops to this many tickets
	TicketsPerDeath = 1,
	BleedInterval = 6, -- every N seconds while in the cap-losing position…
	TicketsPerFlagAdvantage = 2, -- …lose this many tickets per flag behind

	-- Capture points
	CaptureRadius = 300,
	CaptureTime = 21, -- seconds for a single player to flip (14 -> 21, +50% per tester request)
	CaptureMaxCappers = 3, -- extra cappers speed it up at half rate
	CaptureDecayTime = 28, -- seconds for progress to drain away
	CaptureLinkDist = 1400, -- spawn points bind to capture points within this distance

	-- Respawns
	RespawnDelay = 4, -- bot respawn and minimum time before deployment
	RespawnMenuDelay = 10, -- seconds after death before the human deploy menu

	-- Vehicles
	VehicleRespawnTime = 40,

	-- Abilities / gadgets
	MaxTurretsPerPlayer = 2,
	TurretLifetime = 240, -- 0 = lasts until destroyed
	BeaconLifetime = 180,
	BeaconHealth = 120,
	AmmoCrateUses = 6,
	AmmoCrateHealth = 100,
	GunshipDuration = 90,
	GunshipSmokeLandingDelay = 10, -- marker plume pops this many seconds before the gunship arrives
	GunshipSmokeDuration = 30,
	HeadcrabSmokeLandingDelay = 6, -- headcrab shell lands this many seconds after its smoke marker pops
	SummonLockout = 300, -- seconds after the round opens before the summon gadgets (gunship, headcrab shell, bugbait) work

	-- Assault stimulant
	StimDuration = 8,
	StimCooldown = 22,

	-- Editor
	EditorAllowed = "host_or_admin", -- "host_or_admin" or "everyone"

	-- Offline play / bots (need a listen server with >1 player slot, not
	-- singleplayer). Bot armies are only created from the editor bot spawner
	-- or the con_bots command - nothing spawns at game start.
	-- Finding C-6: BotAllowed is enforced by CON.Bots.Sync (sv_bots.lua) --
	-- the one queue entry point shared by the editor bot spawner and the
	-- con_bots command - and the editor SPAWN_BOTS op refuses earlier still
	-- (sv_editor.lua). false blocks bot CREATION; existing bots and removals
	-- are untouched.
	BotAllowed = true,
	-- Bots do not board or drive vehicles while this is false. The module
	-- stays loaded and the server ejects a bot that is already seated, so the
	-- switch also works mid-round.
	BotVehicles = false,
}

CON.FlagNames = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett", "Kilo", "Lima", "Mike", "November", "Oscar", "Papa", "Quebec", "Romeo", "Sierra", "Tango", "Uniform", "Victor", "Whiskey", "Xray", "Yankee", "Zulu" } -- full NATO phonetic set; initials are unique (Xray spelled without the hyphen so the final-word letter parse stays honest)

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
