-- HUD: compass and round clock, objectives, tickets and minimap, the reticle
-- capture bar, health and ammunition, vehicle health, beam effects, notices.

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
-- strip, diamonds and their progress indicators read this list; the reticle
-- capture bar / tick sound stay entity-based because they matter only while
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
		local radius = net.ReadUInt( 16 )
		table.insert( list, {
			pos = pos,
			owner = owner,
			contested = contested,
			capturing = capture,
			progress = progress,
			radius = radius,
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

-- hide stock HL2 HUD pieces; we draw our own. Hiding CHudWeaponSelection
-- also disables the engine's weapon-switch commands, so the bind handler
-- below owns slot, scroll and last-weapon switching.
local vehicleHudInfo
hook.Add( "HUDShouldDraw", "contention_hidehud", function( name )
	if name == "CHudHealth" or name == "CHudAmmo" or name == "CHudBattery"
		or name == "CHudSecondaryAmmo" or name == "CHudWeaponSelection" then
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

-- Battlefield-style HUD theme -----------------------------------------------
-- The concept mockup (docs/hud-mockup.svg) is authored at 1920x1080. Live
-- positions scale from screen height so the modules keep their proportions
-- and stay pinned to the screen edges at other resolutions. The 960 divisor
-- gives 1080p a 1.125x pass: the concept's panel geometry is sound, but its
-- 8-13px labels read too small at a normal viewing distance.
function CON.HudScale()
	return math.Clamp( ScrH() / 960, 0.7, 2.8 )
end

local hudFontSpecs = {
	tiny = { 13, 700 },
	small = { 15, 700 },
	label = { 16, 700 },
	name = { 20, 700 },
	cond = { 20, 700 },
	num = { 24, 700 },
	weapon = { 28, 700 },
	big = { 42, 700 },
	ammo = { 60, 700 },
}
local hudFontScale
local function ensureHudFonts( scale )
	local bucket = math.floor( scale * 100 + 0.5 )
	if hudFontScale == bucket then return end
	hudFontScale = bucket
	for name, spec in pairs( hudFontSpecs ) do
		surface.CreateFont( "ConHUD_" .. name, {
			font = "Roboto",
			size = math.max( 7, math.floor( spec[ 1 ] * scale + 0.5 ) ),
			weight = spec[ 2 ],
			extended = true,
		} )
	end
end

local function hudText( text, font, x, y, color, alignX, alignY )
	ensureHudFonts( CON.HudScale() )
	draw.SimpleText( text, "ConHUD_" .. font, x, y, color,
		alignX or TEXT_ALIGN_LEFT, alignY or TEXT_ALIGN_TOP )
end

-- Angular BF-style panel. `side` names the edge that carries the cut corners:
-- "left" cuts the right edge (bottom-left module), "right" cuts the left edge
-- (bottom-right player panel) and "top" cuts both upper corners (squad panel).
local function hudPanel( x, y, w, h, cut, side, fill, border )
	local pts
	if side == "right" then
		pts = {
			{ x = x + cut, y = y },
			{ x = x + w, y = y },
			{ x = x + w, y = y + h },
			{ x = x, y = y + h },
			{ x = x, y = y + h - cut },
			{ x = x, y = y + cut },
		}
	elseif side == "top" then
		pts = {
			{ x = x + cut, y = y },
			{ x = x + w - cut, y = y },
			{ x = x + w, y = y + cut },
			{ x = x + w, y = y + h },
			{ x = x, y = y + h },
			{ x = x, y = y + cut },
		}
	else
		pts = {
			{ x = x, y = y },
			{ x = x + w - cut, y = y },
			{ x = x + w, y = y + cut },
			{ x = x + w, y = y + h },
			{ x = x + w - cut, y = y + h },
			{ x = x, y = y + h },
		}
	end
	draw.NoTexture()
	surface.SetDrawColor( fill )
	surface.DrawPoly( pts )
	if border then
		surface.SetDrawColor( border )
		for i = 1, #pts do
			local a, b = pts[ i ], pts[ i % #pts + 1 ]
			surface.DrawLine( a.x, a.y, b.x, b.y )
		end
	end
end

local function hudBar( x, y, w, h, frac, track, fill )
	surface.SetDrawColor( track )
	surface.DrawRect( x, y, w, h )
	frac = math.Clamp( frac, 0, 1 )
	if frac > 0 then
		surface.SetDrawColor( fill )
		surface.DrawRect( x, y, math.max( 1, w * frac ), h )
	end
end

local function teamColor( t, a )
	local c = CON.Colors[ t ] or CON.Colors.neutral
	return Color( c.r, c.g, c.b, a == nil and c.a or a )
end

-- Shared by the squad panel in cl_squads so both modules use one geometry.
CON.Hud = CON.Hud or {}
CON.Hud.Scale = CON.HudScale
CON.Hud.Panel = hudPanel
CON.Hud.Text = hudText
CON.Hud.EnsureFonts = ensureHudFonts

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
-- Viewer-relative ownership colors: YOUR side is blue, the enemy orange,
-- neutral reads white — regardless of which faction you enlisted in.
local function relColor( owner, myTeam, a )
	local alpha = a == nil and 255 or a
	if owner == 0 or not CON.IsCombatTeam( owner ) then return Color( 235, 235, 235, alpha ) end
	if owner == myTeam then return Color( 101, 168, 255, alpha ) end
	return Color( 255, 154, 60, alpha )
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
-- small margin, nearest first). Reads the server snapshot so PVS-culled
-- or NoDraw point markers still trigger the reticle bar and tick sound.
local function zoneTarget( lp )
	local ppos = lp:GetPos()
	local best, bestD
	for _, item in ipairs( CON.CaptureHud.list or {} ) do
		local dx = ppos.x - item.pos.x
		local dy = ppos.y - item.pos.y
		local d = math.sqrt( dx * dx + dy * dy )
		if d <= ( item.radius or 300 ) + 60 and ( best == nil or d < bestD ) then
			best, bestD = item, d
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
	if not cp then return end
	if cp.contested then return end
	if not CON.IsCombatTeam( cp.capturing ) then return end
	surface.PlaySound( "buttons/blip1.wav" )
end )

-- round-start ticking: one blip for each of the last five seconds before
-- the round opens. The shared countdown end time keeps every client in sync.
local countdownTickSecond = 0
timer.Create( "contention_round_countdown_tick", 0.1, 0, function()
	local endAt = GetGlobalFloat( "con_round_countdown", 0 )
	if endAt <= 0 or GetGlobalInt( "con_round_state", 0 ) ~= 0 then
		countdownTickSecond = 0
		return
	end
	local remaining = math.ceil( endAt - CurTime() )
	local firstTick = math.max( math.floor( CON.GetConfig( "RoundTickFrom", 5 ) ), 1 )
	if remaining < 1 or remaining > firstTick then
		countdownTickSecond = 0
		return
	end
	if countdownTickSecond == remaining then return end
	countdownTickSecond = remaining
	surface.PlaySound( "buttons/blip1.wav" )
end )

-- The server's ready-up lock clears human commands, but weapon prediction
-- still runs on the client. Mirror the gate here so firing and reloading do
-- not play ahead of the server and leave the viewmodel waiting on a reload
-- that never started. View angles stay untouched, so free look still works.
hook.Add( "CreateMove", "contention_roundstart_lock", function( cmd )
	if GetGlobalInt( "con_round_state", 0 ) ~= 0 then return end
	local endAt = GetGlobalFloat( "con_round_countdown", 0 )
	if endAt <= 0 or endAt <= CurTime() then return end
	cmd:ClearButtons()
	cmd:ClearMovement()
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
	local s = CON.HudScale()
	local heading = ( 90 - EyeAngles().y ) % 360
	local cx = w / 2
	local panelW, panelH = 456 * s, 31 * s
	local panelY = 20 * s
	local window = 60

	surface.SetDrawColor( 6, 11, 16, 122 )
	surface.DrawRect( cx - panelW / 2, panelY, panelW, panelH )
	surface.SetDrawColor( 184, 210, 228, 38 )
	surface.DrawRect( cx - panelW / 2, panelY + panelH, panelW, math.max( 1, s ) )

	for bearing = 0, 345, 15 do
		local delta = ( bearing - heading + 180 ) % 360 - 180
		if math.abs( delta ) <= window then
			local x = cx + delta * ( panelW / 2 / window )
			local major = bearing % 45 == 0
			surface.SetDrawColor( 184, 210, 228, major and 92 or 58 )
			surface.DrawRect( x, panelY + 3 * s, math.max( 1, s ), ( major and 8 or 6 ) * s )
		end
	end
	for bearing = 0, 315, 45 do
		local delta = ( bearing - heading + 180 ) % 360 - 180
		if math.abs( delta ) <= window then
			local x = cx + delta * ( panelW / 2 / window )
			local col = bearing == 0 and Color( 223, 234, 242, 235 ) or Color( 132, 152, 168, 235 )
			if math.abs( delta ) < 4 then col = Color( 101, 200, 255, 255 ) end
			hudText( compassLabels[ bearing ], "small", x, panelY + 13 * s,
				col, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
		end
	end

	local markerY = panelY + panelH
	draw.NoTexture()
	surface.SetDrawColor( 101, 200, 255, 255 )
	surface.DrawPoly( {
		{ x = cx, y = markerY + 9 * s },
		{ x = cx - 5 * s, y = markerY },
		{ x = cx + 5 * s, y = markerY },
	} )
	hudText( string.format( "%03d°", math.floor( heading + 0.5 ) % 360 ), "small",
		cx, markerY + 12 * s, Color( 101, 200, 255, 255 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
end

local function drawRoundClock( w )
	local endAt = GetGlobalFloat( "con_round_endat", 0 )
	if endAt <= 0 then return end
	local s = CON.HudScale()
	local left = math.max( endAt - CurTime(), 0 )
	hudText( string.format( "%02d:%02d", math.floor( left / 60 ), math.floor( left % 60 ) ),
		"big", w / 2, 86 * s, Color( 241, 247, 251, 245 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
end

-- The round-start countdown banner. A dark rectangle keeps the timer and its
-- instruction readable over bright or busy map geometry. An admin restart can
-- arm the countdown below the normal population, so only claim both sides are
-- full when they actually are.
local function drawCountdownBanner( w, h, remaining, full )
	local titleY = math.max( h * 0.18, 130 )
	local subtitleY = titleY + 30
	local title = string.format( "ROUND STARTS IN %d", remaining )
	local subtitle = full and "Both sides are full - prepare to deploy"
		or "Prepare to deploy"

	surface.SetFont( "DermaLarge" )
	local titleW = surface.GetTextSize( title )
	surface.SetFont( "DermaDefault" )
	local subtitleW, subtitleH = surface.GetTextSize( subtitle )

	local padX, padY = 26, 14
	local boxW = math.max( titleW, subtitleW ) + padX * 2
	local boxH = ( subtitleY + subtitleH + padY ) - ( titleY - padY )
	local boxX, boxY = w / 2 - boxW / 2, titleY - padY

	surface.SetDrawColor( 6, 11, 16, 190 )
	surface.DrawRect( boxX, boxY, boxW, boxH )
	surface.SetDrawColor( 255, 190, 90, 120 )
	surface.DrawOutlinedRect( boxX, boxY, boxW, boxH )

	draw.SimpleText( title, "DermaLarge", w / 2, titleY, Color( 255, 190, 90 ), TEXT_ALIGN_CENTER )
	draw.SimpleText( subtitle, "DermaDefault", w / 2, subtitleY, Color( 220, 220, 220 ), TEXT_ALIGN_CENTER )
end

-- Local tactical map: north-up, centred on the player. The scale matches the
-- mockup's 50 m / 40 px bar, so the full map covers roughly 335 m across.
local MAP_UNITS_PER_PIXEL = 52.49 * 50 / 40

local function mapPoint( pos, origin, cx, cy, scale )
	return cx + ( pos.x - origin.x ) / MAP_UNITS_PER_PIXEL * scale,
		cy - ( pos.y - origin.y ) / MAP_UNITS_PER_PIXEL * scale
end

local function drawMiniMap( x, y, size, scale, myTeam, lp )
	surface.SetDrawColor( 9, 17, 23, 245 )
	surface.DrawRect( x, y, size, size )

	surface.SetDrawColor( 158, 185, 203, 22 )
	local grid = 34 * scale
	for gx = x + grid, x + size - 1, grid do
		surface.DrawRect( gx, y, math.max( 1, scale * 0.7 ), size )
	end
	for gy = y + grid, y + size - 1, grid do
		surface.DrawRect( x, gy, size, math.max( 1, scale * 0.7 ) )
	end

	local cx, cy = x + size / 2, y + size / 2
	local origin = lp:GetPos()
	local mySquad = lp:GetNWInt( "con_squad", 0 )

	-- Teammates: squadmates read brighter than the rest of the team.
	for _, member in ipairs( player.GetAll() ) do
		if member ~= lp and IsValid( member ) and member:Team() == myTeam and member:Alive() then
			local mx, my = mapPoint( member:GetPos(), origin, cx, cy, scale )
			if mx > x and mx < x + size and my > y and my < y + size then
				local sameSquad = mySquad > 0 and member:GetNWInt( "con_squad", 0 ) == mySquad
				local dot = ( sameSquad and 3 or 2 ) * scale
				surface.SetDrawColor( 8, 18, 27, 230 )
				surface.DrawRect( mx - dot - scale, my - dot - scale, dot * 2 + 2 * scale, dot * 2 + 2 * scale )
				surface.SetDrawColor( 101, 168, 255, sameSquad and 240 or 130 )
				surface.DrawRect( mx - dot, my - dot, dot * 2, dot * 2 )
			end
		end
	end

	-- Capture points, with contested state and capture progress.
	local points = CON.CaptureHud and CON.CaptureHud.list or {}
	for index, item in ipairs( points ) do
		local mx, my = mapPoint( item.pos, origin, cx, cy, scale )
		local tile = 20 * scale
		if mx > x - tile and mx < x + size + tile and my > y - tile and my < y + size + tile then
			local owner = relColor( item.owner, myTeam, 255 )
			local accent = item.contested and Color( 255, 193, 92, 255 ) or owner
			surface.SetDrawColor( 10, 20, 29, 235 )
			surface.DrawRect( mx - tile / 2, my - tile / 2, tile, tile )
			surface.SetDrawColor( accent )
			surface.DrawOutlinedRect( mx - tile / 2, my - tile / 2, tile, tile )
			hudText( item.letter or "?", "small", mx, my - scale,
				accent, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
			if item.progress > 0 then
				local barY = my + tile / 2 + 3 * scale
				surface.SetDrawColor( 42, 29, 14, 255 )
				surface.DrawRect( mx - tile / 2, barY, tile, 2 * scale )
				surface.SetDrawColor( item.contested and Color( 255, 193, 92, 255 )
					or relColor( item.capturing, myTeam, 255 ) )
				surface.DrawRect( mx - tile / 2, barY, tile * math.Clamp( item.progress, 0, 1 ), 2 * scale )
			end
			if CON.SquadOrder and CON.SquadOrder.index == index then
				surface.SetDrawColor( 142, 224, 138, 230 )
				surface.DrawOutlinedRect( mx - tile / 2 - 2 * scale, my - tile / 2 - 2 * scale,
					tile + 4 * scale, tile + 4 * scale )
			end
		end
	end

	-- Player arrow, rotated to the rendered view (north-up map).
	local heading = math.rad( ( 90 - EyeAngles().y ) % 360 )
	local cos, sin = math.cos( heading ), math.sin( heading )
	local function turn( px, py )
		return cx + ( px * cos - py * sin ) * scale, cy + ( px * sin + py * cos ) * scale
	end
	local tipX, tipY = turn( 0, -11 )
	local rightX, rightY = turn( 7, 8 )
	local backX, backY = turn( 0, 4 )
	local leftX, leftY = turn( -7, 8 )
	draw.NoTexture()
	surface.SetDrawColor( 8, 18, 27, 255 )
	-- Two convex halves keep the notched arrow reliable on every renderer.
	surface.DrawPoly( { { x = tipX, y = tipY }, { x = rightX, y = rightY }, { x = backX, y = backY } } )
	surface.DrawPoly( { { x = tipX, y = tipY }, { x = backX, y = backY }, { x = leftX, y = leftY } } )
	local itipX, itipY = turn( 0, -8 )
	local irightX, irightY = turn( 5, 5.5 )
	local ibackX, ibackY = turn( 0, 2.5 )
	local ileftX, ileftY = turn( -5, 5.5 )
	surface.SetDrawColor( 223, 240, 255, 255 )
	surface.DrawPoly( { { x = itipX, y = itipY }, { x = irightX, y = irightY }, { x = ibackX, y = ibackY } } )
	surface.DrawPoly( { { x = itipX, y = itipY }, { x = ibackX, y = ibackY }, { x = ileftX, y = ileftY } } )

	-- North marker and 50 m scale bar.
	hudText( "N", "tiny", cx, y + 5 * scale, Color( 217, 231, 241, 235 ),
		TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
	local barX, barY = x + 12 * scale, y + size - 16 * scale
	local barW = 40 * scale
	surface.SetDrawColor( 217, 231, 241, 180 )
	surface.DrawRect( barX, barY, barW, math.max( 1, scale ) )
	surface.DrawRect( barX, barY - 3 * scale, math.max( 1, scale ), 6 * scale )
	surface.DrawRect( barX + barW - scale, barY - 3 * scale, math.max( 1, scale ), 6 * scale )
	hudText( "50 M", "tiny", barX + barW + 6 * scale, barY - 5 * scale,
		Color( 201, 216, 227, 230 ) )
end

local function drawObjectiveModule( lp, h, scale, myTeam )
	local points = CON.CaptureHud and CON.CaptureHud.list or {}
	local columns = 6
	local shown = math.min( #points, columns * 3 )
	local rows = math.max( 1, math.ceil( shown / columns ) )
	local panelX = 36 * scale
	local panelW = 276 * scale
	local panelBottom = h - 40 * scale
	local mapSize = 268 * scale
	local mapX = panelX + 4 * scale
	local mapY = panelBottom - 4 * scale - mapSize
	local dividerY = mapY - 16 * scale
	local ticketsTop = dividerY - 50 * scale
	local tileSize = 28 * scale
	local tileGap = 8 * scale
	local tileStride = 36 * scale
	local bottomRowY = ticketsTop - 6 * scale - tileSize
	local tileTop = bottomRowY - ( rows - 1 ) * tileStride
	local headerTop = tileTop - 19 * scale
	local panelTop = headerTop - 25 * scale
	local contentX = panelX + 16 * scale

	hudPanel( panelX, panelTop, panelW, panelBottom - panelTop, 14 * scale, "left",
		Color( 6, 11, 16, 225 ), Color( 217, 231, 241, 66 ) )

	-- Header: class + squad on the left, section label on the right.
	local iconX, iconY = contentX + 6 * scale, headerTop + 10 * scale
	surface.SetDrawColor( 143, 195, 255, 225 )
	surface.DrawOutlinedRect( iconX - 5 * scale, iconY - 5 * scale, 10 * scale, 10 * scale )
	surface.DrawRect( iconX - scale, iconY - 8 * scale, 2 * scale, 3 * scale )
	surface.DrawRect( iconX - scale, iconY + 5 * scale, 2 * scale, 3 * scale )
	surface.DrawRect( iconX - 8 * scale, iconY - scale, 3 * scale, 2 * scale )
	surface.DrawRect( iconX + 5 * scale, iconY - scale, 3 * scale, 2 * scale )

	local eliteId = lp:GetNWString( "con_elite", "" )
	local classId = eliteId ~= "" and eliteId or lp:GetNWString( "con_class", "assault" )
	local cls = CON.GetClassOrDefault( classId )
	hudText( string.upper( cls.name ), "cond", contentX + 22 * scale, headerTop,
		Color( 234, 242, 248, 245 ) )
	hudText( "OBJECTIVES", "small", panelX + panelW - 8 * scale, headerTop + 2 * scale,
		Color( 132, 153, 169, 235 ), TEXT_ALIGN_RIGHT )

	-- Objective tiles.
	if shown == 0 then
		hudText( "NO OBJECTIVES", "small", contentX, tileTop + 9 * scale, Color( 93, 113, 128, 220 ) )
	end
	for index = 1, shown do
		local item = points[ index ]
		local row = math.floor( ( index - 1 ) / columns )
		local col = ( index - 1 ) % columns
		local tx = contentX + col * ( tileSize + tileGap )
		local ty = tileTop + row * tileStride
		local accent = item.contested and Color( 255, 193, 92, 255 )
			or relColor( item.owner, myTeam, 255 )
		surface.SetDrawColor( item.contested and Color( 26, 18, 8, 235 ) or Color( 10, 20, 29, 235 ) )
		surface.DrawRect( tx, ty, tileSize, tileSize )
		surface.SetDrawColor( accent )
		surface.DrawOutlinedRect( tx, ty, tileSize, tileSize )
		hudText( item.letter or "?", "cond", tx + tileSize / 2, ty + tileSize / 2 - scale,
			accent, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
		if item.progress > 0 then
			local barY = ty + tileSize - 4 * scale
			surface.SetDrawColor( 42, 29, 14, 255 )
			surface.DrawRect( tx + 2 * scale, barY, tileSize - 4 * scale, 2 * scale )
			surface.SetDrawColor( item.contested and Color( 255, 193, 92, 255 )
				or relColor( item.capturing, myTeam, 255 ) )
			surface.DrawRect( tx + 2 * scale, barY,
				( tileSize - 4 * scale ) * math.Clamp( item.progress, 0, 1 ), 2 * scale )
		end
		if CON.SquadOrder and CON.SquadOrder.index == index then
			surface.SetDrawColor( 142, 224, 138, 220 )
			surface.DrawOutlinedRect( tx - 2 * scale, ty - 2 * scale, tileSize + 4 * scale, tileSize + 4 * scale )
		end
	end
	if #points > shown then
		hudText( "+" .. ( #points - shown ), "tiny",
			contentX + columns * ( tileSize + tileGap ) - tileGap, tileTop + tileSize,
			Color( 132, 153, 169, 220 ) )
	end

	-- Ticket rows.
	local startTickets = math.max( CON.GetConfig( "StartTickets", 250 ), 1 )
	for index, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		local y = ticketsTop + ( index - 1 ) * 24 * scale
		local col = teamColor( teamId, 255 )
		local tickets = GetGlobalInt( "con_tickets_" .. teamId, 0 )
		hudText( string.upper( CON.TeamName( teamId ) ), "tiny", contentX, y, col )
		hudText( tostring( tickets ), "label", contentX + 252 * scale, y - scale,
			col, TEXT_ALIGN_RIGHT )
		hudBar( contentX, y + 14 * scale, 252 * scale, 2 * scale,
			tickets / startTickets,
			Color( col.r, col.g, col.b, 70 ), Color( col.r, col.g, col.b, 200 ) )
	end

	surface.SetDrawColor( 184, 210, 228, 38 )
	surface.DrawRect( panelX, dividerY, panelW, math.max( 1, scale ) )

	-- Local map.
	drawMiniMap( mapX, mapY, mapSize, scale, myTeam, lp )
end

-- The under-reticle bar only adds information while the local player is
-- doing something: a secure owned point leaves it hidden. Keeping the state
-- decision separate also makes the four live states easy to regression-test
-- without a game client.
local function captureStatusState( owner, contested, capturing, myTeam )
	if contested then return "CONTESTED", 255, 193, 92, 255 end
	if CON.IsCombatTeam( capturing ) then
		if capturing == myTeam then return "CAPTURING", 101, 168, 255, 255 end
		return "NEUTRALIZING", 255, 154, 60, 255
	end
	if owner == myTeam then return nil end
	return "CAPTURE", 217, 231, 241, 245
end

local function drawCaptureStatus( lp, w, h, scale, myTeam )
	if not lp:Alive() then return end
	local cp = zoneTarget( lp )
	if not cp then return end

	local owner = cp.owner
	local contested = cp.contested
	local capturing = cp.capturing
	local progress = math.Clamp( cp.progress, 0, 1 )
	local letter = cp.letter or string.sub( captureDesignation( cp ), 1, 1 )
	local state, ar, ag, ab, aa = captureStatusState( owner, contested, capturing, myTeam )
	if not state then return end
	local accent = Color( ar, ag, ab, aa )

	local bw, bh = 360 * scale, 32 * scale
	local bx, by = w / 2 - bw / 2, h / 2 + 108 * scale
	surface.SetDrawColor( 6, 11, 16, 225 )
	surface.DrawRect( bx, by, bw, bh )
	surface.SetDrawColor( 217, 231, 241, 66 )
	surface.DrawOutlinedRect( bx, by, bw, bh )

	-- A diamond rather than the square used by the other objective tiles:
	-- the capture bar is a transient action prompt, not another map marker.
	local iconX, iconY = bx + 25 * scale, by + 16 * scale
	local outerR, innerR = 11 * scale, 8 * scale
	local function diamond( r )
		surface.DrawLine( iconX, iconY - r, iconX + r, iconY )
		surface.DrawLine( iconX + r, iconY, iconX, iconY + r )
		surface.DrawLine( iconX, iconY + r, iconX - r, iconY )
		surface.DrawLine( iconX - r, iconY, iconX, iconY - r )
	end
	surface.SetDrawColor( accent.r, accent.g, accent.b, 70 )
	diamond( outerR )
	draw.NoTexture()
	surface.SetDrawColor( 26, 18, 8, 240 )
	surface.DrawPoly( {
		{ x = iconX, y = iconY - innerR },
		{ x = iconX + innerR, y = iconY },
		{ x = iconX, y = iconY + innerR },
		{ x = iconX - innerR, y = iconY },
	} )
	surface.SetDrawColor( accent )
	diamond( innerR )
	hudText( letter, "small", iconX, iconY, accent,
		TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
	hudText( state, "small", bx + 42 * scale, by + 11 * scale, accent )
	hudText( "CAPTURE", "small", bx + 164 * scale, by + 11 * scale, Color( 132, 152, 168, 235 ) )
	hudBar( bx + 230 * scale, by + 14 * scale, 82 * scale, 3 * scale, progress,
		Color( 23, 35, 44, 235 ), accent )
	hudText( math.floor( progress * 100 + 0.5 ) .. "%", "small",
		bx + 338 * scale, by + 11 * scale, accent, TEXT_ALIGN_RIGHT )
end

-- HL2's stock weapons carry localization tokens in PrintName ("#HL2_Pistol").
-- Resolve them before display so the weapon panel never shows raw tokens.
local function localizedName( name )
	name = tostring( name or "" )
	if string.sub( name, 1, 1 ) == "#" then
		local key = string.sub( name, 2 )
		local phrase = language and language.GetPhrase and language.GetPhrase( key )
		name = ( phrase and phrase ~= "" and phrase ~= key ) and phrase or key
	end
	return name
end

local function weaponLabel( wep )
	if not IsValid( wep ) then return "UNARMED" end
	local name = wep.GetPrintName and wep:GetPrintName() or wep.PrintName or wep:GetClass()
	local label = string.upper( localizedName( name ) )
	-- "Contention" is the gamemode's brand on every custom weapon, not part
	-- of the weapon's identity; the panel and chips read better without it.
	return ( string.gsub( label, "^CONTENTION ", "" ) )
end

local chipAliases = {
	AMMUNITION = "AMMO",
	CROSSBOW = "XBOW",
	HEADCRAB = "SHELL",
	MEDICAL = "MEDKIT",
	RESPAWN = "BEACON",
}

local function shortWeaponLabel( wep )
	local label = weaponLabel( wep )
	if #label > 9 then label = string.match( label, "^%S+" ) or label end
	label = chipAliases[ label ] or label
	if #label > 9 then label = string.sub( label, 1, 9 ) end
	return label
end

local function weaponAmmo( lp, wep )
	if not IsValid( wep ) then return -1, nil end
	local clip = wep.Clip1 and wep:Clip1() or -1
	local ammoType = wep.GetPrimaryAmmoType and wep:GetPrimaryAmmoType() or nil
	local reserve = ( ammoType and ammoType >= 0 ) and lp:GetAmmoCount( ammoType ) or nil
	-- A Primary table without a named ammunition type has no reserve pool
	-- that the HUD can label reliably.
	if wep.Primary ~= nil and ( wep.Primary.Ammo == nil or wep.Primary.Ammo == "" ) then
		reserve = nil
	end
	return clip, reserve
end

-- Weapon slot helpers. SWEP.Slot/SlotPos are registration fields; the live
-- entity exposes the resolved values through GetSlot/GetSlotPos. Keep the
-- field fallback for mocks and engine weapons that expose only one form.
local function weaponSlot( wep )
	if not IsValid( wep ) then return 0 end
	local slot = wep.GetSlot and wep:GetSlot()
	if slot == nil then slot = wep.Slot end
	return slot or 0
end

local function weaponSlotPos( wep )
	if not IsValid( wep ) then return 0 end
	local pos = wep.GetSlotPos and wep:GetSlotPos()
	if pos == nil then pos = wep.SlotPos end
	return pos or 0
end

-- Engine slot order still sorts pickups that are not part of the class
-- loadout; the loadout itself defines the HUD key order below.
local function sortCarriedWeapons( list )
	table.sort( list, function( a, b )
		local sa, sb = weaponSlot( a ), weaponSlot( b )
		if sa ~= sb then return sa < sb end
		local pa, pb = weaponSlotPos( a ), weaponSlotPos( b )
		if pa ~= pb then return pa < pb end
		return a:GetClass() < b:GetClass()
	end )
end

local function carriedWeapons( ply )
	local list = {}
	for _, wep in ipairs( ply:GetWeapons() ) do
		if IsValid( wep ) then list[ #list + 1 ] = wep end
	end
	return list
end

local function playerClassId( ply )
	if not IsValid( ply ) then return "assault" end
	local elite = ply.GetNWString and ply:GetNWString( "con_elite", "" )
	if elite and elite ~= "" then return elite end
	local classId = ply.GetNWString and ply:GetNWString( "con_class", "" )
	if classId and classId ~= "" then return classId end
	return "assault"
end

-- The stock crossbow is locked to the engine's launcher bucket, so key
-- numbers cannot come from GetSlot. Follow the class loadout instead:
-- primary, pistol, gadgets, grenade. Anything picked up outside the loadout
-- keeps engine slot order after it.
local function orderedCarriedWeapons( ply )
	local list = carriedWeapons( ply )
	local byClass = {}
	for _, wep in ipairs( list ) do
		byClass[ wep:GetClass() ] = wep
	end
	local ordered, used = {}, {}
	if CON and CON.OrderLoadout and ply.GetNWString then
		local teamId = ( ply.Team and ply:Team() ) or 0
		local chosen = ply:GetNWString( "con_prim", "" )
		local gadget = ply:GetNWString( "con_support_gadget", "" )
		for _, class in ipairs( CON.OrderLoadout( playerClassId( ply ), teamId, chosen, gadget ) ) do
			local wep = byClass[ class ]
			if wep and not used[ wep ] then
				used[ wep ] = true
				ordered[ #ordered + 1 ] = wep
			end
		end
	end
	local rest = {}
	for _, wep in ipairs( list ) do
		if not used[ wep ] then rest[ #rest + 1 ] = wep end
	end
	sortCarriedWeapons( rest )
	for _, wep in ipairs( rest ) do ordered[ #ordered + 1 ] = wep end
	return ordered
end

local function weaponKeyFor( list, wep )
	if not IsValid( wep ) then return nil end
	for i, other in ipairs( list ) do
		if other == wep then return i end
	end
	return nil
end

-- Player:SelectWeapon is server-only; client selection goes through the
-- input library so prediction and deploy animations run normally.
local function selectWeapon( wep )
	if IsValid( wep ) then input.SelectWeapon( wep ) end
end

-- HL2's stock picker is hidden, and hud_fastswitch 0 expects a selection
-- menu. This picker follows the same loadout order as the chips.
local WEAPON_PICKER_HOLD = 1.6
local weaponPicker = { open = false, index = 1, key = 0, expires = 0 }

local function fastSwitchEnabled()
	local cv = GetConVar and GetConVar( "hud_fastswitch" )
	return cv ~= nil and cv:GetBool() and true or false
end

local function closeWeaponPicker()
	weaponPicker.open = false
	weaponPicker.index = 1
	weaponPicker.key = 0
	weaponPicker.expires = 0
end

local function selectCarriedKey( ply, key )
	local list = orderedCarriedWeapons( ply )
	local target = list[ key ]
	if IsValid( target ) then selectWeapon( target ) end
end

local function confirmWeaponPicker( ply )
	if not weaponPicker.open then return false end
	local list = orderedCarriedWeapons( ply )
	local target = list[ weaponPicker.index ]
	closeWeaponPicker()
	selectWeapon( target )
	return IsValid( target )
end

local function openWeaponPicker( ply, key )
	local list = orderedCarriedWeapons( ply )
	if key < 1 or key > #list then return false end
	weaponPicker.open = true
	weaponPicker.index = key
	weaponPicker.key = key
	weaponPicker.expires = CurTime() + WEAPON_PICKER_HOLD
	return true
end

local function pressWeaponKey( ply, key )
	if fastSwitchEnabled() then
		closeWeaponPicker()
		selectCarriedKey( ply, key )
		return
	end
	-- A second press of the same key confirms the highlighted weapon. A
	-- different key moves the highlight instead, so the picker can browse.
	if weaponPicker.open and weaponPicker.key == key then
		confirmWeaponPicker( ply )
	else
		openWeaponPicker( ply, key )
	end
end

local function moveWeaponPicker( ply, step )
	local list = orderedCarriedWeapons( ply )
	if #list == 0 then return end
	local wasOpen = weaponPicker.open
	weaponPicker.open = true
	if not wasOpen then weaponPicker.index = step > 0 and 0 or 1 end
	weaponPicker.index = ( ( weaponPicker.index - 1 + step ) % #list ) + 1
	weaponPicker.key = weaponPicker.index
	weaponPicker.expires = CurTime() + WEAPON_PICKER_HOLD
end

local function updateWeaponPicker( ply )
	if not weaponPicker.open then return end
	if fastSwitchEnabled() or not IsValid( ply ) then
		closeWeaponPicker()
		return
	end
	if ply.Alive and not ply:Alive() then
		closeWeaponPicker()
		return
	end
	if CurTime() > weaponPicker.expires then closeWeaponPicker() end
end

local function cycleCarried( ply, step )
	local list = orderedCarriedWeapons( ply )
	if #list < 2 then return end
	local active = ply:GetActiveWeapon()
	local index
	for i, wep in ipairs( list ) do
		if wep == active then index = i break end
	end
	if not index then index = step > 0 and 0 or 1 end
	local target = list[ ( ( index - 1 + step ) % #list ) + 1 ]
	selectWeapon( target )
end

local function lastCarried( ply )
	local prev = ply.GetPreviousWeapon and ply:GetPreviousWeapon()
	if IsValid( prev ) and prev:IsWeapon() and prev ~= ply:GetActiveWeapon() then
		selectWeapon( prev )
	end
end

-- A vehicle with no handheld weapons must keep the number keys and wheel
-- inert; the jeep passenger seat opts back in through the server flag.
local function canSwitchWeapons( ply )
	if not ply:InVehicle() then return true end
	return ply.GetAllowWeaponsInVehicle and ply:GetAllowWeaponsInVehicle() and true or false
end

hook.Add( "PlayerBindPress", "contention_weapon_switching", function( ply, bind, pressed )
	if not pressed or not IsValid( ply ) then return end

	-- With hud_fastswitch 0, the picker is open and a click confirms it
	-- instead of firing the highlighted weapon.
	if bind == "+attack" and weaponPicker.open then
		confirmWeaponPicker( ply )
		return true
	end

	local slot = string.match( bind, "^slot([1-9])$" )
	if slot then
		-- Contention's jeep, APC and helicopter use the number keys for
		-- seats or pods; their server handlers own those presses.
		local seatKeys = vehicleHudInfo and vehicleHudInfo( ply )
		if seatKeys then
			closeWeaponPicker()
		elseif canSwitchWeapons( ply ) then
			pressWeaponKey( ply, tonumber( slot ) )
		end
		return true
	end
	if bind == "invnext" or bind == "invprev" then
		if canSwitchWeapons( ply ) then
			local step = bind == "invnext" and 1 or -1
			if weaponPicker.open and not fastSwitchEnabled() then
				moveWeaponPicker( ply, step )
			else
				closeWeaponPicker()
				cycleCarried( ply, step )
			end
		end
		return true
	elseif bind == "lastinv" then
		closeWeaponPicker()
		if canSwitchWeapons( ply ) then lastCarried( ply ) end
		return true
	end
end )

local function drawPlayerPanel( lp, w, h, scale )
	local panelW, panelH = 360 * scale, 196 * scale
	local panelX = w - 36 * scale - panelW
	local panelY = h - 40 * scale - panelH
	local contentX = panelX + 16 * scale
	local contentW = panelW - 32 * scale

	hudPanel( panelX, panelY, panelW, panelH, 14 * scale, "right",
		Color( 7, 13, 19, 220 ), Color( 184, 210, 228, 44 ) )

	-- Health
	local hp = lp:Health()
	local maxhp = math.max( lp:GetMaxHealth(), 1 )
	local hpFrac = math.Clamp( hp / maxhp, 0, 1 )
	local hpCol = hp <= 30 and Color( 255, 101, 91, 255 ) or Color( 142, 224, 138, 255 )
	local iconX, iconY = contentX, panelY + 11 * scale
	surface.SetDrawColor( hpCol )
	surface.DrawRect( iconX, iconY + 4 * scale, 12 * scale, 4 * scale )
	surface.DrawRect( iconX + 4 * scale, iconY, 4 * scale, 12 * scale )
	hudText( "HEALTH", "small", contentX + 20 * scale, panelY + 9 * scale,
		Color( 169, 196, 211, 235 ) )
	hudText( tostring( hp ), "cond", panelX + panelW - 16 * scale, panelY + 8 * scale,
		hpCol, TEXT_ALIGN_RIGHT )
	hudBar( contentX, panelY + 34 * scale, contentW, 5 * scale, hpFrac,
		Color( 23, 35, 44, 230 ), hpCol )
	for i = 1, 9 do
		surface.SetDrawColor( 8, 16, 24, 200 )
		surface.DrawRect( contentX + contentW * i / 10, panelY + 34 * scale,
			math.max( 1, scale ), 5 * scale )
	end

	surface.SetDrawColor( 184, 210, 228, 36 )
	surface.DrawRect( contentX, panelY + 50 * scale, contentW, math.max( 1, scale ) )

	-- Weapon
	local wep = lp:GetActiveWeapon()
	local carried = orderedCarriedWeapons( lp )
	local slot = weaponKeyFor( carried, wep )
	if not slot then slot = weaponSlot( wep ) + 1 end
	local clip, reserve = weaponAmmo( lp, wep )
	local weaponName = weaponLabel( wep )
	if #weaponName > 18 then weaponName = string.sub( weaponName, 1, 18 ) end

	local tileX, tileY = contentX, panelY + 60 * scale
	local tileSize = 28 * scale
	surface.SetDrawColor( 11, 22, 34, 240 )
	surface.DrawRect( tileX, tileY, tileSize, tileSize )
	surface.SetDrawColor( 101, 168, 255, 220 )
	surface.DrawOutlinedRect( tileX, tileY, tileSize, tileSize )
	hudText( tostring( slot ), "cond", tileX + tileSize / 2, tileY + tileSize / 2,
		Color( 143, 195, 255, 255 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
	hudText( weaponName, "weapon", contentX + 38 * scale, tileY + tileSize / 2,
		Color( 242, 248, 252, 245 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )

	-- Loaded ammunition
	local clipMax = IsValid( wep ) and math.max( wep:GetMaxClip1(), 1 ) or 1
	local big, small, caption, captionCol
	if clip and clip >= 0 then
		big = tostring( clip )
		small = reserve ~= nil and ( "/ " .. reserve ) or ""
		if clip <= math.ceil( clipMax * 0.25 ) and ( reserve or 0 ) > 0 then
			caption, captionCol = "LOW AMMO — R", Color( 255, 193, 92, 235 )
		end
	elseif reserve ~= nil then
		big = tostring( reserve )
		small = ""
	else
		big, small, caption = "—", "", "NO AMMO"
		captionCol = Color( 112, 133, 148, 235 )
	end
	local ammoX = panelX + panelW - 100 * scale
	hudText( big, "ammo", ammoX, panelY + 142 * scale, Color( 241, 247, 251, 245 ),
		TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM )
	hudText( small, "cond", panelX + panelW - 12 * scale, panelY + 142 * scale,
		Color( 132, 152, 168, 235 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM )
	if caption then
		hudText( caption, "tiny", ammoX, panelY + 144 * scale, captionCol,
			TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
	end

	-- Carried weapon chips. The loadout order keeps each weapon in a fixed
	-- position while the active weapon changes. The active chip is
	-- highlighted in place.
	local chipW, chipH, chipGap = 104 * scale, 24 * scale, 8 * scale
	local chipsY = panelY + 162 * scale
	for i = 1, 3 do
		local chipX = contentX + ( i - 1 ) * ( chipW + chipGap )
		local other = carried[ i ]
		local active = IsValid( other ) and other == wep
		surface.SetDrawColor( active and Color( 101, 168, 255, 34 ) or Color( 10, 19, 27, 220 ) )
		surface.DrawRect( chipX, chipsY, chipW, chipH )
		surface.SetDrawColor( active and Color( 101, 168, 255, 190 ) or Color( 132, 152, 168, 56 ) )
		surface.DrawOutlinedRect( chipX, chipsY, chipW, chipH )
		if IsValid( other ) then
			local textCol = active and Color( 223, 238, 255, 245 ) or Color( 169, 191, 208, 235 )
			local countCol = active and Color( 143, 195, 255, 235 ) or Color( 132, 152, 168, 235 )
			surface.SetDrawColor( active and Color( 101, 168, 255, 190 ) or Color( 132, 152, 168, 120 ) )
			surface.DrawOutlinedRect( chipX + 5 * scale, chipsY + 5 * scale, 14 * scale, 14 * scale )
			hudText( tostring( i ), "tiny", chipX + 12 * scale, chipsY + 12 * scale,
				textCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
			hudText( shortWeaponLabel( other ), "tiny", chipX + 24 * scale, chipsY + 7 * scale,
				textCol )
			local otherClip, otherReserve = weaponAmmo( lp, other )
			local count = ( otherClip and otherClip >= 0 ) and otherClip or ( otherReserve or 0 )
			hudText( tostring( count ), "tiny", chipX + chipW - 7 * scale, chipsY + 7 * scale,
				countCol, TEXT_ALIGN_RIGHT )
		else
			hudText( "—", "tiny", chipX + chipW / 2, chipsY + 12 * scale,
				Color( 93, 113, 128, 200 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
		end
	end
end

-- hud_fastswitch 0 picker. The highlighted row does not switch until the
-- player clicks or presses the same key again; it closes on timeout.
local function drawWeaponPicker( lp, w, h, scale )
	if not weaponPicker.open then return end
	local list = orderedCarriedWeapons( lp )
	if #list == 0 then return end
	local rowH, rowGap = 30 * scale, 4 * scale
	local panelW = 300 * scale
	local panelH = 54 * scale + #list * ( rowH + rowGap )
	local x = w / 2 - panelW / 2
	local y = h / 2 - panelH / 2
	hudPanel( x, y, panelW, panelH, 14 * scale, "top",
		Color( 7, 13, 19, 235 ), Color( 184, 210, 228, 70 ) )
	hudText( "SELECT WEAPON", "small", x + 16 * scale, y + 14 * scale,
		Color( 169, 196, 211, 235 ) )
	hudText( "CLICK OR PRESS AGAIN", "tiny", x + panelW - 16 * scale, y + 16 * scale,
		Color( 132, 152, 168, 220 ), TEXT_ALIGN_RIGHT )
	for i, wep in ipairs( list ) do
		local rowY = y + 42 * scale + ( i - 1 ) * ( rowH + rowGap )
		local active = i == weaponPicker.index
		surface.SetDrawColor( active and Color( 101, 168, 255, 44 ) or Color( 10, 19, 27, 210 ) )
		surface.DrawRect( x + 12 * scale, rowY, panelW - 24 * scale, rowH )
		surface.SetDrawColor( active and Color( 101, 168, 255, 210 ) or Color( 132, 152, 168, 54 ) )
		surface.DrawOutlinedRect( x + 12 * scale, rowY, panelW - 24 * scale, rowH )
		hudText( tostring( i ), "cond", x + 30 * scale, rowY + rowH / 2,
			active and Color( 143, 195, 255, 255 ) or Color( 132, 152, 168, 235 ),
			TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
		hudText( shortWeaponLabel( wep ), "small", x + 48 * scale, rowY + rowH / 2,
			active and Color( 242, 248, 252, 245 ) or Color( 169, 191, 208, 235 ),
			TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )
		local clip, reserve = weaponAmmo( lp, wep )
		local count = ( clip and clip >= 0 ) and clip or ( reserve or 0 )
		hudText( tostring( count ), "small", x + panelW - 24 * scale, rowY + rowH / 2,
			active and Color( 143, 195, 255, 235 ) or Color( 132, 152, 168, 235 ),
			TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
	end
end

hook.Add( "HUDPaint", "contention_hud", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) then return end
	local w, h = ScrW(), ScrH()
	local scale = CON.HudScale()
	ensureHudFonts( scale )
	local editing = lp:GetNWBool( "con_editing", false )
	if editing or not lp:Alive() or not canSwitchWeapons( lp ) then
		closeWeaponPicker()
	else
		updateWeaponPicker( lp )
	end

	if debugWatermark:GetBool() then
		local watermark = Color( 210, 220, 230, 155 )
		draw.SimpleText( lp:SteamID64(), "DermaDefault", 14, 54, watermark, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		draw.SimpleText( lp:Nick(), "DermaDefault", 14, 69, watermark, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
	end

	if not editing then
		drawCompass( w )
		drawRoundClock( w )
	end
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
		local countdownEnd = GetGlobalFloat( "con_round_countdown", 0 )
		if countdownEnd > 0 then
			local remaining = math.max( math.ceil( countdownEnd - CurTime() ), 0 )
			drawCountdownBanner( w, h, remaining, n1 >= need and n2 >= need )
		elseif n1 < need or n2 < need then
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


	if lp:Alive() and not editing and roundState ~= 2 then
		hudText( "[F4] DEPLOY", "tiny", w / 2, 126 * scale,
			Color( 132, 152, 168, 180 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
	end

	local myTeam = lp:Team()
	if not editing then
		drawObjectiveModule( lp, h, scale, myTeam )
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
		for index, item in ipairs( CON.CaptureHud.list or {} ) do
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
						-- flashing amber: frozen fight over this flag
						local pulse = math.min( 200 + 55 * math.abs( math.sin( CurTime() * 6 ) ), 255 )
						col = Color( 255, 193, 92, pulse )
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

					-- capture progress mini-bar under the meters: the reticle
					-- bar only shows while you stand in a zone and the world
					-- halo is PVS-bound - the diamond rides the server
					-- snapshot everywhere
					if item.progress > 0 then
						local pw = math.max( 18, size * 1.4 )
						local px, py = x - pw / 2, y + size + 19
						surface.SetDrawColor( 10, 10, 10, 190 )
						surface.DrawRect( px - 1, py - 1, pw + 2, 6 )
						surface.SetDrawColor( relColor( item.capturing, myTeam, 235 ) )
						surface.DrawRect( px, py, math.ceil( pw * item.progress ), 4 )
					end
					if CON.SquadOrder and CON.SquadOrder.index == index then
						local orderCol = Color( 120, 255, 140, 240 )
						local b = size + 6
						local arm = 7
						surface.SetDrawColor( orderCol )
						surface.DrawLine( x - b, y - b, x - b + arm, y - b )
						surface.DrawLine( x - b, y - b, x - b, y - b + arm )
						surface.DrawLine( x + b, y - b, x + b - arm, y - b )
						surface.DrawLine( x + b, y - b, x + b, y - b + arm )
						surface.DrawLine( x - b, y + b, x - b + arm, y + b )
						surface.DrawLine( x - b, y + b, x - b, y + b - arm )
						surface.DrawLine( x + b, y + b, x + b - arm, y + b )
						surface.DrawLine( x + b, y + b, x + b, y + b - arm )
						local tag = CON.SquadOrder.kind == 2 and "DEFEND" or "ATTACK"
						draw.SimpleText( tag, "DermaDefaultBold", x, y - b - 3, orderCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM )
					end
				end
			end
		end
	end

	-- Capture state sits under the reticle, BF3-style. It appears only while
	-- the player is working a zone; secure owned ground leaves the reticle
	-- clear, and the persistent ownership view stays in the bottom-left
	-- module and the world diamonds.
	if roundState == 1 and not editing then
		drawCaptureStatus( lp, w, h, scale, myTeam )
	end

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


	-- Unified health + weapon panel, bottom right (docs/hud-mockup.svg).
	-- The jeep passenger keeps the infantry panel; every other vehicle seat
	-- uses the centre-bottom vehicle meters above.
	if not editing and lp:Alive()
		and ( not lp:InVehicle() or ( vehicleKind == "jeep" and seatIndex == 2 ) ) then
		drawPlayerPanel( lp, w, h, scale )
	end

	drawWeaponPicker( lp, w, h, scale )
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
