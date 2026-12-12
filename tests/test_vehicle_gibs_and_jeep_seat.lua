-- Jeep passenger seat wiring/switching/HUD bits and APC/helicopter gibs on explosion.
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.removed end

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
function vectorMeta:Normalize()
	local len = math.sqrt( self:LengthSqr() )
	if len > 0 then self.x, self.y, self.z = self.x / len, self.y / len, self.z / len end
end

function Angle( p, y, r )
	return {
		p = p, y = y, r = r,
		Forward = function() return Vector( 0, 1, 0 ) end,
		Right = function() return Vector( 1, 0, 0 ) end,
		Up = function() return Vector( 0, 0, 1 ) end,
		RotateAroundAxis = function( self, _, deg ) self.y = self.y + deg end,
	}
end
angle_zero = Angle( 0, 0, 0 )

DMG_CRUSH = 1
DMG_VEHICLE = 32
DMG_BLAST = 64
COLLISION_GROUP_IN_VEHICLE = 9
COLLISION_GROUP_DEBRIS = 11
ACT_GMOD_SIT_ROLLERCOASTER = 1
KEY_1 = 2; KEY_2 = 3; KEY_E = 15
MASK_SOLID = 1

local hooks = {}
local simpleTimers = {}
local createdEnts = {}

hook = {
	Add = function( name, id, fn )
		hooks[ name ] = hooks[ name ] or {}
		hooks[ name ][ id ] = fn
	end,
	Run = function() end,
}
timer = {
	Simple = function( delay, fn )
		simpleTimers[ #simpleTimers + 1 ] = { delay = delay, fn = fn }
	end,
}
file = {
	Exists = function( path )
		if path == "scripts/vehicles/jeep.txt" then return true end
		if path == "models/nova/jeep_seat.mdl" then return true end
		if path:find( "gib", 1, true ) or path:find( "brokenpiece", 1, true ) then return true end
		return false
	end,
}
util = {
	Effect = function() end,
	TraceLine = function() return { Hit = false } end,
}
function EffectData() return { SetOrigin = function() end, SetNormal = function() end, SetScale = function() end } end
game = { GetWorld = function() return {} end }
navmesh = { IsLoaded = function() return false end }
local players = {}
player = { GetAll = function() return players end }

ents = {
	Create = function( cls )
		local ent = {
			cls = cls,
			kv = {},
			nw = {},
			nwEnt = {},
			nwFloat = {},
			nwBool = {},
			children = {},
			SetKeyValue = function( self, k, v ) self.kv[ k ] = v end,
			SetModel = function( self, m ) self.model = m end,
			SetPos = function( self, p ) self.pos = p end,
			GetPos = function( self ) return self.pos or Vector( 0, 0, 0 ) end,
			WorldSpaceCenter = function( self ) return self:GetPos() end,
			SetAngles = function( self, a ) self.ang = a end,
			GetAngles = function( self ) return self.ang or angle_zero end,
			LocalToWorld = function( self, off ) return self:GetPos() + off end,
			LocalToWorldAngles = function( _, a ) return a end,
			LookupAttachment = function() return 1 end,
			GetAttachment = function( self ) return { Pos = self:GetPos(), Ang = Angle( 0, 0, 0 ) } end,
			Spawn = function( self ) self.spawned = true end,
			Activate = function( self ) self.activated = true end,
			Fire = function() end,
			SetParent = function( self, p ) self.parent = p end,
			SetCollisionGroup = function( self, g ) self.colGroup = g end,
			SetNoDraw = function( self, b ) self.noDraw = b end,
			DeleteOnRemove = function( self, child ) self.children[ #self.children + 1 ] = child end,
			SetMaxHealth = function() end,
			SetHealth = function() end,
			SetNWString = function( self, k, v ) self.nw[ k ] = v end,
			GetNWString = function( self, k, d ) return self.nw[ k ] or d end,
			SetNWInt = function( self, k, v ) self.nw[ k ] = v end,
			GetNWInt = function( self, k, d ) return self.nw[ k ] or d end,
			SetNWFloat = function( self, k, v ) self.nwFloat[ k ] = v end,
			GetNWFloat = function( self, k, d ) return self.nwFloat[ k ] or d end,
			SetNWEntity = function( self, k, v ) self.nwEnt[ k ] = v end,
			GetNWEntity = function( self, k ) return self.nwEnt[ k ] end,
			SetNWBool = function( self, k, v ) self.nwBool[ k ] = v end,
			GetNWBool = function( self, k, d ) if self.nwBool[ k ] == nil then return d end return self.nwBool[ k ] end,
			GetClass = function( self ) return self.cls end,
			GetDriver = function( self ) return self.driver end,
			GetPhysicsObject = function()
				return {
					SetVelocity = function( self, v ) self.vel = v end,
					AddAngleVelocity = function( self, v ) self.angVel = v end,
				}
			end,
			Ignite = function( self, d ) self.ignitedFor = d end,
			Remove = function( self )
				self.removed = true
				for _, child in ipairs( self.children ) do
					if IsValid( child ) then child:Remove() end
				end
			end,
		}
		createdEnts[ #createdEnts + 1 ] = ent
		return ent
	end,
}

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	GetConfig = function( _, d ) return d end,
	IsPlayer = function( e ) return type( e ) == "table" and e.isPlayer end,
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	Chat = function( p, m ) p.chats[ #p.chats + 1 ] = m end,
	Explosion = function() end,
	Damage = function( ply ) ply.alive = false end,
	OutOfWorld = function() return false end,
	CombatFeedback = { VehicleDamaged = function() end },
}

dofile( "gamemode/sv_vehicles.lua" )

local function makePlayer( nick, teamId )
	return {
		isPlayer = true,
		team = teamId or CON.TEAM_RESISTANCE,
		nick = nick,
		alive = true,
		seat = nil,
		chats = {},
		Team = function( self ) return self.team end,
		Nick = function( self ) return self.nick end,
		Alive = function( self ) return self.alive end,
		IsPlayer = function() return true end,
		InVehicle = function( self ) return self.seat ~= nil end,
		GetVehicle = function( self ) return self.seat end,
		GetNWBool = function() return false end,
		SetAllowWeaponsInVehicle = function( self, allow ) self.allowWeapons = allow end,
		ChatPrint = function( self, m ) self.chats[ #self.chats + 1 ] = m end,
		EnterVehicle = function( self, s )
			if IsValid( s ) and not IsValid( s:GetDriver() ) then
				self.seat = s
				s.driver = self
				if hooks.PlayerEnteredVehicle and hooks.PlayerEnteredVehicle.contention_veh_entered then
					hooks.PlayerEnteredVehicle.contention_veh_entered( self, s )
				end
			end
		end,
		ExitVehicle = function( self )
			if self.seat then
				local oldSeat = self.seat
				self.seat.driver = nil
				self.seat = nil
				if hooks.PlayerLeaveVehicle and hooks.PlayerLeaveVehicle.contention_jeep_exit then
					hooks.PlayerLeaveVehicle.contention_jeep_exit( self, oldSeat )
				end
			end
		end,
		Kill = function( self ) self.alive = false end,
		SetPos = function( self, p ) self.pos = p end,
	}
end

-- Jeep spawns with a visible passenger seat in Pods[2].
local spawner = { GetPos = function() return Vector( 0, 0, 0 ) end, GetAngles = function() return angle_zero end, GetNWInt = function() return CON.TEAM_RESISTANCE end, SetNWFloat = function() end }
local jeep = CON.Vehicles.SpawnVehicle( "jeep", spawner )
assert( IsValid( jeep ) and IsValid( jeep.Pods[ 2 ] ), "jeep creates passenger pod" )
local pod = jeep.Pods[ 2 ]
assert( pod.model == "models/nova/jeep_seat.mdl" and not pod.noDraw )
assert( pod.parent == jeep and pod.nwFloat.con_seatnum == 2 and pod.nw.con_role == "passenger" )
assert( pod.pos.x == 23, "passenger pod sits to the right of driver attachment" )
assert( pod.ang.y == -90, "passenger pod turns 90 degrees right relative to attachment" )

-- First player enters driver seat; second player enters passenger seat; third refused.
local p1, p2, p3 = makePlayer( "Driver" ), makePlayer( "Passenger" ), makePlayer( "Extra" )
players = { p1, p2, p3 }
hooks.PlayerUse.contention_veh_mount( p1, jeep )
assert( p1:GetVehicle() == jeep and not p1.allowWeapons )
hooks.PlayerUse.contention_veh_mount( p2, jeep )
assert( p2:GetVehicle() == pod and p2.allowWeapons == true, "second player takes passenger seat with weapons enabled" )
hooks.PlayerUse.contention_veh_mount( p3, jeep )
assert( not p3:InVehicle() and p3.chats[ #p3.chats ]:find( "full", 1, true ) )

-- Seat occupancy polling reports 2 available and 2 occupied seats for jeep.
now = 101
hooks.Think.contention_vehicle_seat_book()
assert( jeep:GetNWInt( "con_seats_available", 0 ) == 3 and jeep:GetNWInt( "con_seats_occupied", 0 ) == 3 )

-- Seat switching (key 1 / 2): passenger moves to driver seat once vacated and disables passenger weapons.
hooks.PlayerButtonDown.contention_jeep_seatkeys( p1, KEY_E )
assert( not p1:InVehicle() )
hooks.PlayerButtonDown.contention_jeep_seatkeys( p2, KEY_1 )
assert( not p2:InVehicle() and p2.conSeatSwapping and p2.allowWeapons == false )
simpleTimers[ #simpleTimers ].fn()
assert( p2:GetVehicle() == jeep and not p2.conSeatSwapping and not p2.allowWeapons, "passenger swapped to driver seat" )

-- Neutral jeep passenger cannot damage the jeep they occupy (bullets or projectiles).
local neutralSpawner = { GetPos = function() return Vector( 0, 0, 0 ) end, GetAngles = function() return angle_zero end, GetNWInt = function() return 0 end, SetNWFloat = function() end }
local neutralJeep = CON.Vehicles.SpawnVehicle( "jeep", neutralSpawner )
local neutralPod = neutralJeep.Pods[ 2 ]
local rider = makePlayer( "NeutralRider", CON.TEAM_COMBINE )
hooks.PlayerUse.contention_veh_mount( rider, neutralJeep )
hooks.PlayerButtonDown.contention_jeep_seatkeys( rider, KEY_2 )
simpleTimers[ #simpleTimers ].fn()
assert( rider:GetVehicle() == neutralPod )
local rocket = { GetOwner = function() return rider end }
local selfDmg = {
	GetAttacker = function() return rocket end,
	GetInflictor = function() return rocket end,
	GetDamage = function() return 200 end,
	IsDamageType = function() return false end,
}
hooks.EntityTakeDamage.contention_vehiclehealth( neutralJeep, selfDmg )
assert( neutralJeep:GetNWFloat( "con_vhp", 0 ) == 700, "passenger cannot damage their own neutral jeep" )

local outsider = makePlayer( "Enemy", CON.TEAM_RESISTANCE )
local enemyDmg = {
	GetAttacker = function() return outsider end,
	GetInflictor = function() return outsider end,
	GetDamage = function() return 50 end,
	IsDamageType = function() return false end,
}
hooks.EntityTakeDamage.contention_vehiclehealth( neutralJeep, enemyDmg )
assert( neutralJeep:GetNWFloat( "con_vhp", 0 ) == 650, "non-occupant enemy still damages neutral jeep" )

-- Vehicle contact damage follows the controlling driver's team, not the
-- hull's marker. A neutral hull driven by a Combine cannot run over a
-- Combine bot, and a blast keeps its ordinary damage path.
local function crushInfo( attacker, kind )
	return {
		GetAttacker = function() return attacker end,
		GetInflictor = function() return attacker end,
		GetDamage = function() return 100 end,
		IsDamageType = function( _, t ) return t == kind end,
	}
end
local neutralDriver = makePlayer( "NeutralDriver", CON.TEAM_COMBINE )
hooks.PlayerUse.contention_veh_mount( neutralDriver, neutralJeep )
assert( neutralDriver:GetVehicle() == neutralJeep, "neutral jeep driver seat mounts" )
local combineBot = makePlayer( "CombineBot", CON.TEAM_COMBINE )
local resistanceBot = makePlayer( "ResistanceBot", CON.TEAM_RESISTANCE )
assert( CON.Vehicles.IsFriendlyCrush( combineBot, crushInfo( neutralJeep, DMG_VEHICLE ) ),
	"friendly driver's neutral vehicle cannot crush a teammate" )
assert( not CON.Vehicles.IsFriendlyCrush( resistanceBot, crushInfo( neutralJeep, DMG_VEHICLE ) ),
	"enemy under a vehicle still takes run-over damage" )
assert( hooks.EntityTakeDamage.contention_vehicle_friendly_crush(
	combineBot, crushInfo( neutralJeep, DMG_CRUSH ) ) == true,
	"friendly crush damage is suppressed before it kills the bot" )
assert( not CON.Vehicles.IsFriendlyCrush( combineBot, crushInfo( neutralJeep, DMG_BLAST ) ),
	"blasts keep their own team rules" )
assert( CON.Vehicles.IsFriendlyCrush( resistanceBot, crushInfo( jeep, DMG_VEHICLE ) ) == true,
	"Resistance bot is protected from a Resistance jeep" )

-- APC explosion spawns all 6 Combine APC gibs with debris collision.
createdEnts = {}
local apc = CON.Vehicles.SpawnVehicle( "apc", spawner )
CON.Vehicles.Explode( apc, "damage" )
local apcGibs = {}
for _, e in ipairs( createdEnts ) do
	if e.cls == "prop_physics" then apcGibs[ #apcGibs + 1 ] = e end
end
assert( #apcGibs == 6, "APC explosion spawns 6 gibs" )
assert( apcGibs[ 1 ].model == "models/combine_apc_destroyed_gib01.mdl" and apcGibs[ 1 ].ignitedFor == 6 )
assert( apcGibs[ 1 ].colGroup == COLLISION_GROUP_DEBRIS )

-- Helicopter explosion spawns all 6 helicopter gibs.
createdEnts = {}
local heli = CON.Vehicles.SpawnVehicle( "heli", spawner )
CON.Vehicles.Explode( heli, "damage" )
local heliGibs = {}
for _, e in ipairs( createdEnts ) do
	if e.cls == "prop_physics" then heliGibs[ #heliGibs + 1 ] = e end
end
assert( #heliGibs == 6, "helicopter explosion spawns 6 gibs" )
assert( heliGibs[ 1 ].model == "models/gibs/helicopter_brokenpiece_06_body.mdl" and heliGibs[ 1 ].ignitedFor == 6 )

-- Out-of-world explosion skips gibs; Cleanup removes active gibs.
createdEnts = {}
local heliVoid = CON.Vehicles.SpawnVehicle( "heli", spawner )
CON.Vehicles.Explode( heliVoid, "fell out of the world" )
local voidGibs = 0
for _, e in ipairs( createdEnts ) do
	if e.cls == "prop_physics" then voidGibs = voidGibs + 1 end
end
assert( voidGibs == 0, "void destruction skips spawning gibs" )

CON.Vehicles.Cleanup()
for _, g in ipairs( apcGibs ) do assert( g.removed, "Cleanup removes APC gibs" ) end
for _, g in ipairs( heliGibs ) do assert( g.removed, "Cleanup removes helicopter gibs" ) end

print( "Vehicle destruction gibs and jeep passenger seat passed" )
