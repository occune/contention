-- The Resistance Sniper's crossbow is a Contention SWEP so it can live on
-- weapon key 1; the stock engine crossbow is locked to the launcher bucket.
-- It must keep the stock bolt, single-shot ammo, zoom, and auto-reload.
SERVER = true
CLIENT = false
AddCSLuaFile = function() end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function isfunction( f ) return type( f ) == "function" end
function CurTime() return 10 end
ACT_VM_PRIMARYATTACK = 1
CON = {}

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta.__mul( a, b ) return Vector( a.x * b, a.y * b, a.z * b ) end
function Angle( p, y, r ) return { p = p or 0, y = y or 0, r = r or 0 } end
function GetConVar( name ) return { GetFloat = function() return 100 end } end

local bolt
local boltCount = 0
ents = {
	Create = function( class )
		boltCount = boltCount + 1
		bolt = { class = class }
		function bolt:SetPos( pos ) self.pos = pos end
		function bolt:SetAngles( ang ) self.angles = ang end
		function bolt:Spawn() self.spawned = true end
		function bolt:SetKeyValue( key, value ) self.keyvalues = self.keyvalues or {}; self.keyvalues[ key ] = value end
		function bolt:SetOwner( owner ) self.owner = owner end
		function bolt:SetVelocity( vel ) self.velocity = vel end
		return bolt
	end,
}

SWEP = {}
dofile( "gamemode/weapons/contention_crossbow.lua" )

assert( SWEP.Slot == 0 and SWEP.SlotPos == 1,
	"the crossbow must be on weapon key 1" )
assert( SWEP.HoldType == "crossbow", "the crossbow must use the crossbow hold pose" )
assert( SWEP.Primary.Ammo == "XBowBolt" and SWEP.Primary.ClipSize == 1,
	"the crossbow must keep the stock bolt ammo and single-shot clip" )
assert( SWEP.Primary.Reserve == 10 and SWEP.ContentionReserve == 10,
	"the crossbow must keep the stock reserve count" )

local sounds = {}
local fov, fovTime
local anim, nextFire, nextSecondary
local clip, reserve = 1, 10
local holstered, deployed = false, false
local shotOwner

