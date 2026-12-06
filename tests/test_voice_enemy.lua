-- Human enemy voice lines trigger only on manual calls, while bots keep
-- automatic enemy sightings and all players alert on visible enemy grenades.
<<<<<<< HEAD
-- The scan also runs during the warmup hold and stops during the postgame.
=======
>>>>>>> main
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function SoundDuration() return 1.0 end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z )
	return setmetatable( { x = x, y = y, z = z }, vectorMeta )
end
function vectorMeta.__sub( a, b )
	return Vector( a.x - b.x, a.y - b.y, a.z - b.z )
end
function vectorMeta:LengthSqr()
	return self.x * self.x + self.y * self.y + self.z * self.z
end
function vectorMeta:GetNormalized()
	local len = math.sqrt( self:LengthSqr() )
	if len <= 0 then return Vector( 0, 0, 0 ) end
	return Vector( self.x / len, self.y / len, self.z / len )
end
function vectorMeta:Dot( other )
	return self.x * other.x + self.y * other.y + self.z * other.z
end
function vectorMeta:DistToSqr( other )
	local dx, dy, dz = self.x - other.x, self.y - other.y, self.z - other.z
	return dx * dx + dy * dy + dz * dz
end

FCVAR_ARCHIVE = 1
CHAN_AUTO = 0
MASK_SHOT = 1

function CreateConVar( _, default )
	local n = tonumber( default ) or 0
	return {
		GetBool = function() return n ~= 0 end,
		GetFloat = function() return n end,
	}
end

local timers = {}
local hooks = {}
local sphereEnts = {}
local players = {}

timer = {
	Create = function( name, _, _, fn ) timers[ name ] = fn end,
	Simple = function( _, fn ) fn() end,
}
hook = { Add = function( name, id, fn ) hooks[ name .. "/" .. id ] = fn end }
player = { GetAll = function() return players end }
ents = { FindInSphere = function() return sphereEnts end }
file = { Exists = function() return true end }
util = { TraceLine = function() return { Hit = false } end }
function math.Clamp( v, lo, hi ) return math.max( lo, math.min( hi, v ) ) end
math.Rand = function() return 0 end

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Round = { state = 1 },
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
}

dofile( "gamemode/sv_voice.lua" )

local spoken = {}
local function makePlayer( teamId, pos, isBot )
	return {
		team = teamId,
		pos = pos,
		hp = 100,
		maxHp = 100,
		bot = isBot == true,
		IsPlayer = function() return true end,
		IsBot = function( self ) return self.bot end,
		GetClass = function() return "player" end,
		Alive = function() return true end,
		Team = function( self ) return self.team end,
		GetPos = function( self ) return self.pos end,
		EyePos = function( self ) return self.pos end,
		EyeAngles = function() return { Forward = function() return Vector( 1, 0, 0 ) end } end,
		WorldSpaceCenter = function( self ) return self.pos end,
		Health = function( self ) return self.hp end,
		GetMaxHealth = function( self ) return self.maxHp end,
		GetModel = function() return "models/player/combine_soldier.mdl" end,
		GetNWBool = function() return false end,
		GetActiveWeapon = function() return nil end,
		EmitSound = function( self, path ) spoken[ #spoken + 1 ] = { speaker = self, path = path } end,
	}
end

local human = makePlayer( CON.TEAM_COMBINE, Vector( 0, 0, 0 ), false )
local bot = makePlayer( CON.TEAM_COMBINE, Vector( 0, 800, 0 ), true )
local enemy = makePlayer( CON.TEAM_RESISTANCE, Vector( 200, 0, 0 ), false )
local botEnemy = makePlayer( CON.TEAM_RESISTANCE, Vector( 200, 800, 0 ), false )
players = { human, bot }

-- Human periodic scan ignores visible enemies.
sphereEnts = { enemy }
timers.contention_voice_scan()
assert( #spoken == 0, "periodic scan must not auto-trigger enemy voice lines for humans" )

-- Bot periodic scan still triggers enemy sightings when looking at an enemy.
sphereEnts = { botEnemy }
timers.contention_voice_scan()
assert( #spoken == 1 and spoken[ 1 ].speaker == bot and string.find( spoken[ 1 ].path, "contact", 1, true ),
	"periodic scan keeps enemy sightings for bots" )

-- Manual call still triggers the enemy context for humans.
assert( CON.Voice.Try( human, "enemy" ) == true, "manual enemy callout succeeds for humans" )
assert( #spoken == 2 and spoken[ 2 ].speaker == human and string.find( spoken[ 2 ].path, "contact", 1, true ),
	"manual callout emits enemy clip" )

-- Periodic scan still detects enemy grenades for humans.
now = 125
players = { human }
local frag = {
	IsPlayer = function() return false end,
	GetClass = function() return "npc_grenade_frag" end,
	GetOwner = function() return enemy end,
	GetPos = function() return Vector( 150, 0, 0 ) end,
	WorldSpaceCenter = function() return Vector( 150, 0, 0 ) end,
}
sphereEnts = { enemy, frag }
timers.contention_voice_scan()
assert( #spoken == 3 and spoken[ 3 ].speaker == human and spoken[ 3 ].path == "npc/combine_soldier/vo/inbound.wav",
	"periodic scan still calls out incoming enemy grenades for humans" )

<<<<<<< HEAD
-- The warmup hold has live fire, so the scan keeps working there. Only the
-- postgame hold goes quiet.
CON.Round.state = 0
now = 130
players = { bot }
sphereEnts = { botEnemy }
timers.contention_voice_scan()
assert( #spoken == 4 and spoken[ 4 ].speaker == bot,
	"periodic scan keeps enemy sightings during warmup" )
CON.Round.state = 2
now = 160
timers.contention_voice_scan()
assert( #spoken == 4, "periodic scan stays silent during the postgame hold" )
CON.Round.state = 1

=======
>>>>>>> main
print( "Manual human / automatic bot enemy voice context and grenade scan passed" )
