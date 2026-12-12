-- Bot vehicle boarding, driving, gunnery, exit, and seat reservations.
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2, TEAM_NONE = 0 }
CON.Bots = { bots = {} }
CON.Bots.FindTarget = function() return nil end
CON.Vehicles = { Live = {} }
function IsValid( entity ) return type( entity ) == "table" and not entity.invalid end
local now = 0
function CurTime() return now end
math.NormalizeAngle = function( angle ) return ( angle + 180 ) % 360 - 180 end
math.AngleDifference = function( first, second ) return math.NormalizeAngle( first - second ) end

local vector = {}
vector.__index = vector
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vector ) end
function vector.__add( first, second ) return Vector( first.x + second.x, first.y + second.y, first.z + second.z ) end
function vector.__sub( first, second ) return Vector( first.x - second.x, first.y - second.y, first.z - second.z ) end
function vector.__mul( value, scale ) return Vector( value.x * scale, value.y * scale, value.z * scale ) end
function vector:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function vector:Length() return math.sqrt( self:LengthSqr() ) end
function vector:Distance( other ) return ( self - other ):Length() end
function vector:GetNormalized()
	local length = self:Length()
	return length > 0 and self * ( 1 / length ) or Vector( 0, 0, 0 )
end
function vector:Angle() return Angle( 0, math.deg( math.atan2( self.y, self.x ) ), 0 ) end
function Angle( pitch, yaw, roll )
	return {
		pitch = pitch, yaw = yaw, roll = roll, p = pitch, y = yaw, r = roll,
		Forward = function( self )
			local radians = math.rad( self.yaw )
			return Vector( math.cos( radians ), math.sin( radians ), 0 )
		end,
	}
end
function LerpAngle( _, _, target ) return target end
bit = require( "bit" )
IN_FORWARD = 1; IN_SPEED = 2; IN_JUMP = 4; IN_DUCK = 8; IN_ATTACK = 16
MASK_SOLID_BRUSHONLY = 1
util = { TraceLine = function() return { Hit = false } end }

dofile( "gamemode/sv_bot_vehicles.lua" )

local function newSeat()
	local seat = { driver = nil, networkEntities = {}, networkAngles = {} }
	function seat:GetDriver() return self.driver end
	function seat:AddDriver( driver ) self.driver = driver end
	function seat:RemoveDriver() self.driver = nil end
	function seat:GetNWEntity( key ) return self.networkEntities[ key ] end
	function seat:SetNWEntity( key, value ) self.networkEntities[ key ] = value end
	function seat:GetNWAngle( key ) return self.networkAngles[ key ] end
	function seat:SetNWAngle( key, value ) self.networkAngles[ key ] = value end
	return seat
end

local function newVehicle( kind, teamId, position, health )
	local vehicle = newSeat()
	vehicle.kind = kind
	vehicle.position = position or Vector( 0, 0, 0 )
	vehicle.networkStrings = { con_vehtype = kind }
	vehicle.networkFloats = { con_vhp = health or 1000, con_vhpmax = 1000 }
	vehicle.networkInts = { con_owner = teamId }
	vehicle.Pods = {}
	function vehicle:GetPos() return self.position end
	function vehicle:WorldSpaceCenter() return self.position end
	function vehicle:GetVelocity() return Vector( 0, 0, 0 ) end
	function vehicle:GetNWString( key, fallback )
		local value = self.networkStrings[ key ]
		if value == nil then return fallback end
		return value
	end
	function vehicle:GetNWFloat( key, fallback )
		local value = self.networkFloats[ key ]
		if value == nil then return fallback end
		return value
	end
	function vehicle:GetNWInt( key, fallback )
		local value = self.networkInts[ key ]
		if value == nil then return fallback end
		return value
	end
	return vehicle
end

