-- Squad and team tactics: distributed objectives, fire-team roles, quick
-- consolidation, patrol rotation, and limited crouching.
CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	TeamName = function( teamId ) return teamId == 1 and "Combine" or "Resistance" end,
	Chat = function() end,
	ChatAll = function() end,
	Vehicles = { Live = {} },
}
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function SysTime() return now end
math.Rand = function( a, b ) return ( a + b ) / 2 end
math.Clamp = function( value, low, high ) return math.max( low, math.min( high, value ) ) end
function CreateConVar( _, default )
	local value = tostring( default )
	return {
		GetBool = function() return value == "1" or value == "true" end,
		GetFloat = function() return tonumber( value ) or 0 end,
	}
end
math.NormalizeAngle = function( a ) return ( a + 180 ) % 360 - 180 end
math.AngleDifference = function( a, b ) return math.NormalizeAngle( a - b ) end

local vector = {}; vector.__index = vector
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vector ) end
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
MASK_SHOT, MASK_SOLID_BRUSHONLY = 1, 2
bit = require( "bit" )

local all = {}
player = { GetAll = function() return all end }
util = { TraceLine = function() return { Hit = false } end }
hook = { Add = function() end }
concommand = { Add = function() end }
timer = { Simple = function( _, fn ) fn() end }
GM = {}

local squadMembers = {}
for index = 1, 4 do squadMembers[ index ] = { members = {} } end
CON.Squads = {
	GetRoster = function( ply ) local index = ply.squad; return squadMembers[ index ], index end,
	GetOrder = function() return nil end,
	SetOrder = function() return true end,
}

local function point( name, owner, x, options )
	options = options or {}
	return {
		name = name, owner = owner, x = x,
		progress = options.progress or 0,
		contested = options.contested or false,
		capturing = options.capturing or 0,
		GetPos = function( self ) return Vector( self.x, 0, 0 ) end,
		GetNWInt = function( self, key, default )
			if key == "con_owner" then return self.owner end
			if key == "con_capturing" then return self.capturing end
			return default
		end,
		GetNWFloat = function( self, key, default )
			if key == "con_progress" then return self.progress end
			if key == "con_radius" then return 300 end
			return default
		end,
		GetNWBool = function( self, key, default )
			if key == "con_contested" then return self.contested end
			return default
		end,
		GetNWString = function( self ) return self.name end,
	}
end

local capturePoints = {}
CON.GetCapturePoints = function() return capturePoints end
dofile( "gamemode/sv_bots.lua" )

