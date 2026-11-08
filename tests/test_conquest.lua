-- Capture and support lifecycle smoke tests with mocked engine APIs.
local now=0
function CurTime() return now end
function IsValid(e) return type(e)=='table' and not e.removed end
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},{__add=function(a,b) return Vector(a.x+b.x,a.y+b.y,a.z+b.z) end, __index={Length=function(v) return math.sqrt(v.x*v.x+v.y*v.y+v.z*v.z) end}}) end
CON={TEAM_COMBINE=1,TEAM_RESISTANCE=2, Round={state=1}, IsCombatTeam=function(t) return t==1 or t==2 end,
 GetConfig=function(_,v) return v end, Clamp01=function(n) return math.max(0,math.min(1,n)) end,
 TeamName=function(t) return t==1 and 'Combine' or 'Resistance' end, ChatAll=function() end,
 GetCapturePoints=function() return {} end}
local playerlist={}; player={GetAll=function() return playerlist end}
local timers={}; timer={Create=function(name,_,_,fn) timers[name]=fn end}
hook={Add=function() end,Run=function() end}; util={AddNetworkString=function() end,Effect=function() end}
ents={FindByClass=function() return {} end}
function EffectData() return {SetOrigin=function() end} end
net={Start=function() end,WriteUInt=function() end,WriteVector=function() end,WriteBool=function() end,Broadcast=function() end}
dofile('gamemode/sv_conquest.lua')
local extra=io.open('gamemode/sv_air_support.lua','r'); if extra then extra:close(); dofile('gamemode/sv_air_support.lua') end
extra=io.open('gamemode/sv_swarm.lua','r'); if extra then extra:close(); dofile('gamemode/sv_swarm.lua') end
local cp={owner=0,progress=0,pos=Vector(0,0,0)}
function cp:GetPos() return self.pos end
function cp:GetNWFloat(k,d) if k=='con_progress' then return self.progress elseif k=='con_capturespeed' then return 1 elseif k=='con_radius' then return 300 end return d end
function cp:SetNWFloat(k,v) if k=='con_progress' then self.progress=v end end
function cp:GetNWInt(k,d) if k=='con_owner' then return self.owner end return d end
function cp:SetNWInt(k,v) if k=='con_owner' then self.owner=v end end
function cp:SetNWBool(k,v) self[k]=v end
function cp:GetNWString(_,d) return d end
local ply={Alive=function() return true end,Team=function() return 1 end,GetNWBool=function() return false end,InVehicle=function() return false end,GetPos=function() return Vector(0,0,0) end}
CON.GetCapturePoints=function() return {cp} end; playerlist={ply}
for _=1,6 do timers.contention_capture() end
assert(cp.owner==1 and cp.progress==0, 'capture should change owner and reset progress')
CON.ResetFlags(); assert(cp.owner==0 and cp.progress==0 and not cp.con_contested)
local victim={Remove=function(self) self.removed=true end}
CON.AirSupport.active={{ent=victim}}; CON.AirSupport.Cleanup(); assert(victim.removed and #CON.AirSupport.active==0)
local crab={Remove=function(self) self.removed=true end}
CON.Swarm.active={{ent=crab}}; CON.Swarm.scans={{}}; assert(CON.Swarm.CountAlive()==1)
CON.Swarm.Cleanup(); assert(crab.removed and #CON.Swarm.active==0 and #CON.Swarm.scans==0)
print('Capture progression, reset, air support and swarm cleanup passed')
