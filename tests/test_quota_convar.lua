-- con_quota controls how many combat players each team needs before the
-- round countdown starts. The same quota applies to both teams, follows
-- changes at runtime, and is clamped to the server's team capacity.
local f = assert( io.open( "gamemode/sv_gamemode.lua" ) )
local src = f:read( "*a" ); f:close()
local a = assert( src:find( "local roundQuota = CreateConVar(", 1, true ) )
local b = assert( src:find( "function CON.WaitForRound(", a, true ) )

local globals = {}
function SetGlobalInt( key, value ) globals[ key ] = value end

CFG = { MinPlayersPerTeam = 10 }
FCVAR_ARCHIVE = 1
FCVAR_NOTIFY = 2

local quotaValue = 10
local created
function CreateConVar( name, default, flags, desc, min, max )
	created = { name = name, default = default, flags = flags, desc = desc, min = min, max = max }
	return { GetInt = function() return quotaValue end }
end

local maxPlayers = 22
game = { MaxPlayers = function() return maxPlayers end }
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
assert( loadstring( src:sub( a, b - 1 ) ) )()

assert( created and created.name == "con_quota", "the quota convar is registered" )
assert( created.default == "10", "con_quota starts at the configured ten players" )
assert( created.flags == FCVAR_ARCHIVE + FCVAR_NOTIFY,
	"the server setting is archived and announced" )
assert( created.min == 1 and created.max == 64,
	"the convar accepts a sane player range" )

local counts = { [ 1 ] = 10, [ 2 ] = 10 }
CON.CountCombatTeam = function( teamId ) return counts[ teamId ] end

assert( CON.GetRoundQuota() == 10, "the default quota needs ten per team" )
assert( CON.TeamsReadyForRound() == true, "ten per team is ready" )

-- Lowering the quota immediately lowers the requirement, and both teams
-- must still meet it.
quotaValue = 6
assert( CON.GetRoundQuota() == 6, "the runtime quota is read on demand" )
counts = { [ 1 ] = 6, [ 2 ] = 5 }
assert( CON.TeamsReadyForRound() == false, "a short Resistance team blocks the round" )
assert( globals.con_wait_need == 6, "the HUD sees the configured quota" )
counts = { [ 1 ] = 5, [ 2 ] = 6 }
assert( CON.TeamsReadyForRound() == false, "a short Combine team blocks the round too" )
counts = { [ 1 ] = 6, [ 2 ] = 6 }
assert( CON.TeamsReadyForRound() == true, "both teams at the quota are ready" )

-- The quota cannot exceed what the server can field.
quotaValue = 12
assert( CON.GetRoundQuota() == 10, "a 22-slot server clamps the quota to ten per team" )
quotaValue = 0
assert( CON.GetRoundQuota() == 1, "a zero quota still needs one player per team" )

-- Tiny servers clamp down to one player per side instead of locking up.
maxPlayers = 2
quotaValue = 10
counts = { [ 1 ] = 1, [ 2 ] = 0 }
assert( CON.TeamsReadyForRound() == false and globals.con_wait_need == 1,
	"a two-slot server needs one player per team" )
counts = { [ 1 ] = 1, [ 2 ] = 1 }
assert( CON.TeamsReadyForRound() == true, "one player per team opens a two-slot server" )

maxPlayers = 3
assert( CON.GetRoundQuota() == 1, "a three-slot server also needs one per team" )

print( "Runtime round-start quota passed" )
