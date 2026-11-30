-- HUD: tickets, timer, capture point strip, health and ammunition, vehicle
-- health, beam effects, and notices.

local beamMat = Material( "sprites/physbeam.vmt" )
local beams = {}

net.Receive( "con_fx_beam", function()
	local start = net.ReadVector()
	local endpos = net.ReadVector()
	local color = net.ReadColor()
	local life = net.ReadFloat() or 0.5
	table.insert( beams, { start = start, endPos = endpos, color = color, dieAt = CurTime() + life } )
end )

hook.Add( "PostDrawTranslucentRenderables", "contention_fx_beams", function( bDepth, bSkybox )
	if bDepth or bSkybox or #beams == 0 then return end
	local now = CurTime()
	for i = #beams, 1, -1 do
		local b = beams[ i ]
		if now >= b.dieAt then
			table.remove( beams, i )
		else
			local frac = math.Clamp( ( b.dieAt - now ) / 0.6, 0, 1 )
			local col = Color( b.color.r, b.color.g, b.color.b, 255 * frac )
			render.SetMaterial( beamMat )
			render.DrawBeam( b.start, b.endPos, 4, 0, 1, col )
		end
	end
end )

-- Capture HUD snapshot (server note in sv_conquest): capture points are
-- invisible solid-none "point" markers whose client presence is PVS-driven,
-- so part of the field can drop out of realm enumeration mid-round. The
-- strip, diamonds and their progress indicators read this list; the burn
-- bar / tick sound stay entity-based because they matter only while
-- standing inside a zone.
CON.CaptureHud = {}
net.Receive( "con_caphud", function()
	local count = net.ReadUInt( 8 )
	local list = {}
	for _ = 1, count do
		local pos = net.ReadVector()
		local owner = net.ReadUInt( 5 )
		local byte = net.ReadUInt( 8 )
		local contested = net.ReadBool()
		local capture = net.ReadUInt( 8 )
		local progress = net.ReadUInt( 8 ) / 255 -- quantized 0-255
		table.insert( list, {
			pos = pos,
			owner = owner,
			contested = contested,
			capturing = capture,
			progress = progress,
			letter = byte > 0 and string.char( byte ) or "?",
		} )
	end
	CON.CaptureHud.list = list
end )

-- notices
local notices = {}
net.Receive( "con_notify", function()
	local msg = net.ReadString()
	local life = net.ReadFloat() or 3
	table.insert( notices, { msg = msg, dieAt = CurTime() + life } )
end )

-- Opt-in per player; keep the preference across sessions.
local vehicleCrosshair = CreateClientConVar( "con_vehicle_crosshair", "0", true, false,
	"Show directional crosshairs in armed Contention vehicle seats", 0, 1 )
local debugWatermark = CreateClientConVar( "con_debug_watermark", "0", true, false,
	"Show debug build watermark on the HUD", 0, 1 )

-- hide stock HL2 HUD pieces; we draw our own
local vehicleHudInfo
hook.Add( "HUDShouldDraw", "contention_hidehud", function( name )
	if name == "CHudHealth" or name == "CHudAmmo" or name == "CHudBattery" or name == "CHudSecondaryAmmo" then
		return false
	end
	-- Keep the stock crosshair hidden in our vehicles even when the optional
	-- replacement is off; it must not defeat the player's HUD preference.
	-- Leave it enabled for the jeep passenger who fires handheld weapons.
	if name == "CHudCrosshair" and vehicleHudInfo then
		local body, kind, index = vehicleHudInfo( LocalPlayer() )
		if body and not ( kind == "jeep" and index == 2 ) then
			return false
		end
	end
end )

local function teamColor( t, a )
	local c = CON.Colors[ t ] or CON.Colors.neutral
	return Color( c.r, c.g, c.b, a or c.a )
end

local function drawCenterNotices()
	local now = CurTime()
	local y = ScrH() * 0.28
	for i = #notices, 1, -1 do
		local n = notices[ i ]
		if now >= n.dieAt then
			table.remove( notices, i )
		else
			local alpha = math.Clamp( ( n.dieAt - now ) * 2, 0, 1 ) * 255
			draw.SimpleText( n.msg, "DermaLarge", ScrW() / 2, y, Color( 255, 255, 255, alpha ), TEXT_ALIGN_CENTER )
			y = y + 34
		end
	end
end

-- Battlefield-style objective UI helpers --------------------------------------
-- Viewer-relative ownership colors: YOUR side is blue, the enemy red,
-- neutral reads white — regardless of which faction you enlisted in.
local function relColor( owner, myTeam, a )
	if owner == 0 or not CON.IsCombatTeam( owner ) then return Color( 235, 235, 235, a or 255 ) end
	if owner == myTeam then return Color( 90, 160, 255, a or 255 ) end
	return Color( 255, 90, 90, a or 255 )
