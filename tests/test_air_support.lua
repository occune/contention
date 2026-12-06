-- Gunship fly-in corridor probing, immediate relations, movetype lock during
-- transit, voice dispatch, arrival timer, and cleanup.
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.removed end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z )
	return setmetatable( { x = x, y = y, z = z }, vectorMeta )
end
function vectorMeta.__add( a, b )
	return Vector( a.x + b.x, a.y + b.y, a.z + b.z )
end

function Angle( p, y, r ) return { p = p, y = y, r = r } end
MASK_SOLID_BRUSHONLY = 2
MOVETYPE_NONE = 0
MOVETYPE_FLY = 4
CHAN_VOICE = 2
D_LI = 3
D_HT = 1
D_NT = 4

local hooks = {}
local timers = {}
local simpleTimers = {}
local blockedAll = false
local relationsCalled = {}
local vehicleRelationsCalled = {}
local broadcasts = {}
local netWrite = nil

hook = { Add = function( name, _, fn ) hooks[ name ] = fn end }
timer = {
	Create = function( name, _, _, fn ) timers[ name ] = fn end,
	Simple = function( delay, fn ) simpleTimers[ #simpleTimers + 1 ] = { delay = delay, fn = fn } end,
}
net = {
	Start = function( name ) netWrite = { name = name } end,
	WriteString = function( val ) netWrite.path = val end,
	Broadcast = function() broadcasts[ #broadcasts + 1 ] = netWrite end,
}
util = {
	AddNetworkString = function() end,
	Effect = function() end,
	TraceHull = function( trace )
		if blockedAll and trace.endpos.z == trace.start.z then
			return { Hit = true, Fraction = 0.05, HitPos = trace.start }
		end
		return { Hit = false, Fraction = 1 }
	end,
}
function EffectData()
	return { SetOrigin = function() end, SetStart = function() end }
end

ents = {
	Create = function( cls )
		return {
			cls = cls,
			nw = {},
			fires = {},
			saveValues = {},
			posHistory = {},
			moveType = MOVETYPE_FLY,
			IsNPC = function() return true end,
			SetPos = function( self, p ) self.pos = p; self.posHistory[ #self.posHistory + 1 ] = p end,
			GetPos = function( self ) return self.pos end,
			SetAngles = function( self, a ) self.ang = a end,
			SetLocalVelocity = function( self, v ) self.vel = v end,
			SetSaveValue = function( self, k, v ) self.saveValues[ k ] = v end,
			SetMoveType = function( self, mt ) self.moveType = mt end,
			GetMoveType = function( self ) return self.moveType end,
			ClearEnemyMemory = function( self ) self.clearedMemory = true end,
			Spawn = function( self ) self.spawned = true end,
			Activate = function( self ) self.activated = true end,
			Fire = function( self, inp, val ) self.fires[ #self.fires + 1 ] = { inp, val } end,
			SetNWEntity = function( self, k, v ) self.nw[ k ] = v end,
			SetNWInt = function( self, k, v ) self.nw[ k ] = v end,
			Remove = function( self ) self.removed = true end,
		}
	end,
}

CON = {
	TEAM_COMBINE = 1,
	GetConfig = function( key, fallback )
		if key == "GunshipDuration" then return 90 end
		return fallback
	end,
	RelateNPCToPlayers = function( ent, teamId )
		relationsCalled[ #relationsCalled + 1 ] = { ent, teamId }
	end,
	RelateNPCToVehicles = function( ent, teamId, disp )
		vehicleRelationsCalled[ #vehicleRelationsCalled + 1 ] = { ent, teamId, disp }
	end,
	Chat = function() end,
	ChatAll = function() end,
}

dofile( "gamemode/sv_air_support.lua" )

local emitted = {}
local caller = {
	Team = function() return CON.TEAM_COMBINE end,
	GetPos = function() return Vector( -1000, 0, 0 ) end,
	EmitSound = function( _, path ) emitted[ #emitted + 1 ] = path end,
}

-- Clear sky: spawns off-station, locks MoveType during transit, applies
-- relations immediately, and plays soldier + Overwatch voice lines.
local gunship = CON.AirSupport.SpawnGunship( caller, Vector( 0, 0, 0 ) )
assert( IsValid( gunship ) )
assert( gunship.posHistory[ 1 ].x == 0 and gunship.posHistory[ 1 ].z == 900,
	"gunship spawns at stationPos first so engine home anchor is on station" )
assert( gunship.pos.x < -3000 and gunship.pos.z == 900, "gunship moves to fly-in start position before first snapshot" )
assert( gunship.moveType == MOVETYPE_NONE, "fly-in locks MoveType to prevent engine jitter" )
assert( #relationsCalled == 1 and relationsCalled[ 1 ][ 1 ] == gunship and relationsCalled[ 1 ][ 2 ] == CON.TEAM_COMBINE,
	"player relations apply immediately at spawn" )
assert( #vehicleRelationsCalled == 1 and vehicleRelationsCalled[ 1 ][ 3 ] == D_NT,
	"vehicle relations apply immediately at spawn" )
assert( gunship.clearedMemory, "enemy memory cleared at spawn" )
assert( emitted[ 1 ] == "npc/combine_soldier/vo/overwatchrequestskyshield.wav", "caller requests skyshield" )
assert( #simpleTimers == 1 and simpleTimers[ 1 ].delay == 2.0, "Overwatch response scheduled after caller line" )
simpleTimers[ 1 ].fn()
assert( #broadcasts == 1 and broadcasts[ 1 ].name == "con_overwatch_vo"
	and broadcasts[ 1 ].path == "npc/overwatch/cityvoice/fprison_airwatchdispatched.wav",
	"Overwatch airwatch dispatch broadcast runs globally" )

local entry = CON.AirSupport.active[ 1 ]
assert( not entry.arrived )

-- Step up to 4.5 seconds in 0.1s ticks: gunship advances ~3600u and arrives on station.
local arrivedAt = nil
for _ = 1, 45 do
	now = now + 0.1
	hooks.Think()
	if entry.arrived and not arrivedAt then arrivedAt = now end
end
assert( entry.arrived and arrivedAt, "gunship arrives on station after fly-in ticks" )
assert( math.abs( gunship.pos.x ) <= 120 and gunship.pos.z == 900, "gunship reaches station position" )
assert( gunship.saveValues.m_vecDesiredPosition == entry.stationPos, "desired position anchored to station on arrival" )
assert( gunship.moveType == MOVETYPE_FLY, "original MoveType restores on arrival" )
assert( math.abs( entry.expires - ( arrivedAt + 90 ) ) < 0.01, "station duration begins upon arrival" )
local patrolFired = false
for _, f in ipairs( gunship.fires ) do
	if f[ 1 ] == "StartPatrol" then patrolFired = true end
end
assert( patrolFired, "StartPatrol fires on arrival" )

-- After arrival, Lua stops calling SetPos so native AI controls movement cleanly.
local posAtArrival = Vector( gunship.pos.x, gunship.pos.y, gunship.pos.z )
now = now + 0.1
hooks.Think()
assert( gunship.pos.x == posAtArrival.x and gunship.pos.y == posAtArrival.y,
	"Lua stops overriding position once arrived on station" )

-- Expiry removes the gunship cleanly.
now = entry.expires
hooks.Think()
assert( gunship.removed and #CON.AirSupport.active == 0 )

-- Blocked sky fallback: spawns directly on station with native MoveType and StartPatrol.
blockedAll = true
now = 300
local indoor = CON.AirSupport.SpawnGunship( caller, Vector( 0, 0, 0 ) )
local indoorEntry = CON.AirSupport.active[ 1 ]
assert( indoor.pos.x == 0 and indoor.pos.y == 0 and indoor.pos.z == 900 )
assert( indoor.moveType == MOVETYPE_FLY and indoorEntry.arrived and indoorEntry.expires == 390 )

CON.AirSupport.Cleanup()
assert( indoor.removed and #CON.AirSupport.active == 0 )

<<<<<<< HEAD
-- Smoke call: the actual spawn is deferred so the gunship does not sit
-- visible waiting; it deploys just early enough to land ten seconds later.
blockedAll = false
now = 500
local timersBeforeSmoke = #simpleTimers
local emittedBeforeSmoke = #emitted
-- The smoke weapon plays the request on the throw, so the delayed gunship
-- deployment must not repeat it ten seconds later.
local smokeCall = CON.AirSupport.SpawnGunship( caller, Vector( 0, 0, 0 ), 10, true )
assert( smokeCall == nil, "delayed smoke call does not spawn a waiting gunship" )
assert( #emitted == emittedBeforeSmoke, "skipped caller line stays silent on the delayed deployment" )
assert( #CON.AirSupport.active == 0, "no gunship exists during the ten-second delay" )
assert( #simpleTimers == timersBeforeSmoke + 2, "delayed smoke call schedules dispatch and deploy timers" )
local deployTimer = simpleTimers[ #simpleTimers ]
assert( deployTimer.delay > 6 and deployTimer.delay < 6.2,
	"gunship deployment waits until just before the final approach" )

now = now + deployTimer.delay
deployTimer.fn()
assert( #CON.AirSupport.active == 1, "gunship deploys at the end of the delay" )
local smokeEntry = CON.AirSupport.active[ 1 ]
local smokeGunship = smokeEntry.ent
assert( IsValid( smokeGunship ) and smokeGunship.pos.x < -3400 and smokeGunship.pos.x > -3700,
	"smoke call uses the full approach corridor" )
assert( smokeGunship.moveType == MOVETYPE_NONE, "deployed smoke call starts its fly-in" )
local smokeArrivedAt = nil
for _ = 1, 40 do
	now = now + 0.1
	hooks.Think()
	if smokeEntry.arrived and not smokeArrivedAt then smokeArrivedAt = now end
end
assert( smokeEntry.arrived and smokeArrivedAt and math.abs( smokeArrivedAt - 510 ) < 0.21,
	"smoke call lands ten seconds after the call" )
CON.AirSupport.Cleanup()

print( "Gunship fly-in, smoke landing delay, relations, voice lines, arrival timer and cleanup passed" )
=======
print( "Gunship fly-in, immediate relations, voice lines, arrival timer and cleanup passed" )
>>>>>>> main
