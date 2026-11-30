-- Helicopter seat camera and shared aim uplink, executed with GMod-style mocks.
SERVER=false; CLIENT=true; CON={}; function IsValid(e) return type(e)=='table' and not e.invalid end
function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
function math.NormalizeAngle(x) return (x+180)%360-180 end
function FrameTime() return 0.125 end
local now=0; function CurTime() return now end
local V={}; V.__index=V
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
function V.__add(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function V.__sub(a,b) return Vector(a.x-b.x,a.y-b.y,a.z-b.z) end
function V.__mul(a,b) return Vector(a.x*b,a.y*b,a.z*b) end
function Angle(p,y,r) return {p=p,y=y,r=r,Forward=function() local v=Vector(1,0,0); function v:Angle() return Angle(p,y,0) end; return v end} end
function LerpAngle(_,_,b) return b end
local hooks={}; hook={Add=function(event,name,f) hooks[name]=f end}
local sent=0; net={Start=function(n) assert(n=='contention_setvehaim') end,WriteAngle=function() end,SendToServer=function() sent=sent+1 end}
util={TraceLine=function() return {Hit=false} end}; MASK_SOLID_BRUSHONLY=1
local body={CannonMuzzle=Vector(130,0,-8),CamDistance=280,CamHeight=46,
 GetClass=function() return 'contention_veh_heli' end,EntIndex=function() return 1 end,
 LocalToWorld=function(_,pos) return pos+Vector(100,200,300) end,WorldSpaceCenter=function() return Vector(100,200,300) end,
 WorldToLocalAngles=function(_,a) return a end, LocalToWorldAngles=function(_,a) return a end}
local function seat(role) return {GetNWEntity=function() return body end,GetNWString=function() return role end,GetNWFloat=function() return role=='gunner' and 2 or 1 end} end
local pilot,gunner=seat('pilot'),seat('gunner')
local p={seat=pilot,GetVehicle=function(self) return self.seat end,EyeAngles=function() return Angle(0,0,0) end}
function LocalPlayer() return p end
dofile('gamemode/sh_util.lua')
local f=assert(io.open('gamemode/entities/contention_veh_heli.lua')); local src=f:read('*a'); f:close()
ENT={}
local a=assert(src:find('local function isGunnerSeat(',1,true)); local b=assert(src:find('\nend )',a,true))+6
assert(loadstring(src:sub(a,b)))()
local draws=0
body.DrawModel=function() draws=draws+1 end
body.UpdateGunnerPose=function() end
local other={DrawModel=function() draws=draws+1 end,UpdateGunnerPose=function() end}
local calc=hooks.contention_heli_3rdperson
local view=calc(p,nil,nil,90); assert(view.origin.x==-180 and view.origin.z==346 and view.fov==90 and sent==1,'pilot remains in orbit')
ENT.Draw(body); assert(draws==1,'pilot sees own helicopter')
calc(p,nil,nil,90); assert(sent==1,'unchanged seat and aim should not resend')
p.seat=gunner; view=calc(p,nil,nil,85); assert(view.origin.x==230 and view.origin.y==200 and view.origin.z==292 and view.fov==85 and view.drawviewer==false and sent==2,'gunner view sits at cannon muzzle')
ENT.Draw(body); assert(draws==1,'gunner must not draw their own hull')
ENT.Draw(other); assert(draws==2,'other helicopters remain visible')
p.seat=pilot; calc(p,nil,nil,90); assert(sent==3,'seat change must resend aim')
ENT.Draw(body); assert(draws==3,'switching to pilot restores hull draw')
p.seat=nil; hooks.contention_veh_aim_session(); ENT.Draw(body); assert(draws==4,'exiting restores hull draw')
p.seat=pilot; calc(p,nil,nil,90); assert(sent==4,'re-entering same seat must resend aim')
p.seat=gunner; calc(p,nil,nil,90); local before=sent
now=0.5; calc(p,nil,nil,90); assert(sent==before+1,'stationary gunner periodically refreshes aim')
print('Helicopter gun camera, local hull visibility and aim session passed')
