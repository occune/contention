-- Build 248 bot AI revision: medic coordination and heal slots, personal
-- space (separation and line of fire), sniper perch spacing, danger-aware
-- routing with the nav area cache, capped sight traces, reaction time,
-- grenade evasion and falling back to a medic.
CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	TeamName = function( t ) return t == 1 and "Combine" or "Resistance" end,
	GetConfig = function( _, default ) return default end,
	GetCapturePoints = function() return {} end,
	Chat = function() end,
	ChatAll = function() end,
	Vehicles = { Live = {} },
}
local now = 100
function CurTime() return now end
function SysTime() return 0 end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
local randomMid = true
math.Rand = function( a, b ) return ( a + b ) / 2 end
math.Clamp = function( v, lo, hi ) return math.max( lo, math.min( hi, v ) ) end
math.NormalizeAngle = function( a ) return ( a + 180 ) % 360 - 180 end
math.AngleDifference = function( a, b ) return math.NormalizeAngle( a - b ) end
function CreateConVar( _, default )
	local value = tostring( default )
	return {
		GetBool = function() return value == "1" end,
		GetFloat = function() return tonumber( value ) or 0 end,
	}
end

local vector = {}; vector.__index = vector
function Vector( x, y, z ) return setmetatable( { x = x or 0, y = y or 0, z = z or 0 }, vector ) end
function vector.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function vector.__sub( a, b ) return Vector( a.x - b.x, a.y - b.y, a.z - b.z ) end
function vector.__mul( a, b ) return Vector( a.x * b, a.y * b, a.z * b ) end
function vector.__unm( a ) return Vector( -a.x, -a.y, -a.z ) end
function vector:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function vector:Length() return math.sqrt( self:LengthSqr() ) end
function vector:Distance( b ) return ( self - b ):Length() end
function vector:GetNormalized() local n = self:Length(); return n > 0 and self * ( 1 / n ) or Vector( 0, 0, 0 ) end
function vector:Normalize() local n = self:Length(); if n > 0 then self.x, self.y, self.z = self.x / n, self.y / n, self.z / n end end
function vector:Cross( b ) return Vector( self.y * b.z - self.z * b.y, self.z * b.x - self.x * b.z, self.x * b.y - self.y * b.x ) end
function vector:Dot( b ) return self.x * b.x + self.y * b.y + self.z * b.z end
function vector:Angle() return Angle( 0, math.deg( math.atan2( self.y, self.x ) ), 0 ) end
function Angle( p, y, r ) return { pitch = p, yaw = y, p = p, y = y, r = r,
	Forward = function( self ) local a = math.rad( self.yaw ); return Vector( math.cos( a ), math.sin( a ), 0 ) end,
	Right = function( self ) local a = math.rad( self.yaw ); return Vector( math.sin( a ), -math.cos( a ), 0 ) end } end
function LerpAngle( _, _, b ) return b end
IN_SPEED, IN_JUMP, IN_ATTACK, IN_RELOAD, IN_DUCK = 1, 2, 4, 8, 16
MASK_SHOT, MASK_SOLID_BRUSHONLY, MASK_SOLID = 1, 2, 4
bit = require( "bit" )

local all = {}
player = { GetAll = function() return all end }
local traceCount = 0
local trace = function() return { Hit = false } end
util = { TraceLine = function( t ) traceCount = traceCount + 1; return trace( t ) end }
local hooks = {}
hook = { Add = function( event, name, fn ) hooks[ event ] = hooks[ event ] or {}; hooks[ event ][ name ] = fn end }
concommand = { Add = function() end }
timer = { Simple = function() end }
local npcs = {}
ents = { FindByClass = function() return npcs end }
GM = {}

dofile( "gamemode/sv_bots.lua" )

