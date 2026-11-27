-- When discovery fails, the fallback must register every shipped class.
GM = {FolderName = 'contention', Folder = 'gamemodes/contention'}
function isstring(v) return type(v) == 'string' end
function istable(v) return type(v) == 'table' end
function string.StripExtension(name) return (name:gsub('%.lua$', '')) end
file = {Find = function() return {} end}
local included, entities, weaponClasses = {}, {}, {}
function include(path)
 local f = assert(io.open('gamemode/' .. path, 'r'), 'missing fallback class: ' .. path)
 f:close()
 included[path] = true
end
scripted_ents = {Register = function(_, name) entities[name] = true end, GetStored = function() return nil end}
weapons = {Register = function(_, name) weaponClasses[name] = true end, GetStored = function() return nil end}
timer = {Simple = function() end}
CON = {}
dofile('gamemode/sh_register.lua')
assert(weaponClasses.contention_headcrab_shell, 'fallback registers headcrab shell')
assert(weaponClasses.contention_antlion_pheromone, 'fallback registers antlion pheromone')
assert(entities.contention_veh_apc and entities.contention_veh_heli, 'fallback registers vehicle classes')
local before = 0
for _ in pairs(included) do before = before + 1 end
CON.RegisterClasses()
local after = 0
for _ in pairs(included) do after = after + 1 end
assert(before == after, 'registration is idempotent')
print('Fallback registration and idempotence passed')
