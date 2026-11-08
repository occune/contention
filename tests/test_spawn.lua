-- Exercise spawn selection from either the original or extracted module.
local path='gamemode/sv_gamemode.lua'; local f=io.open('gamemode/sv_spawn.lua','r')
if f then path='gamemode/sv_spawn.lua' else f=assert(io.open(path,'r')) end
local source=f:read('*a'); f:close()
local a=assert(source:find('local function spawnAvailable',1,true))
local b=source:find('-- Overlap ghosting',a,true) or (#source+1)
local chunk=assert(loadstring(source:sub(a,b-1)))
local V={}; V.__index=V
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
function V.__add(x,y) return Vector(x.x+y.x,x.y+y.y,x.z+y.z) end
function V.__sub(x,y) return Vector(x.x-y.x,x.y-y.y,x.z-y.z) end
function IsValid(x) return type(x)=='table' and not x.invalid end
local now=1; function CurTime() return now end
CON={Register={spawn={}},TEAM_COMBINE=1,TEAM_RESISTANCE=2}; navmesh={IsLoaded=function() return false end}
MASK_SOLID=1; MASK_SOLID_BRUSHONLY=2; angle_zero={}; local actors={}; player={GetAll=function() return actors end}
local ground=true
util={TraceLine=function(t) if t.mask==MASK_SOLID_BRUSHONLY then return {Hit=false} end; return ground and {Hit=true,HitPos=Vector(t.start.x,t.start.y,0),HitNormal=Vector(0,0,1)} or {Hit=false} end,
TraceHull=function() return {Hit=false} end}
ents={FindByClass=function() return {} end}
chunk()
local marker={GetNWInt=function(_,k,d) if k=='con_team' then return 1 end return d end,GetPos=function() return Vector(0,0,0) end,GetAngles=function() return angle_zero end}
CON.Register.spawn={marker}
local positions={}
for i=1,32 do
 local p={Team=function() return 1 end,GetPos=function() return Vector(5000,0,0) end,GetAngles=function() return angle_zero end,Alive=function() return false end}
 actors[#actors+1]=p; local pos=assert(CON.ChooseSpawnPos(p))
 for _,other in ipairs(positions) do assert(math.abs(pos.x-other.x)>=36 or math.abs(pos.y-other.y)>=36, 'reserved hulls overlap') end
 positions[#positions+1]=pos
end
ground=false; now=5
local p={Team=function() return 1 end,GetPos=function() return Vector(0,0,0) end,GetAngles=function() return angle_zero end}
assert(CON.ChooseSpawnPos(p)==nil, 'invalid ground should retain engine fallback')
print('Spawn reservations and invalid-ground fallback passed')
