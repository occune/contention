-- Shared magazine refill behavior must not consume extra reserve or animate.
SERVER=false; CLIENT=false; CON={}; function IsValid(x) return type(x)=='table' and not x.invalid end
dofile('gamemode/sh_util.lua')
local function functionFrom(path,startMarker,endMarker)
 local f=assert(io.open(path)); local s=f:read('*a'); f:close(); local a=assert(s:find(startMarker,1,true)); local b=assert(s:find(endMarker,a,true)); SWEP={}; assert(loadstring(s:sub(a,b-1)))()
end
local ply={ammo=9,GetAmmoCount=function(self) return self.ammo end,RemoveAmmo=function(self,n) self.ammo=self.ammo-n end,GetActiveWeapon=function(self) return self.active end}
local function weapon() return {Primary={ClipSize=8,Ammo='Buckshot'},clip=3,GetOwner=function() return ply end,Clip1=function(self) return self.clip end,SetClip1=function(self,n) self.clip=n end,SendWeaponAnim=function(self) self.anim=true end} end
ACT_VM_IDLE=7
functionFrom('gamemode/weapons/contention_base.lua','function SWEP:FinishReload()','function SWEP:OnDrop()')
local base=weapon(); ply.active=base; SWEP.FinishReload(base); assert(base.clip==8 and ply.ammo==4 and base.anim)
functionFrom('gamemode/weapons/contention_shotgun.lua','function SWEP:FinishReload()','function SWEP:Reload()')
local shotgun=weapon(); ply.ammo=2; SWEP.FinishReload(shotgun); assert(shotgun.clip==5 and ply.ammo==0 and not shotgun.anim)
print('Base and shotgun reload refill semantics passed')
