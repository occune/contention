-- Squadmate spawning and squad-scoped deploy beacons.
local spawnFile = assert( io.open( "gamemode/sv_spawn.lua", "r" ) )
local spawnSource = spawnFile:read( "*a" )
spawnFile:close()

local gamemodeFile = assert( io.open( "gamemode/sv_gamemode.lua", "r" ) )
local gamemodeSource = gamemodeFile:read( "*a" )
gamemodeFile:close()

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z )
	return setmetatable( { x = x, y = y, z = z }, vectorMeta )
end
function vectorMeta.__add( a, b )
	return Vector( a.x + b.x, a.y + b.y, a.z + b.z )
end
function vectorMeta.__sub( a, b )
	return Vector( a.x - b.x, a.y - b.y, a.z - b.z )
end
function vectorMeta.__mul( a, s )
	if type( a ) == "number" then return Vector( s.x * a, s.y * a, s.z * a ) end
	return Vector( a.x * s, a.y * s, a.z * s )
end

function IsValid( ent )
	return type( ent ) == "table" and not ent.invalid
end

local now = 10
function CurTime() return now end

angle_zero = {}
function Angle( p, y, r ) return { p = p, y = y, r = r } end
MASK_SOLID = 1
MASK_SOLID_BRUSHONLY = 2
navmesh = { IsLoaded = function() return false end }

local allPlayers = {}
local beacons = {}
player = { GetAll = function() return allPlayers end }
ents = {
	FindByClass = function( cls )
		if cls == "contention_respawn_beacon" then return beacons end
		return {}
	end,
}
util = {
	TraceLine = function( trace )
		if trace.mask == MASK_SOLID_BRUSHONLY then return { Hit = false } end
		return {
			Hit = true,
			HitPos = Vector( trace.start.x, trace.start.y, 0 ),
			HitNormal = Vector( 0, 0, 1 ),
		}
	end,
	TraceHull = function() return { Hit = false } end,
}

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Register = { spawn = {} },
	Squads = { Names = { "Alpha", "Bravo", "Charlie" } },
	TeamName = function( teamId )
		return teamId == 1 and "Combine" or "Resistance"
	end,
	GetCapturePoints = function() return {} end,
}

assert( loadstring( spawnSource ) )()

local function makePlayer( index, nick, teamId, squadId, leader, pos, opts )
	opts = opts or {}
	return {
		idx = index,
		nick = nick,
		team = teamId,
		squad = squadId,
		leader = leader,
		alive = opts.alive ~= false,
		inVehicle = opts.inVehicle == true,
		editing = opts.editing == true,
		pos = pos,
		EntIndex = function( self ) return self.idx end,
		Nick = function( self ) return self.nick end,
		IsPlayer = function() return true end,
		GetClass = function() return "player" end,
		Alive = function( self ) return self.alive end,
		Team = function( self ) return self.team end,
		InVehicle = function( self ) return self.inVehicle end,
		GetPos = function( self ) return self.pos end,
		GetAngles = function() return angle_zero end,
		GetNWInt = function( self, key, fallback )
			if key == "con_squad" then return self.squad end
			return fallback
		end,
		GetNWBool = function( self, key, fallback )
			if key == "con_squad_leader" then return self.leader end
			if key == "con_editing" then return self.editing end
			return fallback
		end,
	}
end

local function makeSpawnBase( index, teamId, pos )
	return {
		idx = index,
		EntIndex = function( self ) return self.idx end,
		GetClass = function() return "contention_spawn_point" end,
		GetNWInt = function( _, key, fallback )
			if key == "con_team" then return teamId end
			return fallback
		end,
		GetPos = function() return pos end,
		GetAngles = function() return angle_zero end,
	}
end

local function makeBeacon( index, teamId, squadId, pos )
	return {
		idx = index,
		EntIndex = function( self ) return self.idx end,
		GetClass = function() return "contention_respawn_beacon" end,
		GetNWInt = function( _, key, fallback )
			if key == "con_owner" then return teamId end
			if key == "con_squad" then return squadId end
			return fallback
		end,
		GetPos = function() return pos end,
		GetAngles = function() return angle_zero end,
	}
end

local base = makeSpawnBase( 10, CON.TEAM_COMBINE, Vector( 0, 0, 0 ) )
CON.Register.spawn = { base }

local deadMe = makePlayer( 1, "Self", CON.TEAM_COMBINE, 1, false, Vector( 0, 0, 0 ), { alive = false } )
local leadMate = makePlayer( 2, "Zed", CON.TEAM_COMBINE, 1, true, Vector( 1200, 0, 0 ) )
local otherMate = makePlayer( 3, "Ada", CON.TEAM_COMBINE, 1, false, Vector( 1800, 0, 0 ) )
local pilotMate = makePlayer( 4, "Pilot", CON.TEAM_COMBINE, 1, false, Vector( 2200, 0, 0 ), { inVehicle = true } )
local editorMate = makePlayer( 5, "Editor", CON.TEAM_COMBINE, 1, false, Vector( 2400, 0, 0 ), { editing = true } )
local deadMate = makePlayer( 6, "Down", CON.TEAM_COMBINE, 1, false, Vector( 2600, 0, 0 ), { alive = false } )
local bravoMate = makePlayer( 7, "OtherSquad", CON.TEAM_COMBINE, 2, true, Vector( 2800, 0, 0 ) )
local enemyMate = makePlayer( 8, "Enemy", CON.TEAM_RESISTANCE, 1, true, Vector( 3000, 0, 0 ) )

