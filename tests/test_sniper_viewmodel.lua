-- The Combine sniper has no v_/c_ model. Its world model origin sits at the
-- rifle's center, so the viewmodel must be pushed forward out of the camera
-- and shifted into the lower-right like a held weapon. Its local +X points
-- from the muzzle to the stock, so both viewmodel and third-person placement
-- must flip it around the view up axis, not just add 180 to yaw.
CLIENT = true
function AddCSLuaFile() end
function IsValid( ent ) return ent ~= nil end
hook = { Add = function() end }
local registeredCommands = {}
concommand = { Add = function( name, fn ) registeredCommands[ name ] = fn end }
local clientConVars = {}
function CreateClientConVar( name, default, shouldSave, userInfo, help, min, max )
	local current = tonumber( default ) or 0
	local cv = {}
	function cv:GetFloat() return current end
	function cv:SetFloat( value )
		current = math.max( min or -math.huge, math.min( max or math.huge, value ) )
	end
	clientConVars[ name ] = cv
	return cv
end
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

-- Vector:AngleEx( up ): the angle whose Forward is this vector and whose Up
-- follows `up`, as the engine builds it.
function vec:AngleEx( up )
	local z = math.max( -1, math.min( 1, self.z ) )
	local p, y = -math.deg( math.asin( z ) ), math.deg( math.atan2( self.y, self.x ) )
	-- Up( roll ) = Up( 0 ) * cos( roll ) + Up( 90 ) * sin( roll )
	local u0, u90 = Angle( p, y, 0 ):Up(), Angle( p, y, 90 ):Up()
	local du = up.x * u0.x + up.y * u0.y + up.z * u0.z
	local d90 = up.x * u90.x + up.y * u90.y + up.z * u90.z
	local result = Angle( p, y, math.deg( math.atan2( d90, du ) ) )
	local cu = result:Up()
	assert( math.abs( cu.x - up.x ) + math.abs( cu.y - up.y ) + math.abs( cu.z - up.z ) < 1e-6,
		"AngleEx mock could not match the up vector" )
	return result
end

local function near( a, b, epsilon )
	return math.abs( a - b ) <= ( epsilon or 1e-6 )
end
local function nearVec( a, b )
	return near( a.x, b.x ) and near( a.y, b.y ) and near( a.z, b.z )
end

