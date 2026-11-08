-- Scoreboard ordering and bounded, private score feedback.
local f=assert(io.open('gamemode/cl_scoreboard.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('local function sortRoster(',1,true)); local b=assert(s:find('\nlocal function collectRosters',a,true))
local sortRoster=assert(loadstring(s:sub(a,b-1)..'\nreturn sortRoster'))()
local function p(name,score,kills,deaths,id)
 local stats={con_score=score,con_kills=kills,con_deaths=deaths}
 return {GetNWInt=function(_,k) return stats[k] end,Nick=function() return name end,EntIndex=function() return id end}
end
local roster={p('A',10,3,1,1),p('B',50,0,5,2),p('C',10,3,0,3),p('D',10,4,9,4)}
sortRoster(roster); assert(roster[1]:Nick()=='B' and roster[2]:Nick()=='D' and roster[3]:Nick()=='C' and roster[4]:Nick()=='A')
local now=0; function CurTime() return now end; function math.Clamp(x,a,b) return math.max(a,math.min(b,x)) end
local receiver,paint,fields; net={Receive=function(_,fn) receiver=fn end,ReadUInt=function() return table.remove(fields,1) end}
hook={Add=function(_,_,fn) paint=fn end}; function IsValid(x) return x~=nil end
local player={editing=false,GetNWBool=function(self) return self.editing end}; function LocalPlayer() return player end
function ScrW() return 1000 end; function ScrH() return 800 end; function Color(...) return {...} end
TEXT_ALIGN_CENTER=1
local shown={}; draw={SimpleTextOutlined=function(text) shown[#shown+1]=text end}
dofile('gamemode/cl_score_feedback.lua')
local function receive(k,n) fields={k,n}; receiver() end
receive(2,8); now=.1; receive(2,12); paint(); assert(#shown==1 and shown[1]=='Teammate healed  +20','combine rapid healing notices')
receive(1,100); receive(3,50); now=1; receive(2,8); receive(1,100); shown={}; paint(); assert(#shown==4,'notice list must be bounded')
player.editing=true; shown={}; paint(); assert(#shown==0,'editor hides feedback')
player.editing=false; now=10; shown={}; paint(); assert(#shown==0,'notices expire')
print('Scoreboard ordering and bounded score feedback passed')
