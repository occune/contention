-- Placement gadgets confirm the support call only after the entity exists.
-- A trace miss or a failed entity creation leaves the item in hand and sends
-- no callout.
SERVER = true
CLIENT = false
function AddCSLuaFile() end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function CurTime() return 10 end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function vectorMeta.__mul( a, b ) return Vector( a.x * b, a.y * b, a.z * b ) end
function Angle() return {} end
MASK_SOLID = 1

local calls = {}
local trace = { Hit = true, HitPos = Vector( 1, 2, 3 ), HitNormal = Vector( 0, 0, 1 ) }
local createAllowed = true
local stripped = nil
local crate, beacon

local function makeEntity()
	local ent = {}
	function ent:SetPos( pos ) self.pos = pos end
	function ent:SetAngles() end
	function ent:Spawn() self.spawned = true end
	function ent:SetupForPlayer( owner ) self.owner = owner end
	function ent:GetPos() return self.pos end
	return ent
end

ents = {
	Create = function( class )
		if not createAllowed then return nil end
		local ent = makeEntity()
		if class == "contention_ammo_crate" then crate = ent end
		if class == "contention_respawn_beacon" then beacon = ent end
		return ent
	end,
	FindByClass = function() return {} end,
}

local ply = {
	Alive = function() return true end,
	Team = function() return 1 end,
	GetAngles = function() return { yaw = 0 } end,
	GetNWInt = function( _, _, default ) return default end,
	EmitSound = function() end,
	StripWeapon = function( _, class ) stripped = class end,
}

CON = {
	KitInit = function() end,
	KitDeploy = function() return true end,
	Chat = function() end,
	TraceAim = function() return trace end,
	Bots = {
		SupportAction = function( owner, action, pos )
			calls[ #calls + 1 ] = { owner = owner, action = action, pos = pos }
		end,
	},
}

local function loadWeapon( path )
	SWEP = {}
	dofile( path )
	function SWEP:GetOwner() return ply end
	function SWEP:SetNextPrimaryFire() end
	return SWEP
end

local ammo = loadWeapon( "gamemode/weapons/contention_ammo_kit.lua" )
ammo:PrimaryAttack()
assert( crate and crate.spawned and crate.owner == ply, "ammunition crate is created for its placer" )
assert( #calls == 1 and calls[ 1 ].owner == ply and calls[ 1 ].action == "ammo",
	"created ammunition crate confirms the support call" )
assert( calls[ 1 ].pos == crate:GetPos(), "ammunition callout uses the crate position" )
assert( stripped == "contention_ammo_kit", "successful ammunition deployment consumes the kit" )

trace.Hit = false
calls, stripped, crate = {}, nil, nil
ammo:PrimaryAttack()
assert( #calls == 0 and stripped == nil and crate == nil,
	"aim miss does not confirm an ammunition deployment" )

trace.Hit = true
createAllowed = false
calls, stripped, crate = {}, nil, nil
ammo:PrimaryAttack()
assert( #calls == 0 and stripped == nil and crate == nil,
	"failed ammunition crate creation does not confirm a deployment" )

createAllowed = true
local beaconKit = loadWeapon( "gamemode/weapons/contention_beacon_kit.lua" )
calls, stripped, beacon = {}, nil, nil
beaconKit:PrimaryAttack()
assert( beacon and beacon.spawned and beacon.owner == ply, "respawn beacon is created for its placer" )
assert( #calls == 1 and calls[ 1 ].owner == ply and calls[ 1 ].action == "beacon",
	"created respawn beacon confirms the support call" )
assert( calls[ 1 ].pos == beacon:GetPos(), "beacon callout uses the beacon position" )
assert( stripped == "contention_beacon_kit", "successful beacon placement consumes the kit" )

trace.Hit = false
calls, stripped, beacon = {}, nil, nil
beaconKit:PrimaryAttack()
assert( #calls == 0 and stripped == nil and beacon == nil,
	"aim miss does not confirm a beacon placement" )

print( "Ammunition and beacon kits confirm only real deployments at the placed position" )
