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
	if teamId == myTeam then return Color( 110, 180, 255, alpha ) end
	return Color( 255, 110, 100, alpha )
end

local function textWidth( text )
	surface.SetFont( "DermaDefaultBold" )
	return surface.GetTextSize( text )
end

local function clippedRight( text, right, y, width, color )
	if width <= 0 then return end
	render.SetScissorRect( math.max( right - width, 0 ), y, math.min( right, ScrW() ), y + 20, true )
	draw.SimpleText( text, "DermaDefaultBold", right - width, y + 10, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )
	render.SetScissorRect( 0, 0, 0, 0, false )
end

local function drawFeed( w, myTeam )
	local now = CurTime()
	local maxName = math.min( 170, w * 0.25 )
	local maxWeapon = math.min( 120, w * 0.19 )
	for i = #notices, 1, -1 do
		if now >= notices[ i ].expires then table.remove( notices, i ) end
	end
	for i, entry in ipairs( notices ) do
		local alpha = math.floor( 230 * math.Clamp( ( entry.expires - now ) / 0.8, 0, 1 ) )
		local victimWidth = math.min( textWidth( entry.victim ), maxName )
		local weapon = "[" .. entry.weapon .. "]"
		local weaponWidth = math.min( textWidth( weapon ), maxWeapon )
		local killerWidth = math.min( textWidth( entry.killer ), maxName )
		local gap = 8
		local right, y = w - 16, 72 + ( i - 1 ) * 23
		local total = victimWidth + weaponWidth + 2 * gap + ( killerWidth > 0 and ( killerWidth + gap ) or 0 )
		surface.SetDrawColor( 20, 26, 32, alpha * 0.8 )
		surface.DrawRect( right - total - 6, y, total + 12, 20 )
		clippedRight( entry.victim, right, y, victimWidth, relativeColor( entry.victimTeam, myTeam, alpha ) )
		right = right - victimWidth - gap
		clippedRight( weapon, right, y, weaponWidth, Color( 225, 230, 232, alpha ) )
		if killerWidth > 0 then
			right = right - weaponWidth - gap
			clippedRight( entry.killer, right, y, killerWidth, relativeColor( entry.killerTeam, myTeam, alpha ) )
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