end

-- The shared meter slot: one 280-wide dark backing with a 276-wide inner
-- fill inset 2px each side. Only y/tall vary per gauge; the vehicle HP,
-- tau charge and gun heat gauges draw backing+fill in one call, while
-- the welder bar's fill lives inside a multi-state branch and uses the
-- backing alone. The caller keeps its own width expression (some gauges
-- ceil, some do not).
local function meterBacking( w, y, tall )
	surface.SetDrawColor( 20, 20, 20, 180 )
	surface.DrawRect( w / 2 - 140, y, 280, tall )
end

local function drawMeter( w, y, tall, fillW, fr, fg, fb, fa )
	meterBacking( w, y, tall )
	surface.SetDrawColor( fr, fg, fb, fa )
	surface.DrawRect( w / 2 - 138, y + 2, fillW, tall - 4 )
end

-- Prose designation for the zone header: point names read "Point Alpha",
-- "Point Bravo", ... so the header carries the full NATO word ("OBJECTIVE
-- BRAVO"). The single-letter tiles (strip, diamonds) ride the server
-- snapshot's initials instead - see sv_conquest's caphud_sync comment.
local function captureDesignation( cp )
	local name = string.upper( cp:GetNWString( "con_name", "?" ) )
	return string.match( name, "([%a%d]+)%s*$" ) or "?"
end

-- The capture zone where the local player currently stands (radius plus a
-- small margin, nearest first). Shared by the burn bar and the tick sound.
local cachedCapturePoints = {}
local nextCaptureScan = 0

local function zoneTarget( lp )
	local now = CurTime()
	if now >= nextCaptureScan then
		nextCaptureScan = now + 0.25
		cachedCapturePoints = ents.FindByClass( "contention_capture_point" )
	end
	local ppos = lp:GetPos()
	local best, bestD
	for _, cp in ipairs( cachedCapturePoints ) do
		if IsValid( cp ) then
			local cpos = cp:GetPos()
			local d = Vector( ppos.x - cpos.x, ppos.y - cpos.y, 0 ):Length()
			if d <= cp:GetNWFloat( "con_radius", 300 ) + 60 and ( best == nil or d < bestD ) then
				best, bestD = cp, d
			end
		end
	end
	return best
end

-- capture ticking: a steady blip while a zone you stand in is actually
-- being worked, PAUSED while the point is contested (Battlefield-style)
timer.Create( "contention_capture_tick", 0.4, 0, function()
	local lp = LocalPlayer()
	if not IsValid( lp ) or not lp:Alive() or lp:GetNWBool( "con_editing", false ) then return end
	if CON.EditorClient and CON.EditorClient.open then return end
	if GetGlobalInt( "con_round_state", 0 ) ~= 1 then return end
	local cp = zoneTarget( lp )
	if not IsValid( cp ) then return end
	if cp:GetNWBool( "con_contested", false ) then return end
	if not CON.IsCombatTeam( cp:GetNWInt( "con_capturing", 0 ) ) then return end
	surface.PlaySound( "buttons/blip1.wav" )
end )

-- Vehicle HUD uses only registered Contention hulls and their seat backlinks.
-- The server records seat existence and occupancy on the hull. Hidden pods
-- do not reliably show their drivers to clients.
local vehicleRoles = {
	apc = { "DRIVER", "GUNNER", "PASSENGER", "PASSENGER", "PASSENGER" },
	heli = { "PILOT", "GUNNER" },
	jeep = { "DRIVER", "PASSENGER" },
}
vehicleHudInfo = function( lp )
	if not IsValid( lp ) or not lp:Alive() or lp:GetNWBool( "con_editing", false ) or not lp:InVehicle() then return end
	local seat = lp:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat:GetNWEntity( "con_vehicle" )
	if not IsValid( body ) then body = seat end
	local kind = body:GetNWString( "con_vehtype", "" )
	if kind == "jalopy" then kind = "jeep" end
	if not vehicleRoles[ kind ] then return end
	local index = math.floor( seat:GetNWFloat( "con_seatnum", 1 ) )
	local armed = ( kind == "jeep" and index == 1 ) or ( kind == "apc" and index == 2 ) or ( kind == "heli" and ( index == 1 or index == 2 ) )
	return body, kind, index, armed
end

local function drawVehicleSeats( body, kind, current, w, h )
	local roles = vehicleRoles[ kind ]
	local available = body:GetNWInt( "con_seats_available", 0 )
	local occupied = body:GetNWInt( "con_seats_occupied", 0 )
	local x, y = w - 14, h - 130 - #roles * 17
	draw.SimpleText( "VEHICLE SEATS", "DermaDefaultBold", x, y, Color( 220, 230, 240 ), TEXT_ALIGN_RIGHT )
	for i, role in ipairs( roles ) do
		local flag = 2 ^ ( i - 1 )
		local exists = bit.band( available, flag ) ~= 0
		local taken = bit.band( occupied, flag ) ~= 0
		local state = not exists and "UNAVAILABLE" or ( taken and "OCCUPIED" or "FREE" )
		local col = i == current and Color( 150, 220, 255 ) or ( not exists and Color( 130, 130, 130 ) or Color( 220, 220, 220 ) )
		draw.SimpleText( string.format( "%d  %s  %s%s", i, role, state, i == current and "  (YOU)" or "" ),
			"DermaDefaultBold", x, y + i * 17, col, TEXT_ALIGN_RIGHT )
	end
end

local function drawVehicleReticle( w, h )
	local x, y = w / 2, h / 2
	-- Direction of fire, not an impact predictor: muzzles are offset from the
	-- camera and rockets/weapon spread have their own constraints.
	for _, pass in ipairs( { { 0, 0, 0, 190, 2 }, { 235, 245, 255, 235, 0 } } ) do
		surface.SetDrawColor( pass[ 1 ], pass[ 2 ], pass[ 3 ], pass[ 4 ] )
		local t = pass[ 5 ]
		surface.DrawRect( x - 1 - t, y - 13 - t, 2 + t * 2, 8 + t * 2 )
		surface.DrawRect( x - 1 - t, y + 5 - t, 2 + t * 2, 8 + t * 2 )
		surface.DrawRect( x - 13 - t, y - 1 - t, 8 + t * 2, 2 + t * 2 )
		surface.DrawRect( x + 5 - t, y - 1 - t, 8 + t * 2, 2 + t * 2 )
	end
end

local compassLabels = { [ 0 ] = "N", [ 45 ] = "NE", [ 90 ] = "E", [ 135 ] = "SE",
	[ 180 ] = "S", [ 225 ] = "SW", [ 270 ] = "W", [ 315 ] = "NW" }
local function drawCompass( w )
	-- Source map coordinates: +X is east and +Y north. EyeAngles() is the
	-- rendered view, including the smoothed third-person vehicle camera.
	local heading = ( 90 - EyeAngles().y ) % 360
	local cx, width = w / 2, math.min( 300, w * 0.35 )
	surface.SetDrawColor( 10, 10, 10, 160 )
	surface.DrawRect( cx - width / 2, 2, width, 25 )
	for bearing = 0, 345, 15 do
		local delta = ( bearing - heading + 180 ) % 360 - 180
		if math.abs( delta ) <= 45 then
			local x = cx + delta * ( width / 90 )
			local label = compassLabels[ bearing ]
			if label then
				draw.SimpleText( label, "DermaDefaultBold", x, 5, Color( 235, 235, 235 ), TEXT_ALIGN_CENTER )
			else
				surface.SetDrawColor( 220, 220, 220, 180 )
				surface.DrawRect( x, 13, 1, 5 )
			end
		end
	end
	surface.SetDrawColor( 120, 200, 255, 255 )
	surface.DrawRect( cx - 1, 20, 2, 6 )
	draw.SimpleText( string.format( "%03d", math.floor( heading + 0.5 ) % 360 ), "DermaDefaultBold", cx, 25,
		Color( 160, 220, 255 ), TEXT_ALIGN_CENTER )
end

hook.Add( "HUDPaint", "contention_hud", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) then return end
	local w, h = ScrW(), ScrH()

	if debugWatermark:GetBool() then
		local watermark = Color( 210, 220, 230, 155 )
		draw.SimpleText( "ALPHA", "DermaDefaultBold", 14, 54, watermark, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		draw.SimpleText( lp:SteamID64(), "DermaDefault", 14, 69, watermark, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		draw.SimpleText( lp:Nick(), "DermaDefault", 14, 84, watermark, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
	end

	if not lp:GetNWBool( "con_editing", false ) then drawCompass( w ) end
	local vehicleBody, vehicleKind, seatIndex, armed = vehicleHudInfo( lp )
	if vehicleBody then
		drawVehicleSeats( vehicleBody, vehicleKind, seatIndex, w, h )
		if armed and vehicleCrosshair:GetBool() then drawVehicleReticle( w, h ) end
	end

	local roundState = GetGlobalInt( "con_round_state", 0 )

	-- waiting-for-players banner (round global 0)
	if roundState == 0 then
		local need = GetGlobalInt( "con_wait_need", 10 )
		local n1, n2 = 0, 0
		for _, p in ipairs( player.GetAll() ) do
			if p:Team() == CON.TEAM_COMBINE then n1 = n1 + 1 end
			if p:Team() == CON.TEAM_RESISTANCE then n2 = n2 + 1 end
		end
		if n1 < need or n2 < need then
			draw.SimpleText( "WAITING FOR PLAYERS", "DermaLarge", w / 2, math.max( h * 0.18, 130 ), Color( 255, 190, 90 ), TEXT_ALIGN_CENTER )
			draw.SimpleText( string.format( "Combine %d/%d    Resistance %d/%d  -  round timer starts when both sides are filled",
				n1, need, n2, need ), "DermaDefault", w / 2, math.max( h * 0.18, 130 ) + 30, Color( 220, 220, 220 ), TEXT_ALIGN_CENTER )
		end
	end

	-- round over banner
	if roundState == 2 then
		local winner = GetGlobalInt( "con_round_winner", 0 )
		local col = winner == 0 and CON.Colors.neutral or CON.Colors[ winner ]
		draw.SimpleText( winner == 0 and "ROUND OVER" or ( CON.TeamName( winner ) .. " VICTORY" ), "DermaLarge", w / 2, math.max( h * 0.18, 130 ), Color( col.r, col.g, col.b ), TEXT_ALIGN_CENTER )
		draw.SimpleText( "Next round starting soon...", "DermaDefault", w / 2, math.max( h * 0.18, 130 ) + 30, Color( 220, 220, 220 ), TEXT_ALIGN_CENTER )
	end


	-- time left. The old code returned out of the WHOLE hook while the
	-- waiting state was up, which silently deleted every other HUD element
	-- with it: flag strip, objective icons, hints (live report: the capture
	-- UI was "completely missing" - most of a bot-testing session is spent
	-- holding for the population threshold). The countdown draws whenever a
	-- round end time exists. Warmup keeps the icons and the strip visible.
	local endAt = GetGlobalFloat( "con_round_endat", 0 )
	if endAt > 0 then
		local left = math.max( endAt - CurTime(), 0 )
		local mm = math.floor( left / 60 )
		local ss = math.floor( left % 60 )
		draw.SimpleText( string.format( "%02d:%02d", mm, ss ), "DermaLarge", w / 2, 40, Color( 230, 230, 230 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
	end

	local myTeam = lp:Team()
	local points = CON.CaptureHud.list or {}

	-- Battlefield-style lower-left cluster: objective ownership tiles above
	-- the two team ticket rows, sharing the same footprint as the health HUD.
	local panelX, panelW = 14, 220
	local columns = math.max( 1, math.floor( ( panelW - 16 ) / 24 ) )
	local objectiveRows = math.ceil( #points / columns )
	local panelH = 8 + objectiveRows * 24 + 34
	local panelY = h - 108 - panelH

	surface.SetDrawColor( 7, 12, 18, 190 )
	surface.DrawRect( panelX, panelY, panelW, panelH )

	-- Capture points: compact square markers, colored by current owner.
	-- A pulsing amber outline calls out contested objectives; the thin
	-- lower fill shows capture progress without adding another text label.
	for index, item in ipairs( points ) do
		local slot = index - 1
		local colIndex = slot % columns
		local rowIndex = math.floor( slot / columns )
		local x = panelX + 8 + colIndex * 24
		local y = panelY + 6 + rowIndex * 24
		local ownerCol = relColor( item.owner, myTeam, 235 )
		surface.SetDrawColor( 8, 13, 19, 235 )
		surface.DrawRect( x, y, 20, 20 )
		if item.contested then
			local pulse = 145 + 110 * math.abs( math.sin( CurTime() * 6 ) )
			surface.SetDrawColor( 255, 135, 55, pulse )
			surface.DrawOutlinedRect( x, y, 20, 20 )
		else
			surface.SetDrawColor( ownerCol.r, ownerCol.g, ownerCol.b, 245 )
			surface.DrawOutlinedRect( x, y, 20, 20 )
		end
		draw.SimpleText( item.letter, "DermaDefaultBold", x + 10, y + 9,
			Color( ownerCol.r, ownerCol.g, ownerCol.b, 245 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
		if item.progress > 0 then
			surface.SetDrawColor( relColor( item.capturing, myTeam, 245 ) )
			surface.DrawRect( x + 2, y + 17, math.max( 1, 16 * item.progress ), 2 )
		end
	end

	local ticketY = panelY + 8 + objectiveRows * 24
	for index, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		local col = teamColor( teamId, 255 )
		local y = ticketY + ( index - 1 ) * 16
		local name = string.upper( CON.TeamName( teamId ) )
		local tickets = GetGlobalInt( "con_tickets_" .. teamId, 0 )
		draw.SimpleText( name, "DermaDefaultBold", panelX + 8, y, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		draw.SimpleText( tostring( tickets ), "DermaDefaultBold", panelX + panelW - 8, y,
			col, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP )
		surface.SetDrawColor( col.r, col.g, col.b, 105 )
		surface.DrawRect( panelX + 8, y + 13, panelW - 16, 2 )
	end

	-- Battlefield-style objective icons ---------------------------------------
	-- A diamond outline with the flag letter floats over each capture point:
	-- blue = your team, red = enemy, white = neutral (viewer-relative — the
	-- same flag reads differently from each side). A distance counter sits
	-- underneath and fades out when you aim straight at the flag so it never
	-- hides a target (ADS readability). Screen-space, so the icon stays
	-- readable at any range. Sources the server snapshot (receive above):
	-- point markers are PVS-bound in the client realm and the enumeration
	-- zeroes out mid-round.
	if roundState ~= 2 then
		for _, item in ipairs( CON.CaptureHud.list or {} ) do
			local pos3 = item.pos + Vector( 0, 0, 118 )
			local tocp = pos3 - EyePos()
			local dist = tocp:Length()
			if dist > 64 then
				local scr = pos3:ToScreen()
				if scr.visible then
					local owner = item.owner
					local contested = item.contested
					local col
					if contested then
						-- flashing white: frozen fight over this flag
						local pulse = math.min( 200 + 55 * math.abs( math.sin( CurTime() * 6 ) ), 255 )
						col = Color( 255, 255, 255, pulse )
					else
						col = relColor( owner, myTeam, 230 )
					end

					-- contextual scaling: closer flags draw larger, capped
					-- so the icon never swallows the world points nearby
					local size = math.Clamp( 21000 / dist, 13, 30 )
					local x, y = scr.x, scr.y
					surface.SetDrawColor( col.r, col.g, col.b, col.a )
					-- diamond outline; the second offset pass keeps the
					-- one-pixel lines readable on bright scenes
					for p = 0, 1 do
						surface.DrawLine( x + p, y - size, x + size + p, y )
						surface.DrawLine( x + size + p, y, x + p, y + size )
						surface.DrawLine( x + p, y + size, x - size + p, y )
						surface.DrawLine( x - size + p, y, x + p, y - size )
					end

					-- aimed-at detection: dot of view and flag direction;
					-- texts dim (outline stays) when you sight the flag
					local aimed = lp:EyeAngles():Forward():Dot( tocp:GetNormalized() ) > 0.9976
					draw.SimpleText( item.letter, "DermaDefaultBold", x, y,
						Color( col.r, col.g, col.b, aimed and 120 or 255 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
					local meters = math.floor( dist / 52.49 + 0.5 )
					draw.SimpleText( meters .. "m", "DermaDefaultBold", x, y + size + 5,
						Color( col.r, col.g, col.b, aimed and 60 or 220 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )

					-- capture progress mini-bar under the meters: the burn bar
					-- is capper-only and the world halo is PVS-bound - the
					-- diamond rides the server snapshot everywhere
					if item.progress > 0 then
						local pw = math.max( 18, size * 1.4 )
						local px, py = x - pw / 2, y + size + 19
						surface.SetDrawColor( 10, 10, 10, 190 )
						surface.DrawRect( px - 1, py - 1, pw + 2, 6 )
						surface.SetDrawColor( relColor( item.capturing, myTeam, 235 ) )
						surface.DrawRect( px, py, math.ceil( pw * item.progress ), 4 )
					end
				end
			end
		end
	end

	-- Capture "burn" bar -------------------------------------------------------
	-- Standing inside a capture zone raises a segmented center-top bar: the
	-- header names the state (CAPTURING / NEUTRALIZING / CONTESTED), the
	-- track renders the OWNER's color behind the capping team's fill —
	-- viewer-relative, so taking an enemy flag burns from red to blue in
	-- your view. A contested point freezes the fill (and the tick sound).
	if roundState == 1 and lp:Alive() then
		local cp = zoneTarget( lp )
		if IsValid( cp ) then
			local owner = cp:GetNWInt( "con_owner", 0 )
			local contested = cp:GetNWBool( "con_contested", false )
			local capturing = cp:GetNWInt( "con_capturing", 0 )
			local progress = cp:GetNWFloat( "con_progress", 0 )
			local designation = captureDesignation( cp )

			local header, hcol
			if contested then
				header, hcol = "CONTESTED OBJECTIVE " .. designation, Color( 255, 95, 95 )
			elseif CON.IsCombatTeam( capturing ) and capturing == myTeam then
				header, hcol = "CAPTURING OBJECTIVE " .. designation, Color( 120, 180, 255 )
			elseif CON.IsCombatTeam( capturing ) then
				header, hcol = "NEUTRALIZING OBJECTIVE " .. designation, Color( 255, 120, 120 )
			else
				header, hcol = "OBJECTIVE " .. designation, Color( 235, 235, 235 )
			end

			local bw, bh = 380, 22
			local bx, by = w / 2 - bw / 2, math.max( h * 0.16, 140 )
			draw.SimpleText( header, "Trebuchet24", w / 2, by - 24, hcol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )

			surface.SetDrawColor( 12, 12, 12, 190 )
			surface.DrawRect( bx, by, bw, bh )

			-- segmented track: owner color behind, capping team in front.
			-- Capture data carries no separate drain phase (progress decays
			-- in place), so a lost zone reads as the fill shrinking, then
			-- recoloring — not a two-stage red-to-white-to-blue pipeline.
			local track = relColor( owner, myTeam, 80 )
			local fill = relColor( capturing, myTeam, 235 )
			local segs, gap = 20, 2
			local segW = ( bw - 8 - ( segs - 1 ) * gap ) / segs
			local filled = math.floor( progress * segs + 0.5 )
			for i = 0, segs - 1 do
				local sx = bx + 4 + i * ( segW + gap )
				surface.SetDrawColor( track.r, track.g, track.b, track.a )
				surface.DrawRect( sx, by + 4, segW, bh - 8 )
				if i < filled then
					surface.SetDrawColor( fill.r, fill.g, fill.b, fill.a )
					surface.DrawRect( sx, by + 4, segW, bh - 8 )
				end
			end

			if contested then
				surface.SetDrawColor( 255, 95, 95, 150 )
				surface.DrawOutlinedRect( bx, by, bw, bh )
			end
		end
	end

	-- class & deploy hint
	local eliteId = lp:GetNWString( "con_elite", "" )
	local classId = eliteId ~= "" and eliteId or lp:GetNWString( "con_class", "assault" )
	local cls = CON.GetClassOrDefault( classId )
	draw.SimpleText( "Class: " .. cls.name .. "   [F4] Deploy menu", "DermaDefault", 14, h - 44, Color( 200, 200, 200, 180 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )

	if not lp:Alive() then
		local diedAt = lp:GetNWFloat( "con_diedat", 0 )
		local respawnAfter = CON.GetConfig( "RespawnMenuDelay", 10 )
		local left2 = math.max( respawnAfter - ( CurTime() - diedAt ), 0 )
		if diedAt > 0 and left2 > 0 then
			draw.SimpleText( string.format( "Deploy menu in %.1f...", left2 ), "DermaLarge", w / 2, h * 0.5, Color( 255, 220, 160 ), TEXT_ALIGN_CENTER )
		else
			draw.SimpleText( "Choose a spawn point and DEPLOY in the [F4] menu", "DermaDefault", w / 2, h * 0.5, Color( 255, 220, 160 ), TEXT_ALIGN_CENTER )
		end
	end

	-- Stimulant tooltip ---------------------------------------------------------
	-- One function reads every stimulant value. The old draw lived in the SWEP
	-- and ran only while the player held the stimulant. A weapon swap or a
	-- vehicle entry therefore removed the only indicator of an active boost.
	-- The server `con_stim` network variable spans the full active window:
	--   * stimulant active       -> "STIMULANT ACTIVE - x.xs" and a duration bar
	--   * stimulant held, idle   -> ready or recharging text at the same spot
	if lp:Alive() then
		local active = lp:GetNWBool( "con_stim", false )
		local wep = lp:GetActiveWeapon()
		local holding = IsValid( wep ) and wep:GetClass() == "contention_stim"
		if active or holding then
			local col = Color( 150, 220, 255, 255 )
			if active then
				local left = math.max( lp:GetNWFloat( "con_stimends", 0 ) - CurTime(), 0 )
				local frac = math.Clamp( left / math.max( CON.GetConfig( "StimDuration", 8 ), 0.01 ), 0, 1 )
				draw.SimpleText( "STIMULANT ACTIVE - " .. string.format( "%.1fs", left ), "DermaDefaultBold", w / 2, h - 170, col, TEXT_ALIGN_CENTER )
				surface.SetDrawColor( 20, 20, 20, 180 )
				surface.DrawRect( w / 2 - 120, h - 154, 240, 8 )
				surface.SetDrawColor( 90, 200, 255, 230 )
				surface.DrawRect( w / 2 - 118, h - 152, 236 * frac, 4 )
			else
				local left = math.max( lp:GetNWFloat( "con_stimready", 0 ) - CurTime(), 0 )
				draw.SimpleText( left > 0 and ( "Stimulant: recharging - " .. string.format( "%.1fs", left ) ) or "Stimulant: ready",
					"DermaDefaultBold", w / 2, h - 170, col, TEXT_ALIGN_CENTER )
			end
		end
	end

	drawCenterNotices()

	-- Ammunition and vehicle status
	if lp:InVehicle() then
		local seat = lp:GetVehicle()
		local body = IsValid( vehicleBody ) and vehicleBody or seat:GetNWEntity( "con_vehicle" )
		if not IsValid( body ) then body = seat end
		local hp = body:GetNWFloat( "con_vhp", 0 )
		local maxhp = body:GetNWFloat( "con_vhpmax", 1 )
		if hp > 0 or body:GetClass() ~= "prop_vehicle_jeep" then
			drawMeter( w, h - 108, 20, 276 * math.Clamp( hp / math.max( maxhp, 1 ), 0, 1 ), 90, 190, 255, 230 )
			draw.SimpleText( "VEHICLE " .. tostring( math.ceil( hp ) ) .. " / " .. tostring( math.ceil( maxhp ) ), "DermaDefault", w / 2, h - 98, Color( 255, 255, 255 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
		end

		if body:GetNWBool( "con_tau", false ) then
			local charge = body:GetNWFloat( "con_taucharge", 0 )
			drawMeter( w, h - 82, 14, 276 * charge, 130 + 120 * charge, 210, 255, 200 )
		end

		-- gun heat bar (BF4-style, request: "a heat bar for both APC and
		-- Jeep akin to a Welding Tool one"): the server books a quantized
		-- 0-1 gauge + lock flag onto the seat that fires (jeep hull, APC or
		-- helicopter gunner pod), so this read needs no binding
		-- beyond the seat itself. Negative default = this seat carries
		-- no gun (pilot/passenger seats here stay silent).
		local heat = seat:GetNWFloat( "con_veheat", -1 )
		if heat >= 0 then
			if seat:GetNWBool( "con_veheatlocked", false ) then
				-- venting: solid red slot, pulsing, with the state inside
				local flash = 100 + 155 * ( 0.5 + 0.5 * math.sin( CurTime() * 12 ) )
				drawMeter( w, h - 66, 14, 276, 255, 60, 40, flash )
				draw.SimpleText( "OVERHEAT - VENTING", "DermaDefaultBold", w / 2, h - 59,
					Color( 255, 190, 180 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
			else
				-- green -> amber -> red ramp (amber lands at 60%)
				local frac = math.Clamp( heat, 0, 1 )
				local r, g
				if frac < 0.6 then
					r, g = 90 + 165 * frac / 0.6, 200
				else
					r, g = 255, 200 - 160 * ( frac - 0.6 ) / 0.4
				end
				drawMeter( w, h - 66, 14, math.ceil( 276 * frac ), r, g, 60, 230 )
			end
		end
	end

	if not lp:InVehicle() or ( vehicleKind == "jeep" and seatIndex == 2 ) then
		local wep = lp:GetActiveWeapon()
		if IsValid( wep ) then
			local clip = wep:Clip1()
			local at = wep:GetPrimaryAmmoType()
			local reserve = ( at and at >= 0 ) and lp:GetAmmoCount( at ) or nil
			-- Named pool: magazine-fed weapons and engine classes (their
			-- ammunition table is real). Clip-only kits (the vanilla medical
			-- kit has an empty ammunition name) draw the bare clip, so they
			-- never read a pool that they do not use. They also show no
			-- reload hint because the kit regenerates itself.
			local named = wep.Primary == nil or ( wep.Primary.Ammo ~= nil and wep.Primary.Ammo ~= "" )
			if clip >= 0 then
				if named and reserve then
					draw.SimpleText( clip .. " / " .. reserve, "DermaLarge", w - 20, h - 60, Color( 230, 230, 230 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM )

					-- reload help (mag-fed weapons only)
					local clipMax = math.max( wep:GetMaxClip1(), 1 )
					if clip <= math.ceil( clipMax * 0.25 ) and reserve > 0 then
						draw.SimpleText( "LOW AMMUNITION — press R", "DermaDefaultBold", w / 2, h - 140, Color( 255, 180, 60 ), TEXT_ALIGN_CENTER )
					end
				else
					draw.SimpleText( tostring( clip ), "DermaLarge", w - 20, h - 60, Color( 230, 230, 230 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM )
				end
			elseif wep:GetClass() == "weapon_frag" and reserve then
				-- Engine sidearm without a magazine: the reserve is the
				-- count. Only the grenade opts in. Utility SWEPs without
				-- ammunition report an invalid ammunition type, so a bare
				-- count there would show the reserve of another weapon
				-- (build 55 diagnostic).
				draw.SimpleText( tostring( reserve ), "DermaLarge", w - 20, h - 60, Color( 230, 230, 230 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM )
			end
		end

		-- health/armor bars bottom-left
		local hp = lp:Health()
		local MaxHealth = lp:GetMaxHealth()
		local hpCol = hp <= 30 and Color( 255, 70, 70 ) or Color( 140, 230, 120 )
		surface.SetDrawColor( 20, 20, 20, 180 )
		surface.DrawRect( 14, h - 92, 220, 18 )
		surface.SetDrawColor( hpCol.r, hpCol.g, hpCol.b, 230 )
		surface.DrawRect( 16, h - 90, 216 * math.Clamp( hp / math.max( MaxHealth, 1 ), 0, 1 ), 14 )
		draw.SimpleText( "HP " .. hp, "DermaDefault", 24, h - 86, Color( 10, 10, 10 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )

		local armor = lp:Armor()
		if armor > 0 then
			surface.SetDrawColor( 20, 20, 20, 180 )
			surface.DrawRect( 14, h - 68, 220, 14 )
			surface.SetDrawColor( 90, 150, 255, 220 )
			surface.DrawRect( 16, h - 66, 216 * math.Clamp( armor / 100, 0, 1 ), 10 )
		end
	end
end )

-- Weld tool HUD: while the engineer welds, waits out one of the tool's
-- two rests (WELD COOLDOWN between sessions, TOOL COOLDOWN after
-- overheating), or holds at a full target, the repair-bar slot shows
-- the state - same geometry as the in-vehicle bar, filled in the
-- TARGET's viewer-relative ownership color.
hook.Add( "HUDPaint", "contention_welder_hud", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) or lp:InVehicle() then return end
	local wep = lp:GetActiveWeapon()
	if not IsValid( wep ) or wep:GetClass() ~= "contention_welder" then return end
	local welding = lp:GetNWBool( "con_welding", false )
	local cooling = lp:GetNWBool( "con_weldcool", false )
	local hottool = lp:GetNWBool( "con_weldhot", false )
	local fulltarg = lp:GetNWBool( "con_weldfull", false )
	if not welding and not cooling and not hottool and not fulltarg then return end
	local target = lp:GetNWEntity( "con_weldtarget" )
	if not IsValid( target ) then return end

	local w, h = ScrW(), ScrH()
	local hp, max, label, owner
	if target:GetClass() == "npc_turret_floor" then
		hp = target:Health() or 0
		max = math.max( target:GetMaxHealth(), 1 )
		label = "REPAIR TURRET "
		owner = target:GetNWInt( "con_owner", 0 )
	else
		hp = target:GetNWFloat( "con_vhp", 0 )
		max = math.max( target:GetNWFloat( "con_vhpmax", 1 ), 1 )
		label = "REPAIR "
		owner = target:GetNWInt( "con_owner", 0 )
	end

	-- same meter slot as the in-vehicle bars: unconditional backing first
	-- (the cooldown states draw their own text over it), the fill only in
	-- the repair branch below
	meterBacking( w, h - 108, 20 )

	if cooling then
		-- WELD COOLDOWN: the between-session tool rest, with its own
		-- name and a real countdown (nothing to do with combat - the
		-- "TARGET IN COMBAT" rule was removed, and no hull carries any
		-- weld rest anymore)
		local coolEnd = lp:GetNWFloat( "con_weldcoolend", 0 )
		local secs = math.max( coolEnd - CurTime(), 0 )
		draw.SimpleText( string.format( "WELD COOLDOWN - %.1fs", secs ), "DermaDefault", w / 2, h - 98,
			Color( 255, 170, 90 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
	elseif hottool then
		-- the operator's tool rest: TOOL COOLDOWN after 10s of actual
		-- welding (own name, own clock - distinct from WELD COOLDOWN)
		local hotEnd = lp:GetNWFloat( "con_weldhotend", 0 )
		local secs = math.max( hotEnd - CurTime(), 0 )
		draw.SimpleText( string.format( "TOOL COOLDOWN - %.1fs", secs ), "DermaDefault", w / 2, h - 98,
			Color( 255, 150, 70 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
	elseif fulltarg then
		-- the "trying to repair a full vehicle" tooltip: replaces the
		-- old dead hold, where the weld state engaged, the hp
		-- pre-check bailed, and nothing at all showed on screen
		draw.SimpleText( "TARGET AT FULL HEALTH", "DermaDefault", w / 2, h - 98,
			Color( 200, 200, 200 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
	else
		local frac = math.Clamp( hp / max, 0, 1 )
		local col = relColor( owner, lp:Team(), 230 )
		surface.SetDrawColor( col.r, col.g, col.b, 230 )
		surface.DrawRect( w / 2 - 138, h - 106, 276 * frac, 16 )
		draw.SimpleText( label .. tostring( math.ceil( hp ) ) .. " / " .. tostring( math.ceil( max ) ),
			"DermaDefault", w / 2, h - 98, Color( 255, 255, 255 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
	end
end )

net.Receive( "con_overwatch_vo", function()
	local path = net.ReadString()
	if not isstring( path ) or path == "" then return end
	if file and file.Exists and not file.Exists( "sound/" .. path, "GAME" ) then return end
	surface.PlaySound( path )
end )

-- ready banner when HUD finishes loading
hook.Add( "InitPostEntity", "contention_hud_ready", function()
	print( "[Contention] HUD online." )
end )
