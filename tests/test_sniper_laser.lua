-- The Combine Sniper projects Half-Life 2's blue sniper laser: npc_sniper's
-- thin bluelaser1 beam to the aim point, with a blueblackflash dot where the
-- shot lands. In HL2 the beam leaves the blue lens on the front of the rifle
-- body, so first person and the world model share the same emitter.
CLIENT = true
SERVER = false
function AddCSLuaFile() end
function IsValid( ent ) return ent ~= nil end
function math.Clamp( value, low, high ) return math.max( low, math.min( high, value ) ) end
MASK_SHOT = 1
MASK_SOLID_BRUSHONLY = 2

local renderHooks = {}
hook = { Add = function( name, id, fn ) renderHooks[ name .. "/" .. id ] = fn end }

local vec = {}
vec.__index = vec
function vec.__add( a, b ) return setmetatable( { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }, vec ) end
function vec.__sub( a, b ) return setmetatable( { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, vec ) end
function vec.__mul( a, s ) return setmetatable( { x = a.x * s, y = a.y * s, z = a.z * s }, vec ) end
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vec ) end
function vec:Distance( other )
	local dx, dy, dz = self.x - other.x, self.y - other.y, self.z - other.z
	return math.sqrt( dx * dx + dy * dy + dz * dz )
end
function vec:Length() return math.sqrt( self.x * self.x + self.y * self.y + self.z * self.z ) end
function vec:Angle()
	local z = math.max( -1, math.min( 1, self.z ) )
	return Angle( -math.deg( math.asin( z ) ), math.deg( math.atan2( self.y, self.x ) ), 0 )
end
-- Screen projection mock: keep the world x/y so tests can check the HUD
-- beam endpoints without a camera matrix.
function vec:ToScreen() return { x = self.x, y = self.y, visible = true } end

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

local function nearVec( a, b )
	return near( a.x, b.x ) and near( a.y, b.y ) and near( a.z, b.z )
end

local materials = {}
function Material( path )
	materials[ path ] = materials[ path ] or { path = path }
	return materials[ path ]
end
function Color( r, g, b, a ) return { r = r, g = g, b = b, a = a } end

local now = 0
function CurTime() return now end

