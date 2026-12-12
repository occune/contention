-- Bot weapon selection: respects OrderLoadout/HasWeapon after kit use,
-- switches to RPG against enemy vehicles, and falls back to pistol when dry.
local now = 10
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function CreateConVar()
	return { GetBool = function() return false end, GetFloat = function() return 0 end }
end
function SysTime() return 0 end
math.Rand = function( a, b ) return ( a + b ) / 2 end
math.NormalizeAngle = function( a ) return ( a + 180 ) % 360 - 180 end
math.AngleDifference = function( a, b ) return math.NormalizeAngle( a - b ) end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, vectorMeta ) end
function vectorMeta.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function vectorMeta.__sub( a, b ) return Vector( a.x - b.x, a.y - b.y, a.z - b.z ) end
function vectorMeta:LengthSqr() return self.x * self.x + self.y * self.y + self.z * self.z end
function vectorMeta:Length() return math.sqrt( self:LengthSqr() ) end
function vectorMeta:Distance( b ) return ( self - b ):Length() end
function vectorMeta:Angle() return { p = 0, y = 0, r = 0, pitch = 0, yaw = 0 } end

IN_SPEED = 1; IN_JUMP = 2; IN_ATTACK = 4; IN_RELOAD = 8; MASK_SHOT = 1; MASK_SOLID_BRUSHONLY = 2
bit = require( "bit" )
local allPlayers = {}
player = { GetAll = function() return allPlayers end }
util = { TraceLine = function() return { Hit = false } end }
hook = { Add = function() end }
concommand = { Add = function() end }
timer = { Simple = function() end }
ents = { FindByClass = function() return {} end }
navmesh = { IsLoaded = function() return false end }
GM = {}

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	GetConfig = function( _, d ) return d end,
	GetCapturePoints = function() return {} end,
	Vehicles = { Live = {} },
	OrderLoadout = function( _, _, chosen )
		if chosen == "contention_shotgun" then
			return { "contention_shotgun", "weapon_pistol", "contention_rpg" }
		end
		return { "contention_smg", "weapon_pistol", "contention_rpg" }
	end,
}

dofile( "gamemode/sv_bots.lua" )

local function makeWeapon( className, clip, ammoType, isGun )
	return {
		cls = className,
		clip = clip,
		ammoType = ammoType,
		ContentionGun = isGun,
		GetClass = function( self ) return self.cls end,
		Clip1 = function( self ) return self.clip end,
		GetPrimaryAmmoType = function( self ) return self.ammoType end,
	}
end

local shotgun = makeWeapon( "contention_shotgun", 6, 1, true )
local pistol = makeWeapon( "weapon_pistol", 18, 2, false )
local rpg = makeWeapon( "contention_rpg", 1, 3, true )

local bot = {
	team = CON.TEAM_COMBINE,
	pos = Vector( 0, 0, 0 ),
	conClass = "engineer",
	conPrim = "contention_shotgun",
	ammo = { [ 1 ] = 12, [ 2 ] = 36, [ 3 ] = 2 },
	weapons = {
		contention_shotgun = shotgun,
		weapon_pistol = pistol,
		contention_rpg = rpg,
	},
	active = shotgun,
	IsPlayer = function() return true end,
	Alive = function() return true end,
	Team = function( self ) return self.team end,
	GetPos = function( self ) return self.pos end,
	EyePos = function( self ) return self.pos end,
	GetNWInt = function( _, _, d ) return d end,
	GetNWBool = function() return false end,
	HasWeapon = function( self, c ) return self.weapons[ c ] ~= nil end,
	GetWeapon = function( self, c ) return self.weapons[ c ] end,
	GetActiveWeapon = function( self ) return self.active end,
	SelectWeapon = function( self, c ) self.active = self.weapons[ c ] end,
	GetAmmoCount = function( self, t ) return self.ammo[ t ] or 0 end,
}

local enemyVeh = {
	pos = Vector( 800, 0, 0 ),
	IsPlayer = function() return false end,
	GetNWInt = function( _, k, d ) return k == "con_owner" and CON.TEAM_RESISTANCE or d end,
	WorldSpaceCenter = function( self ) return self.pos end,
}
CON.Vehicles.Live[ enemyVeh ] = { hp = 500, max = 1000 }
allPlayers = { bot }

local state = { nextSpecial = 999, kitSwapAt = now - 0.1, fireKit = true }

