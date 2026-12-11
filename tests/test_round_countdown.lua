-- The full-population hold arms a ten-second countdown, refuses to restart
-- it while armed, and can be cancelled when a team drops below the minimum.
local f = assert( io.open( 'gamemode/sv_gamemode.lua' ) )
local s = f:read( '*a' ); f:close()
local a = assert( s:find( 'function CON.BeginRoundCountdown(', 1, true ) )
local b = assert( s:find( 'function CON.WaitForRound(', a, true ) )

local now = 50
function CurTime() return now end
local globals = {}
function SetGlobalFloat( key, value ) globals[ key ] = value end
CFG = { RoundStartCountdown = 10 }
local messages, events, unlocks = {}, {}, 0
CON = {
	Round = { state = 0 },
	ChatAll = function( msg ) messages[ #messages + 1 ] = msg end,
	UnlockRoundStartPlayers = function() unlocks = unlocks + 1 end,
}
hook = { Run = function( name, length ) events[ #events + 1 ] = { name, length } end }

assert( loadstring( s:sub( a, b - 1 ) ) )()

assert( CON.BeginRoundCountdown() == true, 'a full population arms the countdown' )
assert( globals.con_round_countdown == 60, 'countdown end is ten seconds from now' )
assert( CON.Round.countdownEnd == 60, 'round state records the countdown end' )
assert( events[ 1 ][ 1 ] == 'ContentionRoundCountdown' and events[ 1 ][ 2 ] == 10,
	'countdown broadcasts its full length once' )
assert( #messages == 1 and messages[ 1 ]:find( '10 seconds', 1, true ),
	'chat announces the countdown length' )

assert( CON.BeginRoundCountdown() == false, 'an armed countdown does not restart' )
assert( #messages == 1 and #events == 1, 'the second arm attempt stays silent' )

now = 55
assert( CON.CancelRoundCountdown() == true, 'a population drop cancels the countdown' )
assert( globals.con_round_countdown == 0 and CON.Round.countdownEnd == 0,
	'cancelling clears both the global and the round state' )
assert( #messages == 2 and messages[ 2 ]:find( 'cancelled', 1, true ),
	'chat announces the cancellation' )
assert( unlocks == 1, 'cancelling the countdown releases the movement lock' )
assert( CON.CancelRoundCountdown() == false, 'an idle hold has nothing to cancel' )
assert( unlocks == 1, 'an idle hold does not touch the movement lock' )

-- An admin restart forces the same countdown without the population gate.
now = 56
assert( CON.BeginRoundCountdown( true ) == true, 'a forced countdown arms' )
assert( #messages == 3 and messages[ 3 ]:find( 'Admin restart', 1, true ),
	'a forced countdown names the admin restart' )
assert( CON.CancelRoundCountdown() == true, 'a forced countdown can still be cancelled' )

-- A zero-length configured countdown skips straight to the round: Begin
-- returns false so the waiter opens the round instead of arming a timer.
CFG.RoundStartCountdown = 0
assert( CON.BeginRoundCountdown() == false and CON.Round.countdownEnd == 0,
	'a zero-length countdown does not arm' )

print( 'Round-start countdown lifecycle passed' )
