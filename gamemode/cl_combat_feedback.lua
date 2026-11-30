-- Server-confirmed combat feedback: a bounded kill feed and brief BF-style
-- hitmarker. No client trace is treated as proof that damage actually landed.
local showHitmarker = CreateClientConVar( "con_hitmarker", "1", true, false, "Show confirmed hitmarkers", 0, 1 )
local hitSound = CreateClientConVar( "con_hitmarker_sound", "1", true, false, "Play a sound for confirmed hits", 0, 1 )
local notices = {}
local markerUntil, killUntil, nextSound = 0, 0, 0
local FEED_LIFE, MAX_NOTICES = 6, 5

net.Receive( "con_combat_death", function()
	local entry = {
		killer = net.ReadString(),
		killerTeam = net.ReadUInt( 2 ),
		weapon = net.ReadString(),
		victim = net.ReadString(),
		victimTeam = net.ReadUInt( 2 ),
		expires = CurTime() + FEED_LIFE,
	}
	table.insert( notices, 1, entry )
	while #notices > MAX_NOTICES do table.remove( notices ) end
end )

net.Receive( "con_combat_hit", function()
	local killed = net.ReadBool()
	local now = CurTime()
	if killed then
		killUntil = now + 0.35
		markerUntil = killUntil
	else
		markerUntil = math.max( markerUntil, now + 0.18 )
	end
	if hitSound:GetBool() and now >= nextSound then
		surface.PlaySound( "buttons/button15.wav" )
		nextSound = now + 0.075
	end
end )

-- The base gamemode's HUDPaint invokes this hook; our feed owns the same
-- channel and must not draw on top of a stock death notice.
hook.Add( "DrawDeathNotice", "contention_hide_stock_deathnotice", function() return true end )

local function relativeColor( teamId, myTeam, alpha )
	if not CON.IsCombatTeam( teamId ) or not CON.IsCombatTeam( myTeam ) then return Color( 225, 230, 232, alpha ) end
	if teamId == myTeam then return Color( 101, 168, 255, alpha ) end
	return Color( 255, 154, 60, alpha )
end

local function textWidth( text, font )
	surface.SetFont( font )
	return surface.GetTextSize( text )
end

-- Right-aligned kill feed, styled like the concept's top-right stack:
-- one dark row with the killer's team as a thin left accent. Exactly one
-- DrawRect per row keeps the bounded-feed regression test honest.
local function drawFeed( w, myTeam )
	local now = CurTime()
	local hasHud = CON.Hud ~= nil
	local s = hasHud and CON.Hud.Scale() or math.Clamp( ScrH() / 960, 0.7, 2.8 )
	if hasHud then CON.Hud.EnsureFonts( s ) end
	local nameFont = hasHud and "ConHUD_name" or "DermaDefaultBold"
	local labelFont = hasHud and "ConHUD_small" or "DermaDefaultBold"
	local rowH = 27 * s
	local gap = 5 * s
	local panelW = math.min( 384 * s, w * 0.45 )
	local right = w - 36 * s
	local left = right - panelW
	local top = 40 * s

	for i = #notices, 1, -1 do
		if now >= notices[ i ].expires then table.remove( notices, i ) end
	end
	for i, entry in ipairs( notices ) do
		local alpha = math.floor( 230 * math.Clamp( ( entry.expires - now ) / 0.8, 0, 1 ) )
		local y = top + ( i - 1 ) * ( rowH + gap )
		surface.SetDrawColor( 6, 11, 16, alpha * 0.82 )
		surface.DrawRect( left, y, panelW, rowH )

		local accent = relativeColor( entry.killerTeam, myTeam, alpha )
		surface.SetDrawColor( accent )
		for ax = 0, math.max( 1, math.floor( 3 * s ) ) - 1 do
			surface.DrawLine( left + ax, y, left + ax, y + rowH )
		end

		local victimWidth = math.min( textWidth( entry.victim, nameFont ), panelW * 0.32 )
		local weapon = "[" .. entry.weapon .. "]"
		local weaponWidth = math.min( textWidth( weapon, labelFont ), panelW * 0.26 )
		local killerWidth = math.min( textWidth( entry.killer, nameFont ), panelW * 0.32 )

		local midY = y + rowH / 2
		local function feedText( text, font, x, width, color, align, clipL, clipR )
			if width <= 0 or clipR <= clipL then return end
			render.SetScissorRect( clipL, y, clipR, y + rowH, true )
			draw.SimpleText( text, font, x, midY, color, align, TEXT_ALIGN_CENTER )
			render.SetScissorRect( 0, 0, 0, 0, false )
		end

		feedText( entry.victim, nameFont, right - 12 * s, victimWidth,
			relativeColor( entry.victimTeam, myTeam, alpha ), TEXT_ALIGN_RIGHT,
			right - 12 * s - victimWidth, right - 12 * s )
		feedText( weapon, labelFont, left + panelW / 2, weaponWidth,
			Color( 219, 232, 242, alpha ), TEXT_ALIGN_CENTER,
			left + panelW / 2 - weaponWidth / 2, left + panelW / 2 + weaponWidth / 2 )
		if killerWidth > 0 then
			feedText( entry.killer, nameFont, left + 14 * s, killerWidth,
				relativeColor( entry.killerTeam, myTeam, alpha ), TEXT_ALIGN_LEFT,
				left + 14 * s, left + 14 * s + killerWidth )
		end
	end
end

local MARKER_STROKES = {
	{ -13, -13, -6, -6 },
	{ 13, -13, 6, -6 },
	{ -13, 13, -6, 6 },
	{ 13, 13, 6, 6 },
}

local function drawMarker( w, h )
	local now = CurTime()
	if not showHitmarker:GetBool() or now >= markerUntil then return end
	local alpha = math.floor( 255 * math.Clamp( ( markerUntil - now ) / 0.1, 0, 1 ) )
	local killed = now < killUntil
	local r, g, b = 245, killed and 80 or 245, killed and 70 or 245
	local x, y = w / 2, h / 2
	-- Four short diagonal strokes leave the exact screen center unobstructed.
	for _, stroke in ipairs( MARKER_STROKES ) do
		surface.SetDrawColor( 0, 0, 0, alpha * 0.75 )
		for dx = -1, 1 do
			for dy = -1, 1 do
				surface.DrawLine( x + stroke[ 1 ] + dx, y + stroke[ 2 ] + dy, x + stroke[ 3 ] + dx, y + stroke[ 4 ] + dy )
			end
		end
		surface.SetDrawColor( r, g, b, alpha )
		surface.DrawLine( x + stroke[ 1 ], y + stroke[ 2 ], x + stroke[ 3 ], y + stroke[ 4 ] )
	end
end

hook.Add( "HUDPaint", "contention_combat_feedback", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) then return end
	if lp:GetNWBool( "con_editing", false ) then return end
	drawFeed( ScrW(), lp:Team() )
	drawMarker( ScrW(), ScrH() )
end )
