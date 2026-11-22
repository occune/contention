-- Server combat event behavior: damage confirmation, deaths and team filters.
local hooks, sent = {}, {}
util={AddNetworkString=function() end}; hook={Add=function(e,_,f) hooks[e]=f end}
function CurTime() return 1 end; function IsValid(x) return type(x)=='table' and not x.invalid end
CON={IsCombatTeam=function(t) return t==1 or t==2 end}; D_HT=1; DMG_FALL=32; bit=require('bit'); weapons={GetStored=function() end}
local current; net={Start=function(n) current={name=n,fields={}} end,WriteString=function(x) table.insert(current.fields,x) end,WriteUInt=function(x) table.insert(current.fields,x) end,WriteBool=function(x) table.insert(current.fields,x) end,Send=function(p) current.recipient=p; sent[#sent+1]=current end,Broadcast=function() sent[#sent+1]=current end}
local function actor(team,name)
 return {IsPlayer=function() return true end,IsNPC=function() return false end,IsWeapon=function() return false end,Team=function() return team end,Nick=function() return name end,IsBot=function() return false end,Health=function() return 100 end,InVehicle=function() return false end,GetClass=function() return 'player' end,GetActiveWeapon=function() return nil end,
  nw={},SetNWEntity=function(self,k,v) self.nw[k]=v end}
end
NULL={}
local a,b,friend=actor(1,'Alpha'),actor(2,'Bravo'),actor(1,'Friendly'); local world={}; game={GetWorld=function() return world end}
local dmg={GetAttacker=function() return a end,GetInflictor=function() return a end,GetDamage=function() return 10 end}
dofile('gamemode/sv_combat_feedback.lua')
hooks.PostEntityTakeDamage(b,dmg,true); assert(#sent==1 and sent[1].fields[1]==false and sent[1].recipient==a)
hooks.PostEntityTakeDamage(friend,dmg,true); hooks.PostEntityTakeDamage(b,dmg,false); assert(#sent==1)
hooks.PlayerDeath(b,a,a); assert(#sent==3 and sent[2].name=='con_combat_death' and sent[2].fields[1]=='Alpha' and sent[3].fields[1]==true)
assert(b.nw.con_killer==a,'enemy kill records the killer for the kill cam')
hooks.PlayerDeath(b,b,b); assert(b.nw.con_killer==NULL,'suicide clears the kill cam target')
hooks.PlayerDeath(b,a,a); assert(b.nw.con_killer==a)
b.conRedeploy=true; hooks.PlayerDeath(b,a,a); assert(b.nw.con_killer==NULL,'redeploy clears the kill cam target')
b.conRedeploy=nil
hooks.PlayerDeath(friend,a,a); assert(friend.nw.con_killer==NULL,'friendly fire does not set the kill cam target')
print('Combat hit, death and friendly-fire filters passed')
