-- Third-person reloads: SendWeaponAnim drives only the first-person
-- viewmodel, so every scripted reload path must also fire the player's
-- reload gesture or the owner model stays in its idle pose. Gesture slots
-- are client-local, so the server broadcasts the activity for each client to
-- restart.
SERVER = true
CLIENT = false
CON = {}
function IsValid( e ) return type( e ) == 'table' and not e.invalid end
ACT_HL2MP_GESTURE_RELOAD_SMG1 = 1803
ACT_HL2MP_GESTURE_RELOAD_AR2 = 1813
ACT_HL2MP_GESTURE_RELOAD_SHOTGUN = 1823
ACT_HL2MP_GESTURE_RELOAD_CROSSBOW = 1873
GESTURE_SLOT_ATTACK_AND_RELOAD = 1
local sent
net = {
	Start = function( name ) sent = { name = name } end,
	WriteEntity = function( entity ) sent.entity = entity end,
	WriteUInt = function( act ) sent.act = act end,
	Broadcast = function() sent.broadcast = true end,
}
dofile( 'gamemode/sh_util.lua' )

local function owner( hold )
	local weapon = { GetHoldType = function() return hold end }
	return { GetActiveWeapon = function() return weapon end }
end

-- The server sends the hold-type activity for the stock player animation
-- model. RPG has no reload sequence in m_anm/f_anm, so it uses the AR2 rifle
-- gesture; unknown hold types fall back to the SMG gesture.
local cases = {
	{ 'smg', ACT_HL2MP_GESTURE_RELOAD_SMG1 },
	{ 'ar2', ACT_HL2MP_GESTURE_RELOAD_AR2 },
	{ 'shotgun', ACT_HL2MP_GESTURE_RELOAD_SHOTGUN },
	{ 'rpg', ACT_HL2MP_GESTURE_RELOAD_AR2 },
	{ 'crossbow', ACT_HL2MP_GESTURE_RELOAD_CROSSBOW },
	{ 'unknown', ACT_HL2MP_GESTURE_RELOAD_SMG1 },
}
for _, case in ipairs( cases ) do
	local ply = owner( case[ 1 ] )
	assert( CON.ReloadGestureActivity( ply ) == case[ 2 ],
		case[ 1 ] .. ' must map to its stock reload gesture' )
end

-- Primary path: broadcast the gesture to every client.
local ply = owner( 'smg' )
assert( CON.ReloadAnim( ply ) == true, 'a valid owner must get the reload gesture' )
assert( sent.name == 'con_reload_gesture', 'the reload gesture must use its own message' )
assert( sent.entity == ply, 'the message must identify the reloading player' )
assert( sent.act == ACT_HL2MP_GESTURE_RELOAD_SMG1, 'the message must carry the activity' )
assert( sent.broadcast, 'every client must restart the gesture' )

-- Server authority: the client prediction copy must not double-drive it.
SERVER = false
sent = nil
assert( CON.ReloadAnim( owner( 'smg' ) ) == false and sent == nil,
	'client-side Reload must not broadcast the networked gesture' )
SERVER = true

assert( CON.ReloadAnim( nil ) == false, 'no owner means no gesture' )
assert( CON.ReloadAnim( { invalid = true } ) == false, 'invalid owners are skipped' )

-- The client receiver restarts the broadcast gesture on its copy of the
-- player, because gesture slots are not networked by the engine.
local receivers = {}
net.Receive = function( name, callback ) receivers[ name ] = callback end
dofile( 'gamemode/cl_weapon_gestures.lua' )
assert( receivers.con_reload_gesture and receivers.con_shoot_gesture,
	'cl_weapon_gestures.lua must listen for both gesture messages' )

local remote = { AnimRestartGesture = function( self, slot, act, autokill )
	self.gesture = { slot = slot, act = act, autokill = autokill }
end }
net.ReadEntity = function() return remote end
net.ReadUInt = function() return ACT_HL2MP_GESTURE_RELOAD_AR2 end
receivers.con_reload_gesture()
assert( remote.gesture.slot == GESTURE_SLOT_ATTACK_AND_RELOAD,
	'the gesture must use the attack/reload slot' )
assert( remote.gesture.act == ACT_HL2MP_GESTURE_RELOAD_AR2,
	'the client must receive the exact activity' )
assert( remote.gesture.autokill == true, 'the reload gesture must auto-stop' )

net.ReadEntity = function() return nil end
receivers.con_reload_gesture() -- a missing player must not error

-- Every path that starts a reload owns a gesture call. The sniper reloads
-- through the base, the shotgun and RPG override it.
local function read( path )
	local f = assert( io.open( path ) )
	local s = f:read( '*a' )
	f:close()
	return s
end

local function functionBody( path, startMarker, endMarker )
	local s = read( path )
	local a = assert( s:find( startMarker, 1, true ), path .. ' is missing ' .. startMarker )
	local b = endMarker and assert( s:find( endMarker, a, true ), path .. ' is missing ' .. endMarker ) or #s + 1
	return s:sub( a, b - 1 )
end

local paths = {
	{ 'gamemode/weapons/contention_base.lua', 'function SWEP:Reload()', 'function SWEP:FinishReload()' },
	{ 'gamemode/weapons/contention_shotgun.lua', 'function SWEP:Reload()', nil },
	{ 'gamemode/weapons/contention_rpg.lua', 'function SWEP:Reload()', 'function SWEP:SecondaryAttack()' },
}
for _, entry in ipairs( paths ) do
	local body = functionBody( entry[ 1 ], entry[ 2 ], entry[ 3 ] )
	assert( body:find( 'CON.ReloadAnim( ply )', 1, true ),
		entry[ 1 ] .. ' reload must fire the third-person gesture' )
end

-- The sniper's custom reload delegates to the base path after clearing zoom.
local sniper = functionBody( 'gamemode/weapons/contention_sniper.lua',
	'function SWEP:Reload()', 'function SWEP:SecondaryAttack()' )
assert( sniper:find( 'BaseClass.Reload( self )', 1, true ),
	'the sniper must keep using the shared reload (and its gesture)' )

print( 'Third-person reload gesture coverage passed' )
