-- In-game map editor: spawn points, capture points, vehicle respawn points.
-- Zeus-style: the editor's camera detaches and flies freely; the active tool
-- places at the crosshair. Every placement op streams the camera's eye
-- position and view direction (see flyPlacement). The body freezes and is
-- marked con_editing for the session (out of play, damage-ignored).
-- Data persists to data/contention/maps/<map>.json.

CON.Editor = {}

local function clampTeam( n )
	if n == 1 or n == 2 then return n end
	return 0
end

-- Wire numbers come from the shared table (sh_editor_operations.lua) so the
-- client and the server cannot drift apart: a changed number on one side
-- silently called the wrong operation on the other (assessment finding C-8).
local EditorOperation = CON.EditorOperation

local function canEdit( ply )
	if not IsValid( ply ) then return false end
	local rule = CON.GetConfig( "EditorAllowed", "host_or_admin" )
	if rule == "everyone" then return true end
	return game.SinglePlayer() or ply:IsListenServerHost() or ply:IsAdmin()
end

-- Factory -------------------------------------------------------------------
local function renumberPoints()
	-- Designations are derived, never stored (saves carry only pos+radius):
	-- every re-letter walks the LIVE points in register order and stamps the
	-- NATO word for that position. Re-lettering ALL points - not just unnamed
	-- ones - is what keeps insertions and deletions from leaving gaps or
	-- duplicate designations; the earlier skip-named variant handed a fresh
	-- point the index of an already-named one. The HUD letter is the NATO
	-- word's INITIAL (see cl_hud captureLetter), and the phonetic alphabet's
	-- initials are unique, so the letters stay unique too.
	local i = 0
	for _, cp in ipairs( CON.Register.capture ) do
		if IsValid( cp ) and cp.GetNWString then
			i = i + 1
			cp:SetPointName( "Point " .. ( CON.FlagNames[ i ] or tostring( i ) ) )
		end
	end
end

function CON.Editor.CreateCapture( pos )
	local e = ents.Create( "contention_capture_point" )
	if not IsValid( e ) then return nil end
	e:SetPos( pos )
	e:Spawn()
	e:Activate()
	e:SetNWInt( "con_owner", 0 )
	renumberPoints()
	-- refresh spawn links
	for _, sp in ipairs( CON.Register.spawn ) do
		if IsValid( sp ) then sp:ReassignLink() end
	end
	return e
end

function CON.Editor.CreateSpawn( pos, teamId )
	local e = ents.Create( "contention_spawn_point" )
	if not IsValid( e ) then return nil end
	e:SetPos( pos )
	e:Spawn()
	e:Activate()
	e:SetNWInt( "con_team", teamId or 0 )
	e:ReassignLink()
	return e
end

function CON.Editor.CreateVehicle( pos, vehKey, teamId )
	local e = ents.Create( "contention_vehicle_spawn" )
	if not IsValid( e ) then return nil end
	e:SetPos( pos )
	e:Spawn()
	e:Activate()
	e:SetNWString( "con_vehtype", vehKey or "jeep" )
	e:SetNWInt( "con_team", teamId or 0 )
	return e
end

-- Marker list ----------------------------------------------------------------
-- SERVER-DRIVEN render data for the Zeus editor. Point-typed capture/spawn
-- markers are NEVER networked while they sit outside the player body's PVS
-- (the flycam places them all over the map while the body stays parked, so
-- that is the normal case - same root cause as the F4 spawn list), so the
-- client cannot enumerate them: spheres were invisible and crosshair
-- selection found nothing. This list streams kind + edict index + position,
-- and ops address markers by that index.
function CON.Editor.SendMarkers( ply )
	local out = {}
	for _, e in ipairs( CON.Register.capture ) do
		if IsValid( e ) then
			table.insert( out, { kind = 1, idx = e:EntIndex(), pos = e:GetPos(), radius = e:GetNWFloat( "con_radius", 300 ) } )
		end
	end
	for _, e in ipairs( CON.Register.spawn ) do
		if IsValid( e ) then
			table.insert( out, { kind = 2, idx = e:EntIndex(), pos = e:GetPos(), team = e:GetNWInt( "con_team", 0 ) } )
		end
	end
	for _, e in ipairs( CON.Register.vehicle ) do
		if IsValid( e ) then
			table.insert( out, { kind = 3, idx = e:EntIndex(), pos = e:GetPos(), team = e:GetNWInt( "con_team", 0 ) } )
		end
	end

	-- the wire form caps the list at 8 bits; an absurd marker count is
	-- truncated (and loudly noted) rather than silently malformed
	local count = #out
	if count > 255 then
		print( "[Contention] Marker list truncated to 255 (had " .. count .. ")." )
		count = 255
	end

	net.Start( "con_markers" )
	net.WriteUInt( count, 8 )
	for i = 1, count do
		local m = out[ i ]
		net.WriteUInt( m.kind, 2 )
		net.WriteUInt( m.idx, 13 )
		net.WriteVector( m.pos )
		if m.kind == 1 then
			net.WriteFloat( m.radius )
		else
			net.WriteUInt( m.team, 3 )
		end
	end
	net.Send( ply )
