-- Contextual reload, turret and headcrab-pod lines choose shipped faction
-- clips and obey the per-speaker cooldown.
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function SoundDuration() return 1.0 end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function vectorMeta:Dot( other ) return self.x * other.x + self.y * other.y + self.z * other.z end
function vectorMeta:DistToSqr( other )
	local dx, dy, dz = self.x - other.x, self.y - other.y, self.z - other.z
	return dx * dx + dy * dy + dz * dz
end

FCVAR_ARCHIVE = 1
CHAN_AUTO = 0
function CreateConVar( _, default )
	local n = tonumber( default ) or 0
	return {
		GetBool = function() return n ~= 0 end,
		GetFloat = function() return n end,
	}
end

timer = { Create = function() end, Simple = function() end }
hook = { Add = function() end }
player = { GetAll = function() return {} end }
ents = { FindInSphere = function() return {} end }
file = { Exists = function() return true end }
util = {
	TraceLine = function() return { Hit = false } end,
	AddNetworkString = function() end,
}
local broadcasts = {}
local pendingMessage = nil
net = {
	Start = function( name ) pendingMessage = { name = name } end,
	WriteString = function( value ) pendingMessage.path = value end,
	Broadcast = function() broadcasts[ #broadcasts + 1 ] = pendingMessage end,
}

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Round = { state = 1 },
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
}

function math.Clamp( v, lo, hi ) return math.max( lo, math.min( hi, v ) ) end
math.Rand = function() return 0 end
math.random = function() return 1 end

dofile( "gamemode/sv_voice.lua" )