local nextIndex = 0
local function actor( teamId, pos, opts )
	opts = opts or {}
	nextIndex = nextIndex + 1
	local a = {
		team = teamId, pos = pos, index = nextIndex, hp = opts.hp or 100, weapons = opts.weapons or {},
		bot = opts.bot ~= false, eyeYaw = opts.eyeYaw or 0,
	}
	function a:Team() return self.team end
	function a:GetPos() return self.pos end
	function a:EyePos() return self.pos + Vector( 0, 0, 64 ) end
	function a:WorldSpaceCenter() return self.pos + Vector( 0, 0, 36 ) end
	function a:Alive() return true end
	function a:IsPlayer() return true end
	function a:IsBot() return self.bot end
	function a:EntIndex() return self.index end
	function a:Health() return self.hp end
	function a:GetMaxHealth() return 100 end
	function a:InVehicle() return false end
	function a:GetNWBool() return false end
	function a:GetNWInt( _, d ) return d end
	function a:HasWeapon( c ) return self.weapons[ c ] ~= nil end
	function a:GetWeapon( c ) return self.weapons[ c ] end
	function a:SelectWeapon( c ) self.active = self.weapons[ c ] end
	function a:GetActiveWeapon() return self.active end
	function a:EyeAngles() return Angle( 0, self.eyeYaw, 0 ) end
	function a:Nick() return "bot" .. self.index end
	function a:GetRunSpeed() return 300 end
	function a:OnGround() return true end
	function a:GetVelocity() return Vector( 0, 0, 0 ) end
	function a:SetEyeAngles( ang ) self.eyeAngle = ang end
	all[ #all + 1 ] = a
	return a
end
local function medkit() return { Clip1 = function() return 100 end, GetClass = function() return "weapon_medkit" end } end

-- 1) One medic per patient: the second medic leaves a claimed patient alone.
local patient = actor( 1, Vector( 0, 0, 0 ), { hp = 40 } )
local medicA = actor( 1, Vector( 200, 0, 0 ), { weapons = { weapon_medkit = medkit() } } )
local medicB = actor( 1, Vector( -200, 0, 0 ), { weapons = { weapon_medkit = medkit() } } )
local stateA = { nextSpecial = now + 100 }
local stateB = { nextSpecial = now + 100 }
CON.Bots.bots[ medicA ], CON.Bots.bots[ medicB ] = stateA, stateB
CON.Bots.UpdateGadgets( medicA, stateA )
assert( stateA.kitAction == "heal_beam" and stateA.kitTarget == patient, "first medic takes the patient" )
CON.Bots.UpdateGadgets( medicB, stateB )
assert( stateB.kitAction == nil, "second medic leaves a claimed patient to the first" )

-- The claim dies with the first medic's beam.
stateA.kitAction, stateA.kitTarget = nil, nil
CON.Bots.UpdateGadgets( medicB, stateB )
assert( stateB.kitAction == "heal_beam" and stateB.kitTarget == patient, "claim lapses once the beam stops" )

-- 2) The heal slot is beside the patient, on the medic's side, not in his
-- line of fire and not on top of him.
local enemy = actor( 2, Vector( 0, 800, 0 ) )
CON.Bots.bots[ patient ] = { target = enemy }
local slot = CON.Bots.HealSlot( medicA, patient, "weapon_medkit" )
local off = slot - patient.pos
assert( off.x > 25, "slot sits on the medic's side of the patient" )
assert( off.y <= 0, "slot is not between the patient and his enemy" )
assert( off:Length() > 30 and off:Length() < 60, "slot is inside the medical kit's reach, not inside the patient" )
CON.Bots.bots[ patient ] = nil

-- 3) A patient already surrounded by two teammates is not crowded further.
stateA = { nextSpecial = now + 100 }
stateB.kitAction, stateB.kitTarget = nil, nil
CON.Bots.bots[ medicA ] = stateA
local buddy1 = actor( 1, Vector( 30, 30, 0 ) )
local buddy2 = actor( 1, Vector( -30, -30, 0 ) )
CON.Bots.UpdateGadgets( medicA, stateA )
assert( stateA.kitAction == nil, "a medic does not join a huddle around a patient" )
buddy1.pos, buddy2.pos = Vector( 900, 900, 0 ), Vector( -900, 900, 0 )

-- 4) Personal space: stacked teammates push apart, and a bot standing in a
-- shooting teammate's lane steps sideways out of it.
local loner = actor( 1, Vector( 3000, 0, 0 ) )
local crowder = actor( 1, Vector( 3030, 0, 0 ) )
local push = CON.Bots.PersonalSpace( loner, {} )
assert( push and push.x < -0.2, "a close teammate pushes the bot away from him" )
crowder.pos = Vector( 5000, 0, 0 )
assert( CON.Bots.PersonalSpace( loner, {} ) == nil, "no push without anyone close" )
local shooter = actor( 1, Vector( 3000, -300, 0 ) )
local foe = actor( 2, Vector( 3000, 600, 0 ) )
CON.Bots.bots[ shooter ] = { target = foe }
loner.pos = Vector( 3010, 0, 0 )
local lane = CON.Bots.PersonalSpace( loner, {} )
assert( lane and lane.x > 0.3 and math.abs( lane.y ) < 0.05, "bot steps sideways out of a teammate's line of fire" )
CON.Bots.bots[ shooter ] = nil
loner.pos, shooter.pos, foe.pos = Vector( 9000, 9000, 0 ), Vector( 9500, 9500, 0 ), Vector( -9000, 0, 0 )

