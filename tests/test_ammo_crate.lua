-- Ammunition crates use finite resupply sounds and ignore allied damage.
SERVER=true
function AddCSLuaFile() end
function IsValid(v) return type(v)=='table' and not v.invalid end
local now=10; function CurTime() return now end
MOVETYPE_NONE,SOLID_BBOX,SIMPLE_USE=1,2,3
local position={Distance=function() return 0 end}
local friend={team=2,Alive=function() return true end,Team=function(self) return self.team end,IsPlayer=function() return true end,GetPos=function() return position end,EmitSound=function(self,s) self.sound=s end}
local enemy={team=1,IsPlayer=function() return true end,Team=function(self) return self.team end}
local canRefill=false
CON={GetConfig=function(_,v) return v end,IsCombatTeam=function(t) return t==1 or t==2 end,RefillPlayerAmmo=function() return canRefill end}
player={GetAll=function() return {friend} end}
ENT={}; dofile('gamemode/entities/contention_ammo_crate.lua')
local crate=setmetatable({nw={}},{__index=ENT})
function crate:SetModel(m) self.model=m end; function crate:SetMoveType() end; function crate:SetSolid() end
function crate:OBBMins() return {} end; function crate:OBBMaxs() return {} end; function crate:SetCollisionBounds() end
function crate:SetUseType() end; function crate:SetCustomCollisionCheck(v) self.customCollision=v end; function crate:SetNWInt(k,v) self.nw[k]=v end; function crate:GetNWInt(k,d) return self.nw[k] or d end
function crate:GetPos() return position end; function crate:Remove() self.invalid=true end
crate:Initialize(); crate:SetupForPlayer(friend)
assert(crate.model=='models/items/item_item_crate.mdl' and crate.health==100, 'ammo pack uses the breakable ammo crate model')
assert(crate.customCollision==true, 'ammo pack opts into the friendly no-collide check')
now=11; crate:Think(); assert(crate.uses==6 and not friend.sound, 'full ammo does not consume a use or play a sound')
canRefill=true; now=12; crate:Think(); assert(crate.uses==5 and friend.sound=='items/ammo_pickup.wav', 'successful refill uses a one-shot pickup sound')
now=13; crate:Use(friend); assert(crate.uses==5, 'cooldown prevents repeated use')
local function hit(attacker,inflictor,amount) crate:OnTakeDamage({GetAttacker=function() return attacker end,GetInflictor=function() return inflictor end,GetDamage=function() return amount end}) end
hit(friend,nil,100); assert(crate.health==100 and not crate.invalid, 'friendly player cannot destroy pack')
local friendlyTurret={GetNWInt=function() return 2 end}; hit(friendlyTurret,nil,100); assert(crate.health==100, 'friendly owned NPC cannot destroy pack')
local friendlyRocket={GetOwner=function() return friend end}; hit(nil,friendlyRocket,100); assert(crate.health==100, 'friendly projectile cannot destroy pack')
hit(enemy,nil,40); assert(crate.health==60); hit(enemy,nil,60); assert(crate.invalid, 'enemy damage destroys pack')
print('Ammo pack model, resupply and team damage passed')
