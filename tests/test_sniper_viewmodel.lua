-- The Combine sniper has no v_/c_ model. Its world model origin sits at the
-- rifle's center, so the viewmodel must be pushed forward out of the camera
-- and shifted into the lower-right like a held weapon. Its local +X points
-- from the muzzle to the stock, so both viewmodel and third-person placement
-- must flip it around the view up axis, not just add 180 to yaw.
CLIENT = true
function AddCSLuaFile() end
function IsValid( ent ) return ent ~= nil end
hook = { Add = function() end }
function math.Clamp( value, low, high ) return math.max( low, math.min( high, value ) ) end

local vec = {}
vec.__index = vec
function vec.__add( a, b ) return setmetatable( { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, vec ) end
function vec.__sub( a, b ) return setmetatable( { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, vec ) end
function vec.__mul( a, s ) return setmetatable( { x = a.x * s, y = a.y * s, z = a.z * s }, vec ) end
function vec.__unm( a ) return setmetatable( { x = -a.x, y = -a.y, z = -a.z }, vec ) end
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vec ) end
function vec:Distance( other )
	local dx, dy, dz = self.x - other.x, self.y - other.y, self.z - other.z
	return math.sqrt( dx * dx + dy * dy + dz * dz )
end
function vec:Angle()
	local z = math.max( -1, math.min( 1, self.z ) )
	return Angle( -math.deg( math.asin( z ) ), math.deg( math.atan2( self.y, self.x ) ), 0 )
end

-- Source angle basis, so pitch, yaw and roll compose like the engine does.
local angle = {}
angle.__index = angle
function Angle( p, y, r )
	return setmetatable( { p = p, y = y, r = r }, angle )
end
local function rad( deg ) return math.rad( deg ) end
function angle:Forward()
	local sp, cp = math.sin( rad( self.p ) ), math.cos( rad( self.p ) )
	local sy, cy = math.sin( rad( self.y ) ), math.cos( rad( self.y ) )
	return Vector( cp * cy, cp * sy, -sp )
end
function angle:Right()
	local sp, cp = math.sin( rad( self.p ) ), math.cos( rad( self.p ) )
	local sy, cy = math.sin( rad( self.y ) ), math.cos( rad( self.y ) )
	local sr, cr = math.sin( rad( self.r ) ), math.cos( rad( self.r ) )
	return Vector( cr * sy - sr * sp * cy, cr * cy + sr * sp * sy, -sr * cp )
end
function angle:Up()
	local sp, cp = math.sin( rad( self.p ) ), math.cos( rad( self.p ) )
	local sy, cy = math.sin( rad( self.y ) ), math.cos( rad( self.y ) )
	local sr, cr = math.sin( rad( self.r ) ), math.cos( rad( self.r ) )
	return Vector( cr * sp * cy - sr * sy, cr * sp * sy + sr * cy, cr * cp )
end

local function near( a, b, epsilon )
	return math.abs( a - b ) <= ( epsilon or 1e-6 )
end
local function nearVec( a, b )
	return near( a.x, b.x ) and near( a.y, b.y ) and near( a.z, b.z )
end

SWEP = {}
dofile( "gamemode/weapons/contention_sniper.lua" )

-- The flipped model must keep its muzzle on the player's view axis and stay
-- upright. A yaw-only flip breaks both properties as soon as pitch changes.
local views = {
	Angle( 0, 0, 0 ),
	Angle( 30, 45, 5 ),
	Angle( -45, 160, -12 ),
	Angle( 90, 0, 0 ),
}
for i = 1, #views do
	local view = views[ i ]
	local pos = Vector( 100, 200, 300 )
	local moved, movedAng = SWEP:GetViewModelPosition( pos, view )
	local expected = pos + view:Forward() * 38 + view:Right() * 10 - view:Up() * 7
	assert( nearVec( moved, expected ), "viewmodel is pushed forward, right and down" )
	assert( nearVec( movedAng:Forward(), -view:Forward() ),
		"viewmodel muzzle follows the view at every pitch" )
	assert( nearVec( movedAng:Up(), view:Up() ),
		"viewmodel stays upright while pitching" )
end

-- Third person: keep the grip in the right hand when the hold pose carries it
-- at chest height, but seat the rifle at the right shoulder when the animation
-- drops the hand to the hip. The heading always follows the player's aim, not
-- the hand axes, which change with the hold animation.
local function makeWeapon( owner )
	return setmetatable( {
		owner = owner,
		GetOwner = function( self ) return self.owner end,
		SetRenderOrigin = function( self, pos ) self.renderOrigin = pos end,
		SetRenderAngles = function( self, ang ) self.renderAngles = ang end,
		DrawModel = function( self )
			self.drew = true
			self.originDuringDraw = self.renderOrigin
			self.anglesDuringDraw = self.renderAngles
		end,
	}, { __index = SWEP } )
end

local aim = Angle( -20, 10, 0 )
local aimVector = aim:Forward()
local eyePos = Vector( 100, 200, 300 )
local shoulderGrip = eyePos + aimVector * 13 + aim:Right() * 7 - aim:Up() * 8

-- The engine's right-hand attachment is authoritative. Even when a model
-- exposes a ValveBiped hand bone, the weapon transform must not read it.
local function ownerWithHand( pos, hasAttachment )
	return {
		EyePos = function() return eyePos end,
		EyeAngles = function() return Angle( -20, 10, 4 ) end,
		GetAimVector = function() return aimVector end,
		LookupAttachment = function( self, name )
			assert( name == "anim_attachment_RH", "third-person grip uses the right-hand weapon attachment" )
			return hasAttachment == false and 0 or 1
		end,
		GetAttachment = function( self, attachment )
			assert( attachment == 1, "the right-hand attachment is queried" )
			return { Pos = pos }
		end,
		LookupBone = function()
			error( "third-person rifle placement must not use a hand bone" )
		end,
		GetBoneMatrix = function()
			error( "third-person rifle placement must not read a hand bone matrix" )
		end,
	}
end

-- A chest-height attachment near the shoulder anchor keeps the grip in the
-- fist and supplies the position directly, without wrist-axis offsets.
local chestHand = shoulderGrip + aimVector * 3
local chestWeapon = makeWeapon( ownerWithHand( chestHand ) )
chestWeapon:DrawWorldModel( 0 )
assert( chestWeapon.drew, "third-person world model is drawn" )
assert( nearVec( chestWeapon.originDuringDraw, chestHand + aimVector * 18 + aim:Up() * 4 ),
	"the actual right-hand attachment holds the rifle grip" )

-- An attachment at hip height must not drag the long rifle through the waist.
local hipHand = shoulderGrip - aim:Up() * 20
local hipWeapon = makeWeapon( ownerWithHand( hipHand ) )
hipWeapon:DrawWorldModel( 0 )
local shoulderOrigin = shoulderGrip + aimVector * 18 + aim:Up() * 4
assert( nearVec( hipWeapon.originDuringDraw, shoulderOrigin ),
	"a hip-height attachment falls back to the shoulder anchor" )
assert( hipWeapon.originDuringDraw.z > hipHand.z + 12,
	"the rifle stays at shoulder height instead of following the hip" )

-- Models without the right-hand attachment use the same safe shoulder
-- fallback rather than guessing a position from a bone.
local missingAttachmentWeapon = makeWeapon( ownerWithHand( chestHand, false ) )
missingAttachmentWeapon:DrawWorldModel( 0 )
assert( nearVec( missingAttachmentWeapon.originDuringDraw, shoulderOrigin ),
	"missing right-hand attachment falls back to the shoulder anchor" )

assert( nearVec( chestWeapon.anglesDuringDraw:Forward(), aimVector * -1 ),
	"the rifle's stock points away from the aim" )
assert( nearVec( chestWeapon.anglesDuringDraw:Forward() * -1, aimVector ),
	"the muzzle points along the player's aim" )
assert( not nearVec( chestWeapon.anglesDuringDraw:Forward(), handAng:Forward() * -1 ),
	"the hand's pose must not steer the rifle off aim" )
assert( chestWeapon.renderOrigin == nil and chestWeapon.renderAngles == nil,
	"render overrides are cleared after drawing" )
assert( SWEP.DrawWorldModelTranslucent == SWEP.DrawWorldModel,
	"translucent passes use the same third-person placement" )

print( "Combine sniper viewmodel and third-person placement passed" )
