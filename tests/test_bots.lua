-- Behavioral regressions for actual player-bot code with mocked GMod APIs.
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2, IsCombatTeam = function(t) return t == 1 or t == 2 end }
local now = 0
function CurTime() return now end
function IsValid(e) return type(e) == 'table' and not e.invalid end
math.Rand = function(a, b) return (a + b) / 2 end
local profileNow = 0
function SysTime() return profileNow end
local profileCvars = {}
function CreateConVar(name, default)
	local value = tostring(default)
	local cvar = {
		GetBool=function() return value == '1' or value == 'true' end,
		GetFloat=function() return tonumber(value) or 0 end,
		SetBool=function(_, v) value = v and '1' or '0' end,
		SetFloat=function(_, v) value = tostring(v) end,
	}
	profileCvars[name] = cvar
	return cvar
end
math.NormalizeAngle = function(a) return (a + 180) % 360 - 180 end
math.AngleDifference = function(a, b) return math.NormalizeAngle(a - b) end
local vector = {}; vector.__index = vector
function Vector(x, y, z) return setmetatable({x=x,y=y,z=z}, vector) end
function vector.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function vector.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function vector.__mul(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function vector.__unm(a) return Vector(-a.x,-a.y,-a.z) end
function vector:LengthSqr() return self.x*self.x+self.y*self.y+self.z*self.z end
function vector:Length() return math.sqrt(self:LengthSqr()) end
function vector:Distance(b) return (self-b):Length() end
function vector:GetNormalized() local n=self:Length(); return n>0 and self*(1/n) or Vector(0,0,0) end
function vector:Normalize() local n=self:Length(); if n>0 then self.x,self.y,self.z=self.x/n,self.y/n,self.z/n end end
function vector:Cross(b) return Vector(self.y*b.z-self.z*b.y,self.z*b.x-self.x*b.z,self.x*b.y-self.y*b.x) end
function vector:Dot(b) return self.x*b.x+self.y*b.y+self.z*b.z end
function vector:Angle() return Angle(0,math.deg(math.atan2(self.y,self.x)),0) end
function Angle(p,y,r) return {pitch=p,yaw=y,p=p,y=y,r=r,
 Forward=function(self) local a=math.rad(self.yaw); return Vector(math.cos(a),math.sin(a),0) end,
 Right=function(self) local a=math.rad(self.yaw); return Vector(math.sin(a),-math.cos(a),0) end} end
function LerpAngle(_,_,b) return b end
IN_SPEED=1; IN_JUMP=2; IN_ATTACK=4; IN_RELOAD=8; MASK_SHOT=1; MASK_SOLID_BRUSHONLY=2
bit=require('bit')
local all={}; player={GetAll=function() return all end}
local trace=function() return {Hit=false} end
util={TraceLine=function(t) return trace(t) end}
hook={Add=function() end}; concommand={Add=function() end}; timer={Simple=function() end}; GM={}
CON.Vehicles={Live={}}
dofile('gamemode/sv_bots.lua')
local function actor(team,pos)
 return {pos=pos,team=team,live=true,onground=true,
 Team=function(self) return self.team end,EyePos=function(self) return self.pos end,GetPos=function(self) return self.pos end,
 WorldSpaceCenter=function(self) return self.pos end,Alive=function(self) return self.live end,
 GetNWBool=function(self) return self.editing or false end,InVehicle=function(self) return self.seat~=nil end,
 GetVehicle=function(self) return self.seat end,IsPlayer=function() return true end,OnGround=function(self) return self.onground end,
 GetRunSpeed=function() return 300 end,GetVelocity=function(self) return self.velocity or Vector(0,0,0) end,
 SetEyeAngles=function(self,a) self.eyeAngle=a end,GetActiveWeapon=function(self) return self.weapon end,EntIndex=function() return 1 end}
end
local function command()
 return {buttons=0,forward=0,side=0,ClearButtons=function(self) self.buttons=0 end,
 ClearMovement=function(self) self.forward=0; self.side=0 end,SetViewAngles=function(self,a) self.angle=a end,
 SetForwardMove=function(self,n) self.forward=n end,SetSideMove=function(self,n) self.side=n end,
 GetSideMove=function(self) return self.side end,SetButtons=function(self,n) self.buttons=n end,GetButtons=function(self) return self.buttons end}
end
local bot=actor(1,Vector(0,0,0)); local close=actor(2,Vector(100,0,0)); local far=actor(2,Vector(200,0,0)); all={bot,close,far}
trace=function(t) if t.mask==MASK_SHOT and t.endpos==close.pos then return {Hit=true,Entity={}} end return {Hit=false} end
assert(CON.Bots.FindTarget(bot)==far, 'wall must block even a nearby enemy')
trace=function() return {Hit=false} end
assert(CON.Bots.FindTarget(bot)==close, 'select nearest visible enemy')
close.team=1; far.editing=true; assert(CON.Bots.FindTarget(bot)==nil, 'friendly and editor players are excluded')
close.team=2; far.editing=false
trace=function(t) if t.mask==MASK_SHOT then return {Hit=true,Entity=close} end return {Hit=false} end
assert(CON.Bots.FindTarget(bot)==close, 'trace may hit the intended target')
local seat={GetPos=function() return Vector(80,0,0) end,GetNWEntity=function(self) return self.hull end}
local hull={}; local engine={WorldSpaceCenter=function() return Vector(80,0,0) end}; hull.engine=engine; seat.hull=hull; close.seat=seat
trace=function(t) if t.mask==MASK_SHOT then return {Hit=true,Entity=engine} end return {Hit=false} end
assert(CON.Bots.FindTarget(bot)==close, 'target vehicle hull should be accepted')
trace=function(t) if t.mask==MASK_SHOT then return {Hit=true,Entity={}} end return {Hit=false} end
assert(CON.Bots.FindTarget(bot)==nil, 'unrelated obstruction must not count as target hull')
close.seat=nil

local state={path={Vector(1000,0,0)},pathAt=1,pathJumps={},aimAng=Angle(0,0,0),stuckCount=0,goalEnt={}}
CON.Bots.bots[bot]=state; local cmd=command(); bot.onground=false
local north=actor(2,Vector(0,200,0)); state.target=north
trace=function() return {Hit=false} end
CON.Bots.Drive(bot,cmd)
assert(state.fire, 'visible and aligned target should be fireable')
assert(math.abs(cmd.angle.yaw-90)<0.01 and math.abs(cmd.forward)<0.01 and math.abs(cmd.side-300)<0.01, 'move east while facing north')
assert(cmd.angle==bot.eyeAngle, 'command and entity angles must match')
local west=actor(2,Vector(-200,0,0)); state.target=west; CON.Bots.Drive(bot,cmd)
assert(math.abs(cmd.forward+300)<0.01 and math.abs(cmd.side)<0.01, 'move east while facing west')
trace=function(t) if t.mask==MASK_SHOT then return {Hit=true,Entity={}} end return {Hit=false} end
state.target=north; CON.Bots.Drive(bot,cmd); assert(not state.fire, 'never fire through newly occluding wall')
north.team=1; CON.Bots.Drive(bot,cmd); assert(state.target==nil and not state.fire, 'target changing teams must be dropped')
north.team=2; state.target=north
trace=function(t) if t.mask==MASK_SOLID_BRUSHONLY then return {Hit=true,HitNormal=Vector(-1,0,0)} end return {Hit=false} end
CON.Bots.Drive(bot,cmd); assert(math.abs(cmd.forward)>1 and math.abs(cmd.side)>1, 'wall slide should alter world movement')

-- Round-start countdown: the movement lock is look-only for humans and a
-- command gate for fake clients. The real Drive must not read the forced
-- standstill as a path failure and abandon the bot's objective.
local lockState = { path = { Vector( 1000, 0, 0 ) }, pathAt = 1, pathJumps = {},
	aimAng = Angle( 0, 0, 0 ), stuckCount = 2, stuckSince = now, stuckYaw = 0,
	stuckAnchor = Vector( 0, 0, 0 ), goalEnt = {} }
CON.Bots.bots[ bot ] = lockState
CON.RoundStartMovementLocked = function() return true end
local lockCmd = command()
CON.Bots.Drive( bot, lockCmd )
assert( lockState.stuckCount == 0 and lockState.stuckSince == nil,
	'countdown hold clears stale stall tracking' )
assert( lockCmd.forward == 0 and lockCmd.side == 0 and lockCmd.buttons == 0,
	'countdown hold emits no bot command' )
CON.Bots.bots[ bot ] = state

bot.IsBot = function() return true end
local savedDrive = CON.Bots.Drive
CON.Bots.Drive = function( _, c )
	c:SetForwardMove( 300 )
	c:SetSideMove( 200 )
	c:SetButtons( bit.bor( c:GetButtons(), IN_JUMP ) )
end
local lockedCmd = command()
GM.StartCommand( GM, bot, lockedCmd )
assert( lockedCmd.forward == 0 and lockedCmd.side == 0, 'round-start lock clears bot movement' )
assert( bit.band( lockedCmd.buttons, IN_JUMP ) == 0, 'round-start lock clears bot jump input' )
CON.RoundStartMovementLocked = function() return false end
local freeCmd = command()
GM.StartCommand( GM, bot, freeCmd )
assert( freeCmd.forward == 300 and freeCmd.side == 200, 'bot movement resumes after the countdown' )

-- The same gate clears a human command during the hold; the human camera is
-- freed by the move-type lock in sv_gamemode, not by input at this layer.
local human = actor( 1, Vector( 0, 0, 0 ) )
human.IsBot = function() return false end
CON.RoundStartMovementLocked = function() return true end
local humanCmd = command()
humanCmd:SetForwardMove( 250 )
humanCmd:SetSideMove( -25 )
humanCmd:SetButtons( bit.bor( IN_JUMP, IN_ATTACK ) )
GM.StartCommand( GM, human, humanCmd )
assert( humanCmd.forward == 0 and humanCmd.side == 0, 'round-start lock clears human movement' )
assert( humanCmd.buttons == 0, 'round-start lock clears human input buttons' )
CON.RoundStartMovementLocked = function() return false end
local humanFree = command()
humanFree:SetForwardMove( 250 )
GM.StartCommand( GM, human, humanFree )
assert( humanFree.forward == 250, 'human movement resumes after the countdown' )
CON.Bots.Drive = savedDrive
CON.RoundStartMovementLocked = nil
bot.IsBot = nil

-- Simulate both command and periodic path rebuilds, without moving.
trace=function() return {Hit=true,HitNormal=Vector(-1,0,0)} end
bot.onground=true; state.target=nil; state.goalEnt={}; state.stuckGoal=nil; state.stuckCount=0; now=0
for i=0,100 do
 now=i*0.25; if not state.path then state.path={Vector(1000,0,0)}; state.pathAt=1 end
 CON.Bots.Drive(bot,cmd)
 if state.avoidGoal then break end
end
assert(state.avoidGoal and state.avoidUntil>now, 'persistent stall must replan repeatedly then avoid objective')
state.goalEnt={}; state.path={Vector(1000,0,0)}; state.pathAt=1; state.stuckCount=0; state.stuckSince=nil; state.stuckGoal=state.goalEnt; now=30
CON.Bots.Drive(bot,cmd); now=32; bot.pos=Vector(60,0,0); CON.Bots.Drive(bot,cmd)
assert(state.stuckSince==now and state.stuckCount==0, 'meaningful movement resets stall clock')
bot.pos=Vector(0,0,0)

local origin={GetID=function() return 1 end,GetCenter=function() return Vector(0,0,0) end}
local lower={GetID=function() return 2 end,GetCenter=function() return Vector(1000,0,0) end}
local upper={GetID=function() return 3 end,GetCenter=function() return Vector(1000,0,500) end}
origin.GetAdjacentAreas=function() return {lower,upper} end
navmesh={GetNavArea=function() return origin end,GetNearestNavArea=function(p) return p.z>250 and upper or lower end,IsLoaded=function() return false end}
local function point(x,z) return {GetPos=function() return Vector(x,0,z) end,GetNWInt=function() return 0 end} end
local pathState={goalEnt=point(1000,0),pathAt=1}; now=40
CON.Bots.UpdatePath(bot,pathState); assert(pathState.path[#pathState.path].z==0)
pathState.goalEnt=point(1000,500); now=40.1; CON.Bots.UpdatePath(bot,pathState)
assert(pathState.path[#pathState.path].z==500, 'stacked floor must rebuild immediately')
pathState.goalEnt=point(1010,500); now=40.2; CON.Bots.UpdatePath(bot,pathState)
assert(pathState.path[#pathState.path].x==1010, 'goal inside same XY cell must update')
local other={goalEnt=pathState.goalEnt,pathAt=1}; CON.Bots.UpdatePath(bot,other)
assert(other.path~=pathState.path and other.pathJumps~=pathState.pathJumps, 'cached path arrays must be private')
navmesh.GetNavArea=function() return nil end; navmesh.GetNearestNavArea=function() return nil end
local fallback={goalEnt=point(1000,0),pathAt=1}; CON.Bots.UpdatePath(bot,fallback)
assert(fallback.pathFallback and fallback.path[#fallback.path].x==1000, 'no navmesh keeps direct fallback')
-- The opt-in profiler is inert by default, then records A* work when enabled.
local profileCvar = profileCvars.con_bot_profile
assert(profileCvar and not profileCvar:GetBool(), 'bot profiling must default off')
profileCvar:SetBool(true)
profileNow = profileNow + 0.01
local beforeProfile = CON.Bots.GetProfileSnapshot()
CON.Bots.NavPath(origin, origin, Vector(0,0,0))
profileNow = profileNow + 0.01
local afterProfile = CON.Bots.GetProfileSnapshot()
assert(afterProfile.navCalls == beforeProfile.navCalls + 1, 'profile must count A* calls')
assert(afterProfile.navFound == beforeProfile.navFound + 1, 'profile must count successful routes')
profileCvar:SetBool(false)
assert(not CON.Bots.GetProfileSnapshot().enabled, 'profiling can be disabled at runtime')

-- A closed door on the walking line is opened once, then left alone until
-- the retry cooldown; an already open door must never be toggled shut.
MASK_SOLID = 4
USE_ON = 0
local door = { live = true, doorState = 0, uses = 0 }
function door:GetClass() return 'prop_door_rotating' end
function door:GetInternalVariable(key)
 if key == 'm_eDoorState' then return self.doorState end
end
function door:Use(activator, caller, useType)
 self.uses = self.uses + 1
 self.activator = activator
 self.caller = caller
 self.useType = useType
end
assert(CON.Bots.IsClosedDoor(door), 'closed prop door must be detected')
door.doorState = 2
assert(not CON.Bots.IsClosedDoor(door), 'open prop door must not be treated as closed')
door.doorState = 0

trace = function(t)
 if t.mask == MASK_SOLID then return { Hit = true, Entity = door } end
 return { Hit = false }
end
local doorState = {
 path = { Vector(1000, 0, 0) }, pathAt = 1, pathJumps = {},
 aimAng = Angle(0, 0, 0), stuckCount = 0, goalEnt = {}, target = nil,
}
CON.Bots.bots[bot] = doorState
bot.pos = Vector(0, 0, 0)
bot.velocity = Vector(0, 0, 0)
bot.onground = true
now = 200
CON.Bots.Drive(bot, cmd)
assert(door.uses == 1, 'closed door on the route must be opened')
assert(door.activator == bot and door.caller == bot and door.useType == USE_ON,
 'the bot opens the door with USE_ON')
CON.Bots.Drive(bot, cmd)
assert(door.uses == 1, 'door use must be throttled')
now = 202
CON.Bots.Drive(bot, cmd)
assert(door.uses == 2, 'a door that stayed closed is retried after the cooldown')
door.doorState = 2
now = 204
CON.Bots.Drive(bot, cmd)
assert(door.uses == 2, 'an open door must not be toggled')

print('Bot target visibility, steering, recovery, route, door and profiler regressions passed')
