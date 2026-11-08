-- Exercise the real helicopter aim receiver, turret pose and rotor helpers.
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function math.NormalizeAngle(x) return (x+180)%360-180 end
function IsValid(e) return type(e)=='table' and not e.invalid end
local angle={}; angle.__index=angle
function Angle(p,y,r) return setmetatable({p=p,y=y,r=r or 0},angle) end
function angle:Forward()
 local p,y=math.rad(self.p),math.rad(self.y)
 local v={x=math.cos(p)*math.cos(y),y=math.cos(p)*math.sin(y),z=-math.sin(p)}
 function v:Angle() return Angle(math.deg(math.atan2(-self.z,math.sqrt(self.x*self.x+self.y*self.y))),math.deg(math.atan2(self.y,self.x)),0) end
 return v
end
local function close(a,b) assert(math.abs(a-b)<0.001, tostring(a)..' ~= '..tostring(b)) end
CON={}; SERVER=false; CLIENT=false; dofile('gamemode/sh_util.lua')
local hull={yaw=170, pitch=0, values={}, calls={}}
function hull:WorldToLocalAngles(a) return Angle(math.NormalizeAngle(a.p-self.pitch),math.NormalizeAngle(a.y-self.yaw),0) end
function hull:LocalToWorldAngles(a) return Angle(a.p+self.pitch,a.y+self.yaw,0) end
function hull:GetClass() return 'contention_veh_heli' end
function hull:SetNWBool(k,v) self.values[k]=v; self.calls[k]=(self.calls[k] or 0)+1 end
function hull:SetNWAngle(k,v) self.values[k]=v; self.calls[k]=(self.calls[k] or 0)+1 end
local a=CON.ClampHeliGunnerAim(hull,Angle(-80,-100,0)); local l=hull:WorldToLocalAngles(a)
close(l.p,-20); close(l.y,40)
a=CON.ClampHeliGunnerAim(hull,Angle(75,100,0)); l=hull:WorldToLocalAngles(a)
close(l.p,75); close(l.y,-40)
-- A full 3-D basis verifies clamping against a pitched and rolled hull, not
-- just independent Euler-angle subtraction.
local p,y,r=math.rad(-25),math.rad(179),math.rad(30)
local cp,sp,cy,sy,cr,sr=math.cos(p),math.sin(p),math.cos(y),math.sin(y),math.cos(r),math.sin(r)
local forward={cp*cy,cp*sy,-sp}
local left={sr*sp*cy-cr*sy,sr*sp*sy+cr*cy,sr*cp}
local up={cr*sp*cy+sr*sy,cr*sp*sy-sr*cy,cr*cp}
local function vecangle(x,y,z) return Angle(math.deg(math.atan2(-z,math.sqrt(x*x+y*y))),math.deg(math.atan2(y,x)),0) end
local tilted={}
function tilted:LocalToWorldAngles(a)
 local v=a:Forward(); return vecangle(forward[1]*v.x+left[1]*v.y+up[1]*v.z,forward[2]*v.x+left[2]*v.y+up[2]*v.z,forward[3]*v.x+left[3]*v.y+up[3]*v.z)
end
function tilted:WorldToLocalAngles(a)
 local v=a:Forward(); return vecangle(forward[1]*v.x+forward[2]*v.y+forward[3]*v.z,left[1]*v.x+left[2]*v.y+left[3]*v.z,up[1]*v.x+up[2]*v.y+up[3]*v.z)
