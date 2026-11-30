local f=assert(io.open('gamemode/cl_deploy.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('local lastDeathOpened = nil',1,true)); local b=assert(s:find('function CON.Deploy.Toggle()',a,true))
local now=10; function CurTime() return now end
function IsValid(x) return type(x)=='table' end
local p={alive=false,team=2,died=10,Alive=function(self) return self.alive end,Team=function(self) return self.team end,GetNWFloat=function(self) return self.died end}
function LocalPlayer() return p end
local think; hook={Add=function(_,_,fn) think=fn end}
local opens=0; CON={IsCombatTeam=function(t) return t==1 or t==2 end,GetConfig=function(_,v) return v end,Deploy={open=false,Build=function() opens=opens+1; CON.Deploy.open=true end}}
assert(loadstring(s:sub(a,b-1)))()
now=19.9; think(); assert(opens==0)
now=20; think(); assert(opens==1, 'menu opens ten seconds after death')
CON.Deploy.open=false; now=21; think(); assert(opens==1, 'closing menu does not reopen it')
p.alive=true; think(); p.alive=false; p.died=22; now=32; think(); assert(opens==2, 'next death opens again')
print('Death deploy menu timing passed')
