-- The round-start countdown is drawn on a dark rectangle so the timer and
-- its instruction stay readable over bright map geometry. The subtitle only
-- claims both sides are full when the population actually meets the minimum:
-- an admin restart can run the countdown below it.
local f = assert( io.open( "gamemode/cl_hud.lua" ) )
local src = f:read( "*a" ); f:close()
local a = assert( src:find( "local function drawCenterBanner", 1, true ) )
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

local function runBanner( full )
	calls = {}
	drawBanner( 1920, 1080, 10, full )
	local rect, title, subtitle
	for _, call in ipairs( calls ) do
		if call.kind == "rect" and not rect then rect = call end
		if call.kind == "text" and call.font == "DermaLarge" then title = call end
		if call.kind == "text" and call.font == "DermaDefault" then subtitle = call end
	end
	return rect, title, subtitle
end

local rect, title, subtitle = runBanner( true )
assert( rect and title and subtitle, "countdown banner draws a box and both text lines" )
assert( calls[ 1 ].kind == "rect", "the rectangle is drawn behind the timer text" )
assert( math.abs( rect.x + rect.w / 2 - 960 ) < 0.01, "the countdown box is horizontally centered" )
assert( rect.y <= title.y and rect.y + rect.h >= subtitle.y + 16,
	"the countdown box covers both text lines" )
assert( title.text == "ROUND STARTS IN 10", "the countdown title keeps its wording" )
assert( subtitle.text == "Both sides are full - prepare to deploy",
	"a full population keeps the both-sides-full instruction" )

local _, _, forcedSubtitle = runBanner( false )
assert( forcedSubtitle and forcedSubtitle.text == "Prepare to deploy",
	"a forced countdown below the minimum drops the both-sides-full claim" )

assert( src:find( "drawCountdownBanner( w, h, remaining, n1 >= need and n2 >= need )", 1, true ),
	"the countdown banner is wired into the HUD with the population state" )

-- The waiting-for-players and round-result (victory) banners use the same
-- boxed background as the countdown.
assert( src:find( 'drawCenterBanner( w, h, "WAITING FOR PLAYERS"', 1, true ),
	"the waiting-for-players banner shares the boxed background" )
assert( src:find( 'drawCenterBanner( w, h, winner == 0 and "ROUND OVER"', 1, true ),
	"the round-result banner shares the boxed background" )
assert( not src:find( 'draw.SimpleText( "WAITING FOR PLAYERS"', 1, true ),
	"no unboxed waiting-for-players text remains" )

print( "Round-start countdown banner background passed" )
