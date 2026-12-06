-- Captured points appear in the deploy list and serve as valid respawn
-- locations, while linked neutral spawn markers avoid duplicate rows.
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

function IsValid( ent )
	return type( ent ) == "table" and not ent.invalid
end

local now = 10
function CurTime() return now end

angle_zero = {}
MASK_SOLID = 1
MASK_SOLID_BRUSHONLY = 2
navmesh = { IsLoaded = function() return false end }
player = { GetAll = function() return {} end }
ents = { FindByClass = function() return {} end }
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

local capturePoints = {}
CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Register = { spawn = {} },
	TeamName = function( teamId )
		return teamId == 1 and "Combine" or "Resistance"
	end,
	GetCapturePoints = function()
		return capturePoints
	end,
}

assert( loadstring( spawnSource ) )()

local function makeCapturePoint( index, name, owner, pos )
	return {
		idx = index,
		EntIndex = function( self ) return self.idx end,
		GetClass = function() return "contention_capture_point" end,
		GetNWInt = function( _, key, fallback )
			if key == "con_owner" then return owner end
			return fallback
		end,
		GetNWString = function( _, key, fallback )
			if key == "con_name" then return name end
			return fallback
		end,
		SetOwner = function( _, nextOwner ) owner = nextOwner end,
		GetPos = function() return pos end,
	}
end

local function makeSpawnMarker( index, teamId, link, pos )
	return {
		idx = index,
		EntIndex = function( self ) return self.idx end,
		GetClass = function() return "contention_spawn_point" end,
		GetNWInt = function( _, key, fallback )
			if key == "con_team" then return teamId end
			return fallback
		end,
		GetNWEntity = function( _, key )
			if key == "con_link" then return link end
			return nil
		end,
		GetPos = function() return pos end,
		GetAngles = function() return angle_zero end,
	}
end

local baseCombine = makeSpawnMarker( 10, CON.TEAM_COMBINE, nil, Vector( 0, 0, 0 ) )
local pointAlpha = makeCapturePoint( 21, "Point Alpha", CON.TEAM_COMBINE, Vector( 1500, 0, 0 ) )
local pointBravo = makeCapturePoint( 22, "Point Bravo", 0, Vector( 3000, 0, 0 ) )
local pointCharlie = makeCapturePoint( 23, "Point Charlie", CON.TEAM_COMBINE, Vector( 4500, 0, 0 ) )
local linkedCharlie = makeSpawnMarker( 11, 0, pointCharlie, Vector( 4600, 0, 0 ) )

CON.Register.spawn = { baseCombine, linkedCharlie }
capturePoints = { pointAlpha, pointBravo, pointCharlie }

local ply = {
	Team = function() return CON.TEAM_COMBINE end,
	GetPos = function() return Vector( 0, 0, 0 ) end,
	GetAngles = function() return angle_zero end,
}

-- Unlinked owned capture points appear once; linked capture points do not
-- duplicate and keep a single Point prefix.
local list = CON.GetSpawnablesForPlayer( ply )
assert( #list == 3, "expected base + linked point + unlinked owned point" )
assert( list[ 1 ].ent == baseCombine and list[ 1 ].label == "Combine Base" )
assert( list[ 2 ].ent == linkedCharlie and list[ 2 ].label == "Point Charlie" )
assert( list[ 3 ].ent == pointAlpha and list[ 3 ].label == "Point Alpha" )

-- Choosing an owned capture point places the respawn near that point.
ply.conSpawnChosen = pointAlpha
local pos, _, source = CON.ChooseSpawnPos( ply )
assert( pos and source == pointAlpha, "owned capture point is used as spawn source" )
assert( math.abs( pos.x - 1500 ) <= 520, "spawn position is centered around capture point" )

-- Losing ownership prevents spawning on that capture point.
pointAlpha.SetOwner( pointAlpha, CON.TEAM_RESISTANCE )
local afterLoss = CON.GetSpawnablesForPlayer( ply )
assert( #afterLoss == 2, "lost capture point leaves the deploy list" )
local fallbackPos, _, fallbackSource = CON.ChooseSpawnPos( ply )
assert( fallbackPos and fallbackSource ~= pointAlpha, "lost capture point cannot be spawned on" )

-- Wire selection in sv_gamemode accepts capture points from the player's list.
pointAlpha.SetOwner( pointAlpha, CON.TEAM_COMBINE )
local entities = {
	[ 10 ] = baseCombine,
	[ 11 ] = linkedCharlie,
	[ 21 ] = pointAlpha,
	[ 22 ] = pointBravo,
}
function Entity( idx ) return entities[ idx ] end
local incomingIdx = 0
local receivers = {}
net = {
	Receive = function( name, fn ) receivers[ name ] = fn end,
	ReadUInt = function() return incomingIdx end,
}
local selStart = assert( gamemodeSource:find( 'net.Receive( "con_spawn_sel"', 1, true ) )
local selEnd = assert( gamemodeSource:find( 'net.Receive( "con_team"', selStart, true ) )
assert( loadstring( gamemodeSource:sub( selStart, selEnd - 1 ) ) )()

ply.conSpawnChosen = nil
incomingIdx = 21
receivers.con_spawn_sel( nil, ply )
assert( ply.conSpawnChosen == pointAlpha, "con_spawn_sel accepts owned capture point" )

incomingIdx = 22
ply.conSpawnChosen = nil
receivers.con_spawn_sel( nil, ply )
assert( ply.conSpawnChosen == nil, "con_spawn_sel rejects unowned capture point" )

print( "Captured point deploy list, selection, and spawning passed" )
