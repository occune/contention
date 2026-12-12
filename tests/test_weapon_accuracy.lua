-- Shared gun fire: spread is already applied by FireBullets, so a precise
-- weapon can opt out of the extra random direction cone. Recoil is a
-- magnitude but Source adds punch pitch to the view and positive pitch
-- looks down, so the shared path must negate it. The shot must also follow
-- the punched crosshair rather than the raw aim vector.
SERVER = false
CLIENT = false
function IsValid( ent ) return ent ~= nil end

local vec = {}
vec.__index = vec
function vec.__add( a, b ) return setmetatable( { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, vec ) end
function vec.__sub( a, b ) return setmetatable( { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, vec ) end
function vec.__mul( a, s ) return setmetatable( { x = a.x * s, y = a.y * s, z = a.z * s }, vec ) end
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vec ) end
function vec:Length()
	return math.sqrt( self.x * self.x + self.y * self.y + self.z * self.z )
end
function vec:GetNormalized()
	local length = self:Length()
	if length == 0 then return Vector( 0, 0, 0 ) end
	return Vector( self.x / length, self.y / length, self.z / length )
end
local angleMeta = {}
angleMeta.__index = angleMeta
function vec:Angle()
	local length = self:Length()
	return setmetatable( {
		p = math.deg( math.asin( -self.z / length ) ),
		y = math.deg( math.atan2( self.y, self.x ) ),
		r = 0,
	}, angleMeta )
end
function angleMeta:Forward()
	local pitch, yaw = math.rad( self.p ), math.rad( self.y )
	return Vector( math.cos( pitch ) * math.cos( yaw ),
		math.cos( pitch ) * math.sin( yaw ), -math.sin( pitch ) )
end
function Angle( p, y, r ) return setmetatable( { p = p, y = y, r = r }, angleMeta ) end
function CurTime() return 0 end
ACT_VM_PRIMARYATTACK = 1

local viewPunch = Angle( 0, 0, 0 )
local fired, punch
local ply = {
	GetAimVector = function() return Vector( 1, 0, 0 ) end,
	GetViewPunchAngles = function() return viewPunch end,
	GetShootPos = function() return Vector( 0, 0, 0 ) end,
	InVehicle = function() return false end,
	FireBullets = function( self, data ) fired = data end,
	ViewPunch = function( self, ang ) punch = ang end,
	MuzzleFlash = function() end,
}

local function makeWeapon( jitter )
	return {
		Primary = {
			Ammo = "357", ClipSize = 6, Delay = 1.5, Damage = 60,
			Spread = 0.4, AimJitter = jitter, NumShots = 1,
			Sound = nil, TracerName = "Tracer", Force = 600, Recoil = 4.5,
		},
		clip = 6,
		GetOwner = function() return ply end,
		Clip1 = function( self ) return self.clip end,
		SetClip1 = function( self, n ) self.clip = n end,
		TakePrimaryAmmo = function( self, n ) self.clip = self.clip - n end,
		SetNextPrimaryFire = function() end,
		EmitSound = function() end,
		SendWeaponAnim = function() end,
		SpreadVec = function() return Vector( 0, 0, 0 ) end,
		CanFireNow = function() return true end,
	}
end

local f = assert( io.open( "gamemode/weapons/contention_base.lua" ) )
local source = f:read( "*a" )
f:close()
local first = assert( source:find( "function SWEP:PrimaryAttack()", 1, true ) )
local second = assert( source:find( "function SWEP:SecondaryAttack()", first, true ) )
SWEP = {}
-- The shared attack also fires the third-person gesture; this test is about
-- aim and recoil, so stub the animation call.
CON = { ShootAnim = function() end }
dofile( "gamemode/sh_util.lua" )
assert( loadstring( source:sub( first, second - 1 ) ) )()

-- Force every random pull to an extreme so a jittered aim vector is obvious.
math.Rand = function( a, b )
	if math.abs( a ) > math.abs( b ) then return a end
	return b
end

local precise = makeWeapon( 0 )
SWEP.PrimaryAttack( precise )
assert( fired.Dir.x == 1 and fired.Dir.y == 0 and fired.Dir.z == 0,
	"AimJitter 0 keeps the bullet on the reticle" )
assert( punch.p == -4.5, "recoil kicks the view upward" )

-- View punch moves the crosshair up but not GetAimVector. With an active
-- punch, the shot must follow the crosshair rather than the raw aim below it.
viewPunch = Angle( -4.5, 0, 0 )
fired, punch = nil, nil
SWEP.PrimaryAttack( precise )
assert( fired.Dir.z > 0, "recoil must not send the shot below the punched crosshair" )
assert( punch.p == -4.5, "the next shot still adds an upward kick" )
viewPunch = Angle( 0, 0, 0 )

fired, punch = nil, nil
local imprecise = makeWeapon( nil )
SWEP.PrimaryAttack( imprecise )
assert( fired.Dir.y ~= 0 and fired.Dir.z ~= 0,
	"weapons with the default cone still scatter off the reticle" )

print( "Precise aim and upward recoil contracts passed" )
