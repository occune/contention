-- A new turret refreshes relationships after its owner is assigned.
SERVER=true
function AddCSLuaFile() end
function CurTime() return 10 end
function IsValid(v) return type(v)=='table' and not v.invalid end
local vector={}; vector.__add=function() return setmetatable({},vector) end; vector.__mul=vector.__add
function Angle() return {} end
MASK_SOLID=1
local owner={count=0,Alive=function() return true end,Team=function() return 2 end,
 GetNWInt=function(self) return self.count end,SetNWInt=function(self,_,v) self.count=v end,
 GetAngles=function() return {yaw=0} end,EmitSound=function() end,StripWeapon=function() end}
local turret={}
for _,name in ipairs({'SetPos','SetAngles','Spawn','Activate','SetMaxHealth','SetHealth'}) do turret[name]=function() end end
function turret:SetNWInt(_,value) self.team=value end
ents={Create=function() return turret end}
local refreshed=false
CON={GetConfig=function(_,default) return default end,Chat=function() end,
 TraceAim=function() return {Hit=true,HitPos=setmetatable({},vector),HitNormal=setmetatable({},vector)} end,
 TurretRelations=function() assert(turret.team==2, 'team is assigned before refresh'); refreshed=true end}
timer={Simple=function() end}
SWEP={}; dofile('gamemode/weapons/contention_turret_kit.lua')
assert(SWEP.Slot==3, 'turret kit uses the dedicated fourth weapon slot')
function SWEP:GetOwner() return owner end
function SWEP:SetNextPrimaryFire() end
SWEP:PrimaryAttack()
assert(refreshed and owner.count==1, 'turret immediately refreshes relationships')
print('Turret deployment relationship refresh passed')
