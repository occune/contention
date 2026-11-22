-- The spawn-list packet count must support more than 31 entries.
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('function CON.SendSpawnList(',1,true))
local b=assert(s:find('function CON.BroadcastSpawnList(',a,true))
local writes={}
net={Start=function(name) writes[#writes+1]={kind='start',name=name} end,
 WriteUInt=function(value,bits) writes[#writes+1]={kind='uint',value=value,bits=bits} end,
 WriteString=function(value) writes[#writes+1]={kind='string',value=value} end,
 Send=function(ply) writes[#writes+1]={kind='send',ply=ply} end}
function IsValid(e) return e~=nil end
CON={GetSpawnablesForPlayer=function(ply) return ply.entries end}
assert(loadstring(s:sub(a,b-1)))()
local entries={}
for i=1,40 do
	entries[i]={kind=(i%2==0) and 'beacon' or 'spawn',label='Spawn '..i,
		ent={EntIndex=function() return i end}}
end
local ply={entries=entries}
CON.SendSpawnList(ply)
assert(writes[1].kind=='start' and writes[1].name=='con_spawnlist')
assert(writes[2].kind=='uint' and writes[2].value==40 and writes[2].bits==8)
local uints,strings=0,0
for _,w in ipairs(writes) do
	if w.kind=='uint' then uints=uints+1 elseif w.kind=='string' then strings=strings+1 end
end
assert(uints==1+40*2,'one count plus two integer fields per entry')
assert(strings==40,'one label per entry')
assert(writes[#writes].kind=='send' and writes[#writes].ply==ply)
print('Spawn-list packet count supports 40 entries')
