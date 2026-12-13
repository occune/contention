-- Deploy rules: a point being retaken spawns the player in its proximity on
-- open floor (not on the point), and a teammate under fire cannot be spawned on.
local f=assert(io.open('gamemode/sv_spawn.lua','r')); local source=f:read('*a'); f:close()
local a=assert(source:find('-- Spawns ---',1,true))
local b=source:find('-- Overlap ghosting',a,true) or (#source+1)
local chunk=assert(loadstring(source:sub(a,b-1)))
local V={}; V.__index=V
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
function V.__add(x,y) return Vector(x.x+y.x,x.y+y.y,x.z+y.z) end
function V.__sub(x,y) return Vector(x.x-y.x,x.y-y.y,x.z-y.z) end
function V:Distance(o) local dx,dy,dz=self.x-o.x,self.y-o.y,self.z-o.z; return math.sqrt(dx*dx+dy*dy+dz*dz) end
function V:Angle() return {p=0,y=math.deg(math.atan2(self.y,self.x)),r=0} end
function Angle(p,y,r) return {p=p,y=y,r=r} end
function IsValid(x) return type(x)=='table' and not x.invalid end
local now=1; function CurTime() return now end
CON={Register={spawn={}},TEAM_COMBINE=1,TEAM_RESISTANCE=2,IsCombatTeam=function(t) return t==1 or t==2 end,
 GetConfig=function(_,d) return d end}
navmesh={IsLoaded=function() return false end}
MASK_SOLID=1; MASK_SOLID_BRUSHONLY=2; angle_zero={}; local actors={}; player={GetAll=function() return actors end}
-- A wall stands east of the point (x > 500): the brush-only sight line to a
-- spot behind it is blocked, so the spawn must pick a spot in the open.
util={TraceLine=function(t)
	if t.mask==MASK_SOLID_BRUSHONLY then return {Hit=(t.endpos.x>500)} end
	return {Hit=true,HitPos=Vector(t.start.x,t.start.y,0),HitNormal=Vector(0,0,1)}
end, TraceHull=function() return {Hit=false} end}
ents={FindByClass=function() return {} end}
chunk()

local nw={con_owner=1,con_contested=true,con_radius=300}
local cp={GetClass=function() return 'contention_capture_point' end,
 GetNWInt=function(_,k,d) local v=nw[k]; if v==nil then return d end return v end,
 GetNWBool=function(_,k,d) local v=nw[k]; if v==nil then return d end return v end,
 GetNWFloat=function(_,k,d) local v=nw[k]; if v==nil then return d end return v end,
 GetPos=function() return Vector(0,0,0) end,GetAngles=function() return angle_zero end}
CON.GetCapturePoints=function() return {cp} end
-- One enemy on the west side of the point: the spot is chosen away from it.
local enemy={Team=function() return 2 end,Alive=function() return true end,GetNWBool=function(_,_,d) return d end,GetPos=function() return Vector(-200,0,0) end}
actors={enemy}
local ply={Team=function() return 1 end,GetPos=function() return Vector(9000,0,0) end,GetAngles=function() return angle_zero end}
ply.conSpawnChosen=cp
assert(CON.PointUnderAttack(cp,1),'a contested owned point is under attack')
local pos,ang,src=CON.ChooseSpawnPos(ply)
assert(pos and src==cp,'the contested point still provides the spawn')
local d=math.sqrt(pos.x*pos.x+pos.y*pos.y)
assert(d>=300*1.4-1,'the player spawns outside the capture radius, not on the point')
assert(pos.x<=500,'a spot behind a wall is rejected')
local turn=(ang.y-math.deg(math.atan2(0-pos.y,0-pos.x)))%360
assert(turn<0.01 or turn>359.99,'the player faces the point')
assert(pos.x>0,'the spot is on the side away from the enemy')

-- Enemy capture progress also counts; an idle point spawns on the marker.
nw.con_contested=false; nw.con_capturing=2; nw.con_progress=0.3
assert(CON.PointUnderAttack(cp,1),'enemy capture progress counts as an attack')
nw.con_capturing=0; nw.con_progress=0; now=5
pos=CON.ChooseSpawnPos(ply)
assert(pos and math.sqrt(pos.x*pos.x+pos.y*pos.y)<200,'a quiet point spawns on its marker')

-- A teammate hurt in the last few seconds is listed but blocked.
local mate={conLastHurtAt=10}
now=12; assert(CON.SquadMateUnderFire(mate),'a recently hurt teammate is under fire')
now=20; assert(not CON.SquadMateUnderFire(mate),'the block lifts after a few quiet seconds')
assert(not CON.SquadMateUnderFire({}),'an unhurt teammate is available')
print('Contested-point proximity spawns and teammate under-fire block passed')
