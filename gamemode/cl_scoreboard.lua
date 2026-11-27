-- Team scoreboard: session score, kills and deaths.
-- TAB uses the normal GMod scoreboard hooks, including mouse-wheel scrolling.

local board
local colors = {
	background = Color( 20, 26, 32, 245 ),
	row = Color( 35, 43, 51, 240 ),
	rowAlt = Color( 42, 50, 58, 240 ),
	text = Color( 228, 233, 236 ),
	muted = Color( 166, 180, 190 ),
	combine = Color( 90, 150, 255 ),
	resistance = Color( 255, 150, 50 ),
	neutral = Color( 175, 185, 190 ),
}

-- Clip names and class labels without slicing UTF-8 player names mid-character.
local function clippedText( panel, text, font, x, y, width, color )
	if width <= 0 then return end
	local sx, sy = panel:LocalToScreen( x, 0 )
	local canvas = panel:GetParent()
	local scroll = IsValid( canvas ) and canvas:GetParent() or nil
	if not IsValid( scroll ) then return end
	local vx, vy = scroll:LocalToScreen( 0, 0 )
	local left, top = math.max( sx, vx, 0 ), math.max( sy, vy, 0 )
	local right = math.min( sx + width, vx + scroll:GetWide(), ScrW() )
	local bottom = math.min( sy + panel:GetTall(), vy + scroll:GetTall(), ScrH() )
	if left >= right or top >= bottom then return end
	render.SetScissorRect( left, top, right, bottom, true )
	draw.SimpleText( text, font, x, y, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )
	render.SetScissorRect( 0, 0, 0, 0, false )
end

local function sortRoster( roster )
	table.sort( roster, function( a, b )
		local as, bs = a:GetNWInt( "con_score", 0 ), b:GetNWInt( "con_score", 0 )
		if as ~= bs then return as > bs end
		local ak, bk = a:GetNWInt( "con_kills", 0 ), b:GetNWInt( "con_kills", 0 )
		if ak ~= bk then return ak > bk end
		local ad, bd = a:GetNWInt( "con_deaths", 0 ), b:GetNWInt( "con_deaths", 0 )
		if ad ~= bd then return ad < bd end
		local an, bn = string.lower( a:Nick() ), string.lower( b:Nick() )
		if an ~= bn then return an < bn end
		return a:EntIndex() < b:EntIndex()
	end )
end

local function collectRosters()
	local groups = { {}, {}, {} }
	for _, ply in ipairs( player.GetAll() ) do
		if IsValid( ply ) then
			local t = ply:Team()
			local index = t == CON.TEAM_COMBINE and 1 or ( t == CON.TEAM_RESISTANCE and 2 or 3 )
			table.insert( groups[ index ], ply )
		end
	end
	for _, roster in ipairs( groups ) do sortRoster( roster ) end
	return groups
end

