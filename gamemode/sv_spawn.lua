-- Spawns --------------------------------------------------------------------
local function spawnAvailable( sp, teamId )
	local fixed = sp:GetNWInt( "con_team", 0 )
	if fixed == teamId then return true end
	if fixed ~= 0 then return false end
	local link = sp:GetNWEntity( "con_link" )
	if not IsValid( link ) then return false end
	return link:GetNWInt( "con_owner", 0 ) == teamId
end

-- An UNCLAIMED neutral spawn (no capture link, or its linked point owned by
-- nobody yet) is open ground: deployable by either team as a last resort.
-- Once a team captures the linked point the spawn is theirs alone again.
local function spawnOpen( sp )
	local link = sp:GetNWEntity( "con_link" )
	return not IsValid( link ) or link:GetNWInt( "con_owner", 0 ) == 0
end

local function beaconAvailable( beacon, ply )
	if not IsValid( beacon ) or beacon:GetNWInt( "con_owner", 0 ) ~= ply:Team() then return false end
	local beaconSquad = beacon:GetNWInt( "con_squad", 0 )
	if beaconSquad <= 0 or not ply.GetNWInt then return true end
	return ply:GetNWInt( "con_squad", 0 ) == beaconSquad
end

local function squadMateAvailable( member, ply )
	if not IsValid( member ) or member == ply then return false end
	if not ( member.IsPlayer and member:IsPlayer() ) then return false end
	if not member:Alive() or member:Team() ~= ply:Team() then return false end
	if member.InVehicle and member:InVehicle() then return false end
	if member.GetNWBool and member:GetNWBool( "con_editing", false ) then return false end
	if not ( ply.GetNWInt and member.GetNWInt ) then return false end
	local squadId = ply:GetNWInt( "con_squad", 0 )
	if squadId <= 0 or member:GetNWInt( "con_squad", 0 ) ~= squadId then return false end
	if CON.OutOfWorld and CON.OutOfWorld( member:GetPos() ) then return false end
	return true
end

-- Out-of-world: a position below the low extreme of the playfield is void.
-- The test uses the navigation mesh on purpose. The gm_bigcity street level
-- sits near z -11100, so an absolute threshold (the old fixed z<-6000
-- vehicle kill line and the first placement check) flagged the entire
-- playfield as void (live report: nothing placed anywhere after the check
-- shipped). The kill line derives once, on first use, from the lowest
-- navigation area minus 1500 units. On a map without a navigation mesh,
-- there is no line, and the test is always false.
function CON.OutOfWorld( pos )
	if not navmesh.IsLoaded() then return false end
	if CON.NavKillLine == nil then
		local ok, areas = pcall( navmesh.GetAllNavAreas )
		CON.NavKillLine = false -- marked unavailable if the scan fails
		if ok and type( areas ) == "table" and #areas > 0 then
			local low
			for _, area in ipairs( areas ) do
				local c = area.GetCenter and area:GetCenter()
				if c and ( low == nil or c.z < low ) then low = c.z end
			end
			if low ~= nil then
				CON.NavKillLine = low - 1500
				print( string.format( "[Contention] Out-of-world line set at z %.0f (lowest nav area %.0f).", CON.NavKillLine, low ) )
			end
		end
	end
	return CON.NavKillLine ~= false and pos.z < CON.NavKillLine
end

