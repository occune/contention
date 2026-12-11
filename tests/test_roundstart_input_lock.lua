-- The round-start hold must also gate client prediction. The server clears
-- human commands, but weapon prediction runs on the client; without the same
-- gate a player can fire and reload ahead of the server and the HUD shows a
-- clip that never changed. The camera stays free: only buttons and movement
-- are cleared.
local f = assert( io.open( "gamemode/cl_hud.lua" ) )
local src = f:read( "*a" ); f:close()
local a = assert( src:find( 'hook.Add( "CreateMove", "contention_roundstart_lock"', 1, true ) )
local b = assert( src:find( "-- Vehicle HUD uses only registered Contention hulls", a, true ) )

local now = 100
function CurTime() return now end
local roundState, countdownEnd = 1, 0
function GetGlobalInt( key, default )
	if key == "con_round_state" then return roundState end
	return default
end
function GetGlobalFloat( key, default )
	if key == "con_round_countdown" then return countdownEnd end
	return default
end

local hooks = {}
hook = {
	Add = function( name, id, fn )
		hooks[ name ] = { id = id, fn = fn }
	end,
}

assert( loadstring( src:sub( a, b - 1 ) ) )()
local registered = assert( hooks.CreateMove, "the client CreateMove hook is registered" )
assert( registered.id == "contention_roundstart_lock", "the hook uses its dedicated identifier" )
local lock = registered.fn

local function makeCommand()
	return {
		buttons = 1,
		movement = 2,
		ClearButtons = function( self )
			self.buttons = 0
			self.buttonClears = ( self.buttonClears or 0 ) + 1
		end,
		ClearMovement = function( self )
			self.movement = 0
			self.movementClears = ( self.movementClears or 0 ) + 1
		end,
		viewAngles = { p = 12, y = 34, r = 0 },
	}
end

-- Live round: the lock is inert.
local cmd = makeCommand()
lock( cmd )
assert( cmd.buttons == 1 and cmd.movement == 2, "live rounds keep weapon and movement input" )

-- Waiting hold with no armed countdown: still live.
roundState, countdownEnd = 0, 0
cmd = makeCommand()
lock( cmd )
assert( cmd.buttons == 1 and cmd.movement == 2, "the waiting hold without a countdown keeps input" )

-- An expired countdown must not keep the player locked.
roundState, countdownEnd = 0, 100
cmd = makeCommand()
lock( cmd )
assert( cmd.buttons == 1 and cmd.movement == 2, "an expired countdown releases input" )

-- Armed countdown: predicted fire, reload and movement are cleared.
now = 100
roundState, countdownEnd = 0, 110
cmd = makeCommand()
lock( cmd )
assert( cmd.buttons == 0 and cmd.buttonClears == 1, "the armed countdown clears predicted weapon buttons" )
assert( cmd.movement == 0 and cmd.movementClears == 1, "the armed countdown clears predicted movement" )
assert( cmd.viewAngles.p == 12 and cmd.viewAngles.y == 34,
	"the armed countdown leaves view angles alone so the camera still turns" )

-- The countdown can arm in the same tick as the state reset; either order is
-- fine because the gate reads the live globals on every command.
roundState, countdownEnd = 0, 109.9
cmd = makeCommand()
lock( cmd )
assert( cmd.buttons == 0 and cmd.movement == 0, "a countdown still in its last fraction keeps the lock" )

print( "Round-start client input lock passed" )
