-- Gunship and headcrab equipment forward the shared target and consume on success.
SERVER = true
function AddCSLuaFile() end
function IsValid(e) return type(e) == 'table' and not e.invalid end
function CurTime() return 10 end
local target, launches, stripped = {}, {}, nil
local ply = {Alive = function() return true end, StripWeapon = function(_, name) stripped = name end}
CON = {
 TEAM_COMBINE = 1,
 RequireTeam = function() return true end,
 SupportTarget = function(owner) assert(owner == ply); return target end,
 AirSupport = {active = {}, SpawnGunship = function(owner, pos) launches.gunship = {owner, pos}; return {} end},
 Swarm = {SpawnShell = function(owner, pos) launches.shell = {owner, pos}; return {} end},
}
local function loadWeapon(path)
 SWEP = {}; dofile(path)
 function SWEP:GetOwner() return ply end
 function SWEP:SetNextPrimaryFire() end
 return SWEP
end
local gunship = loadWeapon('gamemode/weapons/contention_gunship_smoke.lua')
gunship:PrimaryAttack()
assert(launches.gunship[1] == ply and launches.gunship[2] == target and stripped == 'contention_gunship_smoke')
local shell = loadWeapon('gamemode/weapons/contention_headcrab_shell.lua')
stripped = nil
shell:PrimaryAttack()
assert(launches.shell[1] == ply and launches.shell[2] == target and stripped == 'contention_headcrab_shell')
launches, stripped = {}, nil
CON.RequireTeam = function() return false end
gunship:PrimaryAttack(); shell:PrimaryAttack()
assert(next(launches) == nil and stripped == nil, 'team gate prevents both launches')
print('Gunship and headcrab shared targeting contracts passed')