local ply = {
	eyeAngles = { p = 0, y = 90, r = 0 },
	aim = Vector( 0, 1, 0 ),
	GetShootPos = function() return Vector( 1, 2, 3 ) end,
	EyeAngles = function() return { p = 0, y = 90, r = 0 } end,
	GetAimVector = function() return Vector( 0, 1, 0 ) end,
	ViewPunch = function( self, ang ) self.punch = ang end,
	SetFOV = function( self, value, time ) fov, fovTime = value, time end,
	EmitSound = function( self, sound ) sounds[ #sounds + 1 ] = sound end,
	Alive = function() return true end,
	GetActiveWeapon = function() return SWEP end,
	GetAmmoCount = function() return reserve end,
}

SWEP.BaseClass = {
	Deploy = function() deployed = true end,
	Holster = function() holstered = true; return true end,
}
SWEP.GetOwner = function() return ply end
SWEP.Clip1 = function() return clip end
SWEP.TakePrimaryAmmo = function( self, n ) clip = clip - n end
SWEP.SetNextPrimaryFire = function( self, t ) nextFire = t end
SWEP.GetNextPrimaryFire = function() return nextFire or 0 end
SWEP.SetNextSecondaryFire = function( self, t ) nextSecondary = t end
SWEP.CanFireNow = function() return clip > 0 end
SWEP.EmitSound = function( self, sound ) sounds[ #sounds + 1 ] = sound end
SWEP.SendWeaponAnim = function( self, activity ) anim = activity end
CON.ShootAnim = function( owner ) shotOwner = owner end

-- Firing creates the stock bolt entity with the player's aim and velocity.
SWEP:PrimaryAttack()
assert( bolt and bolt.class == "crossbow_bolt" and bolt.spawned,
	"the crossbow must spawn the stock crossbow bolt" )
assert( bolt.owner == ply, "the bolt must be owned by the shooter" )
assert( bolt.keyvalues and bolt.keyvalues.damage == "100",
	"the bolt must carry the stock sk_plr_dmg_crossbow damage" )
assert( bolt.pos.x == 1 and bolt.pos.y == 2 and bolt.pos.z == 3,
	"the bolt must start at the shooter's eye" )
assert( bolt.velocity.y == 2500, "the bolt must use the stock air velocity" )
assert( clip == 0, "firing must consume the single bolt in the clip" )
assert( nextFire == 10.75, "the crossbow must keep the stock 0.75s fire delay" )
assert( anim == ACT_VM_PRIMARYATTACK, "firing must play the viewmodel attack" )
assert( shotOwner == ply, "firing must drive the third-person attack gesture" )
assert( ply.punch.p == -2, "the crossbow must kick upward" )
assert( sounds[ #sounds - 1 ] == "Weapon_Crossbow.Single"
	and sounds[ #sounds ] == "Weapon_Crossbow.BoltFly",
	"firing must play both stock crossbow sounds" )

-- A reload in progress blocks another shot.
local previousBolt = boltCount
SWEP.reloading = true
clip = 1
SWEP:PrimaryAttack()
assert( boltCount == previousBolt, "the crossbow must not fire while reloading" )
SWEP.reloading = false

-- Only the server owns the projectile; the client prediction still plays
-- the viewmodel animation.
SERVER = false
previousBolt = boltCount
clip = 1
SWEP:PrimaryAttack()
assert( boltCount == previousBolt, "the client must not create a bolt entity" )
assert( clip == 0, "the client prediction must still consume the clip" )
SERVER = true

-- The stock crossbow reloads itself once the fire delay expires.
clip = 0
nextFire = 9
reserve = 5
local reloaded = 0
SWEP.Reload = function() reloaded = reloaded + 1 end
SWEP:Think()
assert( reloaded == 1, "an empty crossbow must reload itself after firing" )

reloaded = 0
clip = 1
SWEP:Think()
assert( reloaded == 0, "a loaded crossbow must not reload" )

reloaded = 0
clip = 0
reserve = 0
SWEP:Think()
assert( reloaded == 0, "an empty crossbow with no reserve must not reload" )

reloaded = 0
reserve = 5
SWEP.GetOwner = function() return { Alive = function() return true end,
	GetActiveWeapon = function() return {} end } end
SWEP:Think()
assert( reloaded == 0, "a holstered crossbow must not reload" )
SWEP.GetOwner = function() return ply end

-- Zoom toggles between the scope and the normal view and resets on holster.
fov = nil
SWEP.zoomLevel = 0
SWEP:SecondaryAttack()
assert( fov == 20 and fovTime == 0.18, "the crossbow must zoom to the stock 20-degree FOV" )
assert( sounds[ #sounds ] == "weapons/sniper/sniper_zoomin.wav",
	"zooming in must play the zoom-in sound" )
assert( nextSecondary == 10.2, "zoom must respect the secondary fire delay" )

SWEP:SecondaryAttack()
assert( fov == 0, "the second zoom press must return to the normal FOV" )
assert( sounds[ #sounds ] == "weapons/sniper/sniper_zoomout.wav",
	"zooming out must play the zoom-out sound" )

SWEP.zoomLevel = 1
SWEP:Holster( "next" )
assert( holstered and fov == 0 and SWEP.zoomLevel == 0,
	"holstering must reset the crossbow zoom" )

SWEP:OnRemove()
assert( fov == 0, "removing the crossbow must reset the owner FOV" )

deployed = false
SWEP.zoomLevel = 1
SWEP:Deploy()
assert( deployed and fov == 0 and SWEP.zoomLevel == 0,
	"deploying must reset the crossbow zoom" )
assert( SWEP:Think() == nil, "Think must stay quiet for an invalid owner" )

print( "Slot-1 crossbow bolt, reload, zoom and gesture contracts passed" )
