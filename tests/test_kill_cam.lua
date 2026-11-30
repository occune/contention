-- Kill cam: death view, convar check, editor check and wall clearance.
local hooks, vars = {}, {}
hook = { Add = function( event, name, fn ) hooks[ name ] = fn end }
function CreateClientConVar( name, default, save )
	assert( save )
	local c = { enabled = default == "1" }
	function c:GetBool() return self.enabled end
	vars[ name ] = c
	return c
end
NULL = {}
function IsValid( e ) return type( e ) == "table" and not e.invalid and e ~= NULL end
local V = {}
V.__index = V
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, V ) end
function V.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function V.__sub( a, b ) return Vector( a.x - b.x, a.y - b.y, a.z - b.z ) end
function V.__mul( a, b )
	if type( a ) == "number" then return Vector( a * b.x, a * b.y, a * b.z ) end
	return Vector( a.x * b, a.y * b, a.z * b )
end
function V:GetNormalized()
	local len = math.sqrt( self.x * self.x + self.y * self.y + self.z * self.z )
	if len == 0 then return Vector( 0, 0, 0 ) end
	return Vector( self.x / len, self.y / len, self.z / len )
end
function V:Angle()
	local d = self:GetNormalized()
	return Angle( math.deg( math.asin( -d.z ) ), math.deg( math.atan2( d.y, d.x ) ), 0 )
end
local A = {}
A.__index = A
function Angle( p, y, r ) return setmetatable( { p = p, y = y, r = r }, A ) end
function A:Forward()
	local p, y = math.rad( self.p ), math.rad( self.y )
	return Vector( math.cos( p ) * math.cos( y ), math.cos( p ) * math.sin( y ), -math.sin( p ) )
end
function A:Right()
	local y = math.rad( self.y )
	return Vector( math.sin( y ), -math.cos( y ), 0 )
end
MASK_SOLID = 1
local traceHit = false
util = { TraceLine = function()
	if not traceHit then return { Hit = false } end
	return { Hit = true, HitPos = Vector( 50, 200, 300 ), HitNormal = Vector( 1, 0, 0 ) }
end }
CON = {}

local ply = {
	alive = false, editing = false, nw = {},
	Alive = function( self ) return self.alive end,
	GetNWBool = function( self, key, default )
		if key == "con_editing" then return self.editing end
		return default
	end,
	GetNWEntity = function( self, key ) return self.nw[ key ] end,
}
local killer = {
	alive = true,
	Alive = function( self ) return self.alive end,
	EyePos = function() return Vector( 100, 200, 300 ) end,
	EyeAngles = function() return Angle( 0, 0, 0 ) end,
	WorldSpaceCenter = function() return Vector( 100, 200, 300 ) end,
}

dofile( "gamemode/cl_kill_cam.lua" )
local calc = hooks.contention_kill_cam

-- Alive players keep the normal view.
ply.alive = true
assert( calc( ply, nil, nil, 90 ) == nil )
ply.alive = false

-- A dead player with no recorded killer keeps the normal view.
assert( calc( ply, nil, nil, 90 ) == nil )

-- A valid killer produces an over-the-shoulder view.
ply.nw.con_killer = killer
local view = assert( calc( ply, nil, nil, 90 ) )
assert( view.drawviewer == false and view.fov == 90 )
assert( math.abs( view.origin.x + 90 ) < 0.01 and math.abs( view.origin.y - 145 ) < 0.01
	and math.abs( view.origin.z - 360 ) < 0.01, "camera sits behind and above the killer" )
assert( view.angles.y > 0 and view.angles.y < 10, "camera looks along the killer aim" )

-- Dead, invalid or disconnected killers are ignored.
killer.alive = false
assert( calc( ply, nil, nil, 90 ) == nil )
killer.alive = true
killer.invalid = true
assert( calc( ply, nil, nil, 90 ) == nil )
killer.invalid = false

-- The convar and the editor both suppress the kill cam.
vars.con_killcam.enabled = false
assert( calc( ply, nil, nil, 90 ) == nil )
vars.con_killcam.enabled = true
ply.editing = true
assert( calc( ply, nil, nil, 90 ) == nil )
ply.editing = false
CON.EditorClient = { open = true }
assert( calc( ply, nil, nil, 90 ) == nil )
CON.EditorClient = nil

-- The deploy menu ends the kill camera.
CON.Deploy = { open = true }
assert( calc( ply, nil, nil, 90 ) == nil )
CON.Deploy = nil

-- A wall between the killer and the camera pulls the camera forward.
traceHit = true
view = assert( calc( ply, nil, nil, 90 ) )
assert( math.abs( view.origin.x - 58 ) < 0.01 and math.abs( view.origin.y - 200 ) < 0.01
	and math.abs( view.origin.z - 300 ) < 0.01, "wall trace clears the camera" )

print( "Kill cam death view, gates and wall clearance passed" )