end

function CON.Editor.Broadcast()
	for _, ply in ipairs( player.GetAll() ) do
		CON.Editor.SendMarkers( ply )
	end
end

-- Reconcile: re-stream the list while a session is open, so deletions and
-- moves made elsewhere (or missed pushes) heal themselves.
timer.Create( "contention_editor_markers", 3, 0, function()
	for _, ply in ipairs( player.GetAll() ) do
		if ply:GetNWBool( "con_editing", false ) then
			CON.Editor.SendMarkers( ply )
		end
	end
end )

-- Placement along the editor's detached camera ray: the client streams the
-- eye position and view direction with the op, we trace out and nudge the
-- hit point off the surface. (Replaces the old trace from the player's own
-- eyes, which the Zeus flycam made meaningless.)
local function flyPlacement( src, dir )
	if src == nil or dir == nil then return nil end
	if dir:LengthSqr() < 0.001 then return nil end
	local tr = util.TraceLine( {
		start = src,
		endpos = src + dir:GetNormalized() * 6000,
		mask = MASK_SOLID,
	} )
	if not tr.Hit then return nil end
	return tr.HitPos + tr.HitNormal * 4
end

-- Persistence ---------------------------------------------------------------
local function dataFolder()
	return "contention/maps"
end

local function dataFile()
	return dataFolder() .. "/" .. game.GetMap() .. ".json"
end

function CON.Editor.Save()
	file.CreateDir( dataFolder() )

	local enc = function( v )
		return { x = v.x, y = v.y, z = v.z }
	end

	local capture = {}
	for _, e in ipairs( CON.Register.capture ) do
		if IsValid( e ) then
			table.insert( capture, { pos = enc( e:GetPos() ), radius = e:GetNWFloat( "con_radius", 300 ) } )
		end
	end

	local spawn = {}
	for _, e in ipairs( CON.Register.spawn ) do
		if IsValid( e ) then
			table.insert( spawn, { pos = enc( e:GetPos() ), team = e:GetNWInt( "con_team", 0 ) } )
		end
	end

	local vehicle = {}
	for _, e in ipairs( CON.Register.vehicle ) do
		if IsValid( e ) then
			table.insert( vehicle, { pos = enc( e:GetPos() ), veh = e:GetNWString( "con_vehtype", "jeep" ), team = e:GetNWInt( "con_team", 0 ) } )
		end
	end

	local payload = util.TableToJSON( { version = 1, capture = capture, spawn = spawn, vehicle = vehicle }, true )
	file.Write( dataFile(), payload or "{}" )
	return true
end

function CON.Editor.LoadMapData( silent )
	local path = dataFile()
	if not file.Exists( path, "DATA" ) then
		if not silent then print( "[Contention] No editor map data for " .. game.GetMap() ) end
		return false
	end

	local data = util.JSONToTable( file.Read( path, "DATA" ) or "" )
	if not data then return false end

	local function dec( v ) return Vector( v.x or 0, v.y or 0, v.z or 0 ) end

	CON.Editor.Wipe( true )

	for _, item in ipairs( data.capture or {} ) do
		local e = CON.Editor.CreateCapture( dec( item.pos ) )
		if IsValid( e ) and item.radius then
			e:SetNWFloat( "con_radius", item.radius )
		end
	end
	for _, item in ipairs( data.spawn or {} ) do
		CON.Editor.CreateSpawn( dec( item.pos ), item.team or 0 )
	end
	for _, item in ipairs( data.vehicle or {} ) do
		CON.Editor.CreateVehicle( dec( item.pos ), item.veh or "jeep", item.team or 0 )
	end

	print( "[Contention] Loaded map data: " .. path )
	return true
end

function CON.Editor.Wipe( noPrint )
	for key, list in pairs( CON.Register ) do
		for _, e in ipairs( list ) do
			if IsValid( e ) then e:Remove() end
		end
		CON.Register[ key ] = {}
	end
	if not noPrint then print( "[Contention] Cleared all editor placements." ) end
end

-- Net plumbing --------------------------------------------------------------
net.Receive( "con_editor_perm", function( _, ply )
	net.Start( "con_editor_perm_res" )
	net.WriteBool( canEdit( ply ) )
	net.Send( ply )
end )

