-- Teamless humans remain observers; first deploy and subsequent deaths differ.
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local function fragment(a,b) local x=assert(s:find(a,1,true)); local y=assert(s:find(b,x,true)); assert(loadstring(s:sub(x,y-1)))() end
local now=100; function CurTime() return now end
function IsValid(x) return type(x)=='table' and not x.invalid end
OBS_MODE_ROAMING=6
CFG={RespawnDelay=4,RespawnMenuDelay=10}
CON={TEAM_COMBINE=1,TEAM_RESISTANCE=2,Round={state=1},IsCombatTeam=function(t) return t==1 or t==2 end,
 Chat=function() end,TeamName=function() return 'Resistance' end}
GM={}; local timers={}; timer={Create=function(name,_,_,fn) timers[name]=fn end,Simple=function(_,fn) fn() end}
local players={}; player={GetAll=function() return players end}
local input,callbacks,reply; callbacks={}; net={ReadUInt=function() return input end,Receive=function(name,fn) callbacks[name]=fn end,
 Start=function() reply={} end,WriteBool=function(v) reply.accepted=v end,WriteString=function(v) reply.message=v end,Send=function() end}
fragment('function GM:PlayerSpawn( ply )','function GM:PlayerSetHandsModel')
fragment('function GM:PlayerDeathThink( ply )','-- Ground pickups')
fragment('net.Receive( "con_team"','-- Startup')
local p={team=0,alive=true,bot=false,conAwaitFirstDeploy=true,Team=function(self) return self.team end,IsBot=function(self) return self.bot end,
 Alive=function(self) return self.alive end,StripWeapons=function(self) self.stripped=true end,StripAmmo=function(self) self.ammoStripped=true end,
 GodEnable=function(self) self.god=true end,GodDisable=function(self) self.god=false end,
 Spectate=function(self,mode) self.mode=mode end,UnSpectate=function(self) self.mode=nil end,SetTeam=function(self,t) self.team=t end,
 SetNWFloat=function(self,k,v) self[k]=v end,GetNWBool=function() return false end,
 Spawn=function(self) assert(not self.mode, 'observer mode is cleared before spawning'); self.spawned=(self.spawned or 0)+1; self.alive=true end}
players={p}; GM:PlayerSpawn(p); assert(p.alive and p.mode==OBS_MODE_ROAMING and p.stripped, 'join remains observer even when engine reports alive')
input=2; callbacks.con_team(nil,p); assert(p.conAwaitFirstDeploy and not p.conReady and not p.spawned, 'team choice never spawns')
timers.contention_respawn_sweep(); assert(not p.spawned, 'first deployment cannot auto spawn')
CON.Round.state=2; callbacks.con_deploy(nil,p); assert(reply.accepted==false and p.conAwaitFirstDeploy, 'round end rejects without consuming first deploy')
CON.Round.state=1
callbacks.con_deploy(nil,p); assert(reply.accepted and p.spawned==1 and not p.conAwaitFirstDeploy and not p.mode, 'first deploy immediately exits observer mode and spawns')
-- Some engine paths may report observers as dead instead.
p.mode=OBS_MODE_ROAMING; p.alive=false; p.conAwaitFirstDeploy=true
callbacks.con_deploy(nil,p); assert(p.spawned==2 and not p.mode and not p.conAwaitFirstDeploy, 'dead observer also exits and spawns')
p.spawned=1
p.alive=false; p.conReady=false; p.conDiedAt=now; now=105
callbacks.con_deploy(nil,p); assert(not reply.accepted and not p.conReady, 'early deployment receives a rejection')
now=110; timers.contention_respawn_sweep(); assert(p.spawned==1, 'human does not auto-deploy at menu time')
callbacks.con_deploy(nil,p); GM:PlayerDeathThink(p); assert(p.spawned==2, 'human deploys after menu delay')
p.alive=false; p.bot=true; p.conReady=false; p.conDiedAt=now; now=114; timers.contention_respawn_sweep(); assert(p.spawned==3, 'bots retain automatic respawn')
-- At a respawn point, DEPLOY with a new class re-equips in place instead of
-- killing the player. Away from it, or toward another spawn, it redeploys.
local function vec(x) return {x=x,Distance=function(self,o) return math.abs(self.x-o.x) end} end
local base={pos=vec(0),GetPos=function(self) return self.pos end}
local far={pos=vec(5000),GetPos=function(self) return self.pos end}
CON.GetSpawnablesForPlayer=function() return {{ent=base,kind='spawn'},{ent=far,kind='spawn'}} end
local equipped=0; CON.EquipClass=function() equipped=equipped+1 end; CON.SelectPrimaryWeapon=function() end
local h={team=1,alive=true,pos=vec(120),Team=function(self) return self.team end,IsBot=function() return false end,
 Alive=function(self) return self.alive end,GetPos=function(self) return self.pos end,InVehicle=function() return false end,
 GetNWBool=function() return false end,Kill=function(self) self.killed=true; self.alive=false end}
players={h}
callbacks.con_deploy(nil,h); assert(reply.accepted and not h.killed and equipped==1, 'class change at a respawn point does not kill')
h.conSpawnChosen=far; callbacks.con_deploy(nil,h); assert(h.killed and h.conRedeploy, 'choosing another spawn still redeploys')
h.alive=true; h.killed=nil; h.conRedeploy=nil; h.conSpawnChosen=nil; h.pos=vec(2000)
callbacks.con_deploy(nil,h); assert(h.killed and equipped==1, 'away from respawn points the change applies on respawn')
print('Join observer, manual respawn flow and in-place class change passed')
