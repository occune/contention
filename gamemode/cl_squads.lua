-- Squad browser and membership controls. F3 opens the squad roster.
CON.SquadMenu = CON.SquadMenu or {}
local M = CON.SquadMenu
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
	frame.Paint = function( self, w, h )
		surface.SetDrawColor( 17, 22, 28, 248 )
		surface.DrawRect( 0, 0, w, h )
		local col = colors[ lp:Team() ] or color_white
		draw.SimpleText( string.upper( CON.TeamName( lp:Team() ) ) .. " FORCES", "DermaDefaultBold",
			14, 34, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		draw.SimpleText( "Select a squad · capacity 5 · F3 closes", "DermaDefault",
			14, 52, Color( 175, 190, 202 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
	end
	M.frame = frame
	local y = 78
	for i, name in ipairs( names ) do
		local count, leader = 0, "OPEN"
		for _, ply in ipairs( player.GetAll() ) do
			if IsValid( ply ) and ply:Team() == lp:Team() and ply:GetNWInt( "con_squad", 0 ) == i then
				count = count + 1
				if ply:GetNWBool( "con_squad_leader", false ) then leader = ply:Nick() end
			end
		end
		local label = string.format( "%s SQUAD     %d / 5     %s", string.upper( name ), count, leader )
		addButton( frame, label, y, function()
			sendAction( 1, i )
			M.Close()
		end, colors[ lp:Team() ] )
		y = y + 35
	end
	addButton( frame, "LEAVE CURRENT SQUAD", y + 4, function()
		sendAction( 2 )
		M.Close()
	end, Color( 100, 65, 55 ) )
	y = y + 46
	local squadIndex = lp:GetNWInt( "con_squad", 0 )
	if squadIndex > 0 and lp:GetNWBool( "con_squad_leader", false ) then
		for _, member in ipairs( player.GetAll() ) do
			if IsValid( member ) and member ~= lp and member:Team() == lp:Team()
				and member:GetNWInt( "con_squad", 0 ) == squadIndex then
				local target = member:EntIndex()
				addButton( frame, "MAKE LEADER: " .. member:Nick(), y, function()
					sendAction( 3, target )
					M.Close()
				end, Color( 60, 85, 105 ) )
				y = y + 35
			end
		end
	end
	frame:SetTall( math.min( 500, y + 20 ) )
	frame:Center()
end

hook.Add( "PlayerButtonDown", "contention_squad_menu_key", function( ply, button )
	if ply ~= LocalPlayer() or button ~= KEY_F3 then return end
	M.Open()
end )

concommand.Add( "con_squad", function()
	M.Open()
end )