local function newBot( teamId, position )
	local entity = {
		team = teamId,
		position = position or Vector( 0, 0, 0 ),
		seat = nil,
		eyeAngle = Angle( 0, 0, 0 ),
		onGround = true,
		runSpeed = 300,
	}
	function entity:Team() return self.team end
	function entity:GetPos() return self.position end
	function entity:EyePos() return self.position end
	function entity:SetEyeAngles( angle ) self.eyeAngle = angle end
	function entity:GetRunSpeed() return self.runSpeed end
	function entity:InVehicle() return self.seat ~= nil end
	function entity:GetVehicle() return self.seat end
	function entity:EnterVehicle( seat )
		self.seat = seat
		if seat.AddDriver then seat:AddDriver( self ) end
	end
	function entity:ExitVehicle()
		if self.seat and self.seat.RemoveDriver then self.seat:RemoveDriver( self ) end
		self.seat = nil
	end
	function entity:OnGround() return self.onGround end
	return entity
end

local function newCommand()
	return {
		buttons = 0,
		forward = 0,
		side = 0,
		ClearButtons = function( self ) self.buttons = 0 end,
		ClearMovement = function( self ) self.forward = 0; self.side = 0 end,
		SetViewAngles = function( self, angle ) self.angle = angle end,
		SetForwardMove = function( self, value ) self.forward = value end,
		SetSideMove = function( self, value ) self.side = value end,
		GetButtons = function( self ) return self.buttons end,
		SetButtons = function( self, value ) self.buttons = value end,
	}
end

local function newGoal( position )
	return { GetPos = function() return position end }
end

-- Role mapping covers all three live vehicle types.
local apc = newVehicle( "apc", CON.TEAM_COMBINE, Vector( 300, 0, 0 ) )
apc.engine = newSeat()
apc.engine:SetNWEntity( "con_vehicle", apc )
apc.Pods[ 2 ] = newSeat(); apc.Pods[ 2 ]:SetNWEntity( "con_vehicle", apc )
apc.Pods[ 3 ] = newSeat(); apc.Pods[ 3 ]:SetNWEntity( "con_vehicle", apc )
assert( CON.BotVehicles.Role( apc, apc.engine ) == "driver" )
assert( CON.BotVehicles.Role( apc, apc.Pods[ 2 ] ) == "gunner" )
assert( CON.BotVehicles.Role( apc, apc.Pods[ 3 ] ) == "passenger" )

local helicopter = newVehicle( "heli", CON.TEAM_COMBINE, Vector( 300, 0, 0 ) )
helicopter.Pods[ 1 ] = newSeat(); helicopter.Pods[ 1 ]:SetNWEntity( "con_vehicle", helicopter )
helicopter.Pods[ 2 ] = newSeat(); helicopter.Pods[ 2 ]:SetNWEntity( "con_vehicle", helicopter )
assert( CON.BotVehicles.Role( helicopter, helicopter.Pods[ 1 ] ) == "pilot" )
assert( CON.BotVehicles.Role( helicopter, helicopter.Pods[ 2 ] ) == "gunner" )

local jeep = newVehicle( "jeep", CON.TEAM_COMBINE, Vector( 300, 0, 0 ) )
jeep.Pods[ 2 ] = newSeat(); jeep.Pods[ 2 ]:SetNWEntity( "con_vehicle", jeep )
assert( CON.BotVehicles.Role( jeep, jeep ) == "driver" )
assert( CON.BotVehicles.Role( jeep, jeep.Pods[ 2 ] ) == "passenger" )

-- A far goal and a nearby friendly APC make the bot approach the APC.
CON.Vehicles.Live[ apc ] = { hp = 1000, maximum = 1000 }
local goal = newGoal( Vector( 3000, 0, 0 ) )
local driver = newBot( CON.TEAM_COMBINE, Vector( 250, 0, 0 ) )
local driverState = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
CON.Bots.bots[ driver ] = driverState
assert( CON.BotVehicles.Update( driver, driverState ) == true )
assert( driverState.vehicleApproach == apc )

local approachCommand = newCommand()
assert( CON.BotVehicles.DriveApproach( driver, approachCommand, driverState ) == true )
assert( driver:InVehicle() and driver:GetVehicle() == apc.engine )
assert( driverState.vehicle.body == apc and driverState.vehicle.role == "driver" )
assert( driverState.vehicleApproach == nil )

assert( CON.BotVehicles.Update( driver, driverState ) == true )
local driveCommand = newCommand()
CON.BotVehicles.Drive( driver, driveCommand, driverState )
assert( driveCommand.forward == 300 )
assert( bit.band( driveCommand.buttons, IN_FORWARD ) ~= 0 )
assert( apc.engine.con_aim ~= nil and apc.engine.con_aim_owner == driver )

