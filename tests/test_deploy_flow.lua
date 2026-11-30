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
print('Join observer and manual respawn flow passed')
