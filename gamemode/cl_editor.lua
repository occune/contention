-- In-game editor UI (client). Console command: con_edit (host/admin or SP).

CON.EditorClient = { open = false, selected = nil, aimPos = nil, selTeam = 0, selVeh = "jalopy", selVehTeam = 0 }

local function sendOp( op )
	net.Start( "con_editor" )
	net.WriteUInt( op, 8 )
	net.SendToServer()
end

local function sendOpEntity( op, ent )
	if not IsValid( ent ) then
		chat.AddText( Color( 255, 140, 90 ), "[Contention] ", color_white, "Aim at a placed marker first to select it." )
		return
	end
	net.Start( "con_editor" )
	net.WriteUInt( op, 8 )
	net.WriteEntity( ent )
	net.SendToServer()
end

local function sendOpCapture( op, plus )
	local ent = CON.EditorClient.selected
	if not IsValid( ent ) or ent:GetClass() ~= "contention_capture_point" then
		chat.AddText( Color( 255, 140, 90 ), "[Contention] ", color_white, "Select a capture point first (aim at it)." )
		return
	end
	net.Start( "con_editor" )
	net.WriteUInt( op, 8 )
	net.WriteEntity( ent )
	net.WriteBool( plus )
	net.SendToServer()
end

local function pickTeamButtons( holder, getter, setter )
	local row = holder:Add( "DPanel" )
	row:Dock( TOP )
	row:DockMargin( 0, 2, 0, 2 )
	row:SetTall( 26 )

	local opts = { { "Neutral", 0 }, { "Combine", 1 }, { "Resistance", 2 } }
	local buttons = {}
	for i, item in ipairs( opts ) do
		local b = row:Add( "DButton" )
		b:Dock( LEFT )
		b:SetWide( 101 )
		b:SetText( item[1] )
		b.DoClick = function()
			setter( item[2] )
			for j, other in ipairs( buttons ) do
				other:SetTextColor( other.thinkVal == item[2] and Color( 120, 255, 120 ) or Color( 220, 220, 220 ) )
			end
		end
		b.thinkVal = item[2]
		buttons[ i ] = b
	end
	-- initial coloring
	for _, b in ipairs( buttons ) do
		b:SetTextColor( b.thinkVal == getter() and Color( 120, 255, 120 ) or Color( 220, 220, 220 ) )
	end
end

local function header( holder, text )
	local l = holder:Add( "DLabel" )
	l:Dock( TOP )
	l:DockMargin( 0, 8, 0, 2 )
	l:SetFont( "DermaDefaultBold" )
	l:SetText( text )
	l:SizeToContents()
	l:SetTextColor( Color( 140, 200, 255 ) )
	return l
end

