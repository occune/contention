-- Exercise the actual helicopter cannon heat handler in isolation.
local f=assert(io.open('gamemode/entities/contention_veh_heli.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('local CANNON_HEAT_PER_SHOT',1,true)); local b=assert(s:find('-- Pilot rocket audio',a,true))
local c=assert(s:find('function ENT:UpdateCannonHeat(',b,true)); local d=assert(s:find('function ENT:FireCannon(',c,true))
local weaponStart=assert(s:find('\t-- Weapons: the pilot',b,true)); local weaponEnd=assert(s:find('\n\treturn true\nend',weaponStart,true))
ENT={}; IN_ATTACK=1; IN_ATTACK2=2
Vector=function(x,y,z) return {x=x,y=y,z=z} end
local CANNON_WAVS={ 'cannon.wav' }
function IsValid(e) return type(e)=='table' and not e.invalid end
assert(loadstring('local CANNON_WAVS={"cannon.wav"}\n'..s:sub(a,b-1)..s:sub(c,d-1)))()
local h=setmetatable({nextShot=0,shots=0},{__index=ENT})
function h:FireCannon() self.shots=self.shots+1; return self.fireOK~=false end
function h:EmitSound() self.ventSound=(self.ventSound or 0)+1 end
local pod={values={},SetNWFloat=function(self,k,v) self.values[k]=v end,SetNWBool=function(self,k,v) self.values[k]=v end,
 GetNWFloat=function(self,k,d) local v=self.values[k]; if v==nil then return d end return v end,GetNWBool=function(self,k,d) local v=self.values[k]; if v==nil then return d end return v end}
local gunner={attack=true,Alive=function() return true end,KeyDown=function(self,k) return k==IN_ATTACK and self.attack end,GetVehicle=function() return pod end}
local now=0
for i=1,100 do now=(i-1)*0.12; h:UpdateCannonHeat(gunner,now,0.12); if h.cannonLockedUntil>0 then break end end
assert(h.cannonLockedUntil>now and h.cannonHeat==1 and h.ventSound==1 and pod.values.con_veheat==1 and pod.values.con_veheatlocked)
local shots=h.shots; local lockedUntil=h.cannonLockedUntil
h:UpdateCannonHeat(gunner,now+0.2,0.2); assert(h.shots==shots,'locked cannon must not fire')
h:UpdateCannonHeat(nil,now+0.3,0.1); assert(pod.values.con_veheat==-1 and not pod.values.con_veheatlocked,'empty seat clears HUD')
h:UpdateCannonHeat(gunner,now+0.4,0.1); assert(h.shots==shots and pod.values.con_veheatlocked,'re-entry must not bypass lock')
gunner.attack=false; h:UpdateCannonHeat(nil,lockedUntil+0.1,0.1); assert(h.cannonHeat==0 and h.cannonLockedUntil==0,'vent completes with empty seat')
h.cannonHeat=0.8; h:UpdateCannonHeat(nil,lockedUntil+1.1,1); assert(math.abs(h.cannonHeat-0.55)<0.0001,'empty seat cools')
h.cannonHeat=0; h.nextShot=0; h.tvMissile={}; local before=h.shots; h:UpdateCannonHeat(gunner,lockedUntil+1.5,0.1)
assert(h.shots==before,'cannon holds fire while the TV missile flies'); h.tvMissile=nil; h.cannonHeat=0.55
h.fireOK=false; gunner.attack=true; h.nextShot=0; h:UpdateCannonHeat(gunner,lockedUntil+2,0); assert(math.abs(h.cannonHeat-0.55)<0.0001,'failed shot adds no heat')
-- Exercise the actual Think weapon dispatch while the primary is locked.
local dispatch=assert(loadstring('return function(self,pilot,gunner,now,dt)\n'..s:sub(weaponStart,weaponEnd-1)..'\nend'))()
h.cannonHeat=1; h.cannonLockedUntil=100; h.nextRocket=0; h.nextTV=0; h.nextShot=0; h.fireOK=true
local prior=h.shots; h.tvShots=0; h.rockets=0
function h:FireTVMissile() self.tvShots=self.tvShots+1 end
function h:UpdateTVMissile() end
function h:FireRocket() self.rockets=self.rockets+1 end
local both={Alive=function() return true end,KeyDown=function() return true end,GetVehicle=function() return pod end}
dispatch(h,both,both,50,0.1)
assert(h.shots==prior and h.tvShots==1 and h.rockets==1,'heat lock must not block the TV missile or pilot rockets')
h.tvMissile={}; dispatch(h,both,both,51,0.1)
assert(h.tvShots==1,'only one TV missile flies at a time')
print('Helicopter gunner heat, lockout, seat transitions and cooling passed')