-- Post-kit swap selects chosen shotgun (not unowned SMG), then switches to RPG
-- because an enemy vehicle is targeted.
CON.Bots.UpdateBehavior( bot, state )
assert( state.fireKit == nil and bot.active == rpg, "switches to RPG against enemy vehicle" )

-- Empty RPG falls back to carried primary shotgun (from conPrim), not SMG.
rpg.clip = 0
bot.ammo[ 3 ] = 0
CON.Bots.UpdateBehavior( bot, state )
assert( bot.active == shotgun, "empty RPG falls back to Engineer's chosen shotgun" )

-- Dry primary shotgun falls back to pistol.
shotgun.clip = 0
bot.ammo[ 1 ] = 0
CON.Bots.UpdateBehavior( bot, state )
assert( bot.active == pistol, "dry primary falls back to pistol" )

-- Friendly fire filters do not hide enemy support NPCs. Canister headcrabs
-- and deployed turrets publish con_owner, so bots pick them up as targets;
-- a feral canister crab becomes a target regardless of its original caller.
local function makeNPC( className, owner, pos )
	return {
		pos = pos,
		cls = className,
		owner = owner,
		IsPlayer = function() return false end,
		IsNPC = function() return true end,
		GetClass = function( self ) return self.cls end,
		GetPos = function( self ) return self.pos end,
		WorldSpaceCenter = function( self ) return self.pos end,
		GetNWInt = function( self, key, default )
			if key == "con_owner" then return self.owner end
			return default
		end,
	}
end
local headcrab = makeNPC( "npc_headcrab", CON.TEAM_RESISTANCE, Vector( 300, 0, 0 ) )
local turret = makeNPC( "npc_turret_floor", CON.TEAM_RESISTANCE, Vector( 600, 0, 0 ) )
CON.Vehicles.Live = {}
allPlayers = {}
ents.FindByClass = function( cls )
	if cls == "npc_*" then return { headcrab, turret } end
	return {}
end
assert( CON.Bots.FindTarget( bot ) == headcrab, "nearest enemy canister headcrab is a bot target" )
headcrab.owner = CON.TEAM_COMBINE
assert( CON.Bots.FindTarget( bot ) == turret, "enemy deployed turret is a bot target" )
CON.Swarm = { IsFeral = function( ent ) return ent == headcrab end }
assert( CON.Bots.FindTarget( bot ) == headcrab, "feral canister headcrab is hostile to its caller" )
CON.Swarm = nil

-- The RPG is reserved for armour: Engineers answer gunships with rockets,
-- but turrets and headcrabs keep the chosen primary.
local gunship = makeNPC( "npc_combinegunship", CON.TEAM_RESISTANCE, Vector( 500, 0, 0 ) )
ents.FindByClass = function() return { gunship } end
rpg.clip, bot.ammo[ 3 ] = 1, 2
shotgun.clip, bot.ammo[ 1 ] = 6, 12
bot.conClass, bot.conPrim, bot.active = "engineer", "contention_shotgun", pistol
CON.Bots.UpdateBehavior( bot, { nextSpecial = 999 } )
assert( bot.active == rpg, "Engineer switches to RPG against an enemy gunship" )
local enemyTurret = makeNPC( "npc_turret_floor", CON.TEAM_RESISTANCE, Vector( 700, 0, 0 ) )
ents.FindByClass = function() return { enemyTurret } end
bot.active = shotgun
CON.Bots.UpdateBehavior( bot, { nextSpecial = 999 } )
assert( bot.active == shotgun, "deployed turret keeps the primary instead of the RPG" )
ents.FindByClass = function() return {} end
CON.Vehicles.Live = {}

-- Resistance Sniper: the stock crossbow is an engine weapon, so it does not
-- carry the ContentionGun marker; the bot path still accepts it by class.
local crossbow = makeWeapon( "weapon_crossbow", 1, 4, false )
bot.weapons.weapon_crossbow = crossbow
bot.ammo[ 4 ] = 10
bot.conClass = "sniper"
bot.conPrim = nil
bot.active = pistol
allPlayers = {}
CON.OrderLoadout = function( classId )
	if classId == "sniper" then
		return { "weapon_crossbow", "weapon_pistol", "contention_beacon_kit", "weapon_frag" }
	end
	return { "contention_smg", "weapon_pistol", "contention_rpg" }
end
CON.Bots.UpdateBehavior( bot, { nextSpecial = 999 } )
assert( bot.active == crossbow, "stock crossbow primary is selected for Sniper bots" )

print( "Bot weapon choice, stock crossbow, RPG anti-vehicle switch and pistol fallback passed" )