function CON.EditorClient.Build()
	local self = CON.EditorClient
	if IsValid( self.frame ) then self.frame:Remove() end

	local frame = vgui.Create( "DFrame" )
	frame:SetSize( 340, 620 )
	frame:SetPos( ScrW() - 360, 40 )
	frame:SetTitle( "Contention Map Editor" )
	frame:SetDeleteOnClose( true )
	frame.OnClose = function() self.open = false end
	-- Required for the panel to receive mouse and keyboard input.
	frame:MakePopup()
	self.frame = frame
	self.open = true

	local scroll = frame:Add( "DScrollPanel" )
	scroll:Dock( FILL )

	local list = vgui.Create( "DListLayout", scroll )
	list:Dock( TOP )
	list:DockPadding( 6, 6, 6, 6 )

	local function btn( text, click )
		local b = list:Add( "DButton" )
		b:Dock( TOP )
		b:DockMargin( 0, 3, 0, 3 )
		b:SetTall( 30 )
		b:SetText( text )
		b.DoClick = click
		return b
	end

	header( list, "CAPTURE POINTS" )
	btn( "Place capture point (look at ground)", function() sendOp( 1 ) end )
	btn( "Selected: resize +", function() sendOpCapture( 6, true ) end )
	btn( "Selected: resize -", function() sendOpCapture( 6, false ) end )
	btn( "Selected: capture time +", function() sendOpCapture( 7, true ) end )
	btn( "Selected: capture time -", function() sendOpCapture( 7, false ) end )
	btn( "Selected: move to aim", function() sendOpEntity( 5, self.selected ) end )
	btn( "Selected: delete", function() sendOpEntity( 4, self.selected ) end )

	header( list, "SPAWN POINTS" )
	pickTeamButtons( list, function() return self.selTeam end, function( v ) self.selTeam = v end )
	btn( "Place spawn point", function()
		net.Start( "con_editor" )
		net.WriteUInt( 2, 8 )
		net.WriteUInt( self.selTeam, 3 )
		net.SendToServer()
	end )

	header( list, "VEHICLE SPAWN POINTS" )
	local combo = list:Add( "DComboBox" )
	combo:Dock( TOP )
	combo:DockMargin( 0, 3, 0, 3 )
	combo:SetTall( 26 )
	combo:AddChoice( "Jalopy (Tau Cannon)", "jalopy", true )
	combo:AddChoice( "Combine APC", "apc" )
	combo:AddChoice( "Combat Helicopter", "heli" )
	combo.OnSelect = function( _, _, _, val ) self.selVeh = val end

	pickTeamButtons( list, function() return self.selVehTeam end, function( v ) self.selVehTeam = v end )
	btn( "Place vehicle spawn", function()
		net.Start( "con_editor" )
		net.WriteUInt( 3, 8 )
		net.WriteString( self.selVeh )
		net.WriteUInt( self.selVehTeam, 3 )
		net.SendToServer()
	end )

	header( list, "MAP FILE" )
	btn( "SAVE to data/contention/maps/<map>.json", function() sendOp( 8 ) end )
	btn( "LOAD from file", function() sendOp( 9 ) end )
	btn( "WIPE all placements (unsaved)", function() sendOp( 10 ) end )
	btn( "Re-letter capture points", function() sendOp( 11 ) end )

	local note = list:Add( "DLabel" )
	note:Dock( TOP )
	note:SetText( "Green marker = selected. Blue marker = placement position.\nNeutral spawns bind to the nearest capture point.\nBase spawns always belong to their team." )
	note:SetTextColor( Color( 200, 200, 200 ) )
	note:SizeToContents()
end

net.Receive( "con_editor_perm_res", function()
	local allowed = net.ReadBool()
	if allowed then
		CON.EditorClient.Build()
	else
		chat.AddText( Color( 255, 140, 90 ), "[Contention] ", color_white, "The in-game editor is host/admin only in this configuration." )
	end
end )

concommand.Add( "con_edit", function()
	if CON.EditorClient.open then
		if IsValid( CON.EditorClient.frame ) then CON.EditorClient.frame:Remove() end
		CON.EditorClient.open = false
		return
	end
	net.Start( "con_editor_perm" )
	net.SendToServer()
end )

-- Selection preview ----------------------------------------------------------
hook.Add( "Think", "con_editor_select", function()
	if not CON.EditorClient.open then return end
	local ply = LocalPlayer()
	if not IsValid( ply ) then return end

	local tr = util.TraceLine( {
		start = ply:GetShootPos(),
		endpos = ply:GetShootPos() + ply:GetAimVector() * 1200,
		filter = ply,
	} )

	local best, bestDist = nil, 300
	for _, cls in ipairs( { "contention_capture_point", "contention_spawn_point", "contention_vehicle_spawn" } ) do
		for _, e in ipairs( ents.FindByClass( cls ) ) do
			if IsValid( e ) then
				local d = tr.HitPos:Distance( e:GetPos() )
				if d < bestDist then
					best, bestDist = e, d
				end
			end
		end
	end
	CON.EditorClient.selected = best
	CON.EditorClient.aimPos = tr.HitPos
end )

hook.Add( "PostDrawTranslucentRenderables", "con_editor_render", function( bDepth, bSkybox )
	if bSkybox or not CON.EditorClient.open then return end

	local self = CON.EditorClient
	if self.aimPos then
		render.SetColorMaterial()
		render.DrawSphere( self.aimPos + Vector( 0, 0, 2 ), 10, 12, 12, Color( 90, 150, 255, 130 ) )
	end

	local sel = self.selected
	if IsValid( sel ) then
		render.SetColorMaterial()
		if sel:GetClass() == "contention_capture_point" then
			render.DrawSphere( sel:GetPos(), sel:GetNWFloat( "con_radius", 300 ), 24, 16, Color( 120, 255, 120, 60 ) )
		else
			render.DrawSphere( sel:GetPos(), 26, 14, 12, Color( 120, 255, 120, 160 ) )
		end
	end
end )