-- The bot stops the throttle near the goal and then releases the seat.
driver.position = Vector( 2900, 0, 0 )
local brakeCommand = newCommand()
CON.BotVehicles.Drive( driver, brakeCommand, driverState )
assert( brakeCommand.forward == 0 )
assert( bit.band( brakeCommand.buttons, IN_FORWARD ) == 0 )
assert( CON.BotVehicles.Update( driver, driverState ) == true )
assert( not driver:InVehicle() )
assert( driverState.vehicle == nil )
assert( driverState.vehicleCooldown > now )

-- Enemy and damaged vehicles are not usable.
CON.Vehicles.Live = {}
CON.Bots.bots = {}
local enemy = newVehicle( "apc", CON.TEAM_RESISTANCE, Vector( 300, 0, 0 ) )
enemy.engine = newSeat()
enemy.engine:SetNWEntity( "con_vehicle", enemy )
CON.Vehicles.Live[ enemy ] = { hp = 1000, maximum = 1000 }
local cautious = newBot( CON.TEAM_COMBINE, Vector( 250, 0, 0 ) )
local cautiousState = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
assert( CON.BotVehicles.Update( cautious, cautiousState ) == false )
assert( cautiousState.vehicleApproach == nil )

CON.Vehicles.Live = {}
local damaged = newVehicle( "apc", CON.TEAM_COMBINE, Vector( 300, 0, 0 ), 100 )
damaged.engine = newSeat()
damaged.engine:SetNWEntity( "con_vehicle", damaged )
CON.Vehicles.Live[ damaged ] = { hp = 100, maximum = 1000 }
local wary = newBot( CON.TEAM_COMBINE, Vector( 250, 0, 0 ) )
local waryState = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
assert( CON.BotVehicles.Update( wary, waryState ) == false )

-- One free seat accepts one reservation.
CON.Vehicles.Live = {}
local reservedJeep = newVehicle( "jeep", CON.TEAM_COMBINE, Vector( 300, 0, 0 ) )
CON.Vehicles.Live[ reservedJeep ] = { hp = 1000, maximum = 1000 }
local firstBot = newBot( CON.TEAM_COMBINE, Vector( 250, 0, 0 ) )
local secondBot = newBot( CON.TEAM_COMBINE, Vector( 260, 0, 0 ) )
local firstState = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
local secondState = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
CON.Bots.bots[ firstBot ] = firstState
CON.Bots.bots[ secondBot ] = secondState
assert( CON.BotVehicles.Update( firstBot, firstState ) == true )
assert( CON.BotVehicles.Update( secondBot, secondState ) == false )

-- A helicopter gunner aims and fires the seat weapon.
CON.Vehicles.Live = {}
CON.Bots.bots = {}
local gunnerHelicopter = newVehicle( "heli", CON.TEAM_COMBINE, Vector( 300, 0, 0 ) )
gunnerHelicopter.Pods[ 1 ] = newSeat(); gunnerHelicopter.Pods[ 1 ]:SetNWEntity( "con_vehicle", gunnerHelicopter )
gunnerHelicopter.Pods[ 2 ] = newSeat(); gunnerHelicopter.Pods[ 2 ]:SetNWEntity( "con_vehicle", gunnerHelicopter )
CON.Vehicles.Live[ gunnerHelicopter ] = { hp = 1000, maximum = 1000 }
local gunner = newBot( CON.TEAM_COMBINE, Vector( 250, 0, 0 ) )
gunner:EnterVehicle( gunnerHelicopter.Pods[ 2 ] )
local enemyTarget = {
	IsPlayer = function() return true end,
	GetPos = function() return Vector( 1000, 0, 0 ) end,
	WorldSpaceCenter = function() return Vector( 1000, 0, 0 ) end,
}
CON.Bots.FindTarget = function() return enemyTarget end
local gunnerState = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
CON.Bots.bots[ gunner ] = gunnerState
assert( CON.BotVehicles.Update( gunner, gunnerState ) == true )
assert( gunnerState.vehicle.role == "gunner" )
local gunnerCommand = newCommand()
CON.BotVehicles.Drive( gunner, gunnerCommand, gunnerState )
assert( bit.band( gunnerCommand.buttons, IN_ATTACK ) ~= 0 )
assert( gunnerHelicopter.Pods[ 2 ].con_aim ~= nil )
assert( gunnerHelicopter.Pods[ 2 ].con_aim_owner == gunner )

