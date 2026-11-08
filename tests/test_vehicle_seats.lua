-- APC and helicopter seat wiring: preserve parent, roles and network links.
SERVER=true; CLIENT=false; CON={}; COLLISION_GROUP_IN_VEHICLE=9
function IsValid(e) return type(e)=='table' and not e.invalid end
local last
ents={Create=function(class)
 assert(class=='prop_vehicle_prisoner_pod'); local pod={calls={},nw={}}; last=pod
 for _,name in ipairs({'SetKeyValue','SetModel','SetPos','SetAngles','Spawn','Fire','SetParent','SetNoDraw','SetCollisionGroup'}) do
  pod[name]=function(self,...) self.calls[name]={...} end
 end
 function pod:SetNWEntity(k,v) self.nw[k]=v end
 function pod:SetNWString(k,v) self.nw[k]=v end
 function pod:SetNWFloat(k,v) self.nw[k]=v end
 return pod
end}
dofile('gamemode/sh_util.lua')
local function check(path, withEngine)
 local f=assert(io.open(path,'r')); local source=f:read('*a'); f:close()
 local a=assert(source:find('function ENT:CreateSeat(',1,true)); local b=assert(source:find('local SEAT_ROLES',a,true))
 ENT={}; assert(loadstring(source:sub(a,b-1)))()
 local hull={Pods={}, engine=withEngine and {} or nil, LocalToWorld=function(_,x) return x end,LocalToWorldAngles=function(_,x) return x end,
 DeleteOnRemove=function(self,p) self.deleted=p end}
 setmetatable(hull,{__index=ENT})
 local pod=hull:CreateSeat('position','angle',2,'gunner')
 assert(pod==last and hull.Pods[2]==pod and hull.seats==hull.Pods and hull.deleted==pod)
 assert(pod.calls.SetParent[1]==(withEngine and hull.engine or hull))
 assert(pod.calls.SetPos[1]=='position' and pod.calls.SetAngles[1]=='angle')
 assert(pod.calls.SetNoDraw[1] and pod.calls.SetCollisionGroup[1]==COLLISION_GROUP_IN_VEHICLE)
 assert(pod.nw.con_vehicle==hull and pod.nw.CombineVehicleParent==hull and pod.nw.con_role=='gunner' and pod.nw.con_seatnum==2)
end
check('gamemode/entities/contention_veh_apc.lua',true)
check('gamemode/entities/contention_veh_apc.lua',false)
check('gamemode/entities/contention_veh_heli.lua',false)
print('APC and helicopter seat construction contracts passed')
