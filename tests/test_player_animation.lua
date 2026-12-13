-- Contention does not derive from the base gamemode, so it does not inherit
-- base's GM:TranslateActivity. Without the hook the engine plays the unarmed
-- HL2MP pose for every player, and a third-person weapon model follows the
-- swinging fist instead of the weapon hold pose.
CLIENT = false
SERVER = false
function AddCSLuaFile() end

ACT_MP_STAND_IDLE = 1
ACT_MP_WALK = 2
ACT_MP_RUN = 3
ACT_MP_CROUCH_IDLE = 4
ACT_MP_CROUCHWALK = 5
ACT_MP_ATTACK_STAND_PRIMARYFIRE = 6
ACT_MP_ATTACK_CROUCH_PRIMARYFIRE = 7
ACT_MP_RELOAD_STAND = 8
ACT_MP_RELOAD_CROUCH = 9
ACT_MP_JUMP = 10
ACT_MP_SWIM = 11
ACT_LAND = 12

ACT_HL2MP_IDLE = 100
ACT_HL2MP_JUMP_SLAM = 200

GM = {}
dofile( "gamemode/sh_player_anim.lua" )

assert( type( GM.TranslateActivity ) == "function",
	"the standalone gamemode must provide GM:TranslateActivity" )

-- A weapon hold pose wins: this is the translation that puts the Combine
-- sniper into the ar2 idle/run set instead of the unarmed set.
local holdActivity = 500
local armed = {
	TranslateWeaponActivity = function( self, act )
		assert( act == ACT_MP_RUN, "the hook must pass the requested activity through" )
		return holdActivity
	end,
}
assert( GM:TranslateActivity( armed, ACT_MP_RUN ) == holdActivity,
	"the active weapon's hold-type translation must be used" )

-- A weapon that cannot translate returns the same activity; fall back to the
-- unarmed HL2MP set exactly like the base gamemode does.
local unarmed = {
	TranslateWeaponActivity = function( self, act ) return act end,
}
local fallback = {
	{ ACT_MP_STAND_IDLE, ACT_HL2MP_IDLE },
	{ ACT_MP_WALK, ACT_HL2MP_IDLE + 1 },
	{ ACT_MP_RUN, ACT_HL2MP_IDLE + 2 },
	{ ACT_MP_CROUCH_IDLE, ACT_HL2MP_IDLE + 3 },
	{ ACT_MP_CROUCHWALK, ACT_HL2MP_IDLE + 4 },
	{ ACT_MP_ATTACK_STAND_PRIMARYFIRE, ACT_HL2MP_IDLE + 5 },
	{ ACT_MP_ATTACK_CROUCH_PRIMARYFIRE, ACT_HL2MP_IDLE + 5 },
	{ ACT_MP_RELOAD_STAND, ACT_HL2MP_IDLE + 6 },
	{ ACT_MP_RELOAD_CROUCH, ACT_HL2MP_IDLE + 6 },
	{ ACT_MP_JUMP, ACT_HL2MP_JUMP_SLAM },
	{ ACT_MP_SWIM, ACT_HL2MP_IDLE + 9 },
	{ ACT_LAND, ACT_LAND },
}
for _, case in ipairs( fallback ) do
	assert( GM:TranslateActivity( unarmed, case[ 1 ] ) == case[ 2 ],
		"empty hands must map activity " .. case[ 1 ] .. " to the HL2MP set" )
end

-- An engine call returning nil must not erase the activity.
local broken = { TranslateWeaponActivity = function() return nil end }
assert( GM:TranslateActivity( broken, ACT_MP_STAND_IDLE ) == ACT_HL2MP_IDLE,
	"a missing weapon translation must still fall back" )

-- Unknown activities pass through untouched instead of becoming nil.
assert( GM:TranslateActivity( unarmed, 9999 ) == 9999,
	"unknown activities must pass through" )

local function read( path )
	local f = assert( io.open( path ) )
	local text = f:read( "*a" )
	f:close()
	return text
end
local server = read( "gamemode/init.lua" )
local client = read( "gamemode/cl_init.lua" )
assert( server:find( 'AddCSLuaFile( "sh_player_anim.lua" )', 1, true ),
	"the animation hook must be shipped to clients" )
assert( server:find( 'include( "sh_player_anim.lua" )', 1, true ),
	"the server needs the animation hook for its hitbox pose" )
assert( client:find( 'include( "sh_player_anim.lua" )', 1, true ),
	"clients need the animation hook to render the hold pose" )

print( "Player hold-type animation contracts passed" )
