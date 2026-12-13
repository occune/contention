-- Bot support callouts are confirmations of a real world action. The kit
-- starts only away from the bot's spawn, and the weapon (not the gadget
-- choice) reports the position that was actually used.
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function CreateConVar( name, default )
	return {
		GetBool = function() return name == "con_bot_callouts" end,
		GetFloat = function() return tonumber( default ) or 0 end,
	}
end
function GetConVar() return { GetFloat = function() return 600 end } end
function SysTime() return 0 end
math.Rand = function( a, b ) return ( a + b ) / 2 end
math.NormalizeAngle = function( a ) return ( a + 180 ) % 360 - 180 end
math.AngleDifference = function( a, b ) return math.NormalizeAngle( a - b ) end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function vectorMeta.__sub( a, b ) return Vector( a.x - b.x, a.y - b.y, a.z - b.z ) end
function vectorMeta.__mul( a, b ) return Vector( a.x * b, a.y * b, a.z * b ) end
function vectorMeta.__unm( a ) return Vector( -a.x, -a.y, -a.z ) end
function vectorMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function vectorMeta:Length() return math.sqrt( self:LengthSqr() ) end
function vectorMeta:Distance( other ) return ( self - other ):Length() end
function vectorMeta:GetNormalized()
	local length = self:Length()
	if length < 0.0001 then return Vector( 0, 0, 0 ) end
	return Vector( self.x / length, self.y / length, self.z / length )
end
function vectorMeta:Angle()
	return { pitch = 0, yaw = 0, roll = 0, p = 0, y = 0, r = 0 }
end
function Angle( p, y, r )
	return { pitch = p or 0, yaw = y or 0, roll = r or 0, p = p or 0, y = y or 0, r = r or 0 }
end
function LerpAngle( _, a ) return a end

IN_SPEED, IN_JUMP, IN_ATTACK, IN_RELOAD = 1, 2, 4, 8
MASK_SHOT, MASK_SOLID_BRUSHONLY = 1, 2
FCVAR_ARCHIVE = 0
bit = require( "bit" )

local allPlayers = {}
player = { GetAll = function() return allPlayers end }
util = { TraceLine = function() return { Hit = false } end }
hook = { Add = function() end }
concommand = { Add = function() end }
timer = { Simple = function() end }
ents = { FindByClass = function() return {} end }
navmesh = { IsLoaded = function() return false end }
GM = {}

local chatLines = {}
local capturePoint = {
	name = "Alpha",
	owner = 2,
	pos = Vector( 300, 0, 0 ),
}
function capturePoint:GetPos() return self.pos end
function capturePoint:GetNWString( _, default ) return self.name or default end
function capturePoint:GetNWInt( key, default )
	if key == "con_owner" then return self.owner end
	return default
end
function capturePoint:GetNWFloat( _, default ) return default end

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Round = { state = 1 },
	Vehicles = { Live = {} },
	IsCombatTeam = function( team ) return team == 1 or team == 2 end,
	TeamName = function( team ) return team == 1 and "Combine" or "Resistance" end,
	GetConfig = function( _, default ) return default end,
	GetCapturePoints = function() return { capturePoint } end,
	Chat = function( _, message ) chatLines[#chatLines + 1] = message end,
	OrderLoadout = function() return {} end,
}

dofile( "gamemode/sv_bots.lua" )

local function makeBot( name, team )
	local weapons = {}
	local bot = {
		name = name,
		team = team,
		pos = Vector( 100, 0, 0 ),
		conSpawnPos = Vector( 100, 0, 0 ),
		conClass = "support",
		weapons = weapons,
		active = nil,
	}
	function bot:IsPlayer() return true end
	function bot:Alive() return true end
	function bot:Team() return self.team end
	function bot:GetPos() return self.pos end
	function bot:EyePos() return self.pos + Vector( 0, 0, 64 ) end
	function bot:GetNWInt( _, default ) return default end
	function bot:GetNWString( _, default ) return default end
	function bot:GetNWBool() return false end
	function bot:Nick() return self.name end
	function bot:GetWeapons() return {} end
	function bot:HasWeapon( class ) return self.weapons[ class ] ~= nil end
	function bot:GetWeapon( class ) return self.weapons[ class ] end
	function bot:GetActiveWeapon() return self.active end
	function bot:SelectWeapon( class ) self.active = self.weapons[ class ] end
	function bot:GetAmmoCount() return 0 end
	function bot:Health() return 100 end
	function bot:GetMaxHealth() return 100 end
	return bot
