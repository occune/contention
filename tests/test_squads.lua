-- Server-authoritative squad membership, capacity and leadership regressions.
-- Scenario note: auto-assignment places newcomers in the LEAST-POPULATED
-- available squad (the README contract, shipped since the first squad commit),
-- so fresh players spread one-per-squad instead of packing Alpha to capacity.
-- Capacity is covered through explicit con_squad_action joins below.
CON = {
	TEAM_COMBINE = 1, TEAM_RESISTANCE = 2,
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	Chat = function() end,
}
local callbacks, timers, receivers, commands = {}, {}, {}, {}
hook = { Add = function( event, name, fn ) callbacks[ event .. ":" .. name ] = fn end }
timer = { Simple = function( _, fn ) fn() end }
util = { AddNetworkString = function() end }
net = {
	Receive = function( name, fn ) receivers[ name ] = fn end,
	ReadUInt = function() return table.remove( net.reads, 1 ) end,
	reads = {},
}
concommand = { Add = function( name, fn ) commands[ name ] = fn end }
player = { GetAll = function() return players end }
players = {}
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function Entity( index ) return players[ index ] end
local function makePlayer( name, teamId )
	local ply = {
		name = name, teamId = teamId, nw = {}, index = #players + 1,
		Team = function( self ) return self.teamId end,
		Nick = function( self ) return self.name end,
		EntIndex = function( self ) return self.index end,
		SetNWInt = function( self, k, v ) self.nw[ k ] = v end,
		GetNWInt = function( self, k, d ) local v = self.nw[ k ]; if v == nil then return d or 0 end return v end,
		SetNWString = function( self, k, v ) self.nw[ k ] = v end,
		GetNWString = function( self, k, d ) return self.nw[ k ] or d or "" end,
		SetNWBool = function( self, k, v ) self.nw[ k ] = v end,
		GetNWBool = function( self, k, d ) local v = self.nw[ k ]; if v == nil then return d or false end return v end,
	}
	players[ #players + 1 ] = ply
	return ply
end

dofile( "gamemode/sv_squads.lua" )
local assign = callbacks[ "PlayerInitialSpawn:contention_squad_initial" ]

-- Six fresh players land one per squad (Alpha through Foxtrot), each leading
-- their solo squad, membership stamped with the team it was granted on.
local alpha = {}
for i = 1, 6 do
	alpha[ i ] = makePlayer( "Player" .. i, CON.TEAM_COMBINE )
	assign( alpha[ i ] )
	assert( alpha[ i ]:GetNWInt( "con_squad" ) == i, "least-populated auto-assign opens squad " .. i )
	assert( alpha[ i ]:GetNWBool( "con_squad_leader" ), "solo member leads squad " .. i )
	assert( alpha[ i ]:GetNWInt( "con_squad_team" ) == CON.TEAM_COMBINE, "membership is team-stamped" )
end

-- Capacity is five: four explicit joins pack Alpha to 5/5; the sixth is refused.
for i = 2, 5 do
	net.reads = { 1, 1 }
	receivers[ "con_squad_action" ]( 0, alpha[ i ] )
	assert( alpha[ i ]:GetNWInt( "con_squad" ) == 1, "explicit join moves into Alpha" )
	assert( not alpha[ i ]:GetNWBool( "con_squad_leader" ), "joiner under a live leader is not leader" )
end
local overflow = makePlayer( "Overflow", CON.TEAM_COMBINE )
net.reads = { 1 }
receivers[ "con_squad_action" ]( 0, overflow )
assert( overflow:GetNWInt( "con_squad" ) == 0, "full squads refuse new members" )

-- A leader may transfer leadership only to a member of their own squad.
net.reads = { 3, alpha[ 3 ]:EntIndex() }
receivers[ "con_squad_action" ]( 0, alpha[ 1 ] )
assert( alpha[ 3 ]:GetNWBool( "con_squad_leader" ), "leadership transfers to chosen member" )
assert( not alpha[ 1 ]:GetNWBool( "con_squad_leader" ), "previous leader is demoted" )

-- Leaving promotes the first remaining member and clears the leaver's state.
net.reads = { 2 }
receivers[ "con_squad_action" ]( 0, alpha[ 3 ] )
assert( alpha[ 3 ]:GetNWInt( "con_squad" ) == 0, "leaving clears squad id" )
assert( alpha[ 1 ]:GetNWBool( "con_squad_leader" ), "leader departure promotes next member" )

-- A team switch removes the player from the old squad before reassigning.
local changed = callbacks[ "PlayerChangedTeam:contention_squad_teamchange" ]
alpha[ 4 ].teamId = CON.TEAM_RESISTANCE
changed( alpha[ 4 ], CON.TEAM_COMBINE, CON.TEAM_RESISTANCE )
assert( alpha[ 4 ]:GetNWInt( "con_squad_team" ) == CON.TEAM_RESISTANCE, "reassignment re-stamps the team" )
assert( alpha[ 4 ]:GetNWInt( "con_squad" ) == 1, "team switch assigns on new side" )

-- Dropping to a non-combat team removes membership without reassignment.
alpha[ 5 ].teamId = 0
changed( alpha[ 5 ], CON.TEAM_COMBINE, 0 )
assert( alpha[ 5 ]:GetNWInt( "con_squad" ) == 0, "teamless players hold no squad" )

print( "Squad least-populated assignment, capacity, leadership and team-change regressions passed" )
