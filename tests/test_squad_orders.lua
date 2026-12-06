-- Squad leader attack/defend orders, replication, capture completion, and bot obedience.
local now = 10
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function Vector( x, y, z ) return { x = x, y = y, z = z } end

local callbacks, receivers, sent = {}, {}, {}
local curMsg
hook = {
	Add = function( event, name, fn ) callbacks[ event .. ":" .. name ] = fn end,
	Run = function( event, ... )
		for k, fn in pairs( callbacks ) do
			if k:sub( 1, #event + 1 ) == event .. ":" then fn( ... ) end
		end
	end,
}
timer = { Simple = function( _, fn ) fn() end }
util = { AddNetworkString = function() end }
concommand = { Add = function() end }
local players = {}
player = { GetAll = function() return players end }
function Entity( idx ) return players[ idx ] end

net = {
	Receive = function( name, fn ) receivers[ name ] = fn end,
	ReadUInt = function() return table.remove( net.reads, 1 ) end,
	Start = function( name ) curMsg = { name = name, uints = {}, strings = {}, vecs = {} } end,
	WriteUInt = function( v ) curMsg.uints[ #curMsg.uints + 1 ] = v end,
	WriteString = function( v ) curMsg.strings[ #curMsg.strings + 1 ] = v end,
	WriteVector = function( v ) curMsg.vecs[ #curMsg.vecs + 1 ] = v end,
	Send = function( ply ) curMsg.to = ply; sent[ #sent + 1 ] = curMsg end,
	reads = {},
}

local capturePoints = {}
CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	IsCombatTeam = function( t ) return t == 1 or t == 2 end,
	GetCapturePoints = function() return capturePoints end,
	Chat = function( ply, msg ) ply.chats[ #ply.chats + 1 ] = msg end,
}

local function makePoint( name, owner, pos )
	return {
		name = name,
		owner = owner,
		pos = pos,
		GetPos = function( self ) return self.pos end,
		GetNWString = function( self, k, d ) return k == "con_name" and self.name or d end,
		GetNWInt = function( self, k, d )
			if k == "con_owner" then return self.owner end
			return d
		end,
		GetNWFloat = function( _, _, d ) return d end,
	}
end

local pointA = makePoint( "Point Alpha", 0, Vector( 1000, 0, 0 ) )
local pointB = makePoint( "Point Bravo", CON.TEAM_COMBINE, Vector( 200, 0, 0 ) )
capturePoints = { pointA, pointB }

local function makePlayer( nick, teamId, isBot )
	local ply = {
		nick = nick,
		teamId = teamId,
		bot = isBot == true,
		nw = {},
		chats = {},
		idx = #players + 1,
		IsBot = function( self ) return self.bot end,
		Team = function( self ) return self.teamId end,
		Nick = function( self ) return self.nick end,
		EntIndex = function( self ) return self.idx end,
		GetPos = function() return Vector( 0, 0, 0 ) end,
		SetNWInt = function( self, k, v ) self.nw[ k ] = v end,
		GetNWInt = function( self, k, d ) return self.nw[ k ] ~= nil and self.nw[ k ] or ( d or 0 ) end,
		SetNWString = function( self, k, v ) self.nw[ k ] = v end,
		GetNWString = function( self, k, d ) return self.nw[ k ] or d or "" end,
		SetNWBool = function( self, k, v ) self.nw[ k ] = v end,
		GetNWBool = function( self, k, d ) return self.nw[ k ] ~= nil and self.nw[ k ] or ( d or false ) end,
	}
	players[ #players + 1 ] = ply
	return ply
end

dofile( "gamemode/sv_squads.lua" )

local leader = makePlayer( "Lead", CON.TEAM_COMBINE, false )
local mate = makePlayer( "Mate", CON.TEAM_COMBINE, false )
local botMate = makePlayer( "BotMate", CON.TEAM_COMBINE, true )
for _, p in ipairs( { leader, mate, botMate } ) do
	net.reads = { 1, 1 }
	receivers.con_squad_action( 0, p )
end
assert( leader:GetNWBool( "con_squad_leader" ) and not mate:GetNWBool( "con_squad_leader" ) )

-- Non-leader cannot issue squad orders.
net.reads = { 1 }
receivers.con_squad_order( 0, mate )
assert( CON.Squads.GetOrder( leader ) == nil, "non-leader order request ignored" )

-- Leader issues ATTACK order on unowned Point Alpha.
sent = {}
net.reads = { 1 }
receivers.con_squad_order( 0, leader )
local ord = CON.Squads.GetOrder( botMate )
assert( ord and ord.kind == 1 and ord.point == pointA and ord.letter == "A" )
assert( #sent == 2, "human squadmates receive order net packet (bots skipped)" )

-- Squad bot prioritizes squad order over closer capture points.
local botModFile = assert( io.open( "gamemode/sv_bots.lua", "r" ) )
local botSrc = botModFile:read( "*a" )
botModFile:close()
local ga = assert( botSrc:find( "function CON.Bots.GoalPoint(", 1, true ) )
local gb = assert( botSrc:find( "-- Target selection", ga, true ) )
CON.Bots = {}
pointA.GetPos = function() return { Distance = function() return 1000 end } end
pointB.GetPos = function() return { Distance = function() return 200 end } end
leader.GetPos = function() return Vector( 0, 0, 0 ) end
botMate.GetPos = function() return Vector( 0, 0, 0 ) end
assert( loadstring( botSrc:sub( ga, gb - 1 ) ) )()
assert( CON.Bots.GoalPoint( botMate, {} ) == pointA, "bot obeys squad order over closer point" )

-- Capturing ordered point clears ATTACK order; losing DEFEND order flips to ATTACK.
pointA.owner = CON.TEAM_COMBINE
hook.Run( "ContentionObjectiveCaptured", pointA, CON.TEAM_COMBINE )
assert( CON.Squads.GetOrder( leader ) == nil, "capturing ATTACK target completes and clears order" )

net.reads = { 2 }
receivers.con_squad_order( 0, leader )
assert( CON.Squads.GetOrder( leader ).kind == 2, "owned point creates DEFEND order" )
pointB.owner = CON.TEAM_RESISTANCE
hook.Run( "ContentionObjectiveCaptured", pointB, CON.TEAM_RESISTANCE )
assert( CON.Squads.GetOrder( leader ).kind == 1, "losing defended point flips order to ATTACK" )

-- Round start clears remaining orders.
hook.Run( "ContentionRoundStart" )
assert( CON.Squads.GetOrder( leader ) == nil, "round start clears squad orders" )

print( "Squad orders issuance, replication, capture lifecycle and bot obedience passed" )
