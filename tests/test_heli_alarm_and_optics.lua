-- Helicopter damage alarms and BF4-style FPV gunner optics shader/HUD.
local now = 100
function CurTime() return now end
function FrameTime() return 0.05 end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function IsFirstTimePredicted() return true end
function math.Clamp( v, lo, hi ) return math.max( lo, math.min( hi, v ) ) end
function math.NormalizeAngle( a ) return ( a + 180 ) % 360 - 180 end
function math.AngleDifference( a, b ) return math.NormalizeAngle( a - b ) end
function math.Approach( cur, target, delta )
	if cur < target then return math.min( cur + delta, target ) end
	if cur > target then return math.max( cur - delta, target ) end
	return cur
end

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
function vectorMeta:DistToSqr( o ) return ( self - o ):LengthSqr() end
function vectorMeta:Distance( o ) return math.sqrt( self:DistToSqr( o ) ) end
function vectorMeta:Dot( o ) return self.x * o.x + self.y * o.y + self.z * o.z end
function vectorMeta:Angle() return Angle( 0, math.deg( math.atan2( self.y, self.x ) ), 0 ) end
function LerpVector( t, a, b ) return a + ( b - a ) * t end

function Angle( p, y, r )
	return {
		p = p, y = y, r = r, pitch = p, yaw = y,
		Forward = function() return Vector( 1, 0, 0 ) end,
		Right = function() return Vector( 0, -1, 0 ) end,
		Up = function() return Vector( 0, 0, 1 ) end,
	}
end
function LerpAngle( _, _, b ) return b end
function Color( r, g, b, a ) return { r = r, g = g, b = b, a = a } end

KEY_1 = 2; KEY_2 = 3; KEY_E = 15; KEY_R = 28; KEY_LSHIFT = 79
IN_ATTACK = 1; IN_ATTACK2 = 2
MASK_SOLID_BRUSHONLY = 2; MASK_SHOT = 1
MOVETYPE_VPHYSICS = 6; SOLID_VPHYSICS = 6; COLLISION_GROUP_NONE = 0
TEXT_ALIGN_LEFT = 0; TEXT_ALIGN_CENTER = 1; TEXT_ALIGN_TOP = 3; TEXT_ALIGN_BOTTOM = 4

local srcFile = assert( io.open( "gamemode/entities/contention_veh_heli.lua", "r" ) )
local src = srcFile:read( "*a" )
srcFile:close()

-- 1. Test server-side damaged and critical alarms in ENT:Think and OnRemove.
SERVER = true; CLIENT = false
function AddCSLuaFile() end
local alarmEmits = {}
local createdSounds = {}
function CreateSound( _, path )
	local patch = {
		path = path,
		playing = false,
		Play = function( self ) self.playing = true end,
		Stop = function( self ) self.playing = false end,
		ChangePitch = function() end,
	}
	createdSounds[ path ] = patch
	return patch
end
hook = { Add = function() end }
timer = { Simple = function() end }
util = { AddNetworkString = function() end, TraceLine = function() return { Hit = true, Fraction = 1, HitPos = Vector( 0, 0, 0 ) } end }
net = { Receive = function() end }
player = { GetAll = function() return {} end }
CON = {
	Vehicles = { Live = {}, IsLive = function() return false end },
	VehicleBurn = function() end,
}

ENT = {}
dofile( "gamemode/entities/contention_veh_heli.lua" )

