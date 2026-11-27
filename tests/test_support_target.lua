-- Support abilities share their hit point and no-hit fallback targeting.
SERVER = true
CLIENT = false
CON = {}
MASK_SOLID = 123
local vector = {}
vector.__index = vector
function vector.__add(a, b) return setmetatable({x = a.x + b.x, y = a.y + b.y, z = a.z + b.z}, vector) end
function vector.__mul(a, b) return setmetatable({x = a.x * b, y = a.y * b, z = a.z * b}, vector) end
local function vec(x, y, z) return setmetatable({x = x, y = y, z = z}, vector) end
local shooter = {GetShootPos = function() return vec(1, 2, 3) end, GetAimVector = function() return vec(0, 1, 0) end}
dofile('gamemode/sh_util.lua')
local hit = vec(10, 20, 30)
CON.TraceAim = function(ply, reach, mask)
 assert(ply == shooter and reach == 4000 and mask == MASK_SOLID)
 return {Hit = true, HitPos = hit}
end
assert(CON.SupportTarget(shooter) == hit, 'hit position is returned unchanged')
CON.TraceAim = function() return {Hit = false} end
local fallback = CON.SupportTarget(shooter)
assert(fallback.x == 1 and fallback.y == 2002 and fallback.z == 3, 'miss aims 2000 units forward')
print('Shared support targeting hit and miss contracts passed')