-- The patient being healed is exempt from the medic's separation push.
local healer = actor( 1, Vector( 7000, 0, 0 ) )
local hurt = actor( 1, Vector( 7040, 0, 0 ), { hp = 30 } )
assert( CON.Bots.PersonalSpace( healer, { kitTarget = hurt } ) == nil, "the medic may stand next to his patient" )
CON.Bots.bots[ healer ] = { kitAction = "heal_beam", kitTarget = hurt }
assert( CON.Bots.PersonalSpace( hurt, {} ) == nil, "the patient is not pushed away from his medic" )
CON.Bots.bots[ healer ] = nil
hurt.pos = Vector( -7000, -7000, 0 )

-- 5) Sniper perches are spaced: a second sniper does not settle on top of
-- the first one's perch.
navmesh = {
	GetNearestNavArea = function( pos )
		return {
			GetClosestPointOnArea = function( _, p ) return Vector( p.x, p.y, 0 ) end,
			GetCenter = function() return Vector( pos.x, pos.y, 0 ) end,
		}
	end,
}
local cp = { GetPos = function() return Vector( 20000, 0, 0 ) end, GetNWInt = function( _, _, d ) return d end,
	GetNWFloat = function( _, _, d ) return d end }
local sniper1 = actor( 1, Vector( 18000, 0, 0 ) )
local sniper2 = actor( 1, Vector( 18000, 50, 0 ) )
local s1 = { isSniper = true }
local s2 = { isSniper = true }
CON.Bots.bots[ sniper1 ], CON.Bots.bots[ sniper2 ] = s1, s2
local perch1 = assert( CON.Bots.SniperPerch( sniper1, s1, cp ), "first sniper finds a perch" )
local perch2 = assert( CON.Bots.SniperPerch( sniper2, s2, cp ), "second sniper finds a perch" )
assert( perch1:Distance( perch2 ) >= CON.Bots.PERCH_SPACING, "sniper perches keep their spacing" )
-- A sniper hit on his perch relocates to another spot shortly after.
sniper1.pos = Vector( perch1.x, perch1.y, 0 )
assert( CON.Bots.BurnPerch( sniper1, s1 ), "a hit on the perch burns it" )
now = now + 1.5
local moved = assert( CON.Bots.SniperPerch( sniper1, s1, cp ), "a burned perch is replaced" )
assert( moved:Distance( perch1 ) >= 500, "the new perch is away from the burned one" )
CON.Bots.bots[ sniper1 ], CON.Bots.bots[ sniper2 ] = nil, nil
sniper1.pos, sniper2.pos = Vector( -20000, 0, 0 ), Vector( -20000, 500, 0 )

-- 6) Danger-aware routing. Two corridors lead from A to D; the short one
-- (via B) is where a teammate just died, so the route takes C instead. The
-- nav cache means the second search reads no area centers again.
local centerReads = 0
local function navArea( id, x, y )
	local a = { id = id }
	a.GetID = function() return id end
	a.GetCenter = function() centerReads = centerReads + 1; return Vector( x, y, 0 ) end
	return a
end
local A, B, C, D = navArea( 1, 0, 0 ), navArea( 2, 500, 0 ), navArea( 3, 500, 300 ), navArea( 4, 1000, 0 )
A.GetAdjacentAreas = function() return { B, C } end
B.GetAdjacentAreas = function() return { A, D } end
C.GetAdjacentAreas = function() return { A, D } end
D.GetAdjacentAreas = function() return { B, C } end
navmesh = { IsLoaded = function() return false end, GetNavArea = function() return B end }
local plain = assert( CON.Bots.NavPath( A, D, Vector( 1000, 0, 0 ) ) )
assert( plain[ 1 ] == B, "without danger the short corridor wins" )
local readsAfterFirst = centerReads
CON.Bots.NavPath( A, D, Vector( 1000, 0, 0 ) )
assert( centerReads == readsAfterFirst, "area centers are cached between searches" )
CON.Bots.MarkDanger( 1, Vector( 500, 0, 0 ) )
local safe = assert( CON.Bots.NavPath( A, D, Vector( 1000, 0, 0 ), nil, CON.Bots.Danger[ 1 ] ) )
assert( safe[ 1 ] == C, "a fresh killzone is routed around" )
now = now + 40
local faded = assert( CON.Bots.NavPath( A, D, Vector( 1000, 0, 0 ), nil, CON.Bots.Danger[ 1 ] ) )
assert( faded[ 1 ] == B, "danger expires" )
local epoch = CON.Bots.DangerEpoch( 1 )
now = now + 6
assert( CON.Bots.DangerEpoch( 1 ) == epoch, "no new danger keeps the route cache epoch" )
CON.Bots.MarkDanger( 1, Vector( 500, 0, 0 ) )
assert( CON.Bots.DangerEpoch( 1 ) == epoch + 1, "new danger advances the route cache epoch" )
CON.Bots.MarkDanger( 1, Vector( 500, 0, 0 ) )
assert( CON.Bots.DangerEpoch( 1 ) == epoch + 1, "the epoch advances at most once per window" )

