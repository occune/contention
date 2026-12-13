-- The sniper scope must leave a full circular lens visible. The old HUD
-- masked the screen down to a small square; the stock GMod scope texture
-- also failed to mask in game. DrawHUD now paints a ring of black quads
-- around a lens that spans the smaller screen dimension.
CLIENT = true
SERVER = false
function AddCSLuaFile() end
local hooks = {}
hook = { Add = function( name, id, fn ) hooks[ name .. "/" .. id ] = fn end }

local screenW, screenH = 1600, 900
function ScrW() return screenW end
function ScrH() return screenH end
function CurTime() return 0 end
function IsValid( ent ) return ent ~= nil end
function LocalPlayer() return nil end

local draws = {}
local currentColor
local textureRequests = 0
local noTextureCalls = 0
surface = {
	SetDrawColor = function( r, g, b, a )
		currentColor = { r = r, g = g, b = b, a = a }
	end,
	GetTextureID = function()
		textureRequests = textureRequests + 1
		return "unused"
	end,
	SetTexture = function() end,
	DrawPoly = function( verts )
		draws[ #draws + 1 ] = {
			kind = "poly",
			verts = verts,
			color = currentColor,
		}
	end,
	DrawRect = function( x, y, w, h )
		draws[ #draws + 1 ] = { kind = "rect", x = x, y = y, w = w, h = h, color = currentColor }
	end,
	DrawLine = function( x1, y1, x2, y2 )
		draws[ #draws + 1 ] = {
			kind = "line",
			x1 = x1,
			y1 = y1,
			x2 = x2,
			y2 = y2,
			color = currentColor,
		}
	end,
	DrawCircle = function( x, y, radius, r, g, b, a )
		draws[ #draws + 1 ] = {
			kind = "circle",
			x = x,
			y = y,
			radius = radius,
			color = { r = r, g = g, b = b, a = a },
		}
	end,
}
draw = {
	NoTexture = function()
		noTextureCalls = noTextureCalls + 1
		draws[ #draws + 1 ] = { kind = "notexture" }
	end,
}

function CreateClientConVar( name, default )
	local value = tonumber( default ) or 0
	return { GetFloat = function() return value end }
end

SWEP = {}
dofile( "gamemode/weapons/contention_sniper.lua" )
SWEP.GetOwner = function() return nil end

local function near( a, b )
	return math.abs( a - b ) <= 1e-6
end
local function distance( x, y, cx, cy )
	return math.sqrt( ( x - cx ) ^ 2 + ( y - cy ) ^ 2 )
end

-- Hip fire has no scope overlay.
SWEP.zoomLevel = 0
SWEP:DrawHUD()
assert( #draws == 0 and textureRequests == 0, "the scope only draws while zoomed" )

local function checkScope()
	local cx, cy = screenW / 2, screenH / 2
	local lensRadius = math.min( screenW, screenH ) / 2
	local corner = distance( 0, 0, cx, cy )

	local polys, lines, ring, rect = 0, 0, false, false
	local seenPoly, noTextureBeforePoly = false, false
	for _, item in ipairs( draws ) do
		if item.kind == "notexture" and not seenPoly then
			noTextureBeforePoly = true
		elseif item.kind == "poly" then
			seenPoly = true
			polys = polys + 1
			assert( #item.verts == 4, "each scope mask segment is a quad" )
			assert( item.color.r == 0 and item.color.g == 0 and item.color.b == 0
				and item.color.a == 255,
				"the scope mask is opaque black" )
			-- Two vertices sit on the lens edge, two extend past the furthest
			-- screen corner so no world is visible outside the lens.
			assert( near( distance( item.verts[ 1 ].x, item.verts[ 1 ].y, cx, cy ), lensRadius ),
				"the mask's inner edge follows the lens" )
			assert( near( distance( item.verts[ 4 ].x, item.verts[ 4 ].y, cx, cy ), lensRadius ),
				"the mask's inner edge closes the ring" )
			assert( distance( item.verts[ 2 ].x, item.verts[ 2 ].y, cx, cy ) > corner,
				"the mask reaches past the screen corner" )
			assert( distance( item.verts[ 3 ].x, item.verts[ 3 ].y, cx, cy ) > corner,
				"the mask reaches past the screen corner" )
		elseif item.kind == "line" then
			lines = lines + 1
			assert( distance( item.x1, item.y1, cx, cy ) <= lensRadius + 1
				and distance( item.x2, item.y2, cx, cy ) <= lensRadius + 1,
				"reticle lines stay inside the lens" )
		elseif item.kind == "circle" then
			ring = true
			assert( near( item.x, cx ) and near( item.y, cy ),
				"the lens ring is centred" )
			assert( near( item.radius, lensRadius ), "the ring matches the lens edge" )
		elseif item.kind == "rect" then
			rect = true
			assert( item.w == 2 and item.h == 2 and near( item.x, cx - 1 ) and near( item.y, cy - 1 ),
				"the reticle centre is a small dot" )
		end
	end
	assert( polys >= 64, "the mask ring is smooth, not a coarse polygon" )
	assert( noTextureBeforePoly, "the mask uses untextured draw colours" )
	assert( lines == 4, "the scope has a four-arm reticle" )
	assert( ring, "the scope has a lens ring" )
	assert( rect, "the scope has a centre dot" )
	return lensRadius
end

-- The first zoom level must fill the screen with a circular lens.
-- SWEP:DrawHUD paints after every HUDPaint hook, so the scope must not
-- draw there or it covers the Contention HUD while aiming down sights.
SWEP.zoomLevel = 1
SWEP:DrawHUD()
assert( #draws == 0, "the scope does not paint over the HUD from DrawHUD" )
SWEP:DrawScopeOverlay()
checkScope()
assert( textureRequests == 0, "the scope no longer depends on a scope texture" )

-- Ultrawide and tall aspect ratios keep the same circular lens. The mask
-- must still reach the corners when the other dimension is larger.
screenW, screenH = 2560, 1080
draws = {}
SWEP:DrawScopeOverlay()
checkScope()

screenW, screenH = 1080, 1920
draws = {}
SWEP:DrawScopeOverlay()
checkScope()

-- The scope draws from HUDPaintBackground, beneath the HUDPaint layer.
local scopeHook = assert( hooks[ "HUDPaintBackground/contention_sniper_scope" ],
	"the scope mask draws in the HUD background pass" )
local alive = true
local lp = { Alive = function() return alive end }
lp.GetActiveWeapon = function() return SWEP end
function LocalPlayer() return lp end
draws = {}
scopeHook()
checkScope()
alive = false
draws = {}
scopeHook()
assert( #draws == 0, "a dead player gets no scope overlay" )
SWEP.zoomLevel = 0
alive = true
draws = {}
scopeHook()
assert( #draws == 0, "hipfire gets no scope overlay" )

print( "Combine sniper scope lens passed" )