-- Session body handling -------------------------------------------------------
-- The editor fully DESPAWNS the player body while flying (live-tester request):
-- invisible, unsolid, MOVETYPE_NONE - no frozen hull parked in the world, no
-- death cam, no ticket hit. Everything is reversible at session end.
local function enterSession( ply )
	ply:SetNWBool( "con_editing", true )
	ply:Freeze( true )
	ply:SetMoveType( MOVETYPE_NONE ) -- no gravity sink while unsolid
	ply:SetNotSolid( true )
	ply:SetNoDraw( true )
	ply:DrawShadow( false )
end

function CON.EditorEndSession( ply )
	if not IsValid( ply ) then return end
	ply:SetNWBool( "con_editing", false )
	ply:Freeze( false )
	if ply:GetMoveType() == MOVETYPE_NONE then ply:SetMoveType( MOVETYPE_WALK ) end
	ply:SetNotSolid( false )
	ply:SetNoDraw( false )
	ply:DrawShadow( true )
end

net.Receive( "con_editor", function( _, ply )
	if not canEdit( ply ) then return end
	local op = net.ReadUInt( 8 )

	-- every success branch ends the same way: the placer's own line plus
	-- both refresh rebroadcasts (deploy spawn list + editor map view)
	local function confirmed( msg )
		CON.Chat( ply, msg )
		CON.BroadcastSpawnList()
		CON.Editor.Broadcast()
	end

	-- flycam session: the editor's body freezes while their camera flies
	if op == EditorOperation.SESSION then
		if net.ReadBool() then
			enterSession( ply )
			CON.Editor.SendMarkers( ply ) -- fresh render list from the body-parked world
		else
			CON.EditorEndSession( ply )
		end
		return
	end

	-- marker ops carry the target's EDICT INDEX (see con_markers): point-
	-- typed markers are un-networked outside the player's PVS, so the old
	-- net.ReadEntity always resolved NULL there. Resolve here where full
	-- world knowledge lives, and re-validate the class.
	local function readMarker( wantCapture )
		local idx = net.ReadUInt( 13 )
		local e = ( idx ~= 0 ) and Entity( idx ) or nil
		if not IsValid( e ) then return nil end
		local cls = e:GetClass()
		if cls ~= "contention_capture_point"
			and cls ~= "contention_spawn_point"
			and cls ~= "contention_vehicle_spawn" then
			return nil
		end
		if wantCapture and cls ~= "contention_capture_point" then return nil end
		return e
	end

	-- placement ops stream the editor camera's eye position + view direction;
	-- the placement lands where that crosshair ray hits the world. Reads left
	-- to right: ops 2 and 3 carry their team/vehicle payload before the ray.
	local function okPlace( isVehicle )
		local pos = flyPlacement( net.ReadVector(), net.ReadVector() )
		if not pos then
			CON.Chat( ply, "Aim the crosshair at the ground to place there." )
			return nil
		end
		-- out-of-world gate: the playfield's low extreme comes FROM THE
		-- NAVMESH, not a fixed z - gm_bigcity sits ~11000 units below the
		-- plane, so absolute thresholds (the old z<-6000 kill line, and my
		-- first pass here) treat every legit street hit as void (live
		-- report: nothing placed anywhere on the map)
		if CON.OutOfWorld( pos ) then
			CON.Chat( ply, "That ray hit below the mapped playfield; nothing placed." )
			return nil
		end
		-- vehicle feasibility check: real drop-off ground + inside the
		-- playfield, so a marker never orbits over unspawnable land
		if isVehicle then
			local ok, why = CON.Vehicles.CanSpawnAt( pos )
			if not ok then
				CON.Chat( ply, "No vehicle ground there: " .. tostring( why ) .. ". Pick solid, drivable ground." )
				return nil
			end
		end
		return pos
	end

	if op == EditorOperation.PLACE_CAPTURE then
		local pos = okPlace()
		if pos then
			local e = CON.Editor.CreateCapture( pos )
			if IsValid( e ) then
				confirmed( "Capture point placed." )
			else
				CON.Chat( ply, "Capture point failed to create (see console)." )
			end
		end
	elseif op == EditorOperation.PLACE_SPAWN then
		local teamId = net.ReadUInt( 3 )
		local pos = okPlace()
		if pos then
			local e = CON.Editor.CreateSpawn( pos, clampTeam( teamId ) )
			if IsValid( e ) then
				confirmed( "Spawn point placed." )
			else
				CON.Chat( ply, "Spawn point failed to create (see console)." )
			end
		end
	elseif op == EditorOperation.PLACE_VEHICLE then
		local veh = net.ReadString()
		local teamId = net.ReadUInt( 3 )
		local pos = okPlace( true )
		if pos then
			if not CON.Vehicles.GetDef( veh ) then veh = "jeep" end
			local e = CON.Editor.CreateVehicle( pos, veh, clampTeam( teamId ) )
			if IsValid( e ) then
				confirmed( "Vehicle spawn placed (" .. veh .. ")." )
			else
				CON.Chat( ply, "Vehicle spawn failed to create (see console)." )
			end
		end
	elseif op == EditorOperation.DELETE then
		local e = readMarker()
		if IsValid( e ) then
			e:Remove()
			confirmed( "Removed." )
		end
	elseif op == EditorOperation.MOVE then
		local e = readMarker()
		local isVehicle = IsValid( e ) and e:GetClass() == "contention_vehicle_spawn"
		local pos = okPlace( isVehicle )
		if IsValid( e ) and pos then
			e:SetPos( pos )
			e:SetAngles( angle_zero )
			if e.ReassignLink then e:ReassignLink() end
			confirmed( "Moved." )
		end
	elseif op == EditorOperation.ADJ_RADIUS then
		local e = readMarker( true )
		local sign = net.ReadBool()
		if IsValid( e ) and e.SetNWFloat then
			local r = e:GetNWFloat( "con_radius", 300 ) + ( sign and 50 or -50 )
			r = math.Clamp( r, 120, 3000 )
			e:SetNWFloat( "con_radius", r )
			CON.Chat( ply, "Capture radius: " .. math.Round( r ) )
			CON.Editor.Broadcast()
		end
	elseif op == EditorOperation.ADJ_TIME then
		local e = readMarker( true )
		local dir = net.ReadBool()
		if IsValid( e ) then
			local t = 1 / math.max( e:GetNWFloat( "con_capturespeed", 1 / CON.GetConfig( "CaptureTime", 14 ) ), 0.02 )
			t = math.Clamp( t + ( dir and 2 or -2 ), 4, 120 )
			e:SetNWFloat( "con_capturespeed", 1 / t )
			CON.Chat( ply, "Capture time: " .. math.Round( t ) .. "s" )
		end
	elseif op == EditorOperation.SPAWN_BOTS then
		if CON.GetConfig( "BotAllowed", true ) ~= true then
			CON.Chat( ply, "Bots are disabled by the BotAllowed configuration." )
			return
		end
		-- desired counts are the standing army: the count goes to ONE team
		-- (no split) and accumulates on repeated presses. CON.Bots.Sync tops
		-- the team up to that target with a 0.4s stagger per bot.
		local count = net.ReadUInt( 6 )
		local teamId = net.ReadUInt( 3 )
		if not CON.IsCombatTeam( teamId ) then
			CON.Chat( ply, "Bot spawner needs a team: Combine or Resistance." )
			return
		end
		local teamName = CON.TeamName( teamId )
		local base = CON.Bots.desired[ teamId ] or 0
		if count == 0 then
			CON.Bots.desired[ teamId ] = 0
			CON.Bots.Sync() -- kicks the surplus of that team
			CON.Chat( ply, "Bot queue for " .. teamName .. " emptied (live bots are kicked to match)." )
			return
		end
		local want = math.min( base + count, game.MaxPlayers() )
		CON.Bots.desired[ teamId ] = want
		CON.Bots.Sync()
		CON.Chat( ply, string.format( "Bots queued: +%d %s (target %d, was %d).", count, teamName, want, base ) )
	elseif op == EditorOperation.DELETE_BOTS then
		CON.Bots.desired[ CON.TEAM_COMBINE ] = 0
		CON.Bots.desired[ CON.TEAM_RESISTANCE ] = 0
		CON.Bots.Sync() -- kicks every registered bot + cancels queued spawns
		-- sweep stragglers not managed by the registry (e.g. console `bot`)
		for _, bot in ipairs( player.GetBots() ) do
			if IsValid( bot ) then bot:Kick( "Bots removed" ) end
		end
		CON.Chat( ply, "All bots removed." )
	elseif op == EditorOperation.SAVE then
		if CON.Editor.Save() then
			CON.Chat( ply, "Saved map data." )
		end
	elseif op == EditorOperation.LOAD then
		CON.Editor.LoadMapData()
		confirmed( "Attempted to load map data (see console for result)." )
	elseif op == EditorOperation.WIPE then
		CON.Editor.Wipe()
		confirmed( "All placements cleared (unsaved)." )
	elseif op == EditorOperation.RENUMBER then
		for _, cp in ipairs( CON.Register.capture ) do
			if IsValid( cp ) then cp:SetNWString( "con_name", "" ) end
		end
		renumberPoints()
		CON.Chat( ply, "Re-lettered capture points." )
	end
end )