end
local tiltedAim=tilted:LocalToWorldAngles(Angle(35,70,0))
local clamped=tilted:WorldToLocalAngles(CON.ClampHeliGunnerAim(tilted,tiltedAim)); close(clamped.p,35); close(clamped.y,40)
-- Install the actual shared receiver, then test its vehicle/role isolation.
local f=assert(io.open('gamemode/entities/contention_veh_apc.lua')); local apc=f:read('*a'); f:close()
local start=assert(apc:find('net.Receive( "contention_setvehaim"',1,true)); local finish=assert(apc:find('\nend )',start,true))+6
local received,handler; net={Receive=function(_,fn) handler=fn end, ReadAngle=function() return received end}
assert(loadstring(apc:sub(start,finish)))()
local pod={role='gunner',parent=hull,GetNWEntity=function(self) return self.parent end,GetNWString=function(self) return self.role end}
local gunner={seat=pod,live=true,IsPlayer=function() return true end,IsBot=function() return false end,Alive=function(self) return self.live end,GetVehicle=function(self) return self.seat end}
hull.Pods={nil,pod}; received=Angle(0,-100,0); handler(0,gunner); close(hull:WorldToLocalAngles(pod.con_aim).y,40); assert(pod.con_aim_owner==gunner)
pod.role='pilot'; received=Angle(5,-100,0); handler(0,gunner); close(pod.con_aim.y,-100)
pod.role='gunner'; pod.parent={GetClass=function() return 'contention_veh_apc' end}; handler(0,gunner); close(pod.con_aim.y,-100); pod.parent=hull
-- Load server helpers from the actual entity source.
f=assert(io.open('gamemode/entities/contention_veh_heli.lua')); local heli=f:read('*a'); f:close()
start=assert(heli:find('function ENT:UpdateGunnerAim(',1,true)); finish=assert(heli:find('function ENT:UpdateCannonHeat(',start,true))
ENT={}; assert(loadstring(heli:sub(start,finish-1)))(); setmetatable(hull,{__index=ENT})
handler(0,gunner); hull:UpdateGunnerAim(gunner); assert(hull.values.con_heli_gunoccupied and hull.values.con_heli_aimvalid)
close(hull:WorldToLocalAngles(hull.values.con_heli_gunaim).y,40)
local count=hull.calls.con_heli_gunaim; hull:UpdateGunnerAim(gunner); assert(hull.calls.con_heli_gunaim==count,'unchanged aim must not be resent')
hull.yaw=120; hull:UpdateGunnerAim(gunner); close(hull:WorldToLocalAngles(pod.con_aim).y,40)
gunner.live=false; hull:UpdateGunnerAim(gunner); assert(not hull.values.con_heli_gunoccupied and not hull.values.con_heli_aimvalid)
gunner.live=true; pod.con_aim=nil; hull:UpdateGunnerAim(gunner); assert(hull.values.con_heli_gunoccupied and not hull.values.con_heli_aimvalid,'new seat waits for aim')
handler(0,gunner); hull:UpdateGunnerAim(gunner); assert(hull.values.con_heli_aimvalid)
-- Rotor helper initializes once, advances at the supplied rate, and retries missing sequences.
local rotor={missing=true,resets=0,frames=0}
function rotor:LookupSequence() return self.missing and -1 or 3 end
function rotor:ResetSequence(seq) assert(seq==3); self.resets=self.resets+1 end
function rotor:SetPlaybackRate(v) self.rate=v end
function rotor:FrameAdvance(dt) self.frames=self.frames+dt end
ENT.UpdateRotorAnimation(rotor,0,0.1); assert(rotor.resets==0 and rotor.frames==0)
rotor.missing=false; ENT.UpdateRotorAnimation(rotor,0.5,0.1); assert(rotor.resets==1 and rotor.rate==0.5 and rotor.frames==0.1)
ENT.UpdateRotorAnimation(rotor,0,0.1); assert(rotor.resets==1 and rotor.rate==0 and rotor.frames==0.2)
-- Run the actual Think ramp, including a gunner-only departure with no bail clock.
start=assert(heli:find('\tself.conRotorRate = math.Approach(',1,true)); finish=assert(heli:find('\n\tself:UpdateGunnerAim',start,true))
local ramp=assert(loadstring('return function(self,audioLive,dt) local FLIGHT={spoolUp=1.2,spoolDown=3}\n'..heli:sub(start,finish-1)..'\nend'))()
function math.Approach(v,target,step) if v<target then return math.min(v+step,target) else return math.max(v-step,target) end end
rotor.conRotorRate=0; rotor.UpdateRotorAnimation=ENT.UpdateRotorAnimation
ramp(rotor,true,0.6); close(rotor.rate,0.5); ramp(rotor,true,0.6); close(rotor.rate,1)
ramp(rotor,false,1.5); close(rotor.rate,0.5); ramp(rotor,false,1.5); close(rotor.rate,0)
-- Exercise the actual client pose function with live, stale and absent aim.
start=assert(heli:find('function ENT:UpdateGunnerPose()',1,true)); finish=assert(heli:find('\nend',start,true))+4
assert(loadstring(heli:sub(start,finish)))()
function hull:GetNWBool(k,d) local v=self.values[k]; if v==nil then return d end; return v end
function hull:GetNWAngle(k,d) return self.values[k] or d end
function hull:GetAngles() return Angle(0,self.yaw,0) end
function hull:SetPoseParameter(k,v) self.values[k]=v end
function hull:InvalidateBoneCache() self.invalidated=true end
hull.values.con_heli_gunaim=Angle(10,hull.yaw-25,0); hull:UpdateGunnerPose(); close(hull.values.weapon_yaw,-25); close(hull.values.weapon_pitch,-10); assert(hull.invalidated)
hull.values.con_heli_aimvalid=false; hull:UpdateGunnerPose(); close(hull.values.weapon_yaw,0); close(hull.values.weapon_pitch,0)
print('Helicopter turret aim, replication, pose and rotor helpers passed')
