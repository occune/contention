-- The spawn-list packet count must support more than 31 entries.
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('function CON.SendSpawnList(',1,true))
local b=assert(s:find('function CON.BroadcastSpawnList(',a,true))
local writes={}
net={Start=function(name) writes[#writes+1]={kind='start',name=name} end,
 WriteUInt=function(value,bits) writes[#writes+1]={kind='uint',value=value,bits=bits} end,
 WriteString=function(value) writes[#writes+1]={kind='string',value=value} end,
 WriteVector=function(value) writes[#writes+1]={kind='vector',value=value} end,
 WriteBool=function(value) writes[#writes+1]={kind='bool',value=value} end,
 Send=function(ply) writes[#writes+1]={kind='send',ply=ply} end}
function IsValid(e) return e~=nil end
vector_origin={x=0,y=0,z=0}
local V={}; V.__index=V
V.__add=function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
CON={GetSpawnablesForPlayer=function(ply) return ply.entries end}
assert(loadstring(s:sub(a,b-1)))()
local entries={}
for i=1,40 do
	entries[i]={kind=(i%2==0) and 'beacon' or 'spawn',label='Spawn '..i,
		ent={EntIndex=function() return i end,IsPlayer=function() return false end,
			GetPos=function() return Vector(i,0,0) end},blocked=(i==3)}
end
local ply={entries=entries}
CON.SendSpawnList(ply)
assert(writes[1].kind=='start' and writes[1].name=='con_spawnlist')
assert(writes[2].kind=='uint' and writes[2].value==40 and writes[2].bits==8)
-- Vector math in the mock: entity position + eye-height offset.
local uints,strings,vectors,bools,blockedCount=0,0,0,0,0
for _,w in ipairs(writes) do
	if w.kind=='uint' then uints=uints+1 elseif w.kind=='string' then strings=strings+1
	elseif w.kind=='vector' then vectors=vectors+1
	elseif w.kind=='bool' then bools=bools+1; if w.value then blockedCount=blockedCount+1 end end
end
assert(vectors==40 and bools==40,'one preview position and one blocked flag per entry')
assert(blockedCount==1,'the blocked flag follows the entry')
for _,w in ipairs(writes) do
	if w.kind=='vector' then assert(w.value.z==64,'markers preview from eye height') end
end
assert(uints==1+40*2,'one count plus two integer fields per entry')
assert(strings==40,'one label per entry')
assert(writes[#writes].kind=='send' and writes[#writes].ply==ply)
print('Spawn-list packet count supports 40 entries with preview positions')