end

local bot = makeBot( "BC-01", CON.TEAM_COMBINE )
bot.weapons.contention_ammo_kit = { GetClass = function() return "contention_ammo_kit" end }
local state = { nextSpecial = 0, goalEnt = capturePoint }
allPlayers = {}

-- At the spawn pad the ammunition kit is refused even though the point is
-- close and the kit is owned.
CON.Bots.UpdateGadgets( bot, state )
assert( state.fireKit == nil, "ammunition kit is not started on the spawn pad" )
assert( #chatLines == 0, "no support callout is emitted before a real action" )

-- Away from spawn, the kit starts and keeps the trigger held long enough for
-- the weapon switch and deploy delay.
state.nextSpecial = 0
bot.pos = Vector( 800, 0, 0 )
capturePoint.pos = Vector( 1000, 0, 0 )
CON.Bots.UpdateGadgets( bot, state )
assert( state.fireKit == true and state.kitWeapon == "contention_ammo_kit",
	"ammunition kit starts away from spawn near the objective" )
assert( state.kitAction == "place_ground" and state.kitConsumable == true,
	"ammunition placement is a success-gated ground action" )
assert( state.kitSwapAt - now == 2.0, "kit window covers the weapon switch and deploy delay" )
assert( #chatLines == 0, "starting a kit does not announce the result" )

-- The weapon strips itself only on success; the bot reacts to that by
-- clearing the kit instead of holding fire for the whole window.
bot.weapons.contention_ammo_kit = nil
CON.Bots.UpdateGadgets( bot, state )
assert( state.fireKit == nil and state.kitWeapon == nil,
	"consumed kit clears the hold immediately" )

-- Event confirmation names the point the action really used.
CON.Bots.bots[ bot ] = state
state.nextCallout, state.calloutCats = 0, {}
allPlayers = { bot }
chatLines = {}
assert( CON.Bots.SupportAction( bot, "gunship", Vector( 900, 0, 0 ) ) == true )
assert( #chatLines == 1 and chatLines[ 1 ]:find( "Gunship smoke down near Alpha", 1, true ),
	"gunship callout names the objective near the reported position" )
assert( CON.Bots.SupportAction( bot, "headcrab", Vector( 5000, 0, 0 ) ) == true )
assert( #chatLines == 2 and chatLines[ 2 ]:find( "77m from Alpha", 1, true ),
	"distant support action reports its real distance from the point" )
assert( CON.Bots.SupportAction( bot, "gunship", Vector( 900, 0, 0 ) ) == false,
	"repeated support category respects its cooldown" )
assert( CON.Bots.SupportAction( bot, "unknown", Vector( 900, 0, 0 ) ) == false,
	"unknown support action is ignored" )
assert( CON.Bots.SupportAction( makeBot( "BC-02", CON.TEAM_COMBINE ), "gunship", Vector( 0, 0, 0 ) ) == false,
	"support action only announces for registered bots" )

-- Ballistic pitch uses the low arc and rejects shots beyond projectile range.
local eye = Vector( 0, 0, 0 )
local pitch = CON.Bots.BallisticPitch( eye, Vector( 1200, 0, 0 ), 900, 600 )
assert( type( pitch ) == "number" and pitch < 0, "flat support throw has an upward pitch" )
local angle = math.rad( -pitch )
local flight = 1200 / ( 900 * math.cos( angle ) )
local height = 900 * math.sin( angle ) * flight - 0.5 * 600 * flight * flight
assert( math.abs( height ) < 1, "ballistic pitch lands the projectile on the target" )
assert( CON.Bots.BallisticPitch( eye, Vector( 1400, 0, 0 ), 900, 600 ) == nil,
	"target beyond projectile range has no ballistic solution" )
assert( type( CON.Bots.BallisticPitch( eye, Vector( 800, 0, 100 ), 900, 600 ) ) == "number",
	"elevated target inside range has a ballistic solution" )

-- Semi-automatic scripted kits fire once per press, so bots tap them; the
-- engine frag grenade and automatic kits keep the held button.
local scripted = function( auto ) return {
	IsScripted = function() return true end,
	Primary = { Automatic = auto }, Secondary = { Automatic = false },
} end
assert( CON.Bots.KitNeedsTap( scripted( false ), false ), "semi-automatic kit is tapped" )
assert( CON.Bots.KitNeedsTap( scripted( true ), true ), "non-automatic secondary (medkit self heal) is tapped" )
assert( not CON.Bots.KitNeedsTap( scripted( true ), false ), "automatic kit keeps the held button" )
assert( not CON.Bots.KitNeedsTap( { IsScripted = function() return false end }, false ),
	"engine weapons (frag grenade) keep the held button" )

-- The sandbox medical kit reaches 64 units, so the bot walks right up to
-- its patient, and it starts a heal only with enough charge.
local medic = makeBot( "BC-03", CON.TEAM_COMBINE )
local medkit = { charge = 100, GetClass = function() return "weapon_medkit" end }
function medkit:Clip1() return self.charge end
medic.weapons.weapon_medkit = medkit
local patient = makeBot( "BC-04", CON.TEAM_COMBINE )
patient.pos = Vector( 900, 0, 0 )
medic.pos = Vector( 800, 0, 0 )
function patient:Health() return 50 end
allPlayers = { medic, patient }
local medState = { nextSpecial = now + 100 }
CON.Bots.UpdateGadgets( medic, medState )
assert( medState.kitAction == "heal_beam" and medState.kitTarget == patient, "medic starts healing the wounded teammate" )
assert( medState.kitReach and medState.kitReach < 64, "medic closes inside the medical kit's 64 unit reach" )
medkit.charge = 5
medState = { nextSpecial = now + 100 }
CON.Bots.UpdateGadgets( medic, medState )
assert( medState.kitAction == nil, "medic waits for the kit to recharge instead of holding a refused heal" )

-- Travel lanes: intermediate waypoints shift sideways inside their nav area,
-- climbs and the final goal keep their centers, and two bots get distinct
-- lanes.
local areas = {}
local function area( id, sx, sy )
	areas[ id ] = { GetSizeX = function() return sx end, GetSizeY = function() return sy end,
		GetZ = function( _, p ) return 0 end }
end
area( 1, 400, 400 ); area( 2, 400, 400 ); area( 3, 40, 40 ); area( 4, 400, 400 )
navmesh.GetNavAreaByID = function( id ) return areas[ id ] end
local pts = { Vector( 0, 0, 0 ), Vector( 400, 0, 0 ), Vector( 800, 0, 0 ), Vector( 1200, 0, 0 ), Vector( 1600, 0, 0 ) }
local ids = { 1, 2, 3, 4, 4 }
local spread = CON.Bots.SpreadPath( { lane = 1 }, pts, ids, { false, false, false, false, false } )
assert( math.abs( spread[ 2 ].y ) > 100 and math.abs( spread[ 2 ].y ) <= 140, "wide area waypoint moves onto the lane" )
assert( spread[ 2 ].x == 400, "lane offset is perpendicular to travel" )
assert( math.abs( spread[ 3 ].y ) < 16, "narrow area keeps the walk line centered" )
assert( spread[ 5 ] == pts[ 5 ], "final goal point is not shifted" )
assert( pts[ 2 ].y == 0, "the cached center route is not modified" )
local other = CON.Bots.SpreadPath( { lane = -1 }, pts, ids, {} )
assert( other[ 2 ].y * spread[ 2 ].y < 0, "opposite lanes walk on opposite sides" )
local climb = CON.Bots.SpreadPath( { lane = 1 }, pts, ids, { false, false, true, false, false } )
assert( climb[ 2 ] == pts[ 2 ] and climb[ 3 ] == pts[ 3 ], "jump legs keep their centers" )
local lanes = { CON.Bots.NextLane(), CON.Bots.NextLane(), CON.Bots.NextLane() }
assert( math.abs( lanes[ 1 ] - lanes[ 2 ] ) > 0.4 and math.abs( lanes[ 2 ] - lanes[ 3 ] ) > 0.4,
	"consecutive bots get well separated lanes" )

print( "Bot support action gating, real-position callouts, ballistic pitch, kit taps, medic reach and travel lanes passed" )
