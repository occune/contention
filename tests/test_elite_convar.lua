-- Elite classes are controlled by the con_elite_classes convar (default 0).
local cvars = {}
function CreateConVar( name, default )
	local val = tostring( default )
	local cv = {
		GetBool = function() return val == "1" or val == "true" end,
		SetBool = function( _, b ) val = b and "1" or "0" end,
	}
	cvars[ name ] = cv
	return cv
end
FCVAR_ARCHIVE = 1
FCVAR_REPLICATED = 2
bit = require( "bit" )

CON = { TEAM_NONE = 0, TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
function CON.IsCombatTeam( t ) return t == 1 or t == 2 end
CON.Round = { state = 1 }
CON.Chat = function( recipient, msg )
	recipient.messages[ #recipient.messages + 1 ] = msg
end
function IsValid( e ) return type( e ) == "table" and not e.invalid end

util = { AddNetworkString = function() end }
hook = { Add = function() end }
local receiver
net = {
	Receive = function( _, fn ) receiver = fn end,
	ReadString = function() return net.nextString end,
}

dofile( "gamemode/sh_classes.lua" )
dofile( "gamemode/sv_battle_points.lua" )

assert( cvars.con_elite_classes ~= nil, "con_elite_classes convar is created" )
assert( CON.AreEliteClassesEnabled() == false, "elite classes default to disabled" )

local ply = {
	team = CON.TEAM_COMBINE,
	messages = {},
	nwInt = { con_battle_points = 10 },
	nwStr = {},
	conClass = "assault",
	conEliteActive = "elite_soldier",
	IsPlayer = function() return true end,
	IsBot = function() return false end,
	Team = function( self ) return self.team end,
	GetNWInt = function( self, k, d ) return self.nwInt[ k ] or d end,
	SetNWInt = function( self, k, v ) self.nwInt[ k ] = v end,
	GetNWString = function( self, k, d ) return self.nwStr[ k ] or d end,
	SetNWString = function( self, k, v ) self.nwStr[ k ] = v end,
}

-- Disabled: GetEffectiveClassId returns standard class, con_elite refuses,
-- TakeEliteForSpawn clears selection without deducting Battle Points.
assert( CON.GetEffectiveClassId( ply ) == "assault", "disabled convar ignores active elite" )
net.nextString = "elite_soldier"
receiver( 1, ply )
assert( ply.conElite == nil and ply.messages[ #ply.messages ]:find( "disabled", 1, true ) )
ply.conElite = "elite_soldier"
assert( CON.TakeEliteForSpawn( ply ) == nil )
assert( ply:GetNWInt( "con_battle_points", 0 ) == 10 and ply.conElite == nil )

-- Awarding Battle Points does not spam elite-class unlock notices while disabled.
ply.nwInt.con_battle_points = 0
ply.messages = {}
assert( CON.AwardBattlePoints( ply, 5 ) )
assert( #ply.messages == 0, "no elite unlock chat when con_elite_classes is 0" )

-- Re-enabling the convar restores elite class selection and cost deduction.
cvars.con_elite_classes:SetBool( true )
assert( CON.AreEliteClassesEnabled() == true )
assert( CON.GetEffectiveClassId( ply ) == "elite_soldier" )
net.nextString = "elite_soldier"
receiver( 1, ply )
assert( ply.conElite == "elite_soldier" )
assert( CON.TakeEliteForSpawn( ply ) == "elite_soldier" )
assert( ply:GetNWInt( "con_battle_points", 0 ) == 0 )

print( "Elite class convar gating passed" )