-- Each pane rebuilds only when its own membership or order changes.
local function rosterSignature( groups )
	local parts = {}
	for i, roster in ipairs( groups ) do
		parts[ #parts + 1 ] = "|" .. i
		for _, ply in ipairs( roster ) do
			parts[ #parts + 1 ] = ":" .. ply:EntIndex() .. "/" .. ply:UserID()
		end
	end
	return table.concat( parts )
end

-- On narrow panes, keep the score and combat columns visible before class
-- and ping. Header and rows share these positions so they cannot drift.
local function columns( width )
	if width < 230 then
		return { deaths = width - 8, kills = width - 33, score = width - 58,
			nameEnd = width - 80, compact = true }
	end
	local ping = width >= 330
	local class = width >= 440
	local right = width - ( ping and 56 or 0 )
	return {
		ping = ping and width - 12 or nil,
		deaths = right - 12,
		kills = right - 56,
		score = right - 104,
		class = class and right - 229 or nil,
		nameEnd = class and right - 229 or right - 129,
	}
end

local function addBlock( scroll, height, paint )
	local panel = vgui.Create( "DPanel", scroll )
	panel:Dock( TOP )
	panel:SetTall( height )
	panel.Paint = paint
	return panel
end

local function addPlayerRow( scroll, ply, index )
	addBlock( scroll, 29, function( self, w, h )
		if not IsValid( ply ) then return end
		local localPlayer = ply == LocalPlayer()
		local layout = columns( w )
		local showYou = localPlayer and not layout.compact
		local bg = index % 2 == 0 and colors.rowAlt or colors.row
		surface.SetDrawColor( bg )
		surface.DrawRect( 0, 0, w, h - 1 )
		if localPlayer then
			surface.SetDrawColor( 228, 233, 236, 220 )
			surface.DrawRect( 0, 0, 3, h - 1 )
			if showYou then draw.SimpleText( "YOU", "DermaDefaultBold", 11, h / 2, colors.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER ) end
		end
		local nameX = showYou and 43 or 11
		clippedText( self, ply:Nick(), "DermaDefaultBold", nameX, h / 2, layout.nameEnd - nameX - 8, colors.text )
		if layout.class then
			local eliteId = ply:GetNWString( "con_elite", "" )
			local class = CON.GetClassOrDefault( eliteId ~= "" and eliteId
				or ply:GetNWString( "con_class", "assault" ) )
			clippedText( self, class.name, "DermaDefault", layout.class, h / 2, 90, colors.muted )
		end
		draw.SimpleText( tostring( ply:GetNWInt( "con_score", 0 ) ), "DermaDefaultBold", layout.score, h / 2, colors.text, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		draw.SimpleText( tostring( ply:GetNWInt( "con_kills", 0 ) ), "DermaDefaultBold", layout.kills, h / 2, colors.text, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		draw.SimpleText( tostring( ply:GetNWInt( "con_deaths", 0 ) ), "DermaDefault", layout.deaths, h / 2, colors.text, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		if layout.ping then
			draw.SimpleText( ply:IsBot() and "BOT" or tostring( ply:Ping() ), "DermaDefault", layout.ping, h / 2, colors.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		end
	end )
end

local function addTeam( scroll, name, teamId, color, roster )
	local count = #roster
	addBlock( scroll, 34, function( _, w, h )
		surface.SetDrawColor( color.r, color.g, color.b, 220 )
		surface.DrawRect( 0, 0, 4, h - 1 )
		surface.SetDrawColor( 48, 57, 65, 245 )
		surface.DrawRect( 4, 0, w - 4, h - 1 )
		draw.SimpleText( name .. "  (" .. count .. ")", "DermaDefaultBold", 12, h / 2, color, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )
		if teamId then
			local tickets = GetGlobalInt( "con_tickets_" .. teamId, 0 )
			draw.SimpleText( tickets .. " tickets", "DermaDefaultBold", w - 12, h / 2, colors.text, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		end
	end )
	if count == 0 then
		addBlock( scroll, 28, function( _, w, h )
			surface.SetDrawColor( colors.row )
			surface.DrawRect( 0, 0, w, h - 1 )
			draw.SimpleText( "No players", "DermaDefault", 12, h / 2, colors.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )
		end )
	else
		for i, ply in ipairs( roster ) do addPlayerRow( scroll, ply, i ) end
	end
end

local function rebuildRoster( frame, scroll, name, teamId, color, roster, unassigned )
	local offset = scroll:GetVBar():GetScroll()
	scroll:Clear()
	addBlock( scroll, 25, function( _, w, h )
		local layout = columns( w )
		draw.SimpleText( "Player", "DermaDefaultBold", 11, h / 2, colors.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )
		if layout.class then draw.SimpleText( "Class", "DermaDefaultBold", layout.class, h / 2, colors.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER ) end
		draw.SimpleText( layout.compact and "S" or "Score", "DermaDefaultBold", layout.score, h / 2, colors.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		draw.SimpleText( layout.compact and "K" or "Kills", "DermaDefaultBold", layout.kills, h / 2, colors.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		draw.SimpleText( layout.compact and "D" or "Deaths", "DermaDefaultBold", layout.deaths, h / 2, colors.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER )
		if layout.ping then draw.SimpleText( "Ping", "DermaDefaultBold", layout.ping, h / 2, colors.muted, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER ) end
	end )
	addTeam( scroll, name, teamId, color, roster )
	if unassigned and #unassigned > 0 then
		addTeam( scroll, "Unassigned", nil, colors.neutral, unassigned )
	end
	-- Wait for the new docked canvas to lay out before restoring its position.
	timer.Simple( 0, function()
		if IsValid( frame ) and IsValid( scroll ) then
			scroll:GetCanvas():InvalidateLayout( true )
			scroll:InvalidateLayout( true )
			scroll:GetVBar():SetScroll( offset )
		end
	end )
end

local function sizeBoard( frame )
	frame:SetSize( math.max( 1, math.min( 1200, ScrW() - 24 ) ), math.max( 1, math.min( 700, ScrH() - 24 ) ) )
	frame:Center()
end

function GM:ScoreboardShow()
	if IsValid( board ) then board:Remove() end
	board = vgui.Create( "DPanel" )
	sizeBoard( board )
	board:DockPadding( 12, 77, 12, 12 )
	board.Paint = function( _, w, h )
		surface.SetDrawColor( colors.background )
		surface.DrawRect( 0, 0, w, h )
		draw.SimpleText( "Contention", "DermaLarge", 14, 10, colors.text, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		draw.SimpleText( "Session score, kills and deaths · active rounds only", "DermaDefault", 16, 47, colors.muted, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
	end
	board.panes = vgui.Create( "DPanel", board )
	board.panes:Dock( FILL )
	board.panes.Paint = nil
	board.combine = vgui.Create( "DScrollPanel", board.panes )
	board.resistance = vgui.Create( "DScrollPanel", board.panes )
	board.panes.PerformLayout = function( self, w, h )
		local gap = math.min( 8, w )
		local left = math.floor( ( w - gap ) / 2 )
		self:GetParent().combine:SetPos( 0, 0 )
		self:GetParent().combine:SetSize( left, h )
		self:GetParent().resistance:SetPos( left + gap, 0 )
		self:GetParent().resistance:SetSize( w - left - gap, h )
	end
	board.nextRefresh = 0
	board.Think = function( self )
		if self.lastW ~= ScrW() or self.lastH ~= ScrH() then
			self.lastW, self.lastH = ScrW(), ScrH()
			sizeBoard( self )
		end
		if CurTime() < self.nextRefresh then return end
		self.nextRefresh = CurTime() + 0.5
		local groups = collectRosters()
		local combineSignature = rosterSignature( { groups[ 1 ] } )
		local resistanceSignature = rosterSignature( { groups[ 2 ], groups[ 3 ] } )
		if combineSignature ~= self.combineSignature then
			self.combineSignature = combineSignature
			rebuildRoster( self, self.combine, "Combine", CON.TEAM_COMBINE, colors.combine, groups[ 1 ] )
		end
		if resistanceSignature ~= self.resistanceSignature then
			self.resistanceSignature = resistanceSignature
			rebuildRoster( self, self.resistance, "Resistance", CON.TEAM_RESISTANCE, colors.resistance, groups[ 2 ], groups[ 3 ] )
		end
	end
	board:MakePopup()
	board:SetKeyboardInputEnabled( false )
end

function GM:ScoreboardHide()
	if IsValid( board ) then board:Remove() end
	board = nil
end
