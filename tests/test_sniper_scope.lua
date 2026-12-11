-- The sniper scope must show a large circular lens. The old HUD masked the
-- screen down to a small square, which left almost nothing visible at 2x.
CLIENT = true
SERVER = false
function AddCSLuaFile() end

local screenW, screenH = 1600, 900
function ScrW() return screenW end
function ScrH() return screenH end

local requested = {}
local draws = {}
local currentColor, currentTexture
surface = {
	SetDrawColor = function( r, g, b, a )
		currentColor = { r = r, g = g, b = b, a = a }
	end,
	GetTextureID = function( path )
		requested[ path ] = ( requested[ path ] or 0 ) + 1
		return path
	end,
	SetTexture = function( tex ) currentTexture = tex end,
	DrawRect = function( x, y, w, h )
		draws[ #draws + 1 ] = { kind = "rect", x = x, y = y, w = w, h = h, color = currentColor }
	end,
	DrawTexturedRect = function( x, y, w, h )
		draws[ #draws + 1 ] = {
			kind = "textured",
			x = x,
			y = y,
			w = w,
			h = h,
			texture = currentTexture,
			color = currentColor,
		}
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

SWEP = {}
dofile( "gamemode/weapons/contention_sniper.lua" )

local function near( a, b )
	return math.abs( a - b ) <= 1e-6
end

-- Hip fire has no scope overlay.
SWEP.zoomLevel = 0
SWEP:DrawHUD()
assert( #draws == 0 and next( requested ) == nil, "the scope only draws while zoomed" )

-- The first zoom level must fill the screen with a circular lens.
SWEP.zoomLevel = 1
SWEP:DrawHUD()
assert( requested[ "gmod/scope" ] == 1, "the scope uses GMod's stock scope texture" )

local textured
for _, draw in ipairs( draws ) do
	if draw.kind == "textured" then
		textured = draw
		break
	end
end
assert( textured, "the scope texture is drawn" )
assert( textured.texture == "gmod/scope", "the texture is GMod's scope mask" )
assert( near( textured.w / textured.h, SWEP.ScopeAspect ),
	"the texture is stretched so its elliptical lens becomes circular" )
assert( textured.h > screenH, "the scope fills more than the screen height" )
assert( near( textured.x + textured.w / 2, screenW / 2 )
	and near( textured.y + textured.h / 2, screenH / 2 ),
	"the scope is centred" )

-- The transparent lens should span the screen height, so the scope shows a
-- full-size view instead of the old small square.
local lensRadius = textured.h * ( 140 / 512 )
assert( math.abs( lensRadius * 2 - screenH ) <= 1,
	"the circular lens spans the screen height" )

-- At 16:9 the stretched texture is wider than the screen, so no side bars
-- are needed.
local function findSideBars()
	local left, right
	for _, draw in ipairs( draws ) do
		if draw.kind == "rect" and draw.h == screenH then
			if draw.x == 0 then left = draw end
			if draw.x + draw.w >= screenW then right = draw end
		end
	end
	return left, right
end
local leftBar, rightBar = findSideBars()
assert( not leftBar and not rightBar, "the scope texture covers a 16:9 screen" )

-- On an ultrawide screen the texture is narrower than the monitor; the
-- leftover columns must be black and meet the texture edges.
screenW, screenH = 2560, 1080
draws = {}
SWEP:DrawHUD()
textured = nil
for _, draw in ipairs( draws ) do
	if draw.kind == "textured" then textured = draw end
end
leftBar, rightBar = findSideBars()
assert( leftBar and rightBar, "black bars cover the sides of an ultrawide screen" )
assert( leftBar.w >= ( screenW - textured.w ) / 2 - 1,
	"the left bar reaches the scope texture" )
assert( rightBar.w >= ( screenW - textured.w ) / 2 - 1,
	"the right bar reaches the scope texture" )

-- The reticle must stay inside the visible lens.
lensRadius = textured.h * ( 140 / 512 )
local lines, ring = 0, false
for _, draw in ipairs( draws ) do
	if draw.kind == "line" then
		lines = lines + 1
		assert( math.abs( draw.x1 - screenW / 2 ) <= lensRadius + 1
			and math.abs( draw.x2 - screenW / 2 ) <= lensRadius + 1
			and math.abs( draw.y1 - screenH / 2 ) <= lensRadius + 1
			and math.abs( draw.y2 - screenH / 2 ) <= lensRadius + 1,
			"reticle lines stay inside the lens" )
	elseif draw.kind == "circle" then
		ring = true
		assert( near( draw.x, screenW / 2 ) and near( draw.y, screenH / 2 ),
			"the lens ring is centred" )
		assert( near( draw.radius, lensRadius ), "the ring matches the lens edge" )
	end
end
assert( lines == 4, "the scope has a four-arm reticle" )
assert( ring, "the scope has a lens ring" )

print( "Combine sniper scope lens passed" )
