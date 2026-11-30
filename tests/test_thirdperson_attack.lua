-- Third-person shooting: SendWeaponAnim drives only the first-person
-- viewmodel, so every firearm attack must also broadcast the player's
-- hold-type firing gesture for clients to restart. Entity:SetAnimation is a
-- legacy leftover and does not drive these gestures in current GMod.
SERVER = true
CLIENT = false
CON = {}
function IsValid( e ) return type( e ) == 'table' and not e.invalid end
ACT_HL2MP_GESTURE_RANGE_ATTACK_SMG1 = 1831
ACT_HL2MP_GESTURE_RANGE_ATTACK_AR2 = 1832
ACT_HL2MP_GESTURE_RANGE_ATTACK_SHOTGUN = 1833
ACT_HL2MP_GESTURE_RANGE_ATTACK_RPG = 1835
ACT_HL2MP_GESTURE_RANGE_ATTACK_GRENADE = 1836
ACT_HL2MP_GESTURE_RANGE_ATTACK_CROSSBOW = 1838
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
-- model. Every Contention firearm has a matching range-attack gesture; the
-- grenade entry is for the gunship smoke throw. Unknown hold types fall back
-- to the SMG gesture.
local cases = {
	{ 'smg', ACT_HL2MP_GESTURE_RANGE_ATTACK_SMG1 },
	{ 'ar2', ACT_HL2MP_GESTURE_RANGE_ATTACK_AR2 },
	{ 'shotgun', ACT_HL2MP_GESTURE_RANGE_ATTACK_SHOTGUN },
	{ 'rpg', ACT_HL2MP_GESTURE_RANGE_ATTACK_RPG },
	{ 'crossbow', ACT_HL2MP_GESTURE_RANGE_ATTACK_CROSSBOW },
	{ 'grenade', ACT_HL2MP_GESTURE_RANGE_ATTACK_GRENADE },
	{ 'unknown', ACT_HL2MP_GESTURE_RANGE_ATTACK_SMG1 },
}
for _, case in ipairs( cases ) do
	local ply = owner( case[ 1 ] )
	assert( CON.AttackGestureActivity( ply ) == case[ 2 ],
		case[ 1 ] .. ' must map to its stock firing gesture' )
end

-- Primary path: broadcast the gesture to every client.
local ply = owner( 'smg' )
assert( CON.ShootAnim( ply ) == true, 'a valid owner must get the firing gesture' )
assert( sent.name == 'con_shoot_gesture', 'the firing gesture must use its own message' )
assert( sent.entity == ply, 'the message must identify the shooting player' )
assert( sent.act == ACT_HL2MP_GESTURE_RANGE_ATTACK_SMG1, 'the message must carry the activity' )
assert( sent.broadcast, 'every client must restart the gesture' )

-- Server authority: the client prediction copy must not double-drive it.
SERVER = false
sent = nil
assert( CON.ShootAnim( owner( 'smg' ) ) == false and sent == nil,
	'client-side PrimaryAttack must not broadcast the networked gesture' )
SERVER = true

assert( CON.ShootAnim( nil ) == false, 'no owner means no gesture' )
assert( CON.ShootAnim( { invalid = true } ) == false, 'invalid owners are skipped' )

-- The client receiver restarts the broadcast gesture on its copy of the
-- player, because gesture slots are not networked by the engine.
local receivers = {}
net.Receive = function( name, callback ) receivers[ name ] = callback end
dofile( 'gamemode/cl_weapon_gestures.lua' )
assert( receivers.con_shoot_gesture, 'cl_weapon_gestures must listen for firing' )

local remote = { AnimRestartGesture = function( self, slot, act, autokill )
	self.gesture = { slot = slot, act = act, autokill = autokill }
end }
net.ReadEntity = function() return remote end
net.ReadUInt = function() return ACT_HL2MP_GESTURE_RANGE_ATTACK_AR2 end
receivers.con_shoot_gesture()
assert( remote.gesture.slot == GESTURE_SLOT_ATTACK_AND_RELOAD,
	'the gesture must use the attack/reload slot' )
assert( remote.gesture.act == ACT_HL2MP_GESTURE_RANGE_ATTACK_AR2,
	'the client must receive the exact activity' )
assert( remote.gesture.autokill == true, 'the firing gesture must auto-stop' )

net.ReadEntity = function() return nil end
receivers.con_shoot_gesture() -- a missing player must not error

local function read( path )
	local f = assert( io.open( path ) )
	local s = f:read( '*a' )
	f:close()
	return s
end

local function functionBody( path, startMarker, endMarker )
	local s = read( path )
	local a = assert( s:find( startMarker, 1, true ), path .. ' is missing ' .. startMarker )
	local b = assert( s:find( endMarker, a, true ), path .. ' is missing ' .. endMarker )
	return s:sub( a, b - 1 )
end

-- The shared gun path covers the SMG, AR2 and sniper; the shotgun delegates
-- its shot to the base before adding the pump.
local base = functionBody( 'gamemode/weapons/contention_base.lua',
	'function SWEP:PrimaryAttack()', 'function SWEP:SecondaryAttack()' )
assert( base:find( 'CON.ShootAnim( ply )', 1, true ),
	'the shared firearm attack must fire the third-person gesture' )

local shotgun = functionBody( 'gamemode/weapons/contention_shotgun.lua',
	'function SWEP:PrimaryAttack()', '-- Mid-reload interrupt' )
assert( shotgun:find( 'self.BaseClass.PrimaryAttack( self )', 1, true ),
	'the shotgun must keep using the shared firearm attack' )

-- The RPG owns its firing path, so it owns the gesture call too.
local rpg = functionBody( 'gamemode/weapons/contention_rpg.lua',
	'function SWEP:PrimaryAttack()', 'function SWEP:Reload()' )
assert( rpg:find( 'CON.ShootAnim( ply )', 1, true ),
	'the RPG firing path must fire the third-person gesture' )

-- The slot-1 crossbow also owns its bolt-firing path.
local crossbow = functionBody( 'gamemode/weapons/contention_crossbow.lua',
	'function SWEP:PrimaryAttack()', '-- The stock crossbow reloads itself' )
assert( crossbow:find( 'CON.ShootAnim( ply )', 1, true ),
	'the crossbow firing path must fire the third-person gesture' )
assert( crossbow:find( 'ents.Create( "crossbow_bolt" )', 1, true ),
	'the crossbow must fire the stock bolt entity' )

-- These guns inherit PrimaryAttack; they must not grow a silent override.
for _, path in ipairs( {
	'gamemode/weapons/contention_smg.lua',
	'gamemode/weapons/contention_ar2.lua',
	'gamemode/weapons/contention_sniper.lua',
} ) do
	assert( not read( path ):find( 'function SWEP:PrimaryAttack', 1, true ),
		path .. ' must keep inheriting the shared attack gesture' )
end

-- The smoke throw already tried to animate in third person; route it through
-- the working gesture path instead of the legacy SetAnimation call.
local smoke = read( 'gamemode/weapons/contention_gunship_smoke.lua' )
assert( smoke:find( 'CON.ShootAnim( ply )', 1, true ),
	'the gunship smoke throw must use the third-person gesture' )
assert( not smoke:find( 'SetAnimation', 1, true ),
	'the gunship smoke throw must not use the legacy SetAnimation path' )

print( 'Third-person shooting gesture coverage passed' )
