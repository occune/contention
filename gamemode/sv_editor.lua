-- In-game map editor: spawn points, capture points, vehicle respawn points.
-- Placement is done by looking at the ground and clicking "place" in the UI.
-- Data persists to data/contention/maps/<map>.json.

CON.Editor = {}

local function clampTeam( n )
	if n == 1 or n == 2 then return n end
	return 0
end

local OP = {
	PLACE_CAPTURE = 1,
	PLACE_SPAWN = 2,
	PLACE_VEHICLE = 3,
	DELETE = 4,
	MOVE = 5,
	ADJ_RADIUS = 6,
	ADJ_TIME = 7,
	SAVE = 8,
	LOAD = 9,
	WIPE = 10,
	RENUMBER = 11,
}

local function canEdit( ply )
	if not IsValid( ply ) then return false end
	local rule = CON.GetConfig( "EditorAllowed", "host_or_admin" )
	if rule == "everyone" then return true end
	return game.SinglePlayer() or ply:IsListenServerHost() or ply:IsAdmin()
end

function CON.Editor.CanEdit( ply )
	return canEdit( ply )
end

-- Factory -------------------------------------------------------------------
local function renumberPoints()
	local flags = CON.FlagNames
	local idx = 0
	for _, cp in ipairs( CON.Register.capture ) do
		if IsValid( cp ) and cp.GetNWString and cp:GetNWString( "con_name", "" ) == "" then
			idx = idx + 1
			cp:SetPointName( "Point " .. ( flags[ idx ] or tostring( idx ) ) )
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
	e:SetNWString( "con_vehtype", vehKey or "jalopy" )
	e:SetNWInt( "con_team", teamId or 0 )
	return e
end

local function placementPos( ply )
	local tr = CON.TraceEye( ply, 2000, { ply } )
	if not tr.Hit then return nil end
	return tr.HitPos + tr.HitNormal * 4
end

local function nearTarget( ply, filterCls )
	local tr = CON.TraceEye( ply, 1200, { ply } )
	local best, bestDist
	for _, e in ipairs( filterCls ) do
		if IsValid( e ) then
			local d = tr.HitPos:Distance( e:GetPos() )
			if bestDist == nil or d < bestDist then
				best, bestDist = e, d
			end
		end
	end
	if bestDist ~= nil and bestDist < 300 then return best end
	return nil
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
	local angEnc = function( a )
		return { p = a.pitch, y = a.yaw, r = a.roll }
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
			table.insert( vehicle, { pos = enc( e:GetPos() ), veh = e:GetNWString( "con_vehtype", "jalopy" ), team = e:GetNWInt( "con_team", 0 ) } )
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
		CON.Editor.CreateVehicle( dec( item.pos ), item.veh or "jalopy", item.team or 0 )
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
net.Receive( "con_editor_perm", function( len, ply )
	net.Start( "con_editor_perm_res" )
	net.WriteBool( canEdit( ply ) )
	net.Send( ply )
end )

net.Receive( "con_editor", function( len, ply )
	if not canEdit( ply ) then return end
	local op = net.ReadUInt( 8 )

	local function okPlace()
		local pos = placementPos( ply )
		if not pos then
			CON.Chat( ply, "Look at the ground to place here." )
			return nil
		end
		if pos:Distance( ply:GetPos() ) > 3000 then return nil end
		return pos
	end

	if op == OP.PLACE_CAPTURE then
		local pos = okPlace()
		if pos then
			local e = CON.Editor.CreateCapture( pos )
			if IsValid( e ) then CON.Chat( ply, "Capture point placed." ) end
		end
	elseif op == OP.PLACE_SPAWN then
		local teamId = net.ReadUInt( 3 )
		local pos = okPlace()
		if pos then
			CON.Editor.CreateSpawn( pos, clampTeam( teamId ) )
			CON.Chat( ply, "Spawn point placed." )
		end
	elseif op == OP.PLACE_VEHICLE then
		local veh = net.ReadString()
		local teamId = net.ReadUInt( 3 )
		local pos = okPlace()
		if pos then
			if not CON.Vehicles.GetDef( veh ) then veh = "jalopy" end
			CON.Editor.CreateVehicle( pos, veh, clampTeam( teamId ) )
			CON.Chat( ply, "Vehicle spawn placed (" .. veh .. ")." )
		end
	elseif op == OP.DELETE then
		local e = net.ReadEntity()
		if IsValid( e ) then
			e:Remove()
			CON.Chat( ply, "Removed." )
		end
	elseif op == OP.MOVE then
		local e = net.ReadEntity()
		local pos = okPlace()
		if IsValid( e ) and pos then
			e:SetPos( pos )
			e:SetAngles( angle_zero )
			if e.ReassignLink then e:ReassignLink() end
			CON.Chat( ply, "Moved." )
		end
	elseif op == OP.ADJ_RADIUS then
		local e = net.ReadEntity()
		local sign = net.ReadBool()
		if IsValid( e ) and e.SetNWFloat then
			local r = e:GetNWFloat( "con_radius", 300 ) + ( sign and 50 or -50 )
			r = math.Clamp( r, 120, 3000 )
			e:SetNWFloat( "con_radius", r )
			CON.Chat( ply, "Capture radius: " .. math.Round( r ) )
		end
	elseif op == OP.ADJ_TIME then
		local e = net.ReadEntity()
		local dir = net.ReadBool()
		if IsValid( e ) then
			local t = 1 / math.max( e:GetNWFloat( "con_capturespeed", 1 / 14 ), 0.02 )
			t = math.Clamp( t + ( dir and 2 or -2 ), 4, 120 )
			e:SetNWFloat( "con_capturespeed", 1 / t )
			CON.Chat( ply, "Capture time: " .. math.Round( t ) .. "s" )
		end
	elseif op == OP.SAVE then
		if CON.Editor.Save() then
			CON.Chat( ply, "Saved map data." )
		end
	elseif op == OP.LOAD then
		CON.Editor.LoadMapData()
		CON.Chat( ply, "Attempted to load map data (see console for result)." )
	elseif op == OP.WIPE then
		CON.Editor.Wipe()
		CON.Chat( ply, "All placements cleared (unsaved)." )
	elseif op == OP.RENUMBER then
		for _, cp in ipairs( CON.Register.capture ) do
			if IsValid( cp ) then cp:SetNWString( "con_name", "" ) end
		end
		renumberPoints()
		CON.Chat( ply, "Re-lettered capture points." )
	end
end )
