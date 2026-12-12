-- A lethal Combine sniper headshot flags the victim for clientside head
-- hiding, spawns blood and two non-skull body chunks. No extra ragdoll is
-- created for the head. Damage and scoring are untouched.
SERVER = true
CLIENT = false
function CurTime() return 20 end
function IsValid( e ) return type( e ) == "table" and not e.invalid and not e.removed end
math.Rand = function( a, b ) return ( a + b ) / 2 end
math.random = function( a, b )
	if b then return a end
	return 1
end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function vectorMeta.__sub( a, b ) return Vector( a.x - b.x, a.y - b.y, a.z - b.z ) end
function vectorMeta.__mul( a, b ) return Vector( a.x * b, a.y * b, a.z * b ) end
function vectorMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function vectorMeta:Length() return math.sqrt( self:LengthSqr() ) end
function vectorMeta:GetNormalized()
	local length = self:Length()
	if length < 0.0001 then return Vector( 0, 0, 0 ) end
	return Vector( self.x / length, self.y / length, self.z / length )
end
function Angle( p, y, r )
	return { pitch = p or 0, yaw = y or 0, roll = r or 0, p = p or 0, y = y or 0, r = r or 0 }
end

HITGROUP_HEAD = 1
HITGROUP_CHEST = 2
MASK_SOLID = 1
COLLISION_GROUP_DEBRIS = 2
CON = {}

