-- Squad browser, membership controls, and squad orders. F3 opens the menu.
CON.SquadMenu = CON.SquadMenu or {}
local M = CON.SquadMenu
CON.SquadOrder = CON.SquadOrder or nil
local names = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel" }
local colors = {
	[ CON.TEAM_COMBINE ] = Color( 90, 150, 255 ),
	[ CON.TEAM_RESISTANCE ] = Color( 255, 150, 50 ),
}

local function sendAction( action, value )
	net.Start( "con_squad_action" )
	net.WriteUInt( action, 2 )
	if action == 1 then net.WriteUInt( value, 4 ) end
	if action == 3 then net.WriteUInt( value, 13 ) end
	net.SendToServer()
end

local function sendOrder( pointIndex )
	net.Start( "con_squad_order" )
	net.WriteUInt( pointIndex or 0, 8 )
	net.SendToServer()
end

net.Receive( "con_squad_order", function()
	local kind = net.ReadUInt( 2 )
	local index = net.ReadUInt( 8 )
	local label = net.ReadString()
	local letter = net.ReadString()
	local pos = net.ReadVector()
	if kind == 0 or index == 0 then
		CON.SquadOrder = nil
	else
		CON.SquadOrder = { kind = kind, index = index, label = label, letter = letter, pos = pos }
	end
end )

local function addButton( parent, label, y, click, tint )
	local b = vgui.Create( "DButton", parent )
	b:SetPos( 12, y )
	b:SetSize( 336, 30 )
	b:SetText( label )
	b:SetFont( "DermaDefaultBold" )
	b:SetTextColor( Color( 235, 240, 245 ) )
	b.Paint = function( self, w, h )
		local c = self:IsHovered() and tint or Color( 38, 47, 57 )
		surface.SetDrawColor( c )
		surface.DrawRect( 0, 0, w, h )
	end
	b.DoClick = click
	return b
end

function M.Close()
	if IsValid( M.frame ) then M.frame:Remove() end
	M.frame = nil
end