local spoken = {}
local function makePlayer( teamId, model )
	return {
		team = teamId,
		pos = Vector( 0, 0, 0 ),
		IsPlayer = function() return true end,
		IsBot = function() return false end,
		Alive = function() return true end,
		Team = function( self ) return self.team end,
		GetPos = function( self ) return self.pos end,
		GetModel = function() return model end,
		GetNWBool = function() return false end,
		EmitSound = function( self, path ) spoken[ #spoken + 1 ] = { speaker = self, path = path } end,
	}
end

local combine = makePlayer( CON.TEAM_COMBINE, "models/player/combine_soldier.mdl" )
local rebel = makePlayer( CON.TEAM_RESISTANCE, "models/player/group03/male_02.mdl" )

assert( CON.Voice.Try( combine, "reload" ) == true, "combine reload callout plays" )
assert( spoken[ 1 ].speaker == combine and spoken[ 1 ].path == "npc/combine_soldier/vo/coverme.wav",
	"combine reload uses the cover-me clip" )

now = now + 0.5
assert( CON.Voice.Try( combine, "reload" ) == false, "reload keeps the speaking cooldown" )
now = 121
assert( CON.Voice.Try( combine, "reload" ) == true, "reload retries after the context cooldown" )

now = 130
assert( CON.Voice.Try( combine, "turret" ) == true, "combine turret placement callout plays" )
assert( spoken[ 3 ].path == "npc/combine_soldier/vo/teamdeployedandscanning.wav",
	"combine turret uses the deployed-and-scanning clip" )

now = 140
assert( CON.Voice.Try( combine, "pod" ) == true, "combine headcrab pod callout plays" )
assert( spoken[ 4 ].path == "npc/combine_soldier/vo/unitisinbound.wav",
	"combine pod uses the unit-inbound clip" )

now = 200
assert( CON.Voice.Try( rebel, "reload" ) == true, "citizen reload callout plays" )
assert( spoken[ 5 ].path == "vo/npc/male01/gottareload01.wav",
	"citizen reload uses the got-to-reload clip" )

now = 225
assert( CON.Voice.Try( rebel, "turret" ) == true, "citizen turret placement callout plays" )
assert( spoken[ 6 ].path == "vo/npc/male01/holddownspot01.wav",
	"citizen turret uses the holding-this-spot clip" )

now = 250
assert( CON.Voice.Try( rebel, "pod" ) == false, "citizen profiles stay silent on Combine pods" )
assert( #spoken == 6, "a refused context emits no clip" )

-- Player-triggered lines also work during the warmup hold (round state 0),
-- where the support gear and reloads are usable. The postgame hold (state 2)
-- stays silent.
local warmup = makePlayer( CON.TEAM_COMBINE, "models/player/combine_soldier.mdl" )
CON.Round.state = 0
now = 300
assert( CON.Voice.Try( warmup, "turret" ) == true, "support callout speaks during warmup" )
assert( spoken[ 7 ].speaker == warmup, "warmup line comes from the caller" )
now = 310
assert( CON.Voice.Try( warmup, "pain" ) == true, "combat pain line speaks during warmup" )
assert( spoken[ 8 ].speaker == warmup, "warmup pain line comes from the damaged player" )
CON.Round.state = 2
now = 320
assert( CON.Voice.Try( warmup, "pod" ) == false, "postgame hold stays silent" )
assert( #spoken == 8, "postgame refusal emits no clip" )
CON.Round.state = 1

-- The Combine throw pool keeps the two existing Overwatch lines and adds the
-- extractor calls. Pin the mock randomizer to each slot so every pool entry is
-- exercised without depending on a roll.
local function combineThrowLine( index )
	math.random = function() return index end
	local thrower = makePlayer( CON.TEAM_COMBINE, "models/player/combine_soldier.mdl" )
	assert( CON.Voice.Try( thrower, "throw" ) == true, "combine throw callout plays" )
	return spoken[ #spoken ].path
end
now = 400
assert( combineThrowLine( 1 ) == "npc/combine_soldier/vo/flush.wav",
	"combine throw keeps the flushing-them-out clip" )
now = 402
assert( combineThrowLine( 2 ) == "npc/combine_soldier/vo/prosecuting.wav",
	"combine throw keeps the prosecuting clip" )
now = 404
assert( combineThrowLine( 3 ) == "npc/combine_soldier/vo/extractoraway.wav",
	"combine throw uses the extractor-away clip" )
now = 406
assert( combineThrowLine( 4 ) == "npc/combine_soldier/vo/extractorislive.wav",
	"combine throw uses the extractor-is-live clip" )

math.random = function() return 1 end

-- Round-start rally lines: the random fighter chosen for each team uses the
-- faction clip that calls the advance.
CON.Round.state = 0
now = 500
local combineStarter = makePlayer( CON.TEAM_COMBINE, "models/player/combine_soldier.mdl" )
assert( CON.Voice.Try( combineStarter, "matchstart" ) == true, "combine round-start rally plays" )
assert( spoken[ #spoken ].path == "npc/combine_soldier/vo/movein.wav",
	"combine round-start rally calls the move-in clip" )
now = 520
local rebelStarter = makePlayer( CON.TEAM_RESISTANCE, "models/player/group03/male_02.mdl" )
assert( CON.Voice.Try( rebelStarter, "matchstart" ) == true, "resistance round-start rally plays" )
assert( spoken[ #spoken ].path == "vo/npc/male01/letsgo01.wav",
	"resistance round-start rally calls the let's-go clip" )
CON.Round.state = 1

-- The countdown dispatcher must address both teams. A positional emit from one
-- team's announcer was inaudible for the other side (Resistance heard nothing),
-- so the dispatcher uses the same team-agnostic broadcast as air support.
-- The per-team rally lines still follow after the dispatcher has spoken.
local countdownTimers = {}
timer.Simple = function( delay, fn )
	countdownTimers[ #countdownTimers + 1 ] = { delay = delay, fn = fn }
end
player.GetAll = function() return { combine, rebel } end
CON.Round = { state = 0, countdownEnd = 700 }
now = 600
local beforeSpeech = #spoken
local beforeBroadcasts = #broadcasts
CON.Voice.Countdown()
assert( #broadcasts == beforeBroadcasts + 1, "the countdown dispatcher broadcasts once" )
assert( broadcasts[ #broadcasts ].name == "con_overwatch_vo",
	"the dispatcher uses the shared Overwatch voice message" )
assert( broadcasts[ #broadcasts ].path == "npc/overwatch/radiovoice/allunitsapplyforwardpressure.wav",
	"the dispatcher selects a shipped radio-voice order" )
assert( #spoken == beforeSpeech, "the dispatcher is not emitted from one team's player" )

assert( #countdownTimers == 1 and countdownTimers[ 1 ].delay == 2,
	"the rally lines wait for the dispatcher to finish" )
countdownTimers[ 1 ].fn()
assert( #spoken == beforeSpeech + 2, "one fighter per team answers the dispatcher" )
assert( spoken[ beforeSpeech + 1 ].speaker == combine
	and spoken[ beforeSpeech + 1 ].path == "npc/combine_soldier/vo/movein.wav",
	"the Combine fighter calls the advance" )
assert( spoken[ beforeSpeech + 2 ].speaker == rebel
	and spoken[ beforeSpeech + 2 ].path == "vo/npc/male01/letsgo01.wav",
	"the Resistance fighter calls the advance too" )

print( "Reload, turret, headcrab pod, grenade throw and countdown voice contexts passed" )
