-- The gunship call grenade settles on impact, starts its marker plume, and
-- calls the gunship with the ten-second landing delay. The client emitter
-- draws a rising grey trail and a small orange nozzle flare.
SERVER = true
CLIENT = false
function AddCSLuaFile() end
math.Rand = function(a, b) return (a + b) / 2 end
local now = 100
function CurTime() return now end
function IsValid(e) return type(e) == 'table' and not e.removed end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector(x, y, z) return setmetatable({x = x, y = y, z = z}, vectorMeta) end
function vectorMeta.__add(a, b) return Vector(a.x + b.x, a.y + b.y, a.z + b.z) end
function vectorMeta.__mul(a, b) return Vector(a.x * b, a.y * b, a.z * b) end
function Angle() return {} end
SOLID_VPHYSICS = 1
MOVETYPE_VPHYSICS = 2
SOLID_NONE = 0
MOVETYPE_NONE = 0
COLLISION_GROUP_PROJECTILE = 10
COLLISION_GROUP_NONE = 0

local timers = {}
timer = {Simple = function(delay, fn) timers[#timers + 1] = {delay = delay, fn = fn} end}
local launches, sounds, supportActions = {}, {}, {}
local config = {GunshipSmokeDuration = 30, GunshipSmokeLandingDelay = 10}
CON = {
 TEAM_COMBINE = 1,
 GetConfig = function(key, fallback)
  if config[key] ~= nil then return config[key] end
  return fallback
 end,
 AirSupport = {
  SpawnGunship = function(owner, pos, delay, skipCallerVoice)
   launches[#launches + 1] = {owner = owner, pos = pos, delay = delay, skipCallerVoice = skipCallerVoice}
   return {}
  end,
 },
 Bots = {
  SupportAction = function(owner, action, pos)
   supportActions[#supportActions + 1] = {owner = owner, action = action, pos = pos}
  end,
 },
}

local function makeEntity()
 local ent = {nw = {}, nwFloat = {}}
 function ent:SetModel(model) self.model = model end
 function ent:PhysicsInit() self.physicsInit = true end
 function ent:SetMoveType(moveType) self.moveType = moveType end
 function ent:SetSolid(solid) self.solid = solid end
 function ent:SetCollisionGroup(group) self.collisionGroup = group end
 function ent:GetPhysicsObject()
  if not self.physics then
   self.physics = {SetMass = function() end, Wake = function() end}
  end
  function self.physics:EnableMotion(value) self.motion = value end
  function self.physics:Sleep() self.slept = true end
  return self.physics
 end
 function ent:SetNWBool(key, value) self.nw[key] = value end
 function ent:SetNWFloat(key, value) self.nwFloat[key] = value end
 function ent:SetNWString(key, value) self.nwStrings = self.nwStrings or {}; self.nwStrings[key] = value end
 function ent:GetNWString(key, default) local v = (self.nwStrings or {})[key]; if v == nil then return default end return v end
 function ent:SetNWVector(key, value) self.nwVectors = self.nwVectors or {}; self.nwVectors[key] = value end
 function ent:GetNWVector(key) return (self.nwVectors or {})[key] end
 function ent:SetNWEntity(key, value) self.nwEntities = self.nwEntities or {}; self.nwEntities[key] = value end
 function ent:GetNWEntity(key) return (self.nwEntities or {})[key] end
 function ent:SetOwner(owner) self.owner = owner end
 function ent:GetOwner() return self.owner end
 function ent:NextThink(time) self.nextThink = time end
 function ent:SetPos(pos) self.pos = pos end
 function ent:GetPos() return self.pos end
 function ent:EmitSound(path) sounds[#sounds + 1] = path end
 function ent:Remove() self.removed = true end
 return setmetatable(ent, {__index = ENT})
end

local owner = {Team = function() return 1 end}
ENT = {}
dofile('gamemode/entities/contention_smoke_grenade.lua')

local smoke = makeEntity()
smoke:SetOwner(owner)
smoke:Initialize()
assert(smoke.model == 'models/weapons/w_eq_smokegrenade_thrown.mdl', 'marker uses the thrown smoke grenade model')
assert(smoke.collisionGroup == COLLISION_GROUP_PROJECTILE, 'marker is a projectile before impact')
assert(smoke.nw.con_smoking == false, 'marker is not smoking in flight')

now = 100.2
smoke:PhysicsCollide({HitPos = Vector(10, 20, 30), HitNormal = Vector(0, 0, 1)}, nil)
assert(smoke.landed and #timers == 1 and timers[1].delay == 0, 'impact queues the settle step')
timers[1].fn()
assert(smoke.pos.x == 10 and smoke.pos.y == 20 and smoke.pos.z == 33, 'canister rests clear of the impact surface')
assert(smoke.moveType == MOVETYPE_NONE and smoke.solid == SOLID_NONE, 'settled marker no longer collides')
assert(smoke.physics.motion == false and smoke.physics.slept, 'settled canister is frozen in place, not removed')
assert(not smoke.removed, 'settled canister stays visible for the smoke duration')
assert(smoke.nw.con_smoking == true, 'impact starts the smoke marker')
local smokeNormal = smoke:GetNWVector('con_smoke_normal')
local smokeDir = smoke:GetNWVector('con_smoke_dir')
assert(smokeNormal.z == 1, 'marker records the surface normal for the jet')
local smokeHorizontal = math.sqrt(smokeDir.x * smokeDir.x + smokeDir.y * smokeDir.y)
assert(smokeHorizontal > 0.5 and smokeHorizontal < 0.8,
 'marker flow still has a clear horizontal heading')
assert(smokeDir.z > 0.65 and smokeDir.z < 0.85,
 'marker plume rises steeply from the canister')
assert(smokeDir.z > smokeHorizontal, 'the plume points more upward than sideways')
assert(math.abs(smoke.nwFloat.con_smoke_end - 130.2) < 0.01, 'smoke lasts the configured duration')
assert(#launches == 1 and launches[1].owner == owner and launches[1].delay == 10, 'gunship arrives ten seconds after the smoke')
assert(launches[1].skipCallerVoice == true, 'the throw already played the caller line, so the delayed call does not repeat it')
assert(launches[1].pos.x == 10 and launches[1].pos.y == 20 and launches[1].pos.z == 33, 'gunship targets the marker')
assert(sounds[1] == 'weapons/smokegrenade/sg_explode.wav', 'marker pops with the smoke grenade sound')
assert(#supportActions == 1 and supportActions[1].owner == owner
 and supportActions[1].action == 'gunship', 'settled smoke confirms the gunship call for the thrower')
assert(supportActions[1].pos.x == 10 and supportActions[1].pos.y == 20 and supportActions[1].pos.z == 33,
 'gunship callout uses the settled marker position, not the throw position')

smoke:PhysicsCollide({HitPos = Vector(0, 0, 0), HitNormal = Vector(0, 0, 1)}, nil)
assert(#timers == 1, 'a second impact does not restart the marker')
assert(#supportActions == 1, 'a second impact does not repeat the gunship confirmation')

now = 131
smoke:Think()
assert(smoke.removed, 'marker removes itself when the smoke ends')

-- Client realm: the marker emits a rising grey plume and a small orange
-- flare at the canister.
SERVER = false
CLIENT = true
ENT = {}
local particleCount, emitterFinished = 0, false
local colors, materials, velocities, positions = {}, {}, {}, {}
local alphas, startSizes, endSizes, lit = {}, {}, {}, {}
local startLengths, endLengths = {}, {}
local maxStartSize, maxEndSize = 0, 0
function ParticleEmitter()
 return {
  Add = function(_, material, position)
   particleCount = particleCount + 1
   local index = particleCount
   assert(position and position.x and position.y and position.z, 'smoke particles need a position')
   materials[index] = material
   positions[index] = position
   local particle = {}
   function particle:SetColor(r, g, b) colors[index] = {r, g, b} end
   function particle:SetStartAlpha(alpha) alphas[index] = alpha end
   function particle:SetEndAlpha() end
   function particle:SetStartSize(size) startSizes[index] = size; maxStartSize = math.max(maxStartSize, size) end
   function particle:SetEndSize(size) endSizes[index] = size; maxEndSize = math.max(maxEndSize, size) end
   function particle:SetDieTime() end
   function particle:SetVelocity(velocity) velocities[index] = velocity end
   function particle:SetStartLength(length) startLengths[index] = length end
   function particle:SetEndLength(length) endLengths[index] = length end
   function particle:SetAirResistance() end
   function particle:SetGravity() end
   function particle:SetRoll() end
   function particle:SetRollDelta() end
   function particle:SetCollide() end
   function particle:SetLighting(value) lit[index] = value end
   return particle
  end,
  Finish = function() emitterFinished = true end,
 }
end
dofile('gamemode/entities/contention_smoke_grenade.lua')

local clientSmoke = makeEntity()
function clientSmoke:GetNWBool(key) return self.nw[key] end
function clientSmoke:GetNWFloat(key) return self.nwFloat[key] end
function clientSmoke:GetPos() return Vector(0, 0, 0) end
clientSmoke:Initialize()
assert(clientSmoke.nextThink == now + 0.1, 'client marker schedules a think')
clientSmoke:SetNWBool('con_smoking', true)
clientSmoke:SetNWFloat('con_smoke_end', 200)
clientSmoke:SetNWVector('con_smoke_normal', Vector(0, 0, 1))
clientSmoke:SetNWVector('con_smoke_dir', Vector(0.8, 0, 0.6))
now = 150
clientSmoke:Think()
assert(particleCount == 23, 'first smoking thought emits the smooth trail burst and flare')
assert(clientSmoke.nextThink == now + 0.04, 'trail refreshes at a smooth cadence')
assert(emitterFinished, 'particle emitter finishes each tick')
assert(maxStartSize <= 10 and maxEndSize <= 36, 'the trail stays narrow and smooth')
for i = 1, particleCount do
 assert(startLengths[i] == 0 and endLengths[i] == 0,
  'sprites keep zero velocity length so the quad cannot stretch across the map')
end
for i = 1, 20 do
 assert(materials[i] == 'particle/particle_smokegrenade', 'trail uses the soft smoke sprite')
 assert(velocities[i].x > 50 and velocities[i].z > 40, 'trail follows the rising impact direction')
 assert(positions[i].x > 50 and positions[i].z > 50, 'trail particles are spread along the rising axis')
 assert(positions[i].z > positions[i].x * 0.6, 'the trail clearly climbs away from the ground')
 assert(startSizes[i] >= 4 and startSizes[i] <= 10, 'trail particles start narrow')
 assert(endSizes[i] >= 18 and endSizes[i] <= 36, 'trail particles stretch out without billowing')
 assert(alphas[i] >= 60 and alphas[i] <= 180, 'the trail stays translucent')
 assert(lit[i] == false, 'the unlit trail stays bright against the ground')
 local color = colors[i]
 assert(color and color[1] >= color[2] and color[2] >= color[3], 'trail keeps a faint warm tint')
 assert(color[1] - color[3] <= 45, 'the trail is grey, not a saturated red blob')
end
local glowCount = 0
for i = 21, particleCount do
 assert(materials[i] == 'particle/particle_glow_05_addnofog', 'the flare uses the UnlitGeneric additive glow sprite')
 assert(lit[i] == false, 'the flare stays additive')
 assert(endSizes[i] == 0, 'the flare fades out without growing')
 local color = colors[i]
 assert(color[1] - color[3] >= 90, 'the flare is orange, not grey')
 glowCount = glowCount + 1
end
assert(glowCount == 3, 'initial pop emits the bright canister mouth flare')

now = now + 0.04
clientSmoke:Think()
assert(particleCount == 27, 'each tick feeds four more trail particles')
for i = 24, 27 do
 assert(lit[i] == false and materials[i] == 'particle/particle_smokegrenade',
  'the continuous trail keeps feeding smooth smoke')
end
now = now + 0.04
clientSmoke:Think()
assert(particleCount == 32, 'every third tick adds another nozzle flare')
assert(materials[32] == 'particle/particle_glow_05_addnofog', 'the nozzle flare stays additive')
now = now + 0.04
clientSmoke:Think()
now = now + 0.04
clientSmoke:Think()
assert(particleCount == 40, 'the trail keeps feeding after the initial burst')
now = now + 0.04
clientSmoke:Think()
assert(particleCount == 45, 'the nozzle flare replaces itself between smoke ticks')
local pausedAt = particleCount
function clientSmoke:GetPos() return Vector(0 / 0, 0, 0) end
now = now + 0.04
clientSmoke:Think()
assert(particleCount == pausedAt and clientSmoke.nextThink == now + 0.1,
 'a non-finite marker position pauses emission instead of corrupting the trail')
print('Gunship smoke grenade impact, call timing, lifetime, rising trail and flare passed')