local alphaBeacon = makeBeacon( 20, CON.TEAM_COMBINE, 1, Vector( 3400, 0, 0 ) )
local bravoBeacon = makeBeacon( 21, CON.TEAM_COMBINE, 2, Vector( 3800, 0, 0 ) )
local teamBeacon = makeBeacon( 22, CON.TEAM_COMBINE, 0, Vector( 4200, 0, 0 ) )

allPlayers = { deadMe, otherMate, leadMate, pilotMate, editorMate, deadMate, bravoMate, enemyMate }
beacons = { alphaBeacon, bravoBeacon, teamBeacon }

-- Alpha squad sees base, squad beacons for Alpha + team-wide, and living
-- foot-mobile Alpha squadmates (leader sorted first).
local list = CON.GetSpawnablesForPlayer( deadMe )
assert( #list == 5, "expected base + 2 usable beacons + 2 eligible squadmates, got " .. #list )
assert( list[ 1 ].ent == base )
assert( list[ 2 ].ent == alphaBeacon and list[ 2 ].label == "Alpha Beacon" )
assert( list[ 3 ].ent == teamBeacon and list[ 3 ].label == "Squad Beacon" )
assert( list[ 4 ].ent == leadMate and list[ 4 ].label == "Squad: Zed (Lead)" and list[ 4 ].kind == "squad" )
assert( list[ 5 ].ent == otherMate and list[ 5 ].label == "Squad: Ada" and list[ 5 ].kind == "squad" )

-- Choosing a squadmate spawns adjacent to them without overlapping their hull.
deadMe.conSpawnChosen = leadMate
local pos, _, source = CON.ChooseSpawnPos( deadMe )
assert( pos and source == leadMate, "squadmate selection spawns on squadmate" )
local dist = math.sqrt( ( pos.x - 1200 ) ^ 2 + pos.y ^ 2 )
assert( dist >= 36 and dist <= 520, "squad spawn keeps hull separation around squadmate" )

-- Choosing another squad's beacon falls back instead of spawning on Bravo's beacon.
now = 12
deadMe.conSpawnChosen = bravoBeacon
local bPos, _, bSource = CON.ChooseSpawnPos( deadMe )
assert( bPos and bSource ~= bravoBeacon, "cannot spawn on another squad's beacon" )

-- Squadmate entering a vehicle invalidates spawning on them.
now = 14
leadMate.inVehicle = true
deadMe.conSpawnChosen = leadMate
local vPos, _, vSource = CON.ChooseSpawnPos( deadMe )
assert( vPos and vSource ~= leadMate, "cannot spawn on squadmate inside a vehicle" )
leadMate.inVehicle = false

-- Wire selection accepts eligible squadmate and Alpha beacon, rejects Bravo mate/beacon.
local entityMap = {
	[ 1 ] = deadMe, [ 2 ] = leadMate, [ 7 ] = bravoMate,
	[ 10 ] = base, [ 20 ] = alphaBeacon, [ 21 ] = bravoBeacon,
}
function Entity( idx ) return entityMap[ idx ] end
local incomingIdx = 0
local receivers = {}
net = {
	Receive = function( name, fn ) receivers[ name ] = fn end,
	ReadUInt = function() return incomingIdx end,
}
local selStart = assert( gamemodeSource:find( 'net.Receive( "con_spawn_sel"', 1, true ) )
local selEnd = assert( gamemodeSource:find( 'net.Receive( "con_team"', selStart, true ) )
assert( loadstring( gamemodeSource:sub( selStart, selEnd - 1 ) ) )()

deadMe.conSpawnChosen = nil
incomingIdx = 2
receivers.con_spawn_sel( nil, deadMe )
assert( deadMe.conSpawnChosen == leadMate, "con_spawn_sel accepts squadmate" )

deadMe.conSpawnChosen = nil
incomingIdx = 7
receivers.con_spawn_sel( nil, deadMe )
assert( deadMe.conSpawnChosen == nil, "con_spawn_sel rejects other squad player" )

deadMe.conSpawnChosen = nil
incomingIdx = 21
receivers.con_spawn_sel( nil, deadMe )
assert( deadMe.conSpawnChosen == nil, "con_spawn_sel rejects other squad beacon" )

-- Beacon kit allows one beacon per squad rather than one per entire team.
SERVER = true
function AddCSLuaFile() end
SWEP = {}
CON.KitInit = function() end
CON.KitDeploy = function() return true end
local chats = {}
CON.Chat = function( target, msg ) chats[ #chats + 1 ] = { target, msg } end
CON.TraceAim = function() return { Hit = true, HitPos = Vector( 100, 0, 0 ), HitNormal = Vector( 0, 0, 1 ) } end

local createdBeacons = {}
local stripped = false
ents.Create = function( cls )
	if cls ~= "contention_respawn_beacon" then return nil end
	local b = {
		cls = cls,
		SetPos = function() end,
		SetAngles = function() end,
		Spawn = function() end,
		SetupForPlayer = function( self, placer ) self.placer = placer end,
	}
	createdBeacons[ #createdBeacons + 1 ] = b
	return b
end

dofile( "gamemode/weapons/contention_beacon_kit.lua" )
function SWEP:SetNextPrimaryFire() end

-- Alpha player cannot place a second Alpha beacon while alphaBeacon exists.
local alphaPlacer = makePlayer( 30, "AlphaSniper", CON.TEAM_COMBINE, 1, false, Vector( 100, 0, 0 ) )
alphaPlacer.EmitSound = function() end
alphaPlacer.StripWeapon = function() stripped = true end
SWEP.GetOwner = function() return alphaPlacer end
SWEP:PrimaryAttack()
assert( #createdBeacons == 0 and not stripped, "second beacon in same squad is blocked" )

-- Bravo player CAN place a beacon for Bravo even though Alpha already has one.
beacons = { alphaBeacon }
local bravoPlacer = makePlayer( 31, "BravoSniper", CON.TEAM_COMBINE, 2, false, Vector( 200, 0, 0 ) )
bravoPlacer.EmitSound = function() end
bravoPlacer.StripWeapon = function() stripped = true end
SWEP.GetOwner = function() return bravoPlacer end
SWEP:PrimaryAttack()
assert( #createdBeacons == 1 and createdBeacons[ 1 ].placer == bravoPlacer and stripped, "separate squad can deploy its own beacon" )

-- Respawn beacon entity stamps both team owner and placer's squad.
ENT = {}
MOVETYPE_NONE = 0
SOLID_BBOX = 2
COLLISION_GROUP_WEAPON = 11
CON.GetConfig = function( _, d ) return d end
dofile( "gamemode/entities/contention_respawn_beacon.lua" )
local beaconEnt = setmetatable( { nw = {}, nwEnt = {} }, { __index = ENT } )
local beaconModel, beaconNoDraw
function beaconEnt:SetModel( model ) beaconModel = model end
function beaconEnt:SetMoveType() end
function beaconEnt:SetSolid() end
function beaconEnt:SetNoDraw() beaconNoDraw = true end
function beaconEnt:DrawShadow() end
function beaconEnt:PhysicsInitBox() end
function beaconEnt:SetCollisionBounds() end
function beaconEnt:SetCollisionGroup() end
function beaconEnt:SetNWInt( k, v ) self.nw[ k ] = v end
function beaconEnt:GetNWInt( k, d ) return self.nw[ k ] or d end
function beaconEnt:SetNWEntity( k, v ) self.nwEnt[ k ] = v end
local chatter, stopped = {}, {}
function beaconEnt:EmitSound( path, level ) chatter[ #chatter + 1 ] = { path = path, level = level } end
function beaconEnt:StopSound( path ) stopped[ #stopped + 1 ] = path end
local beaconNow = 50
CurTime = function() return beaconNow end
SoundDuration = function() return 1.2 end
math.Rand = math.Rand or function( a ) return a end
beaconEnt:Initialize()
beaconEnt:SetupForPlayer( bravoPlacer )
assert( beaconEnt:GetNWInt( "con_owner", 0 ) == CON.TEAM_COMBINE )
assert( beaconEnt:GetNWInt( "con_squad", 0 ) == 2, "beacon stamps placer squad index" )
assert( beaconModel == "models/props_lab/citizenradio.mdl",
	"deployed beacon draws the citizen radio model" )
assert( not beaconNoDraw, "deployed beacon is not hidden" )

-- A deployed beacon loops HL2 radio chatter: one clip on deploy, the next
-- once the clip and its short gap have passed, and silence on removal.
assert( #chatter == 1 and chatter[ 1 ].path:find( "^ambient/levels/prison/radio_random%d+%.wav$" ),
	"deployed beacon starts radio chatter" )
function beaconEnt:NextThink() end
beaconEnt.lifeEnds = beaconNow + 100
beaconEnt:Think()
assert( #chatter == 1, "chatter waits for the current clip to finish" )
beaconNow = beaconNow + 1.2 + 1.6
beaconEnt:Think()
assert( #chatter == 2 and chatter[ 2 ].path ~= chatter[ 1 ].path, "chatter continues with a different clip" )
timer = timer or {}
timer.Simple = function() end
beaconEnt:OnRemove()
assert( stopped[ #stopped ] == chatter[ 2 ].path, "removing the beacon stops its chatter" )

print( "Squadmate spawns and squad-scoped deploy beacons passed" )