function CON.GetSpawnablesForPlayer( ply )
	local teamId = ply:Team()
	local out = {}
	local linkedCapturePoints = {}
	for _, sp in ipairs( CON.Register.spawn ) do
		if IsValid( sp ) and spawnAvailable( sp, teamId ) then
			local fixed = sp:GetNWInt( "con_team", 0 )
			local label
			if fixed ~= 0 then
				label = CON.TeamName( fixed ) .. " Base"
			else
				local link = sp:GetNWEntity( "con_link" )
				if IsValid( link ) then
					linkedCapturePoints[ link ] = true
					local name = link:GetNWString( "con_name", "?" )
					label = ( string.sub( name, 1, 6 ) == "Point " ) and name or ( "Point " .. name )
				else
					label = "Point ?"
				end
			end
			table.insert( out, { ent = sp, label = label, kind = "spawn" } )
		end
	end
	-- Owned capture points act as direct respawn points when no neutral spawn
	-- marker is linked to them.
	if CON.GetCapturePoints then
		for _, cp in ipairs( CON.GetCapturePoints() ) do
			if IsValid( cp ) and cp:GetNWInt( "con_owner", 0 ) == teamId and not linkedCapturePoints[ cp ] then
				table.insert( out, { ent = cp, label = cp:GetNWString( "con_name", "Capture Point" ), kind = "spawn" } )
			end
		end
	end
	for _, b in ipairs( ents.FindByClass( "contention_respawn_beacon" ) ) do
		if beaconAvailable( b, ply ) then
			local bSquad = b:GetNWInt( "con_squad", 0 )
			local squadName = bSquad > 0 and CON.Squads and CON.Squads.Names and CON.Squads.Names[ bSquad ]
			local label = squadName and ( squadName .. " Beacon" ) or "Squad Beacon"
			table.insert( out, { ent = b, label = label, kind = "beacon" } )
		end
	end
	if ply.GetNWInt and ply:GetNWInt( "con_squad", 0 ) > 0 then
		local mates = {}
		for _, member in ipairs( player.GetAll() ) do
			if squadMateAvailable( member, ply ) then
				mates[ #mates + 1 ] = member
			end
		end
		table.sort( mates, function( a, b )
			local aLead = a:GetNWBool( "con_squad_leader", false )
			local bLead = b:GetNWBool( "con_squad_leader", false )
			if aLead ~= bLead then return aLead end
			local aName = a.Nick and a:Nick() or ""
			local bName = b.Nick and b:Nick() or ""
			return aName < bName
		end )
		for _, member in ipairs( mates ) do
			local nick = member.Nick and member:Nick() or "Squadmate"
			local suffix = member:GetNWBool( "con_squad_leader", false ) and " (Lead)" or ""
			table.insert( out, { ent = member, label = "Squad: " .. nick .. suffix, kind = "squad" } )
		end
	end
	-- unclaimed neutral markers: open ground, listed so the deploy menu
	-- matches what automatic spawning will actually use
	for _, sp in ipairs( CON.Register.spawn ) do
		if IsValid( sp ) and sp:GetNWInt( "con_team", 0 ) == 0 and spawnOpen( sp ) then
			table.insert( out, { ent = sp, label = "Open ground spawn", kind = "spawn" } )
		end
	end
	return out
end

-- Deterministic rings extend the search beyond a crowded marker. The preferred
-- 90u bubble can be relaxed, but actual standing hulls must never overlap.
local SPAWN_RING_OFFSETS = {
	{ 0, 1 }, { 70, 8 }, { 130, 10 }, { 200, 14 }, { 280, 20 },
	{ 360, 24 }, { 440, 30 }, { 520, 36 },
}
local spawnReservations = {} -- player -> short-lived position, including same-tick spawns
local spawnRotation = 0
local nextSpawnWarning = 0

-- Player bodies are checked separately below. In particular, the spawning
-- player's old engine position must not block its own ground or hull trace.
local function spawnTraceFilter( ent )
	return not ent:IsPlayer()
end

local function spawnConflict( a, b, preferred )
	local dz = math.abs( a.z - b.z )
	if dz >= 72 then return false end
	local dx, dy = math.abs( a.x - b.x ), math.abs( a.y - b.y )
	if preferred then return dx * dx + dy * dy < 90 * 90 end
	-- Slight clearance over the 32x32 standing hull, including diagonal pairs.
	return dx < 36 and dy < 36
end

local function canSpawnAt( pos, ply, preferred )
	local at = pos + Vector( 0, 0, 2 )
	local tr = util.TraceHull( {
		start = at,
		endpos = at + Vector( 0, 0, 2 ),
		mins = Vector( -16, -16, 0 ),
		maxs = Vector( 16, 16, 72 ),
		mask = MASK_SOLID,
		filter = spawnTraceFilter,
	} )
	if tr.StartSolid or tr.AllSolid or tr.Hit then return false end
	for _, other in ipairs( player.GetAll() ) do
		if other ~= ply and IsValid( other ) and other:Alive()
			and not other:GetNWBool( "con_editing", false )
			and spawnConflict( pos, other:GetPos(), preferred ) then
			return false
		end
	end
	for other, reserved in pairs( spawnReservations ) do
		if not IsValid( other ) or reserved.expires <= CurTime() then
			spawnReservations[ other ] = nil
		elseif other ~= ply and spawnConflict( pos, reserved.pos, preferred ) then
			return false
		end
	end
	return true
end

local function groundSpot( pos )
	-- Keep the marker's floor: do not drop through a roof or place a player in
	-- midair when there is no ground. This is relative to the marker, including
	-- maps whose entire playfield sits far below world z=0.
	local tr = util.TraceLine( {
		start = pos + Vector( 0, 0, 64 ),
		endpos = pos - Vector( 0, 0, 96 ),
		mask = MASK_SOLID,
		filter = spawnTraceFilter,
	} )
	if tr.StartSolid or not tr.Hit or tr.HitNormal.z < 0.7 then return nil end
	-- A nearby lower deck or the top of a low ceiling is not this marker's
	-- floor, even though the vertical trace can see it.
	if tr.HitPos.z > pos.z + 32 or tr.HitPos.z < pos.z - 64 then return nil end
	return tr.HitPos + Vector( 0, 0, 4 )
end

local function jitterSpawnPos( pos, ply, preferred )
	local phase = ( spawnRotation * 2.3999632297287 ) % ( math.pi * 2 )
	for _, ring in ipairs( SPAWN_RING_OFFSETS ) do
		local off, count = ring[ 1 ], ring[ 2 ]
		for i = 1, count do
			local yaw = phase + ( ( i - 1 ) / count ) * ( math.pi * 2 )
			local probe = Vector( pos.x + math.cos( yaw ) * off, pos.y + math.sin( yaw ) * off, pos.z )
			-- Do not place a player on the other side of a wall only because it
			-- happens to be near the marker in straight-line distance.
			local clear = true
			if off > 0 then
				local path = util.TraceLine( {
					start = pos + Vector( 0, 0, 36 ),
					endpos = probe + Vector( 0, 0, 36 ),
					mask = MASK_SOLID_BRUSHONLY,
				} )
				clear = not path.StartSolid and not path.Hit
			end
			if clear then
				local cand = groundSpot( probe )
				if cand and canSpawnAt( cand, ply, preferred ) then return cand end
			end
		end
	end
	return nil
end

function CON.ChooseSpawnPos( ply )
	local teamId = ply:Team()
	local candidates, seen = {}, {}
	local function add( ent, angles )
		if IsValid( ent ) and not seen[ ent ] then
			seen[ ent ] = true
			candidates[ #candidates + 1 ] = {
				pos = ent:GetPos(),
				ang = angles or ( ent.GetAngles and ent:GetAngles() or angle_zero ),
				ent = ent,
			}
		end
	end

	-- An explicit deploy selection is tried first, but must still be valid.
	local chosen = ply.conSpawnChosen
	if IsValid( chosen ) then
		local cls = chosen.GetClass and chosen:GetClass() or nil
		if chosen.IsPlayer and chosen:IsPlayer() and squadMateAvailable( chosen, ply ) then
			add( chosen, chosen.GetAngles and chosen:GetAngles() or angle_zero )
		elseif cls == "contention_respawn_beacon" and beaconAvailable( chosen, ply ) then
			add( chosen, angle_zero )
		elseif cls == "contention_capture_point" and chosen:GetNWInt( "con_owner", 0 ) == teamId then
			add( chosen, angle_zero )
		elseif cls == "contention_spawn_point" and ( spawnAvailable( chosen, teamId )
			or ( chosen:GetNWInt( "con_team", 0 ) == 0 and spawnOpen( chosen ) ) ) then
			add( chosen )
		end
	end

	local bases, owned, open = {}, {}, {}
	local linkedCapturePoints = {}
	for _, sp in ipairs( CON.Register.spawn ) do
		if IsValid( sp ) then
			local fixed = sp:GetNWInt( "con_team", 0 )
			if spawnAvailable( sp, teamId ) then
				if fixed == 0 then
					local link = sp:GetNWEntity( "con_link" )
					if IsValid( link ) then linkedCapturePoints[ link ] = true end
				end
				table.insert( fixed ~= 0 and bases or owned, sp )
			elseif fixed == 0 and spawnOpen( sp ) then
				table.insert( open, sp )
			end
		end
	end
	if CON.GetCapturePoints then
		for _, cp in ipairs( CON.GetCapturePoints() ) do
			if IsValid( cp ) and cp:GetNWInt( "con_owner", 0 ) == teamId and not linkedCapturePoints[ cp ] then
				table.insert( owned, cp )
			end
		end
	end
	spawnRotation = spawnRotation + 1
	local function addRotated( list )
		for i = 0, #list - 1 do add( list[ ( ( spawnRotation + i ) % #list ) + 1 ] ) end
	end
	addRotated( bases )
	addRotated( owned )
	for _, beacon in ipairs( ents.FindByClass( "contention_respawn_beacon" ) ) do
		if beaconAvailable( beacon, ply ) then add( beacon, angle_zero ) end
	end
	addRotated( open )

	-- With no custom spawn, validate the position the engine selected instead.
	if #candidates == 0 then
		candidates[ 1 ] = { pos = ply:GetPos(), ang = ply:GetAngles() }
	end

	for _, preferred in ipairs( { true, false } ) do
		for _, candidate in ipairs( candidates ) do
			local pos = jitterSpawnPos( candidate.pos, ply, preferred )
			if pos then
				spawnReservations[ ply ] = { pos = pos, expires = CurTime() + 0.5 }
				return pos, candidate.ang, candidate.ent
			end
		end
	end

	-- Impossible or misconfigured geometry: leave the engine position intact
	-- rather than teleporting into an unvalidated marker center. This fallback
	-- cannot guarantee separation; log it so the map can be fixed.
	if CurTime() >= nextSpawnWarning then
		nextSpawnWarning = CurTime() + 5
		print( "[Contention] No safe spawn found; using engine spawn (may overlap). Check map spawn markers and available floor space." )
	end
	return nil, nil
end
