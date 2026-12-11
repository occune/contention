-- Server score, real stock medical kit wrapper, and actual death integration.
local hooks={}; hook={}
function hook.Add(event,name,fn) hooks[event]=hooks[event] or {}; hooks[event][name]=fn end
function hook.Run(event,...) for _,fn in pairs(hooks[event] or {}) do fn(...) end end
function IsValid(e) return type(e)=='table' and not e.invalid end
function CurTime() return 10 end
CON={Round={state=1},IsCombatTeam=function(t) return t==1 or t==2 end,Tickets={[1]=250,[2]=250}}
local messages={}; local current
util={AddNetworkString=function(n) assert(n=='con_score_award') end}
net={Start=function() current={} end,WriteUInt=function(v) current[#current+1]=v end,Send=function(p) messages[#messages+1]={recipient=p,fields=current} end}
local calls=0
local medkit={HealSuccess=function(_,target,amount) calls=calls+1; return 'stock-result' end}
weapons={GetStored=function() return medkit end}
local function actor(team,bot)
 local p={team=team,stats={},bot=bot or false}
 function p:IsPlayer() return true end; function p:IsBot() return self.bot end; function p:Team() return self.team end; function p:Alive() return not self.dead end
 function p:GetNWInt(k,d) local n=self.stats[k]; if n==nil then return d end return n end
 function p:SetNWInt(k,v) self.stats[k]=v end; function p:SetNWFloat() end
 return p
end
local a,b,foe=actor(1),actor(1),actor(2)
dofile('gamemode/sv_score.lua'); dofile('gamemode/sv_score.lua')
local tool={GetOwner=function() return a end}
assert(medkit.HealSuccess(tool,b,20)=='stock-result' and calls==1)
assert(a.stats.con_score==20 and #messages==1 and messages[1].recipient==a,'stock teammate healing must award exactly once')
medkit.HealSuccess(tool,a,20); medkit.HealSuccess(tool,foe,20); medkit.HealSuccess(tool,b,0)
b.dead=true; medkit.HealSuccess(tool,b,20); b.dead=false
assert(a.stats.con_score==20,'self, enemy, dead and zero healing must not score')
hook.Run('ContentionPlayerHealed',a,b,8); assert(a.stats.con_score==28,'custom medkit event awards actual healing')
CON.Round.state=0; hook.Run('ContentionPlayerHealed',a,b,10); assert(a.stats.con_score==28,'warmup must not score')
CON.Round.state=1
local beacon={owner=a,team=1,GetClass=function() return 'contention_respawn_beacon' end,GetNWInt=function(self) return self.team end,GetNWEntity=function(self) return self.owner end}
CON.ScoreBeaconSpawn(b,beacon); assert(a.stats.con_score==78 and messages[#messages].fields[1]==3)
CON.ScoreBeaconSpawn(a,beacon); beacon.team=2; CON.ScoreBeaconSpawn(b,beacon); beacon.team=1; a.team=2; CON.ScoreBeaconSpawn(b,beacon); a.team=1
beacon.invalid=true; CON.ScoreBeaconSpawn(b,beacon); beacon.invalid=false; a.invalid=true; CON.ScoreBeaconSpawn(b,beacon); a.invalid=false
assert(a.stats.con_score==78,'self, wrong team, invalid beacon and missing placer must not score')
local bot=actor(1,true); assert(CON.AwardScore(bot,'kill',100) and bot.stats.con_score==100); local n=#messages
assert(CON.AwardScore(bot,'heal',1) and #messages==n,'no private HUD packet is sent to bots')
assert(not CON.AwardScore(a,'kill',0) and not CON.AwardScore(a,'kill',0/0) and not CON.AwardScore(a,'invalid',10))
-- Exercise the real GM death path, including the final ticket and team switch.
local f=assert(io.open('gamemode/sv_gamemode.lua')); local src=f:read('*a'); f:close()
local first=assert(src:find('function GM:PlayerDeath(',1,true)); local last=assert(src:find('function GM:PlayerDeathThink(',first,true))
GM={}; CFG={TicketsPerDeath=1}; CON.TEAM_COMBINE=1; CON.TEAM_RESISTANCE=2
function CON.AddTickets(t,n) CON.Tickets[t]=CON.Tickets[t]+n end
function CON.EndRound() CON.Round.state=2 end; function CON.RestartRound() end
assert(loadstring(src:sub(first,last-1)))()
CON.Tickets[2]=1; GM:PlayerDeath(foe,nil,a); assert(a.stats.con_score==178 and CON.Round.state==2,'last-ticket kill awards before round end')
CON.Round.state=1; CON.Tickets[2]=5; foe.conTeamSwitch=true; GM:PlayerDeath(foe,nil,a); assert(a.stats.con_score==178,'team-switch deaths do not award score')
GM:PlayerDeath(b,nil,a); GM:PlayerDeath(a,nil,a); assert(a.stats.con_score==178,'friendly kills and suicides do not score')
-- Exercise the real placement/award portion of PlayerSpawn, including failure.
local spawnStart=assert(src:find('local pos, ang, spawnSource = CON.ChooseSpawnPos',1,true))
local spawnEnd=assert(src:find('\nend',spawnStart,true))
local place=assert(loadstring('return function(ply)\n'..src:sub(spawnStart,spawnEnd-1)..'\nend'))()
function b:SetPos(v) self.pos=v end; function b:SetAngles() end; function b:SetEyeAngles() end
CON.FreezeForRoundStart=function() return false end
angle_zero={}; CON.ChooseSpawnPos=function() return {x=1},angle_zero,beacon end
place(b); assert(a.stats.con_score==228 and b.pos.x==1,'successful placement awards beacon owner')
CON.ChooseSpawnPos=function() return nil,nil,beacon end
place(b); assert(a.stats.con_score==228,'failed placement does not award beacon owner')
CON.ChooseSpawnPos=function() return {x=2},angle_zero,nil end
place(b); assert(a.stats.con_score==228,'engine fallback does not award beacon owner')
print('Session score, stock and custom heals, beacons and death validation passed')
