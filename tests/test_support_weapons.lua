-- Gunship smoke throws at the aim point; headcrab equipment forwards the
-- shared support target. Both consume on a successful launch.
SERVER = true
CLIENT = false
function AddCSLuaFile() end
function IsValid(e) return type(e) == 'table' and not e.invalid end
function CurTime() return 10 end
local vector = {}
vector.__index = vector
vector.__add = function(a, b) return setmetatable({x = a.x + b.x, y = a.y + b.y, z = a.z + b.z}, vector) end
vector.__mul = function(a, b) return setmetatable({x = a.x * b, y = a.y * b, z = a.z * b}, vector) end
local function vec(x, y, z) return setmetatable({x = x, y = y, z = z}, vector) end
function Angle() return {} end
COLLISION_GROUP_PROJECTILE = 10
ACT_VM_THROW = 11

local target, launches, stripped = {}, {}, nil
local shots = {}
local voiced = {}
local created = {}
local supportActions = {}
ents = {
 Create = function(cls)
  local ent = {cls = cls, nw = {}}
  function ent:SetPos(pos) self.pos = pos end
  function ent:SetAngles(ang) self.ang = ang end
  function ent:SetOwner(owner) self.owner = owner end
  function ent:SetNWEntity(key, value) self.nw[key] = value end
  function ent:SetNWString(key, value) self.nw[key] = value end
  function ent:SetNWInt(key, value) self.nw[key] = value end
  function ent:Spawn() self.spawned = true end
  function ent:Activate() self.activated = true end
  function ent:SetCollisionGroup(group) self.collisionGroup = group end
  function ent:GetPhysicsObject()
   return {Wake = function() end, SetVelocity = function(_, velocity) ent.velocity = velocity end}
  end
  function ent:Remove() self.removed = true end
  created[#created + 1] = ent
  return ent
 end,
}
local ply = {
 Team = function() return CON.TEAM_COMBINE end,
 Alive = function() return true end,
 GetShootPos = function() return vec(1, 2, 3) end,
 GetAimVector = function() return vec(0, 1, 0) end,
 GetVelocity = function() return vec(0, 0, 0) end,
 StripWeapon = function(_, name) stripped = name end,
}
CON = {
 TEAM_COMBINE = 1,
 TEAM_RESISTANCE = 2,
 RequireTeam = function() return true end,
 SupportTarget = function(owner) assert(owner == ply); return target end,
 AirSupport = {
  active = {},
  PlayCallVoice = function(owner) voiced[#voiced + 1] = {owner, 'gunship'}; return true end,
 },
 Swarm = {SpawnShell = function(owner, pos) launches.shell = {owner, pos}; return {} end},
 GetConfig = function(_, fallback) return fallback end,
 VoiceEvent = function(owner, context) voiced[#voiced + 1] = {owner, context}; return true end,
 ShootAnim = function(owner) shots[#shots + 1] = owner; return true end,
 Bots = {
  SupportAction = function(owner, action, pos)
   supportActions[#supportActions + 1] = {owner = owner, action = action, pos = pos}
  end,
 },
}
local function loadWeapon(path)
 SWEP = {}; dofile(path)
 function SWEP:GetOwner() return ply end
 function SWEP:SetNextPrimaryFire() end
 function SWEP:SendWeaponAnim(anim) self.anim = anim end
 return SWEP
end
local gunship = loadWeapon('gamemode/weapons/contention_gunship_smoke.lua')
assert(gunship.ViewModel == 'models/weapons/cstrike/c_eq_smokegrenade.mdl', 'gunship call uses the smoke grenade viewmodel')
assert(gunship.WorldModel == 'models/weapons/w_eq_smokegrenade.mdl', 'gunship call uses the smoke grenade world model')
assert(gunship.HoldType == 'grenade', 'gunship call holds the smoke grenade')
gunship:PrimaryAttack()
assert(#created == 1 and created[1].cls == 'contention_smoke_grenade', 'gunship call throws a smoke grenade')
assert(created[1].owner == ply and created[1].nw.con_owner == ply, 'smoke grenade keeps the thrower')
assert(created[1].velocity.x == 0 and created[1].velocity.y == 900, 'smoke grenade receives the throw velocity')
assert(stripped == 'contention_gunship_smoke', 'gunship call is consumed when thrown')
assert(gunship.anim == ACT_VM_THROW, 'throwing the smoke grenade plays the throw animation')
assert(#shots == 1 and shots[1] == ply,
 'gunship smoke drives the third-person firing gesture')
assert(#voiced == 1 and voiced[1][1] == ply and voiced[1][2] == 'gunship',
 'gunship smoke plays its own skyshield request on the throw')
local shell = loadWeapon('gamemode/weapons/contention_headcrab_shell.lua')
stripped = nil
shell:PrimaryAttack()
-- The headcrab shell is a thrown smoke marker like the gunship call; the
-- grenade itself calls the shell in when its smoke pops.
assert(#created == 2 and created[2].cls == 'contention_smoke_grenade', 'headcrab shell throws a smoke grenade')
assert(created[2].nw.con_smoke_call == 'headcrab', 'the smoke marks a headcrab strike')
assert(created[2].owner == ply and created[2].velocity.y == 900, 'the marker is thrown at the aim')
assert(stripped == 'contention_headcrab_shell', 'headcrab shell is consumed when thrown')
assert(#voiced == 2 and voiced[2][1] == ply and voiced[2][2] == 'pod', 'headcrab shell call announces the pod')
assert(launches.shell == nil and #supportActions == 0, 'the shell is not spawned until the smoke pops')
created, launches, stripped, voiced = {}, {}, nil, {}
CON.RequireTeam = function() return false end
gunship:PrimaryAttack(); shell:PrimaryAttack()
assert(#created == 0 and next(launches) == nil and stripped == nil and #voiced == 0, 'team gate prevents both launches')
assert(#supportActions == 0, 'refused headcrab shell does not confirm a call')
print('Gunship smoke and headcrab launch contracts passed')
