-- Round-end messages.
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('function CON.EndRound(',1,true))
local b=assert(s:find('function CON.RestartRound(',a,true))
local now=10; function CurTime() return now end
local messages={}; local globals={}
CON={TEAM_COMBINE=1,TEAM_RESISTANCE=2,Round={state=1},
 ChatAll=function(m) messages[#messages+1]=m end,
 TeamName=function(t) return t==1 and 'Combine' or 'Resistance' end}
function SetGlobalInt(k,v) globals[k]=v end
function SetGlobalFloat(k,v) globals[k]=v end
local ended=nil
hook={Run=function(name,winner) if name=='ContentionRoundEnd' then ended=winner end end}
assert(loadstring(s:sub(a,b-1)))()
CON.EndRound(0)
assert(CON.Round.state==2 and CON.Round.winner==0)
assert(messages[#messages]=='The round ended in a draw.')
assert(ended==0)
-- A second call must not change the finished round.
CON.EndRound(1)
assert(#messages==1 and CON.Round.winner==0)
-- A team win keeps the team name.
CON.Round.state=1; messages={}
CON.EndRound(1)
assert(messages[#messages]=='Combine has won the round!')
assert(CON.Round.winner==1 and ended==1)
print('Round-end messages passed')
