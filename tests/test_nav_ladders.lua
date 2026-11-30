-- Finding C-5: the nav ladder index must survive a call that lands before
-- the navigation mesh loads, and it must rebuild once the mesh appears.
-- CON.Bots.BuildLadders used to wedge an EMPTY index in place (LADDER
-- non-nil, so NavPath's lazy rebuild never fired) and LADDER_FAILED never
-- reset, which cost bots their ladder links for the whole session.
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
CON.Config = { BotAllowed = true }
function CON.IsCombatTeam( t ) return t == 1 or t == 2 end
function CON.GetConfig( k, f ) local v = CON.Config[ k ]; if v == nil then return f end return v end
function CON.TeamName( t ) return t == 1 and "Combine" or "Resistance" end
CON.ChatAll = function() end
CON.Chat = function() end
CON.GetCapturePoints = function() return {} end

GM = {}
local hooks = {}
hook = {
	Add = function( event, name, fn ) hooks[ event ] = hooks[ event ] or {}; hooks[ event ][ name ] = fn end,
	Run = function( event, ... )
		local list = hooks[ event ]
		if not list then return end
		for _, fn in pairs( list ) do fn( ... ) end
	end,
}
timer = { Create = function() end, Simple = function() end, Remove = function() end }
concommand = { Add = function() end }
function CreateConVar()
	return { GetBool = function() return false end, GetFloat = function() return 10 end, GetInt = function() return 10 end }
end
function SysTime() return 0 end
function CurTime() return 100 end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
math.NormalizeAngle = function( a ) return ( a + 180 ) % 360 - 180 end
math.AngleDifference = function( a, b ) return math.NormalizeAngle( a - b ) end

local V = {}
V.__index = V
function Vector( x, y, z ) return setmetatable( { x = x or 0, y = y or 0, z = z or 0 }, V ) end
function V:Distance( o ) return math.sqrt( ( self.x - o.x ) ^ 2 + ( self.y - o.y ) ^ 2 + ( self.z - o.z ) ^ 2 ) end
V.__sub = function( a, b ) return Vector( a.x - b.x, a.y - b.y, a.z - b.z ) end
V.__add = function( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end

-- Mock navigation mesh: two areas joined ONLY by a ladder link, so a route
-- exists only while the ladder index is live.
local meshLoaded = false
local ladderFail = false
local function area( id, x, y, z )
	return {
		GetID = function() return id end,
		GetCenter = function() return Vector( x, y, z ) end,
		GetAdjacentAreas = function() return {} end,
	}
end
local bottom, top = area( 11, 0, 0, 0 ), area( 22, 0, 0, 400 )
navmesh = {
	IsLoaded = function() return meshLoaded end,
	GetNavLadderCount = function()
		if ladderFail then error( "mesh read failed" ) end
		return meshLoaded and 1 or 0
	end,
	GetNavLadder = function()
		return { m_bottomArea = bottom, m_topForwardArea = top,
			m_topBehindArea = nil, m_topLeftArea = nil, m_topRightArea = nil }
	end,
}

dofile( "gamemode/sv_bots.lua" )

local function ladderRoute()
	return CON.Bots.NavPath( bottom, top, Vector( 0, 0, 400 ) )
end

-- 1) Called before the mesh loads: no crash and no route. The fix keeps
--    LADDER nil so NavPath retries; the old code wedged an empty index here.
CON.Bots.BuildLadders()
assert( ladderRoute() == nil, "an unloaded mesh yields no route and no error" )

-- 2) The mesh finishes loading: both the OnNavMeshLoad rebuild and the lazy
--    rebuild in NavPath must recover, so the ladder route resolves.
meshLoaded = true
assert( hooks.OnNavMeshLoad and hooks.OnNavMeshLoad.contention_bots_nav_ladders,
	"the OnNavMeshLoad rebuild hook is registered" )
hooks.OnNavMeshLoad.contention_bots_nav_ladders()
local route = assert( ladderRoute(), "the ladder route resolves after the mesh loads" )
assert( route[ 1 ] == top, "the route crosses the ladder to the top area" )

-- 3) A transient indexing failure clears on the next build attempt.
ladderFail = true
hooks.OnNavMeshLoad.contention_bots_nav_ladders()
assert( ladderRoute() == nil, "a failed ladder indexing yields no ladder route" )
ladderFail = false
hooks.OnNavMeshLoad.contention_bots_nav_ladders()
assert( ladderRoute() ~= nil, "the ladder route recovers after a transient failure" )

-- 4) Standard GMod navmesh API: navmesh.GetAllNavAreas() + area:GetLadders()
--    with CNavLadder accessor methods (no GetNavLadderCount/GetNavLadder).
local gmodLadder = {
	GetBottomArea = function() return bottom end,
	GetTopForwardArea = function() return top end,
	GetTopBehindArea = function() return nil end,
	GetTopLeftArea = function() return nil end,
	GetTopRightArea = function() return nil end,
}
bottom.GetLadders = function() return { gmodLadder } end
top.GetLadders = function() return { gmodLadder } end
navmesh = {
	IsLoaded = function() return true end,
	GetAllNavAreas = function() return { bottom, top } end,
}
CON.Bots.BuildLadders()
local gmodRoute = assert( ladderRoute(), "GMod GetAllNavAreas/GetLadders API resolves ladder routes" )
assert( gmodRoute[ 1 ] == top, "GMod ladder route crosses to the top area" )

print( "Nav ladder rebuild contracts passed" )
