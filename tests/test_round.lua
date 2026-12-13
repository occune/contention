-- Round-start lifecycle and spawn sequencing using the actual round function.
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('-- Round-start movement lock',1,true)); local b=assert(s:find('function CON.EndRound(',a,true))
local now=10; function CurTime() return now end
local order={}; local function record(x) order[#order+1]=x end
CFG={StartTickets=250,RoundTime=1500}; CON={TEAM_COMBINE=1,TEAM_RESISTANCE=2,Tickets={},Round={},
 CleanupDynamic=function() record('cleanup') end,UpdateTicketGlobals=function() record('tickets') end,ResetFlags=function() record('flags') end,
 IsCombatTeam=function(t) return t==1 or t==2 end,EditorEndSession=function() record('editor') end,ChatAll=function() record('chat') end}
function SetGlobalInt() end; function SetGlobalFloat() end
hook={Run=function() record('hook') end}
local ply={GetNWBool=function() return true end,Team=function() return 1 end,IsBot=function() return false end,Alive=function() return true end,Spawn=function() record('spawn') end}
player={GetAll=function() return {ply} end}
assert(loadstring(s:sub(a,b-1)))()
CON.StartRound()
assert(table.concat(order,',')=='cleanup,tickets,flags,editor,spawn,chat,hook')
assert(CON.Round.state==1 and CON.Tickets[1]==250 and CON.Tickets[2]==250)
order={}; ply.conAwaitFirstDeploy=true; CON.StartRound(); assert(not table.concat(order,','):find('spawn',1,true), 'round start cannot bypass first deploy')
order={}; ply.conAwaitFirstDeploy=false; ply.Alive=function() return false end; CON.StartRound(); assert(table.concat(order,','):find('spawn',1,true), 'round restart respawns a dead human')
-- The round reset returns the map to its initial state but keeps the
-- gamemode's own map-data entities.
local cleaned; game={CleanUpMap=function(clients,keep) cleaned={clients=clients,keep=keep} end}
order={}; CON.StartRound()
assert(cleaned and cleaned.clients==false, 'round restart cleans up the map')
local kept={}; for _,c in ipairs(cleaned.keep) do kept[c]=true end
assert(kept.contention_capture_point and kept.contention_spawn_point and kept.contention_vehicle_spawn, 'map cleanup keeps editor-placed objectives and spawns')
game=nil
local bot={GetNWBool=function() return true end,Team=function() return 1 end,IsBot=function() return true end,Alive=function() return false end,Spawn=function() record('spawn') end}
order={}; player.GetAll=function() return {bot} end; CON.StartRound(true); assert(table.concat(order,',')=='spawn,chat,hook', 'prepared round start respawns a bot that died during the countdown')
order={}; bot.Alive=function() return true end; CON.StartRound(true); assert(not table.concat(order,','):find('spawn',1,true), 'prepared round start leaves surviving bots in place')
print('Round start reset and spawn order passed')
