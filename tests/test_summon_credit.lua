-- Indirect kills from turrets, gunships, and antlions credit the owner
-- for kills, score, kill feed, hitmarkers, and kill cam (while feral crabs do not).
local hooks = {}
local sent = {}
local current
hook = { Add = function( event, _, fn ) hooks[ event ] = fn end }
util = { AddNetworkString = function() end }
weapons = { GetStored = function() end }
bit = require( "bit" )
D_HT = 1
DMG_FALL = 32
NULL = {}
function CurTime() return 10 end
function IsValid( e ) return type( e ) == "table" and not e.invalid end

local world = {}
game = { GetWorld = function() return world end }
net = {
	Start = function( name ) current = { name = name, fields = {} } end,
	WriteString = function( v ) current.fields[ #current.fields + 1 ] = v end,
	WriteUInt = function( v ) current.fields[ #current.fields + 1 ] = v end,
	WriteBool = function( v ) current.fields[ #current.fields + 1 ] = v end,
	Send = function( ply ) current.recipient = ply; sent[ #sent + 1 ] = current end,
	Broadcast = function() sent[ #sent + 1 ] = current end,
}

local awards = {}
CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Round = { state = 1 },
	Tickets = { [ 1 ] = 250, [ 2 ] = 250 },
	ScoreRewards = { kill = 100 },
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	AddTickets = function( t, d ) CON.Tickets[ t ] = CON.Tickets[ t ] + d end,
	EndRound = function() end,
	RestartRound = function() end,
	AwardScore = function( ply, kind, amount )
		awards[ #awards + 1 ] = { ply = ply, kind = kind, amount = amount }
	end,
}

dofile( "gamemode/sv_combat_feedback.lua" )

-- Load GM:PlayerDeath from sv_gamemode.lua.
local f = assert( io.open( "gamemode/sv_gamemode.lua", "r" ) )
local src = f:read( "*a" )
f:close()
local a = assert( src:find( "function GM:PlayerDeath(", 1, true ) )
local b = assert( src:find( "function GM:PlayerDeathThink(", a, true ) )
GM = {}
CFG = { TicketsPerDeath = 1 }
assert( loadstring( src:sub( a, b - 1 ) ) )()

local function makePlayer( teamId, nick )
	return {
		team = teamId,
		nick = nick,
		nwInt = {},
		nwEnt = {},
		IsPlayer = function() return true end,
		IsNPC = function() return false end,
		IsWeapon = function() return false end,
		IsBot = function() return false end,
		InVehicle = function() return false end,
		Team = function( self ) return self.team end,
		Nick = function( self ) return self.nick end,
		Health = function() return 100 end,
		GetClass = function() return "player" end,
		GetActiveWeapon = function() return nil end,
		GetNWInt = function( self, k, d ) return self.nwInt[ k ] or d end,
		SetNWInt = function( self, k, v ) self.nwInt[ k ] = v end,
		SetNWFloat = function() end,
		SetNWEntity = function( self, k, v ) self.nwEnt[ k ] = v end,
	}
end

local combine = makePlayer( CON.TEAM_COMBINE, "TurretOwner" )
local rebel = makePlayer( CON.TEAM_RESISTANCE, "Rebel" )

local turret = {
	conContention = combine,
	IsPlayer = function() return false end,
	IsNPC = function() return true end,
	IsWeapon = function() return false end,
	GetClass = function() return "npc_turret_floor" end,
	GetNWInt = function( _, k, d ) return k == "con_owner" and CON.TEAM_COMBINE or d end,
}

-- Turret kill credits owner in both GM:PlayerDeath and sv_combat_feedback.
GM:PlayerDeath( rebel, turret, turret )
assert( combine:GetNWInt( "con_kills", 0 ) == 1, "turret kill increments owner kills" )
assert( #awards == 1 and awards[ 1 ].ply == combine and awards[ 1 ].amount == 100, "turret kill awards score" )

hooks.PlayerDeath( rebel, turret, turret )
assert( sent[ 1 ].name == "con_combat_death" and sent[ 1 ].fields[ 1 ] == "TurretOwner" and sent[ 1 ].fields[ 3 ] == "Turret" )
assert( sent[ 2 ].name == "con_combat_hit" and sent[ 2 ].recipient == combine and sent[ 2 ].fields[ 1 ] == true )
assert( rebel.nwEnt.con_killer == combine )

-- Gunship kill via con_caller credits caller.
local gunship = {
	IsPlayer = function() return false end,
	IsNPC = function() return true end,
	IsWeapon = function() return false end,
	GetClass = function() return "npc_combinegunship" end,
	GetNWInt = function( _, k, d ) return k == "con_owner" and CON.TEAM_COMBINE or d end,
	GetNWEntity = function( _, k ) return k == "con_caller" and combine or nil end,
}
GM:PlayerDeath( rebel, gunship, gunship )
assert( combine:GetNWInt( "con_kills", 0 ) == 2, "gunship kill increments caller kills" )

-- Feral headcrab (con_owner == 0) must NOT credit caller.
local feralCrab = {
	IsPlayer = function() return false end,
	IsNPC = function() return true end,
	IsWeapon = function() return false end,
	GetClass = function() return "npc_headcrab" end,
	GetNWInt = function( _, k, d ) return k == "con_owner" and 0 or d end,
	GetNWEntity = function( _, k ) return k == "con_caller" and combine or nil end,
}
sent = {}
GM:PlayerDeath( rebel, feralCrab, feralCrab )
assert( combine:GetNWInt( "con_kills", 0 ) == 2, "feral crab kill does not credit former caller" )
hooks.PlayerDeath( rebel, feralCrab, feralCrab )
assert( sent[ 1 ].fields[ 1 ] == "Headcrab" and rebel.nwEnt.con_killer == NULL )

print( "Summon and projectile kill credit passed" )