local hooks = {}
hook = {
	Add = function( event, name, fn )
		hooks[ event ] = hooks[ event ] or {}
		hooks[ event ][ name ] = fn
	end,
}
local timers = {}
timer = {
	Simple = function( delay, fn )
		timers[ #timers + 1 ] = { delay = delay, fn = fn }
	end,
}
local function runTimers( delay )
	local pending = timers
	timers = {}
	for _, entry in ipairs( pending ) do
		if entry.delay == delay then
			entry.fn()
		else
			timers[ #timers + 1 ] = entry
		end
	end
end

local effects, decals, gibModels = {}, {}, {}
local ragdollCreates = 0
function EffectData()
	local data = {}
	function data:SetOrigin( value ) self.origin = value end
	function data:SetNormal( value ) self.normal = value end
	function data:SetScale( value ) self.scale = value end
	function data:SetMagnitude( value ) self.magnitude = value end
	function data:SetColor( value ) self.color = value end
	function data:SetFlags( value ) self.flags = value end
	return data
end
util = {
	Effect = function( name ) effects[ #effects + 1 ] = name end,
	TraceLine = function()
		return { Hit = true, HitPos = Vector( 10, 20, 90 ), HitNormal = Vector( 0, 0, 1 ) }
	end,
	Decal = function( name ) decals[ #decals + 1 ] = name end,
}

local function makePhysics()
	local phys = {}
	function phys:Wake() self.awake = true end
	function phys:SetVelocity( value ) self.velocity = value end
	function phys:AddAngleVelocity( value ) self.angular = value end
	return phys
end

local function makeBoneEntity()
	local ent = { boneScales = {} }
	function ent:SetModel( model ) self.model = model end
	function ent:SetPos( pos ) self.pos = pos end
	function ent:SetAngles( ang ) self.ang = ang end
	function ent:Spawn() self.spawned = true end
	function ent:Activate() self.activated = true end
	function ent:SetCollisionGroup( group ) self.collisionGroup = group end
	function ent:GetPos() return self.pos end
	function ent:LookupBone( name )
		if name == "ValveBiped.Bip01_Head1" then return 5 end
		return nil
	end
	function ent:GetBoneCount() return 10 end
	function ent:GetBoneName( index )
		if index == 5 then return "ValveBiped.Bip01_Head1" end
		return "bone" .. index
	end
	function ent:GetBonePosition( index )
		if index == 5 then return Vector( 10, 20, 94 ) end
		return Vector( 10, 20, 30 )
	end
	function ent:ManipulateBoneScale( index, scale ) self.boneScales[ index ] = scale end
	function ent:Remove() self.removed = true end
	return ent
end

local ragdoll = makeBoneEntity()
ragdoll:SetPos( Vector( 10, 20, 30 ) )
ragdoll:SetAngles( Angle( 0, 0, 0 ) )

ents = {
	Create = function( class )
		if class == "prop_ragdoll" then
			ragdollCreates = ragdollCreates + 1
			return nil
		end
		if class == "prop_physics" then
			local gib = makeBoneEntity()
			function gib:GetPhysicsObject()
				self.physicsObject = self.physicsObject or makePhysics()
				return self.physicsObject
			end
			gibModels[ #gibModels + 1 ] = gib
			return gib
		end
		return nil
	end,
}

local sniper = { GetClass = function() return "contention_sniper" end }
local other = { GetClass = function() return "weapon_pistol" end }
local attacker = {
	GetShootPos = function() return Vector( 10, 20, 200 ) end,
	GetActiveWeapon = function() return sniper end,
}
function attacker:IsPlayer() return true end

local victim = {
	lastHitGroup = HITGROUP_CHEST,
	ragdoll = ragdoll,
	nw2 = {},
}
function victim:IsPlayer() return true end
function victim:LastHitGroup() return self.lastHitGroup end
function victim:GetPos() return Vector( 10, 20, 30 ) end
function victim:GetRagdollEntity() return self.ragdoll end
function victim:SetNW2Bool( name, value ) self.nw2[ name ] = value end
function victim:GetNW2Bool( name ) return self.nw2[ name ] == true end

dofile( "gamemode/sv_gore.lua" )

local death = assert( hooks.PlayerDeath.contention_sniper_headshot_gore )
local scale = assert( hooks.ScalePlayerDamage.contention_sniper_hitgroup_track )

-- Chest kill: no gore even with the sniper.
scale( victim, HITGROUP_CHEST )
death( victim, sniper, attacker )
runTimers( 0 )
assert( ragdoll.boneScales[ 5 ] == nil and #gibModels == 0 and #effects == 0,
	"chest kill does not remove the head or spawn gore" )

-- Headshot from another weapon: no gore.
attacker.GetActiveWeapon = function() return other end
scale( victim, HITGROUP_HEAD )
death( victim, other, attacker )
runTimers( 0 )
assert( ragdoll.boneScales[ 5 ] == nil and #gibModels == 0 and #effects == 0,
	"non-sniper headshot does not spawn sniper gore" )

-- Lethal sniper headshot: flag the victim for clientside head hiding, plus
-- blood and two body chunks. The server never touches the proxy ragdoll.
attacker.GetActiveWeapon = function() return sniper end
scale( victim, HITGROUP_HEAD )
death( victim, sniper, attacker )
assert( victim.conSniperGoreApplied == nil, "gore waits for the death ragdoll" )
assert( victim:GetNW2Bool( "con_sniper_headless" ) == false,
	"the headless flag waits until gore is applied" )
runTimers( 0 )
assert( victim.conSniperGoreApplied == true, "gore applies once the ragdoll exists" )
assert( victim:GetNW2Bool( "con_sniper_headless" ) == true,
	"the server flags the victim for clientside head hiding" )
assert( next( ragdoll.boneScales ) == nil,
	"the server never manipulates the hl2mp_ragdoll proxy" )
assert( ragdollCreates == 0, "no extra ragdoll is spawned for the head" )
assert( #gibModels == 2, "two body chunks are spawned" )
for _, gib in ipairs( gibModels ) do
	assert( gib.spawned and gib.activated and gib.physicsObject and gib.physicsObject.velocity,
		"body chunks receive physics velocity" )
	assert( gib.physicsObject.angular, "body chunks receive angular velocity" )
	assert( not string.find( gib.model, "hgibs.mdl", 1, true ),
		"the generic skull gib model is never spawned" )
end
local sawImpact, sawSpray = false, false
for _, name in ipairs( effects ) do
	if name == "BloodImpact" then sawImpact = true end
	if name == "bloodspray" then sawSpray = true end
end
assert( sawImpact and sawSpray, "headshot emits blood impact and spray effects" )
assert( decals[ 1 ] == "Blood", "headshot leaves a blood decal on the surface behind it" )

-- A repeated death event cannot duplicate the gore.
death( victim, sniper, attacker )
runTimers( 0 )
assert( #gibModels == 2 and ragdollCreates == 0, "gore applies only once per victim" )

-- Respawning clears the flag and guard so the next death is processed.
victim.conSniperGoreApplied = true
victim.conSniperGoreAttempts = 2
local spawn = assert( hooks.PlayerSpawn.contention_sniper_headless_reset )
spawn( victim )
assert( victim.conSniperGoreApplied == nil and victim.conSniperGoreAttempts == nil,
	"respawning clears the one-shot gore guard" )
assert( victim:GetNW2Bool( "con_sniper_headless" ) == false,
	"respawning clears the headless flag" )

print( "Combine sniper lethal headshot gore, blood, clientside head flag, non-skull body chunks and single-application guard passed" )