local pilot = {
	Alive = function() return true end,
	KeyDown = function() return false end,
	EyeAngles = function() return Angle( 0, 0, 0 ) end,
	GetVehicle = function() return nil end,
	GetNWBool = function() return false end,
	GetPos = function() return Vector( 0, 0, 200 ) end,
	GetShootPos = function() return Vector( 0, 0, 200 ) end,
	GetAimVector = function() return Vector( 1, 0, 0 ) end,
	CollisionRulesChanged = function() end,
}
local heli = setmetatable( {
	nwFloat = { con_vhp = 1000, con_vhpmax = 1000 },
	nwBool = {},
	nwAng = {},
	Pods = { { GetDriver = function() return pilot end }, { GetDriver = function() return nil end } },
	GetNWFloat = function( self, k, d ) return self.nwFloat[ k ] or d end,
	SetNWFloat = function( self, k, v ) self.nwFloat[ k ] = v end,
	SetNWBool = function( self, k, v ) self.nwBool[ k ] = v end,
	GetNWBool = function( self, k, d ) return self.nwBool[ k ] or d end,
	SetNWAngle = function( self, k, v ) self.nwAng[ k ] = v end,
	GetNWBool = function( self, k, d ) return d end,
	GetNWInt = function() return 0 end,
	GetPos = function() return Vector( 0, 0, 200 ) end,
	GetAngles = function() return Angle( 0, 0, 0 ) end,
	WorldSpaceAABB = function() return Vector( -100, -100, 160 ), Vector( 100, 100, 260 ) end,
	LocalToWorld = function( _, p ) return p + Vector( 0, 0, 200 ) end,
	WorldToLocalAngles = function( _, a ) return a end,
	LocalToWorldAngles = function( _, a ) return a end,
	OBBMins = function() return Vector( -100, -100, -40 ) end,
	OBBMaxs = function() return Vector( 100, 100, 60 ) end,
	SetPoseParameter = function() end,
	InvalidateBoneCache = function() end,
	GetPhysicsObject = function()
		return {
			IsValid = function() return true end,
			EnableGravity = function() end,
			Wake = function() end,
			GetVelocity = function() return Vector( 0, 0, 0 ) end,
			SetVelocity = function() end,
			SetAngles = function() end,
		}
	end,
	IsOnFire = function() return false end,
	CollisionRulesChanged = function() end,
	LookupSequence = function() return 0 end,
	ResetSequence = function() end,
	SetPlaybackRate = function() end,
	SetCycle = function() end,
	GetCycle = function() return 0 end,
	FrameAdvance = function() end,
	SequenceDuration = function() return 1 end,
	NextThink = function() end,
	EmitSound = function( _, snd ) alarmEmits[ #alarmEmits + 1 ] = snd end,
}, { __index = ENT } )

heli.aimYaw = 0; heli.aimPitch = 0; heli.visRoll = 0
heli.nextShot = 0; heli.cannonHeat = 0; heli.cannonLockedUntil = 0
heli.nextTV = 0; heli.nextRocket = 0; heli.conGrounded = true
heli.conHadPilot = true; heli.conOccupiedUntil = 0

-- Full HP: no alarms.
heli:Think()
assert( #alarmEmits == 0 and not createdSounds[ "npc/attack_helicopter/aheli_crash_alert2.wav" ].playing )

-- 40% HP: plays damaged alarm klaxon, critical loop stays off.
now = 102
heli.nwFloat.con_vhp = 400
heli:Think()
assert( #alarmEmits == 1 and alarmEmits[ 1 ] == "npc/attack_helicopter/aheli_damaged_alarm1.wav" )
assert( not createdSounds[ "npc/attack_helicopter/aheli_crash_alert2.wav" ].playing )

-- 20% HP: activates critical looping crash alert.
now = 104
heli.nwFloat.con_vhp = 200
heli:Think()
assert( createdSounds[ "npc/attack_helicopter/aheli_crash_alert2.wav" ].playing, "critical HP starts crash alert loop" )

-- Repairing to 60% HP stops critical alarm; OnRemove also cleans up.
now = 106
heli.nwFloat.con_vhp = 600
heli:Think()
assert( not createdSounds[ "npc/attack_helicopter/aheli_crash_alert2.wav" ].playing, "repair above 25% stops crash alert" )

heli.nwFloat.con_vhp = 150
heli:Think()
assert( createdSounds[ "npc/attack_helicopter/aheli_crash_alert2.wav" ].playing )
heli:OnRemove()
assert( heli.criticalAlarmSound == nil, "OnRemove stops and clears alarm sound" )

-- 2. Test client FPV gunner shader, mode cycling, zoom toggle, and HUDPaint.
SERVER = false; CLIENT = true
local clientHooks = {}
hook = { Add = function( ev, name, fn ) clientHooks[ name ] = fn end }
CreateClientConVar = function() return { GetBool = function() return true end } end
Material = function( m ) return { name = m } end
surface = {
	PlaySound = function() end,
	SetDrawColor = function() end,
	DrawLine = function() end,
	DrawRect = function() end,
	DrawOutlinedRect = function() end,
}
draw = { SimpleText = function() end }
function ScrW() return 1920 end
function ScrH() return 1080 end

local colorMods, sharpens, overlays = {}, {}, {}
DrawColorModify = function( t ) colorMods[ #colorMods + 1 ] = t end
DrawSharpen = function( c ) sharpens[ #sharpens + 1 ] = c end
DrawMaterialOverlay = function( m ) overlays[ #overlays + 1 ] = m end

local overrides = {}
render = {
	SuppressEngineLighting = function() end,
	MaterialOverride = function( m ) overrides[ #overrides + 1 ] = m end,
	SetColorModulation = function() end,
}
ents = { FindByClass = function() return {} end }

local body = {
	CannonMuzzle = Vector( 130, 0, -8 ),
	GetClass = function() return "contention_veh_heli" end,
	EntIndex = function() return 1 end,
	GetPos = function() return Vector( 0, 0, 500 ) end,
	GetAngles = function() return Angle( 0, 0, 0 ) end,
	LocalToWorld = function( _, p ) return p end,
	WorldToLocalAngles = function( _, a ) return a end,
	GetNWFloat = function( _, k, d ) return k == "con_vhp" and 400 or d end,
	GetNWBool = function( _, k, d ) return d end,
}
local gunnerSeat = {
	GetNWEntity = function() return body end,
	GetNWString = function() return "gunner" end,
	GetNWFloat = function() return 2 end,
}
local pilotSeat = {
	GetNWEntity = function() return body end,
	GetNWString = function() return "pilot" end,
	GetNWFloat = function() return 1 end,
}
local lp = {
	seat = gunnerSeat,
	Alive = function() return true end,
	InVehicle = function( self ) return self.seat ~= nil end,
	GetVehicle = function( self ) return self.seat end,
	GetNWBool = function() return false end,
	EyeAngles = function() return Angle( 0, 0, 0 ) end,
	GetPos = function() return Vector( 0, 0, 500 ) end,
	Team = function() return 1 end,
}
function LocalPlayer() return lp end
local enemyPlayer = {
	draws = 0,
	Alive = function() return true end,
	Team = function() return 2 end,
	GetNWBool = function() return false end,
	GetPos = function() return Vector( 500, 0, 0 ) end,
	DrawModel = function( self ) self.draws = self.draws + 1 end,
}
player = { GetAll = function() return { lp, enemyPlayer } end }

CON = {
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	VehicleViewAim = function() return Angle( 0, 0, 0 ) end,
	VehicleOrbitView = function() return {} end,
}

ENT = {}
dofile( "gamemode/entities/contention_veh_heli.lua" )

-- Default mode is FLIR thermal: desaturates world and draws thermal heat signatures.
clientHooks.contention_heli_gunner_shader()
assert( #colorMods == 1 and colorMods[ 1 ]["$pp_colour_colour"] == 0, "default gunner shader applies FLIR thermal" )
clientHooks.contention_heli_gunner_thermal( false, false )
assert( enemyPlayer.draws == 1 and overrides[ 1 ].name == "models/debug/debugwhite", "thermal draws enemy heat signature" )
clientHooks.contention_heli_gunner_hud()

-- KEY_R cycles to IRNV; KEY_LSHIFT toggles 2.2x zoom in CalcView.
clientHooks.contention_heli_gunner_optics( lp, KEY_R )
clientHooks.contention_heli_gunner_shader()
assert( colorMods[ 2 ]["$pp_colour_mulg"] > colorMods[ 2 ]["$pp_colour_mulr"], "second mode applies soft green IRNV tint" )
assert( #overlays == 0, "FLIR and IRNV keep noise overlays off" )

clientHooks.contention_heli_gunner_optics( lp, KEY_R )
clientHooks.contention_heli_gunner_shader()
assert( #overlays == 1 and overlays[ 1 ] == "effects/combine_binocoverlay", "STD OPTIC restores combine_binocoverlay" )

clientHooks.contention_heli_gunner_optics( lp, KEY_LSHIFT )
local zoomed = clientHooks.contention_heli_3rdperson( lp, nil, nil, 90 )
assert( zoomed.fov < 50, "Shift toggles gunner zoom" )

-- Switching to pilot seat suppresses gunner shader/HUD and resets zoom.
lp.seat = pilotSeat
clientHooks.contention_heli_gunner_reset()
assert( CON.HeliGunnerZoom == false, "leaving gunner seat resets zoom" )
local before = #colorMods
clientHooks.contention_heli_gunner_shader()
assert( #colorMods == before, "pilot seat does not render gunner shader" )

print( "Helicopter damage alarms and FPV gunner optics shader/HUD passed" )
