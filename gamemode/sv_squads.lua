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
		squads[ i ] = { name = name, members = {}, leader = nil, order = nil }
	end
end

util.AddNetworkString( "con_squad_action" )
util.AddNetworkString( "con_squad_order" )

local function sendOrder( ply, order )
	if not IsValid( ply ) or ( ply.IsBot and ply:IsBot() ) then return end
	if not ( net and net.Start and net.WriteUInt and net.WriteString and net.WriteVector and net.Send ) then
		return
	end
	net.Start( "con_squad_order" )
	if order and IsValid( order.point ) then
		net.WriteUInt( order.kind or 1, 2 )
		net.WriteUInt( order.index or 0, 8 )
		net.WriteString( order.label or "Objective" )
		net.WriteString( order.letter or "?" )
		net.WriteVector( order.point:GetPos() )
	else
		net.WriteUInt( 0, 2 )
		net.WriteUInt( 0, 8 )
		net.WriteString( "" )
		net.WriteString( "" )
		net.WriteVector( Vector and Vector( 0, 0, 0 ) or nil )
	end
	net.Send( ply )
end

local function broadcastSquadOrder( squad )
	if not squad then return end
	for _, member in ipairs( squad.members ) do
		sendOrder( member, squad.order )
	end
end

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
		if #squad.members == 0 then squad.order = nil end
	end
	setPlayerSquad( ply, 0, false )
<<<<<<< HEAD
	sendOrder( ply, nil )
=======
>>>>>>> main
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
<<<<<<< HEAD
	sendOrder( ply, target.order )
=======
>>>>>>> main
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

function S.GetOrder( ply )
	if not IsValid( ply ) then return nil end
	local squad = findSquad( ply )
	if not squad or not squad.order or not IsValid( squad.order.point ) then return nil end
	return squad.order
end

function S.SetOrder( ply, pointIndex )
	if not validMember( ply ) then return false end
	local squad = findSquad( ply )
	if not squad or squad.leader ~= ply then return false end

	if not pointIndex or pointIndex <= 0 then
		squad.order = nil
		broadcastSquadOrder( squad )
		CON.Chat( ply, "Squad order cleared." )
		return true
	end

	local points = CON.GetCapturePoints and CON.GetCapturePoints() or {}
	local cp = points[ pointIndex ]
	if not IsValid( cp ) then return false end

	local label = cp:GetNWString( "con_name", "Point ?" )
	local letter = string.match( string.upper( label ), "([%a%d])[%a%d]*%s*$" ) or "?"
	local kind = ( cp:GetNWInt( "con_owner", 0 ) == ply:Team() ) and 2 or 1
	squad.order = {
		kind = kind,
		point = cp,
		index = pointIndex,
		label = label,
		letter = letter,
	}
	broadcastSquadOrder( squad )
	local verb = kind == 2 and "DEFEND" or "ATTACK"
	for _, member in ipairs( squad.members ) do
		if IsValid( member ) then
			CON.Chat( member, "Squad order: " .. verb .. " " .. label .. " (from " .. ply:Nick() .. ")." )
		end
	end
	return true
end

net.Receive( "con_squad_order", function( _, ply )
	local pointIndex = net.ReadUInt( 8 )
	S.SetOrder( ply, pointIndex )
end )

hook.Add( "ContentionRoundStart", "contention_squad_clear_orders", function()
	for _, squads in pairs( S.Teams ) do
		for _, squad in ipairs( squads ) do
			if squad.order then
				squad.order = nil
				broadcastSquadOrder( squad )
			end
		end
	end
end )

hook.Add( "ContentionObjectiveCaptured", "contention_squad_order_capture", function( cp, teamId )
	if not IsValid( cp ) then return end
	for sqTeam, squads in pairs( S.Teams ) do
		for _, squad in ipairs( squads ) do
			local order = squad.order
			if order and order.point == cp then
				if sqTeam == teamId and order.kind == 1 then
					squad.order = nil
					broadcastSquadOrder( squad )
					for _, member in ipairs( squad.members ) do
						if IsValid( member ) then
							CON.Chat( member, "Squad order complete: " .. order.label .. " captured." )
						end
					end
				elseif sqTeam ~= teamId and order.kind == 2 then
					order.kind = 1
					broadcastSquadOrder( squad )
				end
			end
		end
	end
end )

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
