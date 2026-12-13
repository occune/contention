-- con_restart is an admin override: it skips the population wait but runs the
-- same ready-up countdown and start presentation. The forced countdown must
-- stay armed even when a team is below the normal minimum, and it must open
-- the round when the timer expires.
local f = assert( io.open( "gamemode/sv_gamemode.lua" ) )
local src = f:read( "*a" ); f:close()
local a = assert( src:find( "function CON.WaitForRound(", 1, true ) )
local b = assert( src:find( "-- Chat helpers", a, true ) )

local now = 100
function CurTime() return now end

local globals = {}
function SetGlobalInt( key, value ) globals[ key ] = value end
function SetGlobalFloat( key, value ) globals[ key ] = value end
function GetGlobalInt( key, default ) return globals[ key ] or default end

CFG = { RoundStartCountdown = 10, MinPlayersPerTeam = 10 }

local timers = {}
timer = {
	Create = function( name, _, _, fn ) timers[ name ] = fn end,
	Remove = function( name ) timers[ name ] = nil end,
}

local events = {}
local function record( event ) events[ #events + 1 ] = event end
local function count( event )
	local n = 0
	for _, item in ipairs( events ) do
		if item == event then n = n + 1 end
	end
	return n
end

local ready = false
CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Tickets = { [ 1 ] = 0, [ 2 ] = 0 },
	Round = {},
	ChatAll = function() end,
	CountCombatTeam = function() return 0 end,
	TeamsReadyForRound = function()
		record( "ready?" )
		return ready
	end,
	UpdateTicketGlobals = function() record( "tickets" ) end,
	UnlockRoundStartPlayers = function() record( "unlock" ) end,
	PrepareRoundStart = function()
		record( "prepare" )
		CON.Round = { state = 0, prepared = true, countdownEnd = 0 }
	end,
	PlayRoundStartPresentation = function() record( "presentation" ) end,
	BeginRoundCountdown = function()
		record( "countdown" )
		CON.Round.countdownEnd = CurTime() + CFG.RoundStartCountdown
		SetGlobalFloat( "con_round_countdown", CON.Round.countdownEnd )
		return true
	end,
	CancelRoundCountdown = function()
		record( "cancel" )
		CON.Round.countdownEnd = 0
		SetGlobalFloat( "con_round_countdown", 0 )
		CON.UnlockRoundStartPlayers()
		return true
	end,
	StartRound = function( prepared )
		record( "start:" .. tostring( prepared ) )
		CON.Round.state = 1
	end,
}

assert( loadstring( src:sub( a, b - 1 ) ) )()

-- Forced flow: prepare and arm the countdown immediately, even though the
-- population gate would say no.
CON.WaitForRound( true )
assert( count( "ready?" ) == 0, "a forced restart skips the population gate" )
assert( count( "prepare" ) == 1, "a forced restart prepares the match" )
assert( count( "countdown" ) == 1, "a forced restart arms the countdown" )
assert( count( "presentation" ) == 1, "a forced restart runs the start presentation" )
assert( CON.Round.countdownEnd == 110, "the forced countdown uses the configured length" )
assert( globals.con_round_countdown == 110, "the forced countdown is published to clients" )
assert( globals.con_round_state == 0, "the forced countdown stays in the warmup state" )
assert( timers.contention_roundwait, "the forced countdown keeps a poll running" )

-- A below-minimum population must not cancel the admin's countdown.
now = 105
local poll = timers.contention_roundwait
poll()
assert( count( "cancel" ) == 0, "the forced countdown ignores the population minimum" )
assert( CON.Round.countdownEnd == 110, "the forced countdown remains armed" )

-- The timer still opens the round at expiry.
now = 111
poll()
assert( count( "start:true" ) == 1, "the forced countdown opens the prepared round" )
assert( timers.contention_roundwait == nil, "the poll stops after opening the round" )
assert( globals.con_round_countdown == 0, "the countdown global clears at round open" )

-- Normal flow still waits for the population, then counts down and cancels
-- when a team drops below the requirement.
events = {}
ready = false
CON.WaitForRound()
local normalPoll = timers.contention_roundwait
assert( normalPoll, "the waiting hold schedules a poll" )
assert( count( "unlock" ) == 1, "entering the waiting hold releases stale locks" )
normalPoll()
assert( count( "prepare" ) == 0 and count( "countdown" ) == 0,
	"the waiting hold does not start the countdown early" )
ready = true
normalPoll()
assert( count( "prepare" ) == 1 and count( "countdown" ) == 1,
	"a ready population prepares and arms the countdown" )
assert( count( "presentation" ) == 1, "a ready population runs the start presentation" )
normalPoll()
assert( count( "cancel" ) == 0, "a full population keeps the countdown armed" )
ready = false
normalPoll()
assert( count( "cancel" ) == 1, "a population drop cancels the normal countdown" )
assert( CON.Round.countdownEnd == 0, "a cancelled countdown is cleared" )

-- The con_restart command uses the forced wait instead of opening instantly.
local forceCalls = {}
CON.WaitForRound = function( force ) forceCalls[ #forceCalls + 1 ] = force end
local notices = {}
CON.CenterNotifyAll = function( message ) notices[ #notices + 1 ] = message end
CON.GetRoundQuota = function() return 5 end
local chats = {}
CON.ChatAll = function( message ) chats[ #chats + 1 ] = message end
local registered = {}
concommand = { Add = function( name, fn ) registered[ name ] = fn end }
function IsValid( ply ) return ply ~= nil end

local ca = assert( src:find( 'concommand.Add( "con_restart"', 1, true ) )
local cb = assert( src:find( 'concommand.Add( "con_tickets"', ca, true ) )
assert( loadstring( src:sub( ca, cb - 1 ) ) )()

registered.con_restart( { IsAdmin = function() return false end } )
assert( #forceCalls == 0, "non-admins cannot restart the round" )
registered.con_restart( { IsAdmin = function() return true end } )
assert( #forceCalls == 1 and forceCalls[ 1 ] == false,
	"con_restart honours con_quota instead of forcing the countdown" )
assert( notices[ #notices ]:find( "waiting for players", 1, true ) and chats[ #chats ]:find( "con_quota", 1, true ),
	"a restart below the quota says the round waits for players" )
ready = true
registered.con_restart( nil )
assert( #forceCalls == 2 and forceCalls[ 2 ] == false,
	"the server console restart also honours con_quota" )
assert( notices[ #notices ] == "Round restarting", "a restart at the quota announces the restart" )

print( "Forced countdown flow and quota-gated con_restart passed" )
