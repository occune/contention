-- Player armor is retired: classes, spawn, pickups and the HUD must stay off it.
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
table.HasValue = function( t, v ) for _, x in ipairs( t ) do if x == v then return true end end return false end
dofile( "gamemode/sh_classes.lua" )

for classId, class in pairs( CON.Classes ) do
	assert( class.armor == nil, classId .. " still defines player armor" )
end

local function read( path )
	local f = assert( io.open( path, "r" ) )
	local text = f:read( "*a" )
	f:close()
	return text
end

local server = read( "gamemode/sv_gamemode.lua" )
assert( server:find( "ply:SetArmor( 0 )", 1, true ), "spawn clears stale player armor" )
assert( server:find( "PlayerCanPickupItem", 1, true ) and server:find( "item_battery", 1, true ),
	"map batteries cannot restore retired armor" )
assert( not server:find( "class.armor", 1, true ), "spawn does not read a class armor stat" )

local hud = read( "gamemode/cl_hud.lua" )
assert( not hud:find( "Armor()", 1, true ), "HUD does not read player armor" )
assert( not hud:find( "health/armor", 1, true ), "HUD does not draw an armor bar" )

print( "Player armor is retired across classes, spawn, pickups and the HUD" )