-- An APC gunner publishes the aim to the engine body for the turret.
CON.Vehicles.Live = {}
CON.Bots.bots = {}
local apcGunnerVehicle = newVehicle( "apc", CON.TEAM_COMBINE, Vector( 300, 0, 0 ) )
apcGunnerVehicle.engine = newSeat()
apcGunnerVehicle.engine:SetNWEntity( "con_vehicle", apcGunnerVehicle )
apcGunnerVehicle.Pods[ 2 ] = newSeat()
apcGunnerVehicle.Pods[ 2 ]:SetNWEntity( "con_vehicle", apcGunnerVehicle )
CON.Vehicles.Live[ apcGunnerVehicle ] = { hp = 1000, maximum = 1000 }
local apcGunner = newBot( CON.TEAM_COMBINE, Vector( 250, 0, 0 ) )
apcGunner:EnterVehicle( apcGunnerVehicle.Pods[ 2 ] )
local apcGunnerState = { goalEnt = goal, aimAng = Angle( 0, 0, 0 ) }
CON.Bots.bots[ apcGunner ] = apcGunnerState
assert( CON.BotVehicles.Update( apcGunner, apcGunnerState ) == true )
assert( apcGunnerState.vehicle.role == "gunner" )
local apcGunCommand = newCommand()
CON.BotVehicles.Drive( apcGunner, apcGunCommand, apcGunnerState )
assert( apcGunnerVehicle.Pods[ 2 ].con_aim ~= nil )
assert( apcGunnerVehicle.engine:GetNWAngle( "con_gunaim" ) ~= nil )
assert( bit.band( apcGunCommand.buttons, IN_ATTACK ) ~= 0 )

-- A dead bot clears its vehicle state.
CON.Bots.FindTarget = function() return nil end
CON.BotVehicles.Reset( gunner, gunnerState )
assert( gunnerState.vehicle == nil and gunnerState.vehicleApproach == nil )
CON.BotVehicles.Reset( apcGunner, apcGunnerState )
assert( apcGunnerState.vehicle == nil and apcGunnerState.vehicleApproach == nil )

-- Shipped config switch: disabled bot vehicles eject an already seated bot
-- and abandon an approach. With no config API at load time the module stays
-- enabled, so the earlier contracts run unchanged.
assert( CON.BotVehicles.IsEnabled(), "missing config keeps bot vehicles enabled for contracts" )
CON.GetConfig = function( key, fallback )
	if key == "BotVehicles" then return false end
	return fallback
end
local parkedVehicle = newVehicle( "jeep", CON.TEAM_COMBINE, Vector( 0, 0, 0 ) )
parkedVehicle:SetNWEntity( "con_vehicle", parkedVehicle )
CON.Vehicles.Live[ parkedVehicle ] = { hp = 1000, maximum = 1000 }
local parkedBot = newBot( CON.TEAM_COMBINE, Vector( 0, 0, 0 ) )
parkedBot:EnterVehicle( parkedVehicle )
local parkedState = {
	vehicle = { body = parkedVehicle, seat = parkedVehicle, role = "driver" },
	vehicleApproach = parkedVehicle,
}
assert( CON.BotVehicles.Update( parkedBot, parkedState ) == false )
assert( not parkedBot:InVehicle(), "disabled module ejects a seated bot" )
assert( parkedState.vehicle == nil and parkedState.vehicleApproach == nil,
	"disabled module clears the bot's vehicle state" )
local approachState = { vehicleApproach = parkedVehicle, vehicleApproachUntil = now + 5 }
assert( CON.BotVehicles.DriveApproach( parkedBot, newCommand(), approachState ) == false )
assert( approachState.vehicleApproach == nil, "disabled module abandons a vehicle approach" )

print( "Bot vehicle contracts passed" )
