-- Battlefield 4-style team squads. Eight NATO-designated squads per team,
-- five players per squad. Membership and leadership are server-authoritative;
-- NW vars are the lightweight HUD/scoreboard view.
CON.Squads = CON.Squads or {}
local S = CON.Squads
S.Names = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel" }
S.Capacity = 5
S.Teams = {
	[ CON.TEAM_COMBINE ] = {},
	[ CON.TEAM_RESISTANCE ] = {},
}
for teamId, squads in pairs( S.Teams ) do
	for i, name in ipairs( S.Names ) do
		squads[ i ] = { name = name, members = {}, leader = nil }
	end
end

util.AddNetworkString( "con_squad_action" )

local function validMember( ply )
	return IsValid( ply ) and CON.IsCombatTeam( ply:Team() )
end

local function setPlayerSquad( ply, index, leader )
	ply:SetNWInt( "con_squad", index or 0 )
	ply:SetNWInt( "con_squad_team", index and ply:Team() or 0 )
	ply:SetNWString( "con_squad_name", index and S.Names[ index ] or "" )
	ply:SetNWBool( "con_squad_leader", leader or false )
end

local function findSquad( ply )
	local teamId = ply:GetNWInt( "con_squad_team", ply:Team() )
	local teamSquads = S.Teams[ teamId ]
	local index = ply:GetNWInt( "con_squad", 0 )
	return teamSquads and teamSquads[ index ] or nil, index, teamId
end

local function removeMember( ply )
	local squad, index = findSquad( ply )
	if squad then
		for i = #squad.members, 1, -1 do
			if squad.members[ i ] == ply then table.remove( squad.members, i ) end
		end
		if squad.leader == ply then squad.leader = squad.members[ 1 ] end
		if IsValid( squad.leader ) then squad.leader:SetNWBool( "con_squad_leader", true ) end
	end
	setPlayerSquad( ply, 0, false )
	if IsValid( ply ) and CON.SendSpawnList then CON.SendSpawnList( ply ) end
	return squad, index
end

local function joinSquad( ply, index )
	if not validMember( ply ) then return false, "Join a combat team first." end
	local teamSquads = S.Teams[ ply:Team() ]
	local target = teamSquads and teamSquads[ index ]
	if not target then return false, "Unknown squad." end
	if #target.members >= S.Capacity then return false, "That squad is full." end
	local current, currentIndex = findSquad( ply )
	if current == target then return true end
	removeMember( ply )
	table.insert( target.members, ply )
	if not IsValid( target.leader ) then target.leader = ply end
	setPlayerSquad( ply, index, target.leader == ply )
	if CON.SendSpawnList then CON.SendSpawnList( ply ) end
	return true, "Joined " .. target.name .. " squad."
end

function S.Assign( ply )
	if not validMember( ply ) then
		removeMember( ply )
		return
	end
	local current = findSquad( ply )
	if current then return end
	local teamSquads = S.Teams[ ply:Team() ]
	local bestIndex, bestCount
	for i, squad in ipairs( teamSquads ) do
		local count = #squad.members
		if count < S.Capacity and ( bestCount == nil or count < bestCount ) then
			bestIndex, bestCount = i, count
		end
	end
	if bestIndex then
		joinSquad( ply, bestIndex )
	else
		setPlayerSquad( ply, 0, false )
	end
end

function S.Remove( ply )
	if IsValid( ply ) then removeMember( ply ) end
end

function S.GetRoster( ply )
	local squad, index = findSquad( ply )
	return squad, index
end

net.Receive( "con_squad_action", function( _, ply )
	local action = net.ReadUInt( 2 )
	if action == 1 then
		local index = net.ReadUInt( 4 )
		local ok, message = joinSquad( ply, index )
		if message then CON.Chat( ply, message ) end
	elseif action == 2 then
		removeMember( ply )
		CON.Chat( ply, "You left your squad." )
	elseif action == 3 then
		local targetIndex = net.ReadUInt( 13 )
		local squad = findSquad( ply )
		local target = Entity( targetIndex )
		if not squad or squad.leader ~= ply or not IsValid( target ) then return end
		if target:Team() ~= ply:Team() or target:GetNWInt( "con_squad", 0 ) ~= ply:GetNWInt( "con_squad", 0 ) then return end
		squad.leader = target
		for _, member in ipairs( squad.members ) do
			member:SetNWBool( "con_squad_leader", member == target )
		end
		CON.Chat( ply, "Squad leadership transferred to " .. target:Nick() .. "." )
	end
end )

hook.Add( "PlayerDisconnected", "contention_squad_disconnect", function( ply )
	removeMember( ply )
end )

-- Assignment after team selection is server-confirmed; bots use the same path.
hook.Add( "PlayerInitialSpawn", "contention_squad_initial", function( ply )
	timer.Simple( 0.2, function()
		if IsValid( ply ) then S.Assign( ply ) end
	end )
end )

hook.Add( "PlayerChangedTeam", "contention_squad_teamchange", function( ply, before, after )
	if not IsValid( ply ) then return end
	removeMember( ply )
	timer.Simple( 0, function()
		if IsValid( ply ) then S.Assign( ply ) end
	end )
end )

hook.Add( "PlayerSpawn", "contention_squad_spawn_assign", function( ply )
	if not validMember( ply ) then return end
	if ply:GetNWInt( "con_squad_team", 0 ) ~= ply:Team() then removeMember( ply ) end
	if ply:GetNWInt( "con_squad", 0 ) == 0 then S.Assign( ply ) end
end )

concommand.Add( "con_squad_debug", function( ply )
	if IsValid( ply ) and not ply:IsAdmin() then return end
	for teamId, squads in pairs( S.Teams ) do
		for i, squad in ipairs( squads ) do
			print( string.format( "[Squads] team=%d %s %d/%d leader=%s", teamId, squad.name,
				#squad.members, S.Capacity, IsValid( squad.leader ) and squad.leader:Nick() or "none" ) )
		end
	end
end )