-- Laser traces use MASK_SHOT. Dot visibility traces use brush-only
-- geometry from the view; wallBetween makes a map brush block that view.
local traceArgs, visArgs
local wallBetween = false
local viewPos = Vector( 0, 0, 0 )
function EyePos() return viewPos end
util = {
	TraceLine = function( args )
		if args.mask == MASK_SOLID_BRUSHONLY then
			visArgs = args
			return { Hit = wallBetween, HitPos = args.endpos }
		end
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

-- HUD mocks. The scoped laser is a 2D overlay, so tests record surface
-- draws instead of render.DrawBeam calls.
local hudLines, hudRects = {}, {}
local surfaceMat
local surfaceColor = { r = 255, g = 255, b = 255, a = 255 }
surface = {
	SetDrawColor = function( r, g, b, a )
		surfaceColor = { r = r, g = g, b = b, a = a or 255 }
	end,
	SetMaterial = function( mat ) surfaceMat = mat end,
	DrawLine = function( x1, y1, x2, y2 )
		hudLines[ #hudLines + 1 ] = {
			x1 = x1, y1 = y1, x2 = x2, y2 = y2,
			r = surfaceColor.r, g = surfaceColor.g, b = surfaceColor.b, a = surfaceColor.a,
		}
	end,
	DrawTexturedRect = function( x, y, w, h )
		hudRects[ #hudRects + 1 ] = { x = x, y = y, w = w, h = h, mat = surfaceMat }
	end,
	DrawPoly = function() end,
	DrawCircle = function() end,
	DrawRect = function() end,
}
draw = { NoTexture = function() end }
function ScrW() return 1600 end
function ScrH() return 900 end

local function clearHud()
	hudLines, hudRects = {}, {}
end
local function hudBeamLine()
	for _, line in ipairs( hudLines ) do
		if line.r == 0 and line.g == 100 and line.b == 255 and line.a == 255 then
			return line
		end
	end
end
local function hudDotRect()
	for _, rect in ipairs( hudRects ) do
		if rect.mat == materials[ "effects/blueblackflash" ] then return rect end
	end
end

function CreateClientConVar( name, default )
	local value = tonumber( default ) or 0
	return { GetFloat = function() return value end }
end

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
-- HL2's beam leaves the blue targeting lens on the rifle body, below the
-- top scope, in both first and third person.
assert( SWEP.LaserMuzzle.x > -4 and SWEP.LaserMuzzle.x < -1
	and SWEP.LaserMuzzle.z > 2 and SWEP.LaserMuzzle.z < 4,
	"the beam starts at the blue lens on the rifle body" )

local eyePos = Vector( 100, 200, 300 )
local eyeAng = Angle( 10, 30, 0 )
local aim = eyeAng:Forward()
local ply = {
	GetShootPos = function() return eyePos end,
	EyeAngles = function() return eyeAng end,
	GetAimVector = function() return aim end,
	ShouldDrawLocalPlayer = function() return false end,
}
SWEP.GetOwner = function() return ply end
function LocalPlayer() return ply end

local vmPos = Vector( 400, 500, 600 )
-- The sniper draws its flipped world model as the viewmodel, so at rest its
-- visual forward axis is the negation of the player's view angle.
local vmAng = Angle( -eyeAng.p, eyeAng.y + 180, -eyeAng.r )
local vm = {
	GetPos = function() return vmPos end,
	GetAngles = function() return vmAng end,
}

local viewMuzzle = SWEP.LaserMuzzle
local expectedMuzzle = vmPos + vmAng:Forward() * viewMuzzle.x
	+ vmAng:Right() * viewMuzzle.y + vmAng:Up() * viewMuzzle.z
assert( nearVec( SWEP:GetLaserMuzzle( vm ), expectedMuzzle ),
	"the first-person beam follows the viewmodel transform" )

SWEP.zoomLevel = 0
SWEP:ViewModelDrawn( vm )

assert( beam, "a deployed sniper always draws its blue laser" )
assert( nearVec( beam.start, expectedMuzzle ),
	"the first-person beam starts at the blue targeting lens" )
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

-- View punch rotates the viewmodel, but the player's raw aim vector stays
-- unpunched. Tracing the raw aim swings the beam below the crosshair after
-- firing, so the first-person beam must follow the punched viewmodel.
local punchedVmAng = Angle( vmAng.p - 4.5, vmAng.y, vmAng.r )
local unpunchGetAngles = vm.GetAngles
vm.GetAngles = function() return punchedVmAng end
beam, dot = nil, nil
SWEP:ViewModelDrawn( vm )
local punchedDir = punchedVmAng:Forward() * -1
local punchedMuzzle = vmPos + punchedVmAng:Forward() * viewMuzzle.x
	+ punchedVmAng:Right() * viewMuzzle.y + punchedVmAng:Up() * viewMuzzle.z
assert( nearVec( beam.start, punchedMuzzle ),
	"the punched beam still starts at the blue targeting lens" )
assert( nearVec( traceArgs.endpos, eyePos + punchedDir * SWEP.LaserRange ),
	"the first-person laser traces along the punched viewmodel" )
assert( not nearVec( traceArgs.endpos, eyePos + aim * SWEP.LaserRange ),
	"recoil must not leave the first-person laser on the raw aim" )
vm.GetAngles = unpunchGetAngles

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

-- Releasing the last zoom level starts the FOV return. Drawing the world
-- beam while the FOV widens flashbangs the screen, so only the fixed-size
-- dot covers the transition instead of leaving the player without a laser.
now = 100
SWEP.BaseClass = { SecondaryAttack = function() end }
ply.SetFOV = function( _, fov ) ply.fov = fov end
ply.EmitSound = function() end
SWEP.zoomLevel = 2
SWEP:SecondaryAttack()
assert( SWEP.zoomLevel == 0 and ply.fov == 0,
	"the last zoom step returns to the normal FOV" )
assert( near( SWEP.laserResumeAt, now + 0.25 ),
	"zooming out delays the world-space laser" )
beam, dot = nil, nil
SWEP:ViewModelDrawn( vm )
assert( not beam and not dot, "the world beam waits while the FOV returns" )
clearHud()
SWEP:DrawHUD()
local target = traceArgs.endpos:ToScreen()
local dotSize = SWEP.LaserDotHudSize
assert( dotSize >= 32, "the scoped laser dot is at least 32 px" )
local hudDot = hudDotRect()
assert( hudDot, "the HUD dot covers the FOV return" )
assert( near( hudDot.x, target.x - dotSize / 2 ) and near( hudDot.y, target.y - dotSize / 2 )
	and near( hudDot.w, dotSize ) and near( hudDot.h, dotSize ),
	"the HUD dot sits on the aim point at a fixed screen size" )
assert( not hudBeamLine(), "the HUD transition draws no beam" )
now = now + 0.26
beam, dot = nil, nil
SWEP:ViewModelDrawn( vm )
assert( beam and dot, "the world beam returns after the FOV transition" )
clearHud()
SWEP:DrawHUD()
assert( not hudBeamLine() and not hudDotRect(),
	"the HUD dot stops when the world beam returns" )

-- Reloading while scoped also returns the FOV, so the dot covers it.
now = 200
SWEP.BaseClass.Reload = function() end
SWEP.zoomLevel = 1
SWEP:Reload()
assert( SWEP.zoomLevel == 0 and ply.fov == 0,
	"reloading drops the scope back to the normal FOV" )
assert( near( SWEP.laserResumeAt, now + 0.25 ),
	"reloading while scoped delays the world-space laser" )
clearHud()
SWEP:DrawHUD()
assert( hudDotRect() and not hudBeamLine(),
	"the HUD dot covers the reload FOV return" )

-- The scope draws only the dot at a fixed screen size. It must never draw a
-- beam, which the narrow FOV would magnify across the lens.
now = 300
SWEP.zoomLevel = 2
beam, dot = nil, nil
SWEP:ViewModelDrawn( vm )
assert( not beam and not dot,
	"the scoped view does not draw the zoomed world laser" )
clearHud()
SWEP:DrawHUD()
assert( not hudDotRect(), "the scoped dot is not drawn over the HUD from DrawHUD" )
SWEP:DrawScopeOverlay()
target = traceArgs.endpos:ToScreen()
hudDot = hudDotRect()
assert( hudDot, "the scoped view keeps the first-person laser dot" )
assert( near( hudDot.x, target.x - dotSize / 2 ) and near( hudDot.y, target.y - dotSize / 2 )
	and near( hudDot.w, dotSize ) and near( hudDot.h, dotSize ),
	"the scoped dot keeps its screen size at full zoom" )
assert( not hudBeamLine(), "the scoped view draws no laser beam" )

-- Narrowing into the scope must not hide the dot. Only the FOV return
-- after a zoom-out needs the world-beam guard.
now = 400
SWEP.zoomLevel = 0
SWEP.laserResumeAt = 0
SWEP:SecondaryAttack()
assert( SWEP.zoomLevel == 1, "the first zoom step selects the wide scope" )
assert( ( SWEP.laserResumeAt or 0 ) <= now,
	"zooming in keeps the first-person laser visible" )
beam, dot = nil, nil
SWEP:ViewModelDrawn( vm )
assert( not beam and not dot, "the wide scope also uses only the dot" )
clearHud()
SWEP:DrawScopeOverlay()
assert( hudDotRect() and not hudBeamLine(),
	"the dot stays visible while zooming in, without a beam" )

-- Hipfire keeps the world-space beam and must not draw the HUD dot too.
now = 500
SWEP.zoomLevel = 0
SWEP.laserResumeAt = 0
clearHud()
SWEP:DrawHUD()
assert( not hudBeamLine() and not hudDotRect(),
	"hipfire uses the world beam, not the HUD dot" )

-- Every client draws a remote sniper's beam from its visible world-model
-- muzzle, not just the owner's viewmodel.
local handPos = Vector( 90, 210, 290 )
local remoteEyePos = Vector( 100, 200, 300 )
local remoteAng = Angle( -15, 70, 3 )
local handAng = Angle( 8, 95, -6 )
local remoteAim = remoteAng:Forward()
local remoteOwner = {
	GetShootPos = function() return remoteEyePos end,
	EyePos = function() return remoteEyePos end,
	EyeAngles = function() return remoteAng end,
	GetAimVector = function() return remoteAim end,
	LookupAttachment = function( _, name )
		assert( name == "anim_attachment_RH", "the world laser uses the right hand" )
		return 1
	end,
	GetAttachment = function() return { Pos = handPos, Ang = handAng } end,
	Alive = function() return true end,
}
local remote = setmetatable( { owner = remoteOwner }, { __index = SWEP } )
remote.GetOwner = function() return remoteOwner end
remoteOwner.GetActiveWeapon = function() return remote end

-- The third-person laser emitter must share the exact hand-anchored
-- transform used by DrawWorldModel, including the hand's posed orientation.
local lift = math.rad( 13 )
local handF, handU = handAng:Forward(), handAng:Up()
local bore = handF * math.cos( lift ) + handU * math.sin( lift )
local boreUp = handU * math.cos( lift ) - handF * math.sin( lift )
local worldPos = handPos + bore * 17 + boreUp * 4.5
local worldAng = ( bore * -1 ):AngleEx( boreUp )
local worldMuzzle = SWEP.LaserMuzzle
local expectedWorldMuzzle = worldPos + worldAng:Forward() * worldMuzzle.x
	+ worldAng:Right() * worldMuzzle.y + worldAng:Up() * worldMuzzle.z
assert( nearVec( remote:GetWorldLaserMuzzle( remoteOwner ), expectedWorldMuzzle ),
	"the third-person laser starts at the world-model muzzle" )

beam, dot = nil, nil
remote:DrawThirdPersonLaser()
assert( beam, "a remote sniper draws its laser in third person" )
assert( nearVec( beam.start, expectedWorldMuzzle ),
	"the remote beam starts at the visible rifle muzzle" )
assert( beam.mat == materials[ "effects/bluelaser1" ],
	"the remote beam uses the npc_sniper material" )
assert( nearVec( beam.endPos, traceArgs.endpos ),
	"the remote beam ends at its owner's aim point" )
assert( dot and nearVec( dot.pos, traceArgs.endpos ),
	"the remote laser draws its impact dot" )
assert( traceArgs.filter == remoteOwner,
	"the remote laser ignores the sniper it belongs to" )

-- The render hook covers other players and avoids doubling the local
-- player's first-person beam. Third person still gets the world-model beam.
local localPly = { ShouldDrawLocalPlayer = function() return false end }
function LocalPlayer() return localPly end
player = { GetAll = function() return { remoteOwner } end }
local drawSniperLasers = assert(
	renderHooks[ "PostDrawTranslucentRenderables/contention_sniper_lasers" ],
	"the sniper registers a third-person laser renderer" )

beam, dot = nil, nil
drawSniperLasers( false, false )
assert( beam and dot, "other clients see a remote sniper's laser" )

beam, dot = nil, nil
localPly = remoteOwner
remoteOwner.ShouldDrawLocalPlayer = function() return false end
drawSniperLasers( false, false )
assert( not beam and not dot, "the local first-person beam is not drawn twice" )

remoteOwner.ShouldDrawLocalPlayer = function() return true end
drawSniperLasers( false, false )
assert( beam and dot, "the local laser still draws in third person" )

beam, dot = nil, nil
drawSniperLasers( true, false )
assert( not beam and not dot, "depth passes skip the third-person laser" )

-- The dot sprite ignores depth, so a map brush between the view and the
-- dot must hide it. The beam itself is depth tested and still draws.
viewPos = Vector( -500, -500, 0 )
beam, dot, visArgs = nil, nil, nil
wallBetween = true
drawSniperLasers( false, false )
assert( beam and not dot, "a wall between the view and the dot hides the dot" )
assert( visArgs and nearVec( visArgs.start, viewPos ),
	"dot visibility is traced from the current view" )
wallBetween = false
beam, dot = nil, nil
drawSniperLasers( false, false )
assert( beam and dot, "a clear line of sight shows the dot" )

-- The visibility trace ends just off the hit surface so the surface the
-- dot lies on does not block it.
local normal = Vector( 0, 0, 1 )
local oldTrace2 = util.TraceLine
util.TraceLine = function( args )
	if args.mask == MASK_SOLID_BRUSHONLY then visArgs = args; return { Hit = false } end
	traceArgs = args
	return { Hit = true, HitPos = args.endpos, HitNormal = normal }
end
beam, dot, visArgs = nil, nil, nil
drawSniperLasers( false, false )
assert( dot and nearVec( visArgs.endpos, traceArgs.endpos + normal * 2 ),
	"the visibility trace stops just off the lit surface" )
util.TraceLine = oldTrace2

-- The scoped HUD dot uses the same check.
function LocalPlayer() return ply end
SWEP.zoomLevel = 2
wallBetween = true
clearHud()
SWEP:DrawScopeOverlay()
assert( not hudDotRect(), "a blocked dot is not drawn on the scope either" )
wallBetween = false
clearHud()
SWEP:DrawScopeOverlay()
assert( hudDotRect(), "an unblocked dot still draws on the scope" )

print( "Combine sniper blue laser sight passed" )
