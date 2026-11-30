-- Exercise the actual helicopter collision handler with mocked physics data.
local f=assert(io.open('gamemode/entities/contention_veh_heli.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('local FLIGHT = {',1,true)); local b=assert(s:find('local ROTOR_SND',a,true))
local c=assert(s:find('function ENT:PhysicsCollide( data )',b,true)); local d=assert(s:find('-- Apply blast knockback',c,true))
ENT={}; IN_JUMP=1; IN_DUCK=2
local now=10
function CurTime() return now end
function IsValid(e) return type(e)=='table' and not e.removed end
local V={}; V.__index=V
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
function V:Dot(v) return self.x*v.x+self.y*v.y+self.z*v.z end
function isvector(v) return getmetatable(v)==V end
assert(loadstring(s:sub(a,b-1)..s:sub(c,d-1)))()
local world={IsWorld=function() return true end}; local prop={IsWorld=function() return false end}
local function hull(up,pilot)
 local h={conGrounded=false,damage=0,grounded=0,pilot=pilot}
 setmetatable(h,{__index=ENT})
 function h:GetPhysicsObject() return {} end
 function h:GetOccupant() return self.pilot end
 function h:GetUp() return Vector(0,0,up or 1) end
 function h:WorldSpaceAABB() return Vector(-100,-100,0),Vector(100,100,100) end
 function h:SetGrounded(g) assert(g==true); self.grounded=self.grounded+1 end
 function h:TakeDamage(n) self.damage=self.damage+n; if self.destroyOnHit then self.removed=true end end
 return h
end
local function collision(h,velocity,normal,hit,entity)
 h:PhysicsCollide({HitEntity=entity or world,OurOldVelocity=velocity,HitNormal=normal,HitPos=hit})
end
local down=Vector(0,0,-500); local normal=Vector(0,0,1); local gear=Vector(0,0,3)
local h=hull(); collision(h,down,normal,gear); assert(h.damage==30 and h.grounded==1)
h=hull(); collision(h,down,Vector(0,0,-1),gear); assert(h.damage==30 and h.grounded==1,'normal sign must not alter landing')
h=hull(); collision(h,Vector(0,0,-470),normal,gear); assert(h.damage==0 and h.grounded==1)
h=hull(); collision(h,Vector(0,0,-800),normal,gear); assert(h.damage==480)
h=hull(); collision(h,Vector(0,0,-1200),normal,gear); assert(h.damage==1080,'extreme touchdown must remain dangerous')
h=hull(); collision(h,down,normal,nil); assert(h.damage==640,'missing hit position must not grant relief')
h=hull(); collision(h,down,normal,Vector(0,0,80)); assert(h.damage==640,'upper body contact must not grant relief')
h=hull(); collision(h,Vector(600,0,-100),normal,gear); assert(h.damage==0,'fast horizontal travel alone must not cause landing damage')
h=hull(); collision(h,down,Vector(0.6,0,0.8),gear); assert(h.damage==0,'floor-like slopes use normal impact speed')
h=hull(); collision(h,Vector(0,0,-800),Vector(0.8,0,0.6),gear); assert(h.damage==560,'steep surface must use ordinary deck damage')
h=hull(); collision(h,Vector(0,0,500),normal,gear); assert(h.damage==640,'upward contact must not gain landing relief')
h=hull(0.5); collision(h,down,normal,gear); assert(h.damage==1600,'tilted crash must retain multiplier')
h=hull(-1); collision(h,down,normal,gear); assert(h.damage==2560,'inverted crash must retain multiplier')
h=hull(); collision(h,Vector(-640,0,-100),Vector(1,0,0),gear); assert(math.abs(h.damage-448)<0.001,'wall damage should be unchanged')
local jump={Alive=function() return true end,KeyDown=function(_,k) return k==IN_JUMP end}
h=hull(1,jump); collision(h,Vector(0,0,-300),normal,gear); assert(h.grounded==0 and h.damage==0)
h=hull(1,jump); collision(h,down,normal,gear); assert(h.damage==30 and h.grounded==1)
local duck={Alive=function() return true end,KeyDown=function(_,k) return k==IN_DUCK end}
h=hull(1,duck); collision(h,down,normal,gear); assert(h.damage==30)
h=hull(); collision(h,down,normal,gear,prop); assert(h.damage==0 and h.grounded==0)
h=hull(); h.conGrounded=nil; collision(h,down,normal,gear); assert(h.damage==0 and h.grounded==0)
h=hull(); collision(h,down,normal,gear); collision(h,down,normal,gear); assert(h.damage==30 and h.grounded==1,'multi-contact cooldown must hold')
now=now+0.11; collision(h,down,normal,gear); assert(h.damage==60)
h=hull(); h.destroyOnHit=true; collision(h,down,normal,gear); assert(h.removed and h.grounded==0,'removed hull must not ground')
print('Helicopter landing and crash classifications passed')
