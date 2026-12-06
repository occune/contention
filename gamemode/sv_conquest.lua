-- Capture-point ownership and the server-driven objective HUD snapshot.

function CON.ResetFlags()
	for _, cp in ipairs( CON.GetCapturePoints() ) do
		cp:SetNWInt( "con_owner", 0 )
		cp:SetNWFloat( "con_progress", 0 )
		cp:SetNWBool( "con_contested", false )
		cp:SetNWInt( "con_capturing", 0 )
		cp.progressTeam = 0
	end
	if CON.BroadcastSpawnList then CON.BroadcastSpawnList() end
end

-- Capture loop ---------------------------------------------------------------
-- One fixed server timer drives every capture point. Progress state stays on
-- the entity (NW vars + progressTeam), just like the old per-entity Think.
-- Build one immutable presence snapshot per capture tick instead of
-- rescanning every player (and resolving vehicle positions) once per flag.
-- Capture points all evaluate the same world state for this tick.
local function capturePresence()
	local presence = {}
	for _, ply in ipairs( player.GetAll() ) do
		local teamId = ply:Team()
		if ply:Alive() and CON.IsCombatTeam( teamId ) and not ply:GetNWBool( "con_editing", false ) then
			local pos = ply:GetPos()
			if ply:InVehicle() then
				local vehicle = ply:GetVehicle()
				if IsValid( vehicle ) then pos = vehicle:GetPos() end
			end
			presence[ #presence + 1 ] = { team = teamId, pos = pos }
		end
	end
	return presence
end

local function processCapture( cp, presence )
	if not IsValid( cp ) then return end

	local radius = cp:GetNWFloat( "con_radius", 300 )
	local radiusSquared = radius * radius
	local pos = cp:GetPos()
	local counts = { [CON.TEAM_COMBINE] = 0, [CON.TEAM_RESISTANCE] = 0 }

	for _, entry in ipairs( presence ) do
		-- Flat squared distance ignores height and avoids allocating a Vector
		-- or taking a square root for every player/flag pair.
		local dx = entry.pos.x - pos.x
		local dy = entry.pos.y - pos.y
		if dx * dx + dy * dy <= radiusSquared then
			counts[ entry.team ] = counts[ entry.team ] + 1
		end
	end

	local a = counts[ CON.TEAM_COMBINE ]
	local b = counts[ CON.TEAM_RESISTANCE ]
	local owner = cp:GetNWInt( "con_owner", 0 )
	local progress = cp:GetNWFloat( "con_progress", 0 )

	if a > 0 and b > 0 then
		-- contested: nobody gains or loses
		cp:SetNWBool( "con_contested", true )
		return
	end
	cp:SetNWBool( "con_contested", false )

	local capturingTeam = a > 0 and CON.TEAM_COMBINE or ( b > 0 and CON.TEAM_RESISTANCE or nil )

	if capturingTeam then
		local speed = cp:GetNWFloat( "con_capturespeed", 1 / 14 )
		local count = math.min( ( a > 0 ) and a or b, CON.GetConfig( "CaptureMaxCappers", 3 ) )
		local rate = speed * ( 1 + ( count - 1 ) * 0.5 )

		if owner == capturingTeam then
			-- already ours: any leftover enemy progress is fought back
			if progress > 0 then
				progress = CON.Clamp01( progress - rate * 0.2 )
				cp:SetNWFloat( "con_progress", progress )
				if progress == 0 then
					cp.progressTeam = 0
					cp:SetNWInt( "con_capturing", 0 )
				end
			end
			return
		end

		if cp.progressTeam ~= capturingTeam then
			cp.progressTeam = capturingTeam
			progress = 0
		end

		progress = CON.Clamp01( progress + rate * 0.2 )
		cp:SetNWFloat( "con_progress", progress )
		cp:SetNWInt( "con_capturing", capturingTeam )

		if progress >= 1 then
			cp:SetNWInt( "con_owner", capturingTeam )
			progress = 0
			cp:SetNWFloat( "con_progress", 0 )
			cp.progressTeam = 0
			cp:SetNWInt( "con_capturing", 0 )
			CON.ChatAll( CON.TeamName( capturingTeam ) .. " captured " .. cp:GetNWString( "con_name", "a point" ) .. "!" )
			hook.Run( "ContentionObjectiveCaptured", cp, capturingTeam )
			if CON.BroadcastSpawnList then CON.BroadcastSpawnList() end
			local fx = EffectData()
			fx:SetOrigin( pos + Vector( 0, 0, 40 ) )
			util.Effect( "Explosion", fx )
		end
	else
		if progress > 0 then
			local decayscale = cp:GetNWFloat( "con_decayscale", 1 / 28 )
			progress = math.max( 0, progress - decayscale * 0.2 )
			cp:SetNWFloat( "con_progress", progress )
			if progress == 0 then
				cp.progressTeam = 0
				cp:SetNWInt( "con_capturing", 0 )
			end
		end
	end
end

timer.Create( "contention_capture", 0.2, 0, function()
	-- idle outside an active round: warmup must not pre-capture points on
	-- the long WAITING FOR PLAYERS hold
	if CON.Round.state ~= 1 then return end
	local points = CON.GetCapturePoints()
	if #points == 0 then return end
	local presence = capturePresence()
	for _, cp in ipairs( points ) do
		processCapture( cp, presence )
	end
end )

-- Capture HUD snapshot -------------------------------------------------------
-- Known issue 13, third attempt. Commit 06310f7 added the capture points to
-- each player PVS through `Entity:AddOriginToPVS`. This build does not
-- provide that method. The error was: "sv_conquest.lua:123: attempt to call
-- method 'AddOriginToPVS' (a nil value)", once per frame through the
-- `SetupPlayerVisibility` pass. The strip and the diamonds therefore use a
-- server-owned snapshot. Capture point markers are invisible entities with
-- no solid, and their client presence follows the PVS. That behavior
-- silently emptied the HUD list in the middle of a round ("Capture point UI
-- is completely absent...").
--
-- The snapshot carries the data that the HUD needs: position, capture point
-- letter, owner, contested state, capturing team, and quantized progress.
-- It also sends a 2-second heartbeat for players who join late. The burn
-- bar and the tick sound still read the live entity. They matter only
-- inside a zone, where the marker is necessarily networked. The remote
-- indicators (strip fill and diamond mini-bar) use this snapshot. The zone
-- spheres in `cl_flags.lua` stay entity-based (the existing PVS behavior for
-- world visuals; this change does not touch it).
util.AddNetworkString( "con_caphud" )

local capSnap = { cfg = "", last = 0 }
timer.Create( "contention_caphud_sync", 0.5, 0, function()
	-- one validated pass: the write list is built once, so a mid-tick
	-- removal can not desync the net stream against its own count
	local rows = {}
	for _, cp in ipairs( CON.GetCapturePoints() ) do
		if IsValid( cp ) then
			local name = string.upper( cp:GetNWString( "con_name", "Point ?" ) )
			-- The strip and diamond letter is the first character of the
			-- NATO word. The previous rule used the last character. That rule
			-- produced duplicates across NATO words: Alpha, Bravo, Charlie,
			-- Delta, and Echo rendered A O E A O (live report). Phonetic
			-- initials are unique, so the tiles read A B C D E.
			local ch = string.match( name, "([%a%d])[%a%d]*%s*$" )
			local pos = cp:GetPos()
			table.insert( rows, {
				x = math.Round( pos.x ), y = math.Round( pos.y ), z = math.Round( pos.z ),
				owner = cp:GetNWInt( "con_owner", 0 ),
				contested = cp:GetNWBool( "con_contested", false ),
				byte = ch and string.byte( ch ) or 0,
				capture = cp:GetNWInt( "con_capturing", 0 ),
				progress = math.floor( math.Clamp( cp:GetNWFloat( "con_progress", 0 ), 0, 1 ) * 255 + 0.5 ),
				radius = math.Round( cp:GetNWFloat( "con_radius", 300 ) ),
			} )
		end
	end

	local parts = {}
	for _, r in ipairs( rows ) do
		table.insert( parts, r.byte .. "|" .. r.owner .. "|" .. ( r.contested and 1 or 0 )
			.. "|" .. r.capture .. "|" .. r.progress .. "|" .. r.radius
			.. "|" .. r.x .. "," .. r.y .. "," .. r.z )
	end
	local cfg = table.concat( parts, "/" )
	local now = CurTime()
	if cfg ~= capSnap.cfg or now - capSnap.last > 2 then
		capSnap.cfg = cfg
		capSnap.last = now
		local count = math.min( #rows, 255 )
		net.Start( "con_caphud" )
		net.WriteUInt( count, 8 )
		for i = 1, count do
			local r = rows[ i ]
			net.WriteVector( Vector( r.x, r.y, r.z ) )
			net.WriteUInt( r.owner, 5 )
			net.WriteUInt( r.byte, 8 )
			net.WriteBool( r.contested )
			net.WriteUInt( r.capture, 8 )
			net.WriteUInt( r.progress, 8 )
			net.WriteUInt( math.Clamp( r.radius, 0, 65535 ), 16 )
		end
		net.Broadcast()
	end
end )
