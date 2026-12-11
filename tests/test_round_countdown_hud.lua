-- The round-start countdown is drawn on a dark rectangle so the timer and
-- its instruction stay readable over bright map geometry.
local f = assert( io.open( "gamemode/cl_hud.lua" ) )
local src = f:read( "*a" ); f:close()
local a = assert( src:find( "local function drawCountdownBanner", 1, true ) )
local b = assert( src:find( "-- Local tactical map", a, true ) )

local calls = {}
local currentFont = nil
surface = {
	SetFont = function( font ) currentFont = font end,
	GetTextSize = function( text )
		return #text * 8, currentFont == "DermaLarge" and 28 or 16
	end,
	SetDrawColor = function() end,
	DrawRect = function( x, y, w, h )
		calls[ #calls + 1 ] = { kind = "rect", x = x, y = y, w = w, h = h }
	end,
	DrawOutlinedRect = function() end,
}
draw = {
	SimpleText = function( text, font, x, y )
		calls[ #calls + 1 ] = { kind = "text", text = text, font = font, x = x, y = y }
	end,
}
function Color( r, g, b, a ) return { r = r, g = g, b = b, a = a } end
TEXT_ALIGN_CENTER = 1

local drawBanner = assert( loadstring( src:sub( a, b - 1 ) .. "\nreturn drawCountdownBanner" ) )()
drawBanner( 1920, 1080, 10 )

local rect, title, subtitle
for _, call in ipairs( calls ) do
	if call.kind == "rect" and not rect then rect = call end
	if call.kind == "text" and call.font == "DermaLarge" then title = call end
	if call.kind == "text" and call.font == "DermaDefault" then subtitle = call end
end

assert( rect and title and subtitle, "countdown banner draws a box and both text lines" )
assert( calls[ 1 ].kind == "rect", "the rectangle is drawn behind the timer text" )
assert( math.abs( rect.x + rect.w / 2 - 960 ) < 0.01, "the countdown box is horizontally centered" )
assert( rect.y <= title.y and rect.y + rect.h >= subtitle.y + 16,
	"the countdown box covers both text lines" )
assert( title.text == "ROUND STARTS IN 10", "the countdown title keeps its wording" )
assert( subtitle.text == "Both sides are full - prepare to deploy",
	"the countdown instruction keeps its wording" )
assert( src:find( "drawCountdownBanner( w, h, remaining )", 1, true ),
	"the countdown banner is wired into the HUD" )

print( "Round-start countdown banner background passed" )