function M.Open()
	if IsValid( M.frame ) then M.Close() return end
	local lp = LocalPlayer()
	if not IsValid( lp ) or not CON.IsCombatTeam( lp:Team() ) then return end
	local frame = vgui.Create( "DFrame" )
	frame:SetSize( 360, 500 )
	frame:Center()
	frame:SetTitle( "SQUAD MANAGEMENT  /  NATO DESIGNATIONS" )
	frame:SetDraggable( true )
	frame:MakePopup()
	frame.OnKeyCodePressed = function( _, code )
		if code == KEY_F3 then M.Close() end
	end
	frame.Paint = function( self, w, h )
		surface.SetDrawColor( 17, 22, 28, 248 )
		surface.DrawRect( 0, 0, w, h )
		local col = colors[ lp:Team() ] or color_white
		draw.SimpleText( string.upper( CON.TeamName( lp:Team() ) ) .. " FORCES", "DermaDefaultBold",
			14, 34, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		draw.SimpleText( "Select a squad | capacity 5 | F3 closes", "DermaDefault",
			14, 52, Color( 175, 190, 202 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
	end
	M.frame = frame
	local scroll = vgui.Create( "DScrollPanel", frame )
	scroll:SetPos( 12, 76 )
	scroll:SetSize( 336, math.min( ScrH() - 160, 520 ) )

	local y = 0
	local function addMenuButton( label, click, tint )
		local b = addButton( scroll, label, y, click, tint )
		b:SetPos( 0, y )
		b:SetWide( 318 )
		y = y + 35
		return b
	end

	for i, name in ipairs( names ) do
		local count, leader = 0, "OPEN"
		for _, ply in ipairs( player.GetAll() ) do
			if IsValid( ply ) and ply:Team() == lp:Team() and ply:GetNWInt( "con_squad", 0 ) == i then
				count = count + 1
				if ply:GetNWBool( "con_squad_leader", false ) then leader = ply:Nick() end
			end
		end
		local label = string.format( "%s SQUAD     %d / 5     %s", string.upper( name ), count, leader )
		addMenuButton( label, function()
			sendAction( 1, i )
			M.Close()
		end, colors[ lp:Team() ] )
	end
	y = y + 4
	addMenuButton( "LEAVE CURRENT SQUAD", function()
		sendAction( 2 )
		M.Close()
	end, Color( 100, 65, 55 ) )
	y = y + 6
	local squadIndex = lp:GetNWInt( "con_squad", 0 )
	if squadIndex > 0 and lp:GetNWBool( "con_squad_leader", false ) then
		for _, member in ipairs( player.GetAll() ) do
			if IsValid( member ) and member ~= lp and member:Team() == lp:Team()
				and member:GetNWInt( "con_squad", 0 ) == squadIndex then
				local target = member:EntIndex()
				addMenuButton( "MAKE LEADER: " .. member:Nick(), function()
					sendAction( 3, target )
					M.Close()
				end, Color( 60, 85, 105 ) )
			end
		end
		local points = CON.CaptureHud and CON.CaptureHud.list or {}
		if #points > 0 then
			y = y + 6
			for idx, item in ipairs( points ) do
				local verb = item.owner == lp:Team() and "DEFEND" or "ATTACK"
				local active = CON.SquadOrder and CON.SquadOrder.index == idx
				local tag = active and "  [ACTIVE]" or ""
				local tint = item.owner == lp:Team() and Color( 55, 115, 165 ) or Color( 165, 95, 45 )
				addMenuButton( verb .. " OBJECTIVE " .. item.letter .. tag, function()
					sendOrder( idx )
					M.Close()
				end, tint )
			end
			if CON.SquadOrder then
				addMenuButton( "CLEAR SQUAD ORDER", function()
					sendOrder( 0 )
					M.Close()
				end, Color( 90, 60, 60 ) )
			end
		end
	end
	local contentH = math.min( ScrH() - 160, y + 6 )
	scroll:SetTall( contentH )
	frame:SetTall( math.min( ScrH() - 80, contentH + 92 ) )
	frame:Center()
end

hook.Add( "PlayerButtonDown", "contention_squad_menu_key", function( ply, button )
	if ply ~= LocalPlayer() or button ~= KEY_F3 then return end
	if not IsFirstTimePredicted() then return end
	M.Open()
end )

local cachedRoster = {}
local nextRosterRefresh = 0
local cachedSquad, cachedTeam = 0, 0

-- Compact live squad roster, parked to the right of the minimap module.
-- Rows mirror the approved concept: name, class, health; your own row
-- carries the blue accent bar.
hook.Add( "HUDPaint", "contention_squad_hud", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) or lp:GetNWBool( "con_editing", false ) or not CON.IsCombatTeam( lp:Team() ) then return end
	local squadIndex = lp:GetNWInt( "con_squad", 0 )
	if squadIndex <= 0 then return end
	local Hud = CON.Hud
	if not Hud then return end

	local now = CurTime()
	if now >= nextRosterRefresh or cachedSquad ~= squadIndex or cachedTeam ~= lp:Team() then
		nextRosterRefresh = now + 0.25
		cachedSquad, cachedTeam = squadIndex, lp:Team()
		local fresh = {}
		for _, member in ipairs( player.GetAll() ) do
			if IsValid( member ) and member:Team() == lp:Team()
				and member:GetNWInt( "con_squad", 0 ) == squadIndex then
				fresh[ #fresh + 1 ] = member
			end
		end
		table.sort( fresh, function( a, b )
			if a == b then return false end
			if a == lp then return true end
			if b == lp then return false end
			if a:GetNWBool( "con_squad_leader", false ) ~= b:GetNWBool( "con_squad_leader", false ) then
				return a:GetNWBool( "con_squad_leader", false )
			end
			return a:Nick() < b:Nick()
		end )
		cachedRoster = fresh
	end

	local roster = {}
	for _, member in ipairs( cachedRoster ) do
		if IsValid( member ) then roster[ #roster + 1 ] = member end
	end

	local s = Hud.Scale()
	local w, h = ScrW(), ScrH()
	local panelW = 280 * s
	local x = 328 * s
	local rowH = 21 * s
	local headerH = 34 * s
	local orderH = 30 * s
	local panelH = headerH + #roster * rowH + orderH
	-- Sit above drawVehicleSeats while seated so the two panels never overlap.
	local bottomY = lp:InVehicle() and ( h - 235 ) or ( h - 40 * s )
	local y = math.max( 60 * s, bottomY - panelH )

	Hud.Panel( x, y, panelW, panelH, 10 * s, "top",
		Color( 6, 11, 16, 210 ), Color( 184, 210, 228, 56 ) )

	local accent = Color( 101, 168, 255, 235 )
	Hud.Text( string.upper( names[ squadIndex ] or "SQUAD" ) .. " SQUAD", "label",
		x + 16 * s, y + 8 * s, Color( 217, 231, 241, 245 ) )
	Hud.Text( #roster .. " / 5", "tiny", x + panelW - 14 * s, y + 9 * s,
		accent, TEXT_ALIGN_RIGHT )
	surface.SetDrawColor( 184, 210, 228, 42 )
	surface.DrawRect( x + 12 * s, y + headerH - 6 * s, panelW - 24 * s, math.max( 1, s ) )

	for i, member in ipairs( roster ) do
		local rowY = y + headerH + ( i - 1 ) * rowH
		local alive = member:Alive()
		local isSelf = member == lp
		if isSelf then
			surface.SetDrawColor( accent )
			surface.DrawRect( x, rowY + 1 * s, 3 * s, rowH - 2 * s )
		end

		local iconX, iconY = x + 16 * s, rowY + 4 * s
		local iconSize = 12 * s
		surface.SetDrawColor( 13, 24, 35, 240 )
		surface.DrawRect( iconX, iconY, iconSize, iconSize )
		surface.SetDrawColor( isSelf and Color( 143, 195, 255, 225 )
			or Color( 132, 152, 168, alive and 150 or 80 ) )
		surface.DrawOutlinedRect( iconX, iconY, iconSize, iconSize )
		surface.DrawRect( iconX + iconSize / 2 - s, iconY + iconSize / 2 - s,
			math.max( 1, 2 * s ), math.max( 1, 2 * s ) )

		local nameCol = isSelf and Color( 242, 248, 252, 255 )
			or ( alive and Color( 205, 215, 224, 240 ) or Color( 125, 138, 150, 220 ) )
		render.SetScissorRect( x + 32 * s, rowY, x + 128 * s, rowY + rowH, true )
		Hud.Text( member:Nick(), "name", x + 32 * s, rowY + 3 * s, nameCol )
		render.SetScissorRect( 0, 0, 0, 0, false )

		local classId = member:GetNWString( "con_elite", "" )
		if classId == "" then classId = member:GetNWString( "con_class", "assault" ) end
		local cls = CON.GetClassOrDefault( classId )
		Hud.Text( cls and string.upper( cls.name ) or "INFANTRY", "tiny",
			x + 134 * s, rowY + 6 * s, alive and Color( 132, 152, 168, 225 )
				or Color( 93, 113, 128, 180 ) )

		local hp = member:Health()
		local hpCol = not alive and Color( 255, 101, 91, 235 )
			or ( hp > 60 and Color( 142, 224, 138, 240 )
			or ( hp > 30 and Color( 255, 193, 92, 240 ) or Color( 255, 101, 91, 240 ) ) )
		Hud.Text( alive and ( hp .. " HP" ) or "DOWN", "tiny",
			x + panelW - 14 * s, rowY + 6 * s, hpCol, TEXT_ALIGN_RIGHT )
	end

	local footerY = y + headerH + #roster * rowH
	surface.SetDrawColor( 184, 210, 228, 34 )
	surface.DrawRect( x + 12 * s, footerY, panelW - 24 * s, math.max( 1, s ) )

	local order = CON.SquadOrder
	local orderCol = order and ( order.kind == 2 and Color( 142, 224, 138, 240 )
		or Color( 255, 193, 92, 240 ) ) or Color( 93, 113, 128, 180 )
	local diamondX, diamondY = x + 20 * s, footerY + 15 * s
	local diamondR = 6 * s
	surface.SetDrawColor( orderCol )
	surface.DrawLine( diamondX, diamondY - diamondR, diamondX + diamondR, diamondY )
	surface.DrawLine( diamondX + diamondR, diamondY, diamondX, diamondY + diamondR )
	surface.DrawLine( diamondX, diamondY + diamondR, diamondX - diamondR, diamondY )
	surface.DrawLine( diamondX - diamondR, diamondY, diamondX, diamondY - diamondR )
	Hud.Text( "SQUAD ORDER", "tiny", x + 32 * s, footerY + 11 * s,
		Color( 132, 152, 168, 220 ) )
	if order then
		local verb = order.kind == 2 and "DEFEND" or "ATTACK"
		Hud.Text( verb .. " " .. ( order.letter or "?" ), "small",
			x + panelW - 14 * s, footerY + 9 * s, orderCol, TEXT_ALIGN_RIGHT )
	else
		Hud.Text( "NONE", "tiny", x + panelW - 14 * s, footerY + 11 * s,
			Color( 93, 113, 128, 180 ), TEXT_ALIGN_RIGHT )
	end
end )

concommand.Add( "con_squad", function()
	M.Open()
end )

-- Issue a squad order toward whichever capture point the leader aims near.
concommand.Add( "con_order", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) or not lp:GetNWBool( "con_squad_leader", false ) then return end
	local points = CON.CaptureHud and CON.CaptureHud.list or {}
	local eye, fwd = lp:EyePos(), lp:EyeAngles():Forward()
	local bestIdx, bestDot = nil, 0.96
	for idx, item in ipairs( points ) do
		local dir = ( item.pos + Vector( 0, 0, 118 ) - eye ):GetNormalized()
		local dot = fwd:Dot( dir )
		if dot > bestDot then
			bestIdx, bestDot = idx, dot
		end
	end
	if bestIdx then
		sendOrder( bestIdx )
	else
		sendOrder( 0 )
	end
end )
