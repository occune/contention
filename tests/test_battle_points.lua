-- Battle Point awards, elite selection, one-life cost, and round reset.
CON = { TEAM_NONE = 0, TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
function CON.IsCombatTeam( teamId ) return teamId == CON.TEAM_COMBINE or teamId == CON.TEAM_RESISTANCE end
CON.Round = { state = 1 }
CON.Chat = function( recipient, message )
	recipient.messages[ #recipient.messages + 1 ] = message
end
function IsValid( entity ) return type( entity ) == "table" and not entity.invalid end

util = { AddNetworkString = function() end }
local hooks = {}
hook = {
	Add = function( name, _, callback ) hooks[ name ] = callback end,
	Run = function( name, ... )
		if hooks[ name ] then return hooks[ name ]( ... ) end
	end,
}
local receiver
net = {
	Receive = function( _, callback ) receiver = callback end,
	ReadString = function() return net.nextString end,
}

dofile( "gamemode/sh_classes.lua" )
dofile( "gamemode/sv_battle_points.lua" )

local function player( teamId, points )
	local entity = {
		team = teamId,
		bot = false,
		messages = {},
		networkInts = {},
		networkStrings = {},
	}
	entity.networkInts.con_battle_points = points or 0
	function entity:IsPlayer() return true end
	function entity:IsBot() return self.bot end
	function entity:Team() return self.team end
	function entity:GetNWInt( key, fallback )
		local value = self.networkInts[ key ]
		if value == nil then return fallback end
		return value
	end
	function entity:SetNWInt( key, value ) self.networkInts[ key ] = value end
	function entity:GetNWString( key, fallback )
		local value = self.networkStrings[ key ]
		if value == nil then return fallback end
		return value
	end
	function entity:SetNWString( key, value ) self.networkStrings[ key ] = value end
	return entity
end

-- Class definitions and team restrictions.
assert( CON.GetEliteClass( "elite_soldier" ).team == CON.TEAM_COMBINE )
assert( CON.GetEliteClass( "barney" ).team == CON.TEAM_RESISTANCE )
assert( CON.GetEliteClass( "alyx" ).team == CON.TEAM_RESISTANCE )
assert( CON.GetEliteClass( "assault" ) == nil, "standard classes are not elite" )
assert( #CON.GetEliteClassesForTeam( CON.TEAM_COMBINE ) == 1 )
assert( #CON.GetEliteClassesForTeam( CON.TEAM_RESISTANCE ) == 2 )

local classPlayer = player( CON.TEAM_COMBINE )
classPlayer.conClass = "assault"
assert( CON.GetEffectiveClassId( classPlayer ) == "assault" )
classPlayer.conEliteActive = "elite_soldier"
assert( CON.GetEffectiveClassId( classPlayer ) == "elite_soldier" )
classPlayer.conEliteActive = "invalid"
assert( CON.GetEffectiveClassId( classPlayer ) == "assault" )

-- Awards, affordability notice, upper limit, and invalid amounts.
local recipient = player( CON.TEAM_COMBINE )
assert( CON.AwardBattlePoints( recipient, 3 ) )
assert( recipient:GetNWInt( "con_battle_points", 0 ) == 3 )
assert( CON.AwardBattlePoints( recipient, 2 ) )
assert( recipient:GetNWInt( "con_battle_points", 0 ) == 5 )
assert( recipient.messages[ #recipient.messages ]:find( "Elite Soldier", 1, true ) )
assert( not CON.AwardBattlePoints( recipient, 0 ) )
assert( not CON.AwardBattlePoints( recipient, -1 ) )
assert( not CON.AwardBattlePoints( recipient, 0 / 0 ) )

recipient:SetNWInt( "con_battle_points", CON.BattlePoints.Maximum - 1 )
assert( CON.AwardBattlePoints( recipient, 10 ) )
assert( recipient:GetNWInt( "con_battle_points", 0 ) == CON.BattlePoints.Maximum )
assert( not CON.AwardBattlePoints( recipient, 1 ) )

CON.Round.state = 2
assert( not CON.AwardBattlePoints( recipient, 1 ) )
CON.Round.state = 1
local spectator = player( CON.TEAM_NONE )
assert( not CON.AwardBattlePoints( spectator, 1 ) )
local bot = player( CON.TEAM_COMBINE )
bot.bot = true
assert( CON.AwardBattlePoints( bot, 5 ) )
assert( #bot.messages == 0, "bots do not receive chat notices" )

-- Score awards feed Battle Points. Healing pays one point per 50 score.
local healer = player( CON.TEAM_COMBINE )
hook.Run( "ContentionScoreAwarded", healer, "heal", 30 )
assert( healer:GetNWInt( "con_battle_points", 0 ) == 0 )
hook.Run( "ContentionScoreAwarded", healer, "heal", 20 )
assert( healer:GetNWInt( "con_battle_points", 0 ) == 1 )
assert( healer.conBattlePointHealCarry == 0 )
hook.Run( "ContentionScoreAwarded", healer, "heal", 75 )
assert( healer:GetNWInt( "con_battle_points", 0 ) == 2 )
assert( healer.conBattlePointHealCarry == 25 )
hook.Run( "ContentionScoreAwarded", healer, "kill", 100 )
assert( healer:GetNWInt( "con_battle_points", 0 ) == 3 )
hook.Run( "ContentionScoreAwarded", healer, "beacon", 50 )
assert( healer:GetNWInt( "con_battle_points", 0 ) == 4 )
hook.Run( "ContentionScoreAwarded", healer, "unknown", 50 )
assert( healer:GetNWInt( "con_battle_points", 0 ) == 4 )

-- Deploy selection checks team and cost.
local selector = player( CON.TEAM_COMBINE, 5 )
net.nextString = "elite_soldier"
receiver( 1, selector )
assert( selector.conElite == "elite_soldier" )
assert( selector:GetNWString( "con_elite_choice", "" ) == "elite_soldier" )
assert( selector.messages[ #selector.messages ]:find( "next respawn", 1, true ) )

local wrongTeam = player( CON.TEAM_COMBINE, 7 )
net.nextString = "barney"
receiver( 1, wrongTeam )
assert( wrongTeam.conElite == nil )
assert( wrongTeam.messages[ #wrongTeam.messages ]:find( "not available", 1, true ) )

local poor = player( CON.TEAM_COMBINE, 4 )
net.nextString = "elite_soldier"
receiver( 1, poor )
assert( poor.conElite == nil )
assert( poor.messages[ #poor.messages ]:find( "You need 5", 1, true ) )

local unknown = player( CON.TEAM_COMBINE, 5 )
net.nextString = "assault"
receiver( 1, unknown )
assert( unknown.conElite == nil and #unknown.messages == 0 )

selector.conElite = "elite_soldier"
net.nextString = ""
receiver( 1, selector )
assert( selector.conElite == nil )
assert( selector:GetNWString( "con_elite_choice", "" ) == "" )
assert( selector.messages[ #selector.messages ]:find( "cleared", 1, true ) )

-- The spawn consumes one life and deducts the cost.
local elitePlayer = player( CON.TEAM_COMBINE, 6 )
elitePlayer.conElite = "elite_soldier"
assert( CON.TakeEliteForSpawn( elitePlayer ) == "elite_soldier" )
assert( elitePlayer:GetNWInt( "con_battle_points", 0 ) == 1 )
assert( elitePlayer.conElite == nil )
assert( elitePlayer:GetNWString( "con_elite_choice", "" ) == "" )

local underfunded = player( CON.TEAM_COMBINE, 4 )
underfunded.conElite = "elite_soldier"
assert( CON.TakeEliteForSpawn( underfunded ) == nil )
assert( underfunded:GetNWInt( "con_battle_points", 0 ) == 4 )
assert( underfunded.conElite == nil )

local enemy = player( CON.TEAM_RESISTANCE, 10 )
enemy.conElite = "elite_soldier"
assert( CON.TakeEliteForSpawn( enemy ) == nil )
assert( enemy:GetNWInt( "con_battle_points", 0 ) == 10 )

local noSelection = player( CON.TEAM_COMBINE, 10 )
assert( CON.TakeEliteForSpawn( noSelection ) == nil )

-- Round reset and explicit clear helpers.
local resetPlayer = player( CON.TEAM_COMBINE, 9 )
resetPlayer.conElite = "alyx"
resetPlayer.conEliteActive = "barney"
resetPlayer.conBattlePointHealCarry = 20
resetPlayer:SetNWString( "con_elite", "barney" )
resetPlayer:SetNWString( "con_elite_choice", "alyx" )
CON.ClearEliteState( resetPlayer, true )
assert( resetPlayer.conElite == nil and resetPlayer.conEliteActive == nil )
assert( resetPlayer.conBattlePointHealCarry == nil )
assert( resetPlayer:GetNWString( "con_elite", "" ) == "" )
assert( resetPlayer:GetNWString( "con_elite_choice", "" ) == "" )
assert( resetPlayer:GetNWInt( "con_battle_points", 0 ) == 0 )

local keptPoints = player( CON.TEAM_COMBINE, 9 )
CON.ClearEliteState( keptPoints, false )
assert( keptPoints:GetNWInt( "con_battle_points", 0 ) == 9 )

local choicePlayer = player( CON.TEAM_COMBINE, 9 )
assert( CON.ClearEliteChoice( choicePlayer ) == false )
choicePlayer.conElite = "elite_soldier"
assert( CON.ClearEliteChoice( choicePlayer ) == true )
assert( choicePlayer.conElite == nil )

local activePlayer = player( CON.TEAM_COMBINE, 9 )
activePlayer.conEliteActive = "elite_soldier"
activePlayer:SetNWString( "con_elite", "elite_soldier" )
CON.ClearEliteActive( activePlayer )
assert( activePlayer.conEliteActive == nil )
assert( activePlayer:GetNWString( "con_elite", "" ) == "" )

print( "Battle Point and elite class contracts passed" )
