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
assert(not weaponClasses.contention_crossbow, 'the stock crossbow is not a Contention class')
assert(entities.contention_veh_apc and entities.contention_veh_heli, 'fallback registers vehicle classes')

-- The fallback is the discovery-failure path, so it must name every class
-- file that ships. A new weapon or entity that is registered only by
-- directory discovery would disappear on a client whose path differs.
local registerFile = assert(io.open('gamemode/sh_register.lua', 'r'))
local registerSource = registerFile:read('*a')
registerFile:close()
local function checkFallback(directory)
	local pipe = assert(io.popen('ls gamemode/' .. directory .. '/*.lua 2>/dev/null'))
	local count = 0
	for path in pipe:lines() do
		local base = path:match('([^/]+)$')
		assert(base and registerSource:find('"' .. base .. '"', 1, true),
			'fallback does not name ' .. directory .. '/' .. tostring(base))
		count = count + 1
	end
	pipe:close()
	assert(count > 0, 'no ' .. directory .. ' class files found')
end
checkFallback('entities')
checkFallback('weapons')

local before = 0
for _ in pairs(included) do before = before + 1 end
CON.RegisterClasses()
local after = 0
for _ in pairs(included) do after = after + 1 end
assert(before == after, 'registration is idempotent')
print('Fallback registration and idempotence passed')