local nextClientModelId = 0
local clientModelsCreated = {}
RENDERGROUP_OPAQUE = 0
function ClientsideModel( modelPath, renderGroup )
	nextClientModelId = nextClientModelId + 1
	local model = {
		modelPath = modelPath,
		renderGroup = renderGroup,
		createdId = nextClientModelId,
	}
	function model:SetNoDraw( value ) self.noDraw = value end
	function model:SetPos( pos ) self.pos = pos end
	function model:SetAngles( ang ) self.ang = ang end
	function model:SetupBones() self.bonesSetup = true end
	function model:DrawModel( flags )
		self.drawCount = ( self.drawCount or 0 ) + 1
		self.drawFlags = flags
		self.posDuringDraw = self.pos
		self.angDuringDraw = self.ang
	end
	function model:Remove() self.removed = true end
	clientModelsCreated[ #clientModelsCreated + 1 ] = model
	return model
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

-- Third person: the rifle's pistol grip sits in the right-hand attachment.
-- The attachment's forward axis droops about 12.5 degrees below the aim in
-- the RPG pose (HL2's rocket launcher tube is authored 13 degrees above it),
-- so the rifle is lifted 13 degrees about the hand's side axis.
local PITCH_UP = math.rad( 13 )
local GRIP = Vector( 17, 0, -4.5 )
local function expectedRifle( handPos, ang, lift )
	local f, u = ang:Forward(), ang:Up()
	local bore = f * math.cos( PITCH_UP ) + u * math.sin( PITCH_UP )
	local up = u * math.cos( PITCH_UP ) - f * math.sin( PITCH_UP )
	-- model +X runs muzzle -> stock, so grip = origin - bore * x + up * z
	local origin = handPos + bore * GRIP.x - up * GRIP.z + u * ( lift or 0 )
	return origin, bore, up
end
local function makeWeapon( owner )
	return setmetatable( {
		owner = owner,
		GetOwner = function( self ) return self.owner end,
		GetPos = function() return Vector( 1, 2, 3 ) end,
		GetAngles = function() return Angle( 0, 0, 0 ) end,
	}, { __index = SWEP } )
end

local aim = Angle( -20, 10, 0 )
local aimVector = aim:Forward()
local eyePos = Vector( 100, 200, 300 )
local handAng = Angle( 12, 130, -8 )

-- Use the real right-hand weapon attachment for both position and angle.
-- Even if the player model has a hand bone, weapon placement must not read it.
local function ownerWithHand( pos, hasAttachment )
	return {
		EyePos = function() return eyePos end,
		EyeAngles = function() return Angle( -20, 10, 4 ) end,
		LookupAttachment = function( self, name )
			assert( name == "anim_attachment_RH", "third-person grip uses the right-hand weapon attachment" )
			return hasAttachment == false and 0 or 1
		end,
		GetAttachment = function( self, attachment )
			assert( attachment == 1, "the right-hand attachment is queried" )
			return { Pos = pos, Ang = handAng }
		end,
		LookupBone = function()
			error( "third-person rifle placement must not use a hand bone" )
		end,
		GetBoneMatrix = function()
			error( "third-person rifle placement must not read a hand bone matrix" )
		end,
	}
end

-- A chest-height hand attachment directly controls the rifle's grip and
-- orientation. The player's aim direction must not overwrite the hand pose.
local chestHand = Vector( 110, 210, 280 )
local chestWeapon = makeWeapon( ownerWithHand( chestHand ) )
chestWeapon:DrawWorldModel( 0 )
local handOrigin, handBore, handUp = expectedRifle( chestHand, handAng )
local renderedModel = chestWeapon.ContentionWorldModel
assert( renderedModel and renderedModel.modelPath == SWEP.WorldModel,
	"third-person sniper draws a dedicated clientside copy of its world model" )
assert( renderedModel.noDraw and renderedModel.renderGroup == RENDERGROUP_OPAQUE,
	"clientside world model is hidden from automatic drawing and uses the opaque pass" )
assert( nearVec( renderedModel.posDuringDraw, handOrigin ),
	"the explicit clientside model position is offset from the right-hand attachment" )
assert( nearVec( renderedModel.angDuringDraw:Forward(), handBore * -1 ),
	"the clientside model muzzle follows the hand attachment, lifted to the RPG bore line" )
assert( nearVec( renderedModel.angDuringDraw:Up(), handUp ),
	"the clientside model keeps the right-hand attachment roll" )
do
	local a = renderedModel.angDuringDraw
	local grip = renderedModel.posDuringDraw + a:Forward() * GRIP.x + a:Up() * GRIP.z
	assert( nearVec( grip, chestHand ), "the pistol grip sits in the right-hand attachment" )
	local f = handAng:Forward()
	local muzzle = a:Forward() * -1
	local lift = math.deg( math.acos( muzzle.x * f.x + muzzle.y * f.y + muzzle.z * f.z ) )
	assert( math.abs( lift - 13 ) < 1e-4, "the rifle is lifted 13 degrees off the drooping hand axis" )
end
assert( not nearVec( renderedModel.angDuringDraw:Forward(), aimVector * -1 ),
	"player aim does not replace the hand attachment orientation" )
assert( clientConVars.con_sniper_grip_up == nil,
	"the old grip-height convar is retired so a stale saved value cannot shift the new grip" )
assert( clientConVars.con_sniper_grip_adjust:GetFloat() == 0,
	"the client grip-adjust convar defaults to no extra offset" )
clientConVars.con_sniper_grip_adjust:SetFloat( 4 )
chestWeapon:DrawWorldModel( 0 )
local raisedOrigin = renderedModel.posDuringDraw
assert( nearVec( raisedOrigin, handOrigin + handAng:Up() * 4 ),
	"changing con_sniper_grip_adjust moves the rendered world model without a rebuild" )
clientConVars.con_sniper_grip_adjust:SetFloat( 0 )
chestWeapon:DrawWorldModel( 0 )
assert( nearVec( renderedModel.posDuringDraw, handOrigin ),
	"restoring the grip-height convar restores the model position" )
assert( renderedModel.bonesSetup and renderedModel.drawCount == 3,
	"the clientside model refreshes its bones before drawing" )
chestWeapon:DrawWorldModel( 0 )
assert( chestWeapon.ContentionWorldModel == renderedModel and renderedModel.drawCount == 4,
	"the clientside world model is reused between draws" )

-- Missing hand attachment: use the known eye-angle fallback, not a bone.
local fallbackAng = Angle( -20, 10, 4 )
local fallbackOwner = {
	EyePos = function() return eyePos end,
	EyeAngles = function() return fallbackAng end,
	LookupAttachment = function( _, name )
		assert( name == "anim_attachment_RH", "fallback checks the right-hand attachment" )
		return 0
	end,
	LookupBone = function()
		error( "fallback must not read a hand bone" )
	end,
}
local fallbackWeapon = makeWeapon( fallbackOwner )
fallbackWeapon:DrawWorldModel( 0 )
local fallbackGrip = eyePos + fallbackAng:Right() * 6 - fallbackAng:Up() * 6
local fallbackHand = Angle( fallbackAng.p + 13, fallbackAng.y, fallbackAng.r )
local fallbackOrigin = expectedRifle( fallbackGrip, fallbackHand )
assert( nearVec( fallbackWeapon.ContentionWorldModel.posDuringDraw, fallbackOrigin ),
	"missing right-hand attachment positions the explicit clientside model at the eye-angle fallback" )
local fallbackFlat = Angle( -20, 10, 0 )
local flatWeapon = makeWeapon( {
	EyePos = function() return eyePos end,
	EyeAngles = function() return fallbackFlat end,
	LookupAttachment = function() return 0 end,
	GetAttachment = function() end,
} )
flatWeapon:DrawWorldModel( 0 )
assert( nearVec( flatWeapon.ContentionWorldModel.angDuringDraw:Forward(), fallbackFlat:Forward() * -1 ),
	"the eye-angle fallback lays the muzzle along the aim" )

assert( type( SWEP.DrawWorldModelTranslucent ) == "function"
	and SWEP.DrawWorldModelTranslucent ~= SWEP.DrawWorldModel,
	"opaque and translucent passes are handled separately" )
local drawCountBeforeTranslucent = renderedModel.drawCount
chestWeapon:DrawWorldModelTranslucent()
assert( renderedModel.drawCount == drawCountBeforeTranslucent,
	"opaque world model is not drawn a second time in the translucent pass" )

local droppedWeapon = makeWeapon( nil )
droppedWeapon:DrawWorldModel( 0 )
assert( nearVec( droppedWeapon.ContentionWorldModel.posDuringDraw, Vector( 1, 2, 3 ) ),
	"dropped sniper uses its entity position" )
assert( droppedWeapon.ContentionWorldModel.angDuringDraw.y == 0,
	"dropped sniper uses its entity angles" )

local removedModel = chestWeapon.ContentionWorldModel
chestWeapon.owner = nil
chestWeapon:OnRemove()
assert( removedModel.removed and chestWeapon.ContentionWorldModel == nil,
	"the dedicated clientside model is removed with its weapon" )
assert( type( registeredCommands.con_sniper_debug ) == "function",
	"the client console exposes the sniper transform diagnostic" )

print( "Combine sniper viewmodel and third-person placement passed" )