local nextIndex = 0
local function bot( teamId, squad, x )
	nextIndex = nextIndex + 1
	local botEnt = {
		team = teamId, squad = squad, index = nextIndex, pos = Vector( x, 0, 0 ),
		Team = function( self ) return self.team end,
		GetPos = function( self ) return self.pos end,
		EntIndex = function( self ) return self.index end,
		GetNWInt = function( self, key, default )
			if key == "con_squad" then return self.squad end
			return default
		end,
		GetNWBool = function( _, key, default )
			if key == "con_squad_leader" then return self.index == 1 end
			return default
		end,
		IsBot = function() return true end,
		Alive = function() return true end,
		GetMaxHealth = function() return 100 end,
		Health = function() return 100 end,
	}
	all[ #all + 1 ] = botEnt
	squadMembers[ squad ].members[ #squadMembers[ squad ].members + 1 ] = botEnt
	CON.Bots.bots[ botEnt ] = {
		tacticalReady = true, tacticalRole = "maneuver",
		crouchUntil = 0, nextCrouchAt = 0, underFireUntil = 0,
	}
	return botEnt, CON.Bots.bots[ botEnt ]
end

local squadBots = {}
for squad = 1, 4 do
	for i = 1, 3 do
		local x = ( squad - 2.5 ) * 400 + ( i - 2 ) * 40
		squadBots[ #squadBots + 1 ] = bot( CON.TEAM_COMBINE, squad, x )
	end
end
local firstBot, firstState = squadBots[ 1 ], CON.Bots.bots[ squadBots[ 1 ] ]

local alpha = point( "Alpha", 0, -1200 )
local bravo = point( "Bravo", 0, 1200 )
local charlie = point( "Charlie", CON.TEAM_COMBINE, -500 )
local delta = point( "Delta", CON.TEAM_COMBINE, 500 )
capturePoints = { alpha, bravo, charlie, delta }

-- Attack squads spread across the two enemy points and ignore unthreatened
-- owned points. This is the fix for parking on a captured objective.
local plan = CON.Bots.RefreshTeamTactics( CON.TEAM_COMBINE, now )
local attackPoints, defendCount = {}, 0
for index = 1, 4 do
	local member = assert( plan.squads[ index ], "every bot squad gets a team assignment" )
	if member.role == "attack" then attackPoints[ member.point ] = true
	elseif member.role == "defend" then defendCount = defendCount + 1 end
	assert( member.point ~= charlie and member.point ~= delta,
		"unthreatened owned points are not squad objectives" )
end
assert( attackPoints[ alpha ] and attackPoints[ bravo ], "attack squads cover more than one point" )
assert( defendCount == 0, "no garrison is left behind while enemy points remain" )

-- A threatened owned point draws exactly one defender; the rest keep attacking.
charlie.progress, charlie.capturing = 0.4, CON.TEAM_RESISTANCE
plan = CON.Bots.RefreshTeamTactics( CON.TEAM_COMBINE, now )
local charlieDefenders = 0
for index = 1, 4 do
	local member = plan.squads[ index ]
	if member.role == "defend" and member.point == charlie then charlieDefenders = charlieDefenders + 1 end
end
assert( charlieDefenders == 1, "one squad counterattacks a threatened point" )

-- Fire-team roles alternate between support by fire and flanking movement.
charlie.progress, charlie.capturing = 0, 0
plan = CON.Bots.RefreshTeamTactics( CON.TEAM_COMBINE, now )
local attackMember = plan.squads[ 1 ]
assert( attackMember.role == "attack", "first squad is attacking" )
local squadOne = squadMembers[ 1 ].members
local roles = {}
for _, member in ipairs( squadOne ) do
	roles[ CON.Bots.GetTacticalRole( member, CON.Bots.bots[ member ], attackMember ) ] = true
end
assert( roles.support and roles.maneuver, "a squad splits into support and maneuver elements" )
local firstRole = CON.Bots.GetTacticalRole( squadOne[ 1 ], CON.Bots.bots[ squadOne[ 1 ] ], attackMember )
now = now + 8
local nextRole = CON.Bots.GetTacticalRole( squadOne[ 1 ], CON.Bots.bots[ squadOne[ 1 ] ], attackMember )
assert( firstRole ~= nextRole, "fire-team elements bound after the overwatch interval" )

local supportSlot = CON.Bots.TacticalSlot( squadOne[ 1 ], alpha, "support", attackMember )
local maneuverSlot = CON.Bots.TacticalSlot( squadOne[ 1 ], alpha, "maneuver", attackMember )
assert( supportSlot:Distance( alpha:GetPos() ) > 300, "support element holds outside the capture zone" )
assert( maneuverSlot:Distance( alpha:GetPos() ) > 0, "maneuver element gets a flank position" )

-- When a point flips, the bot marks it for a short consolidation and skips a
-- stale attack assignment instead of standing on the captured point.
alpha.owner = CON.TEAM_COMBINE
firstState.goalEnt = alpha
firstState.lastGoalPoint, firstState.lastGoalOwner = alpha, 0
CON.Bots.UpdateTacticalGoal( firstBot, firstState )
assert( firstState.avoidGoal == alpha and firstState.avoidUntil > now,
	"captured point is avoided during consolidation" )
firstState.squadTactics = attackMember
assert( CON.Bots.GoalPoint( firstBot, firstState ) == bravo,
	"stale attack order falls through to the next enemy point" )

-- Once every point is owned, part of the team patrols between owned points
-- instead of every squad sitting on a capture zone.
alpha.owner, bravo.owner = CON.TEAM_COMBINE, CON.TEAM_COMBINE
plan = CON.Bots.RefreshTeamTactics( CON.TEAM_COMBINE, now )
local defend, patrol = 0, 0
local oldPatrolPoint
for index = 1, 4 do
	local member = plan.squads[ index ]
	if member.role == "defend" then defend = defend + 1 end
	if member.role == "patrol" then
		patrol = patrol + 1
		if oldPatrolPoint == nil then oldPatrolPoint = member.point end
	end
end
assert( defend >= 1 and patrol >= 1, "all-owned map leaves a garrison and a patrol" )
now = now + 10
local nextPlan = CON.Bots.RefreshTeamTactics( CON.TEAM_COMBINE, now )
local changedPatrol = false
for index = 1, 4 do
	local member = nextPlan.squads[ index ]
	if member.role == "patrol" and plan.squads[ index ].role == "patrol"
		and member.point ~= plan.squads[ index ].point then
		changedPatrol = true
	end
end
assert( changedPatrol, "patrol objectives rotate between owned points" )

-- Crouching is limited to support/defend elements under fire, in short bursts,
-- and never used by the assault element.
firstState.tacticalRole = "maneuver"
firstState.underFireUntil, firstState.nextCrouchAt, firstState.crouchUntil = now + 10, 0, 0
assert( not CON.Bots.ShouldCrouch( firstState, now, 900, true ),
	"attacking bots do not crouch" )
firstState.tacticalRole = "support"
assert( CON.Bots.ShouldCrouch( firstState, now, 900, true ),
	"support element crouches under fire at range" )
local crouchEnd = firstState.crouchUntil
assert( not CON.Bots.ShouldCrouch( firstState, crouchEnd + 0.01, 900, true ),
	"crouch is a burst, not a permanent stance" )
now = firstState.nextCrouchAt + 0.01
firstState.underFireUntil = now + 5
assert( CON.Bots.ShouldCrouch( firstState, now, 900, true ),
	"support element can crouch again after the pause" )
firstState.underFireUntil = 0
assert( not CON.Bots.ShouldCrouch( firstState, now + 0.1, 900, true ),
	"support element stands when no longer under fire" )
assert( not CON.Bots.ShouldCrouch( firstState, now, 900, false ),
	"bots do not crouch while moving" )
assert( not CON.Bots.ShouldCrouch( firstState, now, 400, true ),
	"close-range support elements keep moving/standing" )

print( "Bot squad objectives, fire-team bounding, consolidation and stance tactics passed" )