-- 7) Sight traces are capped: many blocked enemies cost at most four traces.
local watcher = actor( 1, Vector( 40000, 0, 0 ) )
for i = 1, 10 do actor( 2, Vector( 40000 + i * 50, 300, 0 ) ) end
trace = function() return { Hit = true, Entity = {} } end
traceCount = 0
assert( CON.Bots.FindTarget( watcher ) == nil, "nothing visible through walls" )
assert( traceCount <= 4, "the target search traces at most four candidates" )
trace = function() return { Hit = false } end

-- 8) Reaction time: a fresh contact is not fired on at once.
local shooterBot = actor( 1, Vector( 60000, 0, 0 ) )
local contact = actor( 2, Vector( 60400, 0, 0 ) )
local shootState = { path = { Vector( 60000, 0, 0 ) }, pathAt = 1, pathJumps = {}, aimAng = Angle( 0, 0, 0 ),
	stuckCount = 0, goalEnt = {}, target = contact }
CON.Bots.bots[ shooterBot ] = shootState
CON.Bots.UpdateCombatSense( shooterBot, shootState, nil, now )
assert( shootState.reactUntil and shootState.reactUntil > now, "a fresh contact starts a reaction delay" )
local cmd = {
	buttons = 0, ClearButtons = function( self ) self.buttons = 0 end, ClearMovement = function() end,
	SetViewAngles = function() end, SetForwardMove = function() end, SetSideMove = function() end,
	SetButtons = function( self, b ) self.buttons = b end, GetButtons = function( self ) return self.buttons end,
}
CON.Bots.Drive( shooterBot, cmd )
assert( not shootState.fire, "no shot before the reaction delay ends" )
now = shootState.reactUntil + 0.01
CON.Bots.Drive( shooterBot, cmd )
assert( shootState.fire, "the bot fires once it has reacted" )
local switchUntil = shootState.reactUntil
CON.Bots.UpdateCombatSense( shooterBot, shootState, contact, now )
assert( shootState.reactUntil == switchUntil, "keeping a target adds no new delay" )

-- 9) Grenade evasion: a live frag nearby sends the bot directly away.
local dodger = actor( 1, Vector( 80000, 0, 0 ) )
npcs = { { GetClass = function() return "npc_grenade_frag" end, GetPos = function() return Vector( 80100, 0, 0 ) end } }
CON.Bots.InvalidateNPCList()
local dodgeState = {}
assert( CON.Bots.UpdateGrenadeEvasion( dodger, dodgeState, now ), "a nearby grenade is noticed" )
assert( dodgeState.evadeVec.x < -0.9 and dodgeState.evadeUntil > now, "the bot runs away from the grenade" )
npcs = {}
CON.Bots.InvalidateNPCList()

-- 10) A badly hurt bot without a kit falls back to the nearest medic.
local hurtBot = actor( 1, Vector( 90000, 0, 0 ), { hp = 25 } )
local fieldMedic = actor( 1, Vector( 90600, 0, 0 ), { weapons = { weapon_medkit = medkit() } } )
local hurtState = {}
assert( CON.Bots.UpdateMedicSeek( hurtBot, hurtState, now ) == fieldMedic, "wounded bot seeks the nearest medic" )
hurtBot.hp = 90
assert( CON.Bots.UpdateMedicSeek( hurtBot, hurtState, now ) == nil, "seeking ends once healed" )

print( "Bot AI revision: medic claims and slots, personal space, sniper spacing, danger routing, trace cap, reaction, grenade evasion, medic fallback passed" )
