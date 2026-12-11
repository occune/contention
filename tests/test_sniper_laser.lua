-- The Combine Sniper projects Half-Life 2's blue sniper laser: npc_sniper's
-- thin bluelaser1 beam from the barrel tip to the aim point, with a
-- blueblackflash dot where the shot lands.
CLIENT = true
SERVER = false
function AddCSLuaFile() end
function IsValid( ent ) return ent ~= nil end
MASK_SHOT = 1

local vec = {}
vec.__index = vec
function vec.__add( a, b ) return setmetatable( { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, vec ) end
function vec.__sub( a, b ) return setmetatable( { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, vec ) end
function vec.__mul( a, s ) return setmetatable( { x = a.x * s, y = a.y * s, z = a.z * s }, vec ) end
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vec ) end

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

local materials = {}
function Material( path )
	materials[ path ] = materials[ path ] or { path = path }
	return materials[ path ]
end
function Color( r, g, b, a ) return { r = r, g = g, b = b, a = a } end

local traceArgs
util = {
	TraceLine = function( args )
		traceArgs = args
		return { Hit = true, HitPos = args.endpos }
	end,
}

local beam, dot, currentMaterial
render = {
	SetMaterial = function( mat ) currentMaterial = mat end,
	DrawBeam = function( startPos, endPos, width, textureStart, textureEnd, color )
		beam = {
			mat = currentMaterial,
			start = startPos,
			endPos = endPos,
			width = width,
			textureStart = textureStart,
			textureEnd = textureEnd,
			color = color,
		}
	end,
	DrawSprite = function( pos, width, height, color )
		dot = {
			mat = currentMaterial,
			pos = pos,
			width = width,
			height = height,
			color = color,
		}
	end,
}

SWEP = {}
dofile( "gamemode/weapons/contention_sniper.lua" )

assert( SWEP.LaserBeamMaterial == "effects/bluelaser1",
	"the sniper uses npc_sniper's thin blue laser beam, not the Strider beam" )
assert( SWEP.LaserDotMaterial == "effects/blueblackflash",
	"the sniper uses Half-Life 2's blue laser dot sprite" )
assert( SWEP.LaserBeamColor.r == 0 and SWEP.LaserBeamColor.g == 100
	and SWEP.LaserBeamColor.b == 255,
	"the beam uses npc_sniper's 0 100 255 blue" )
assert( SWEP.LaserBeamWidth > 0 and SWEP.LaserDotSize > 0,
	"the laser needs a visible beam and dot" )
assert( SWEP.LaserMuzzle.x < 0 and SWEP.LaserMuzzle.x > -40,
	"the muzzle sits at the rifle's front, not its centre" )

local eyePos = Vector( 100, 200, 300 )
local eyeAng = Angle( 10, 30, 0 )
local aim = eyeAng:Forward()
local ply = {
	GetShootPos = function() return eyePos end,
	EyeAngles = function() return eyeAng end,
	GetAimVector = function() return aim end,
}
SWEP.GetOwner = function() return ply end

local vmPos = Vector( 400, 500, 600 )
local vmAng = Angle( -20, 120, -5 )
local vm = {
	GetPos = function() return vmPos end,
	GetAngles = function() return vmAng end,
}

local muzzle = SWEP.LaserMuzzle
local expectedMuzzle = vmPos + vmAng:Forward() * muzzle.x
	+ vmAng:Right() * muzzle.y + vmAng:Up() * muzzle.z
assert( nearVec( SWEP:GetLaserMuzzle( vm ), expectedMuzzle ),
	"the laser muzzle follows the viewmodel transform" )

SWEP.zoomLevel = 0
SWEP:ViewModelDrawn( vm )

assert( beam, "a deployed sniper always draws its blue laser" )
assert( nearVec( beam.start, expectedMuzzle ), "the beam starts at the rifle muzzle" )
assert( beam.mat == materials[ "effects/bluelaser1" ],
	"the beam uses the npc_sniper bluelaser1 material" )
assert( beam.width == SWEP.LaserBeamWidth, "the beam uses the configured width" )
assert( beam.color.r == SWEP.LaserBeamColor.r
	and beam.color.g == SWEP.LaserBeamColor.g
	and beam.color.b == SWEP.LaserBeamColor.b
	and beam.color.a == 255,
	"the beam is tinted npc_sniper blue" )
assert( nearVec( beam.endPos, traceArgs.endpos ),
	"the beam ends at the traced aim point" )
assert( dot, "a hit draws the laser dot" )
assert( dot.mat == materials[ "effects/blueblackflash" ],
	"the dot uses the blueblackflash sprite" )
assert( dot.width == SWEP.LaserDotSize and dot.height == SWEP.LaserDotSize,
	"the dot uses the configured size" )
assert( nearVec( dot.pos, traceArgs.endpos ), "the dot sits on the aim point" )

assert( nearVec( traceArgs.start, eyePos ), "the laser traces from the shooter's eye" )
assert( nearVec( traceArgs.endpos, eyePos + aim * SWEP.LaserRange ),
	"the laser traces along the full aim range" )
assert( traceArgs.filter == ply and traceArgs.mask == MASK_SHOT,
	"the laser ignores the shooter and stops on shot-blocking geometry" )

-- A miss still shows the beam, but nothing should be painted in the sky.
local oldTrace = util.TraceLine
util.TraceLine = function( args )
	traceArgs = args
	return { Hit = false, HitPos = args.endpos }
end
beam, dot = nil, nil
SWEP:ViewModelDrawn( vm )
assert( beam and not dot, "a miss draws the beam without a dot" )
util.TraceLine = oldTrace

-- Missing endpoints must not throw.
beam, dot = nil, nil
SWEP:ViewModelDrawn( nil )
assert( not beam and not dot, "no viewmodel means no laser" )
local oldGetOwner = SWEP.GetOwner
SWEP.GetOwner = function() return nil end
SWEP:ViewModelDrawn( vm )
assert( not beam and not dot, "no owner means no laser" )
SWEP.GetOwner = oldGetOwner

print( "Combine sniper blue laser sight passed" )
