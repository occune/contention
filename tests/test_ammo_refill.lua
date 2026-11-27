-- A refill reports only actual reserve or magazine changes.
function IsValid(v) return type(v)=='table' and not v.invalid end
CON={}
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('local REFILL =',1,true)); local b=assert(s:find('-- Player hooks',a,true))
assert(loadstring(s:sub(a,b-1)))()
local ammo={}; local caps={Grenade=3,RPG_Round=4}
local gun={ContentionGun=true,clip=5,Clip1=function(self) return self.clip end,GetMaxClip1=function() return 5 end,SetClip1=function(self,n) self.clip=n end}
local p={Alive=function() return true end,GetAmmoCount=function(_,kind) return ammo[kind] or 0 end,
 GiveAmmo=function(_,amount,kind) ammo[kind]=math.min((ammo[kind] or 0)+amount,caps[kind] or 10) end,GetWeapons=function() return {gun} end}
assert(CON.RefillPlayerAmmo(p), 'empty reserve changes')
assert(not CON.RefillPlayerAmmo(p), 'full reserve and magazine do not change')
gun.clip=3; assert(CON.RefillPlayerAmmo(p) and gun.clip==5, 'magazine refill reports change')
gun.clip=6; assert(not CON.RefillPlayerAmmo(p) and gun.clip==6, 'overfilled magazine is not reduced')
print('Ammo refill change tracking passed')
