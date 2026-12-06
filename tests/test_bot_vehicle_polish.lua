-- Vehicle polish: navmesh approach routing, helicopter obstacle climb, and
-- ground driver whisker steering across arbitrary maps.
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function vectorMeta.__sub( a, b ) return Vector( a.x - b.x, a.y - b.y, a.z - b.z ) end
function vectorMeta.__mul( a, s )
	if type( a ) == "number" then return Vector( s.x * a, s.y * a, s.z * a ) end
	return Vector( a.x * s, a.y * s, a.z * s )
end
function vectorMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function vectorMeta:Length() return math.sqrt( self:LengthSqr() ) end
function vectorMeta:Distance( b ) return ( self - b ):Length() end
function vectorMeta:GetNormalized()
	local n = self:Length()
	return n > 0 and self * ( 1 / n ) or Vector( 0, 0, 0 )
end
function vectorMeta:Angle() return Angle( 0, math.deg( math.atan2( self.y, self.x ) ), 0 ) end

function Angle( p, y, r ) return { p = p, y = y, r = r, pitch = p, yaw = y } end
function LerpAngle( _, _, b ) return b end
function math.NormalizeAngle( a ) return ( a + 180 ) % 360 - 180 end
function math.AngleDifference( a, b ) return math.NormalizeAngle( a - b ) end
function math.Clamp( v, lo, hi ) return math.max( lo, math.min( hi, v ) ) end

IN_FORWARD = 1; IN_SPEED = 2; IN_JUMP = 4; IN_DUCK = 8
IN_MOVELEFT = 16; IN_MOVERIGHT = 32; IN_ATTACK = 64
MASK_SOLID_BRUSHONLY = 2
bit = require( "bit" )

local traceFn = function() return { Hit = false } end
util = { TraceLine = function( t ) return traceFn( t ) end }

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Vehicles = { Live = {} },
	Bots = {
		bots = {},
		FindTarget = function() return nil end,
		UpdatePath = function( _, state, targetOverride )
			-- Simulate a two-waypoint detour around a wall to reach targetOverride.
			state.path = { Vector( 0, 300, 0 ), targetOverride:GetPos() }
			state.pathJumps = { false, false }
			state.pathAt = 1
		end,
	},
}

dofile( "gamemode/sv_bot_vehicles.lua" )

local function newCommand()
	return {
		buttons = 0, forward = 0, side = 0,
		ClearButtons = function( self ) self.buttons = 0 end,
		ClearMovement = function( self ) self.forward = 0; self.side = 0 end,
		SetViewAngles = function( self, a ) self.ang = a end,
		SetForwardMove = function( self, v ) self.forward = v end,
		SetSideMove = function( self, v ) self.side = v end,
		SetButtons = function( self, b ) self.buttons = b end,
		GetButtons = function( self ) return self.buttons end,
	}
end

local function newBot( pos )
	return {
		team = CON.TEAM_COMBINE,
		pos = pos,
		seat = nil,
		IsPlayer = function() return true end,
		Team = function( self ) return self.team end,
		GetPos = function( self ) return self.pos end,
		EyePos = function( self ) return self.pos + Vector( 0, 0, 64 ) end,
		OnGround = function() return true end,
		GetRunSpeed = function() return 300 end,
		SetEyeAngles = function() end,
		InVehicle = function( self ) return self.seat ~= nil end,
		GetVehicle = function( self ) return self.seat end,
		EnterVehicle = function( self, s ) self.seat = s; s.driver = self end,
	}
end

-- 1. Navmesh vehicle approach steers along detour waypoint (north to y=300),
--    rather than straight east into the wall.
local jeep = {
	pos = Vector( 500, 0, 0 ),
	ang = Angle( 0, -90, 0 ),
	GetPos = function( self ) return self.pos end,
	WorldSpaceCenter = function( self ) return self.pos end,
	GetAngles = function( self ) return self.ang end,
	GetDriver = function() return nil end,
	GetNWString = function( _, k, d ) return k == "con_vehtype" and "jeep" or d end,
	GetNWInt = function( _, k, d ) return k == "con_owner" and CON.TEAM_COMBINE or d end,
	GetNWFloat = function( _, _, d ) return d end,
}
CON.Vehicles.Live[ jeep ] = { hp = 700, maximum = 700 }
local goal = { GetPos = function() return Vector( 2000, 0, 0 ) end }
local bot = newBot( Vector( 0, 0, 0 ) )
local state = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
CON.Bots.bots[ bot ] = state

assert( CON.BotVehicles.Update( bot, state ) == true )
assert( state.vehicleApproach == jeep and #state.path == 2, "UpdatePath plans route to vehicle" )
local cmd = newCommand()
CON.BotVehicles.DriveApproach( bot, cmd, state )
assert( math.abs( cmd.ang.yaw - 90 ) < 1, "DriveApproach follows first navmesh detour waypoint" )

-- 2. Helicopter pilot climbs over forward obstacles.
local heli = {
	pos = Vector( 0, 0, 100 ),
	Pods = {},
	GetPos = function( self ) return self.pos end,
	WorldSpaceCenter = function( self ) return self.pos end,
	GetNWString = function( _, k, d ) return k == "con_vehtype" and "heli" or d end,
	GetNWInt = function( _, k, d ) return k == "con_owner" and CON.TEAM_COMBINE or d end,
	GetNWFloat = function( _, _, d ) return d end,
}
local pilotPod = { GetDriver = function() return bot end }
heli.Pods[ 1 ] = pilotPod
bot.seat = pilotPod
state.vehicleApproach = nil
state.vehicle = { body = heli, seat = pilotPod, role = "pilot", enteredAt = now, lastCheck = now }
CON.Vehicles.Live = { [ heli ] = { hp = 1000, maximum = 1000 } }

traceFn = function( t )
	-- Forward probe sees a wall 150u ahead (<0.35 of 550u); downward probe is clear.
	if t.endpos.z == t.start.z then return { Hit = true, Fraction = 0.25 } end
	return { Hit = false }
end
local heliCmd = newCommand()
CON.BotVehicles.Drive( bot, heliCmd, state )
assert( bit.band( heliCmd.buttons, IN_JUMP ) ~= 0, "pilot climbs when forward obstacle detected" )
assert( heliCmd.forward == 0, "pilot halts forward push when close to obstacle" )

-- 3. Ground driver whiskers steer around an ahead blockage toward clearer side.
bot.seat = jeep
jeep.driver = bot
state.vehicle = { body = jeep, seat = jeep, role = "driver", enteredAt = now, lastCheck = now }
traceFn = function( t )
	local dx, dy = t.endpos.x - t.start.x, t.endpos.y - t.start.y
	if math.abs( dy ) < 20 and dx > 0 then return { Hit = true, Fraction = 0.3 } end
	if dy < -50 then return { Hit = true, Fraction = 0.4 } end -- right side blocked
	return { Hit = false } -- left side clear
end
local driveCmd = newCommand()
CON.BotVehicles.Drive( bot, driveCmd, state )
assert( bit.band( driveCmd.buttons, IN_MOVELEFT ) ~= 0, "driver steers toward clearer left whisker" )

print( "Navmesh vehicle approach and map-agnostic pilot/driver avoidance passed" )
