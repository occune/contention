-- Verify included client modules are shipped, and server modules load in
-- dependency order. No GMod runtime is needed for this static contract.
local function read(path) local f=assert(io.open(path)); local s=f:read('*a'); f:close(); return s end
local server=read('gamemode/init.lua'); local client=read('gamemode/cl_init.lua')
for path in client:gmatch('include%(%s*"([^"]+)"%s*%)') do
 assert(server:find('AddCSLuaFile( "'..path..'" )',1,true), path..' is not shipped to clients')
 local f=assert(io.open('gamemode/'..path,'r'), path..' does not exist'); f:close()
end
local function included(path)
 local pos=assert(server:find('include( "'..path..'" )',1,true),path..' is not included')
 local f=assert(io.open('gamemode/'..path,'r')); f:close(); return pos
end
assert(included('sv_gamemode.lua') < included('sv_score.lua'))
assert(included('sv_score.lua') < included('sv_spawn.lua'))
assert(included('sv_spawn.lua') < included('sv_vehicles.lua'))
assert(included('sv_conquest.lua') < included('sv_air_support.lua'))
assert(included('sv_air_support.lua') < included('sv_swarm.lua'))
assert(included('sv_swarm.lua') < included('sv_bots.lua'))
print('Client shipping and server module order passed')
