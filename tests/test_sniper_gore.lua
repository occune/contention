-- A lethal Combine sniper headshot hides the ragdoll head and spawns blood
-- plus one matching detached head. Generic HL2 gibs must not appear. Damage
-- and scoring are untouched.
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

local effects, decals, headPieces, physicsEnts = {}, {}, {}, {}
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
	function phys:AddVelocity( value )
		self.velocity = ( self.velocity or Vector( 0, 0, 0 ) ) + value
	end
	function phys:AddAngleVelocity( value ) self.angular = value end
	function phys:EnableCollisions( value ) self.collisionsEnabled = value end
	function phys:EnableGravity( value ) self.gravityEnabled = value end
	return phys
end

local function makeBoneEntity()
	local ent = { boneScales = {} }
	function ent:SetModel( model ) self.model = model end
	function ent:SetPos( pos ) self.pos = pos end
	function ent:SetAngles( ang ) self.ang = ang end
	function ent:SetSkin( skin ) self.skin = skin end
	function ent:Spawn() self.spawned = true end
	function ent:Activate() self.activated = true end
	function ent:SetCollisionGroup( group ) self.collisionGroup = group end
	function ent:GetPos() return self.pos end
	function ent:GetAngles() return self.ang end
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
	function ent:GetPhysicsObjectCount() return 2 end
	function ent:TranslatePhysBoneToBone( index )
		if index == 0 then return 5 end
		return 0
	end
	function ent:GetPhysicsObjectNum( index )
		self.physics = self.physics or {}
		if not self.physics[ index ] then self.physics[ index ] = makePhysics() end
		return self.physics[ index ]
	end
	function ent:Remove() self.removed = true end
	return ent
end

local ragdoll = makeBoneEntity()
ragdoll:SetPos( Vector( 10, 20, 30 ) )
ragdoll:SetAngles( Angle( 0, 0, 0 ) )

ents = {
	Create = function( class )
		if class == "prop_ragdoll" then
			local head = makeBoneEntity()
			function head:GetBonePosition( index )
				if index == 5 then return Vector( 10, 20, 70 ) end
				return Vector( 10, 20, 30 )
			end
			headPieces[ #headPieces + 1 ] = head
			return head
		end
		if class == "prop_physics" then
			physicsEnts[ #physicsEnts + 1 ] = true
			return makeBoneEntity()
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
}
function victim:IsPlayer() return true end
function victim:LastHitGroup() return self.lastHitGroup end
function victim:GetPos() return Vector( 10, 20, 30 ) end
function victim:GetModel() return "models/player/combine_soldier.mdl" end
function victim:GetSkin() return 0 end
function victim:GetRagdollEntity() return self.ragdoll end

dofile( "gamemode/sv_gore.lua" )

local death = assert( hooks.PlayerDeath.contention_sniper_headshot_gore )
local scale = assert( hooks.ScalePlayerDamage.contention_sniper_hitgroup_track )

-- Chest kill: no gore even with the sniper.
scale( victim, HITGROUP_CHEST )
death( victim, sniper, attacker )
runTimers( 0 )
assert( ragdoll.boneScales[ 5 ] == nil and #headPieces == 0 and #physicsEnts == 0 and #effects == 0,
	"chest kill does not remove the head or spawn gore" )

-- Headshot from another weapon: no gore.
attacker.GetActiveWeapon = function() return other end
scale( victim, HITGROUP_HEAD )
death( victim, other, attacker )
runTimers( 0 )
assert( ragdoll.boneScales[ 5 ] == nil and #headPieces == 0 and #physicsEnts == 0 and #effects == 0,
	"non-sniper headshot does not spawn sniper gore" )

-- Lethal sniper headshot: head hidden, blood and one matching head piece.
attacker.GetActiveWeapon = function() return sniper end
scale( victim, HITGROUP_HEAD )
death( victim, sniper, attacker )
assert( victim.conSniperGoreApplied == nil, "gore waits for the death ragdoll" )
runTimers( 0 )
assert( victim.conSniperGoreApplied == true, "gore applies once the ragdoll exists" )
assert( ragdoll.boneScales[ 5 ] and ragdoll.boneScales[ 5 ].x == 0
	and ragdoll.boneScales[ 5 ].y == 0 and ragdoll.boneScales[ 5 ].z == 0,
	"death ragdoll head bone is scaled away" )
assert( #headPieces == 1 and headPieces[ 1 ].spawned, "a detached head piece is created" )
assert( headPieces[ 1 ]:GetPos().z == 54,
	"head piece is shifted so its visible head matches the death ragdoll head" )
local headBoneHidden = true
for index = 0, headPieces[ 1 ]:GetBoneCount() - 1 do
	if index ~= 5 and headPieces[ 1 ].boneScales[ index ] == nil then headBoneHidden = false end
end
assert( headBoneHidden, "head piece hides every bone except the head" )
assert( #physicsEnts == 0, "no unrelated HL2 gib models are spawned" )
local headPhys = headPieces[ 1 ]:GetPhysicsObjectNum( 0 )
local hiddenPhys = headPieces[ 1 ]:GetPhysicsObjectNum( 1 )
assert( headPhys.velocity and headPhys.collisionsEnabled == nil,
	"the visible head receives the throw velocity and keeps colliding" )
assert( hiddenPhys.collisionsEnabled == false and hiddenPhys.gravityEnabled == false,
	"invisible head-piece bones stop colliding and falling" )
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
assert( #headPieces == 1 and #physicsEnts == 0, "gore applies only once per victim" )

print( "Combine sniper lethal headshot gore, blood, matching head piece and single-application guard passed" )
