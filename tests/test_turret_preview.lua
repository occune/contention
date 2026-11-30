-- Turret kit projects a client-only translucent preview at the placement spot
-- and hides or cleans up when holstered, out of range, or switched away.
CLIENT = true
SERVER = false
function AddCSLuaFile() end
function IsValid( e ) return type( e ) == "table" and not e.removed end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function vectorMeta.__mul( a, s )
	if type( a ) == "number" then return Vector( s.x * a, s.y * a, s.z * a ) end
	return Vector( a.x * s, a.y * s, a.z * s )
end
function Angle( p, y, r ) return { p = p, y = y, r = r } end
MASK_SOLID = 1
RENDERGROUP_TRANSLUCENT = 1
RENDERMODE_TRANSALPHA = 4

local hooks = {}
hook = { Add = function( name, id, fn ) hooks[ name ] = fn end }
CON = {
	KitInit = function() end,
	KitDeploy = function() return true end,
	GetConfig = function( _, d ) return d end,
}

local traceHit = true
util = {
	TraceLine = function()
		if not traceHit then return { Hit = false } end
		return { Hit = true, HitPos = Vector( 100, 0, 0 ), HitNormal = Vector( 0, 0, 1 ) }
	end,
}

local blendHistory = {}
local colorHistory = {}
render = {
	SetBlend = function( b ) blendHistory[ #blendHistory + 1 ] = b end,
	SetColorModulation = function( r, g, b ) colorHistory[ #colorHistory + 1 ] = { r, g, b } end,
}

local ghost = nil
function ClientsideModel( mdl )
	ghost = {
		mdl = mdl,
		draws = 0,
		SetNoDraw = function( self, v ) self.noDraw = v end,
		SetRenderMode = function( self, m ) self.renderMode = m end,
		SetPos = function( self, p ) self.pos = p end,
		SetAngles = function( self, a ) self.ang = a end,
		SetupBones = function() end,
		DrawModel = function( self ) self.draws = self.draws + 1 end,
		Remove = function( self ) self.removed = true end,
	}
	return ghost
end

local localPly = {
	alive = true,
	inVehicle = false,
	editing = false,
	turrets = 0,
	activeCls = "contention_turret_kit",
	Alive = function( self ) return self.alive end,
	InVehicle = function( self ) return self.inVehicle end,
	GetNWBool = function( self, k ) return k == "con_editing" and self.editing end,
	GetNWInt = function( self, k, d ) return k == "con_turrets" and self.turrets or d end,
	GetActiveWeapon = function( self ) return { GetClass = function() return self.activeCls end } end,
	GetShootPos = function() return Vector( 0, 0, 64 ) end,
	GetAimVector = function() return Vector( 1, 0, 0 ) end,
	GetAngles = function() return { yaw = 45 } end,
}
function LocalPlayer() return localPly end

SWEP = {}
dofile( "gamemode/weapons/contention_turret_kit.lua" )

-- Valid placement: draws client-only translucent cyan preview at hit + normal*2.
hooks.PostDrawTranslucentRenderables( false, false )
assert( IsValid( ghost ) and ghost.mdl == "models/combine_turrets/floor_turret.mdl" )
assert( ghost.noDraw == true and ghost.renderMode == RENDERMODE_TRANSALPHA )
assert( ghost.pos.x == 100 and ghost.pos.z == 2 and ghost.ang.y == 45 )
assert( ghost.draws == 1 and blendHistory[ 1 ] == 0.45 and blendHistory[ 2 ] == 1 )
assert( colorHistory[ 1 ][ 3 ] == 1.0 and colorHistory[ 1 ][ 1 ] < 0.5, "valid placement tints cyan" )

-- At turret limit: tints red.
localPly.turrets = 2
colorHistory = {}
hooks.PostDrawTranslucentRenderables( false, false )
assert( ghost.draws == 2 and colorHistory[ 1 ][ 1 ] == 1.0 and colorHistory[ 1 ][ 3 ] < 0.5, "at limit tints red" )

-- Miss: does not draw when aim trace misses.
traceHit = false
hooks.PostDrawTranslucentRenderables( false, false )
assert( ghost.draws == 2, "miss does not draw preview" )

-- Switching weapons or holstering removes the client preview entity.
traceHit = true
localPly.activeCls = "contention_ar2"
hooks.PostDrawTranslucentRenderables( false, false )
assert( ghost.removed, "weapon switch removes preview entity" )

-- Re-create then test Holster cleanup.
localPly.activeCls = "contention_turret_kit"
hooks.PostDrawTranslucentRenderables( false, false )
assert( IsValid( ghost ) and SWEP:Holster() == true and ghost.removed, "Holster removes preview entity" )

print( "Turret kit client-only translucent preview passed" )
