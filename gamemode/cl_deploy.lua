-- Deploy menu: F4. Pick class + spawn point; DEPLOY when dead arms the
-- respawn at that row, DEPLOY while alive is a server-confirmed redeploy.

CON.Deploy = {
	open = false,
	selectedClass = nil,
	selectedIdx = nil,        -- edict index of the chosen spawn row (see con_spawn_sel)
	selectedSpawnLabel = nil, -- label echoed by the redeploy chat line
}

local lastToggleAt = 0

-- Panel:Remove is deferred to the next frame. A close therefore marks the
-- old frame for deletion while the shared state must already be clear. All
-- close paths clear the state first so a stale OnRemove callback can never
-- clear a newer menu that was built in the same frame.
function CON.Deploy.Forget()
	local self = CON.Deploy
	self.frame = nil
	self.open = false
	self.deployPending = false
end

function CON.Deploy.Close()
	local frame = CON.Deploy.frame
	CON.Deploy.Forget()
	if IsValid( frame ) then frame:Remove() end
end

function CON.Deploy.Build()
	local self = CON.Deploy
	CON.Deploy.Close()
	self.selectedClass = nil

	local frameWidth = math.min( ScrW() - 40, 500 )
	local frameHeight = math.min( ScrH() - 40, 640 )
	local frame = vgui.Create( "DFrame" )
	frame:SetSize( frameWidth, frameHeight )
	frame:SetPos( ( ScrW() - frameWidth ) / 2, ( ScrH() - frameHeight ) / 2 )
	frame:SetTitle( "Deploy — choose class and spawn" )
	frame:SetDeleteOnClose( true )
	frame.OnClose = function( pnl )
		if self.frame == pnl then CON.Deploy.Forget() end
	end
	frame.OnRemove = function( pnl )
		if self.frame == pnl then CON.Deploy.Forget() end
	end
	-- Without MakePopup the frame never receives mouse or keyboard input.
	frame:MakePopup()
	-- The frame holds the keyboard while it is open, so the engine does not
	-- deliver the F4 bind here. Close from the frame itself and stamp the
	-- toggle so the same press cannot immediately rebuild the menu.
	frame.OnKeyCodePressed = function( pnl, code )
		if code == KEY_F4 then
			lastToggleAt = RealTime()
			CON.Deploy.Close()
		end
	end
	self.frame = frame
	self.open = true

	local leftScroll = frame:Add( "DScrollPanel" )
	leftScroll:Dock( LEFT )
	leftScroll:SetWide( 220 )
	leftScroll:DockMargin( 6, 6, 2, 6 )
	local left = leftScroll:Add( "DListLayout" )
	left:Dock( TOP )

	local right = frame:Add( "DListLayout" )
	right:Dock( FILL )
	right:DockMargin( 2, 6, 6, 6 )

	local lp = LocalPlayer()

	local clsTitle = left:Add( "DLabel" )
	clsTitle:Dock( TOP )
	clsTitle:SetText( "CLASSES" )
	clsTitle:SetFont( "DermaDefaultBold" )
	clsTitle:SizeToContents()

	-- declared before clickClass references it; assigned after the class
	-- button block (the picker row docks below those buttons)
	local buildPrimRow, buildGadgetRow

	local clickClass = function( id )
		self.selectedClass = id
		net.Start( "con_class" )
		net.WriteString( id )
		net.SendToServer()
		for _, b in ipairs( self.classButtons or {} ) do
			b:SetTextColor( b.classId == id and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
		end
		if buildPrimRow then buildPrimRow( id ) end
		if buildGadgetRow then buildGadgetRow( id ) end
	end

	self.classButtons = {}
	for _, id in ipairs( CON.ClassOrder ) do
		local c = CON.GetClassOrDefault( id )
		local b = left:Add( "DButton" )
		b:Dock( TOP )
		b:DockMargin( 0, 3, 0, 3 )
		b:SetTall( 40 )
		b:SetText( c.name )
		b.classId = id
		b:SetTextColor( ( lp:GetNWString( "con_class", "assault" ) == id ) and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
		b.DoClick = function() clickClass( id ) end
		table.insert( self.classButtons, b )
	end

	-- The engineer's double primary: BF4-style "PRIMARY" pick. The row
	-- rebuilds on every class press and only shows for multi-primary
	-- classes, so the other three render nothing.
	local primTitle = left:Add( "DLabel" )
	primTitle:Dock( TOP )
	primTitle:DockMargin( 0, 10, 0, 0 )
	primTitle:SetText( "PRIMARY" )
	primTitle:SetFont( "DermaDefaultBold" )
	primTitle:SizeToContents()

	self.primButtons = {}
	local primRow = left:Add( "DListLayout" )
	primRow:Dock( TOP )

	local function colorPrimRow()
		local chosen = lp:GetNWString( "con_prim", "" )
		local prims = CON.GetPrimaries( self.selectedClass or lp:GetNWString( "con_class", "assault" ) )
		local leading = ( chosen ~= "" and chosen ) or ( prims and prims[ 1 ] )
		for _, b in ipairs( self.primButtons or {} ) do
			b:SetTextColor( b.primClass == leading and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
		end
	end

	buildPrimRow = function( id )
		primRow:Clear()
		self.primButtons = {}
		local prims = CON.GetPrimaries( id )
		primTitle:SetVisible( prims ~= nil and #prims > 1 )
		if not prims or #prims < 2 then return end
		for _, w in ipairs( prims ) do
			local b = primRow:Add( "DButton" )
			b:Dock( TOP )
			b:DockMargin( 0, 2, 0, 2 )
			b:SetTall( 26 )
			-- BF4-style short label:Contention/weapon prefixes stripped
			b:SetText( string.upper( string.gsub( string.gsub( w, "^contention_", "" ), "^weapon_", "" ) ) )
			b.primClass = w
			b.DoClick = function( pnl )
				net.Start( "con_prim" )
				net.WriteString( w )
				net.SendToServer()
				for _, ob in ipairs( self.primButtons or {} ) do
					ob:SetTextColor( ob == pnl and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
				end
			end
			table.insert( self.primButtons, b )
		end
		colorPrimRow()
	end
	buildPrimRow( lp:GetNWString( "con_class", "assault" ) )

	-- Optional team gadget. The turret kit is Engineer equipment and is
	-- deliberately absent; a class with one remaining option renders no row.
	local gadgetTitle = left:Add( "DLabel" )
	gadgetTitle:Dock( TOP )
	gadgetTitle:DockMargin( 0, 10, 0, 0 )
	gadgetTitle:SetText( "SUPPORT GADGET" )
	gadgetTitle:SetFont( "DermaDefaultBold" )
	gadgetTitle:SizeToContents()
	local gadgetRow = left:Add( "DListLayout" )
	gadgetRow:Dock( TOP )
	self.gadgetButtons = {}
	buildGadgetRow = function( id )
		gadgetRow:Clear()
		self.gadgetButtons = {}
		local choices = CON.GetGadgets( id, lp:Team() )
		gadgetTitle:SetVisible( choices ~= nil and #choices > 1 )
		if not choices or #choices < 2 then return end
		local selected = lp:GetNWString( "con_support_gadget", "" )
		if not table.HasValue( choices, selected ) then selected = choices[ 1 ] end
		local labels = {
			contention_antlion_pheromone = "BUGBAIT",
			contention_gunship_smoke = "GUNSHIP CALL",
			contention_headcrab_shell = "HEADCRAB SHELL",
		}
		for _, weapon in ipairs( choices ) do
			local b = gadgetRow:Add( "DButton" )
			b:Dock( TOP )
			b:DockMargin( 0, 2, 0, 2 )
			b:SetTall( 26 )
			b:SetText( labels[ weapon ] or weapon )
			b:SetTextColor( weapon == selected and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
			b.DoClick = function( pnl )
				net.Start( "con_support_gadget" )
				net.WriteString( weapon )
				net.SendToServer()
				for _, other in ipairs( self.gadgetButtons ) do
					other:SetTextColor( other == pnl and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
				end
			end
			table.insert( self.gadgetButtons, b )
		end
	end
	buildGadgetRow( lp:GetNWString( "con_class", "assault" ) )

	-- Team switching: server respawns the player on the chosen side
	local otherTeam = ( lp:Team() == CON.TEAM_COMBINE ) and CON.TEAM_RESISTANCE or CON.TEAM_COMBINE
	local teamBtn = left:Add( "DButton" )
	teamBtn:Dock( TOP )
	teamBtn:DockMargin( 0, 10, 0, 3 )
	teamBtn:SetTall( 38 )
	teamBtn:SetText( "SWITCH TO " .. string.upper( CON.TeamName( otherTeam ) ) )
	teamBtn:SetTextColor( CON.TeamColor( otherTeam ) )
	teamBtn.DoClick = function()
		net.Start( "con_team" )
		net.WriteUInt( otherTeam, 3 )
		net.SendToServer()
		if IsValid( frame ) then frame:Close() end
	end

	-- Battle Points and elite classes. The list depends on the current team.
	if not CON.AreEliteClassesEnabled or CON.AreEliteClassesEnabled() then
		local eliteTitle = left:Add( "DLabel" )
		eliteTitle:Dock( TOP )
		eliteTitle:DockMargin( 0, 10, 0, 0 )
		eliteTitle:SetText( "ELITE CLASSES" )
		eliteTitle:SetFont( "DermaDefaultBold" )
		eliteTitle:SizeToContents()

		local battlePointsLabel = left:Add( "DLabel" )
		battlePointsLabel:Dock( TOP )
		battlePointsLabel:SetText( "BATTLE POINTS: " .. lp:GetNWInt( "con_battle_points", 0 ) )
		battlePointsLabel:SetTextColor( Color( 220, 230, 240 ) )
		battlePointsLabel:SizeToContents()
		self.battlePointsLabel = battlePointsLabel

		self.eliteButtons = {}
		local eliteClasses = CON.GetEliteClassesForTeam( lp:Team() )
		if #eliteClasses == 0 then
			local emptyLabel = left:Add( "DLabel" )
			emptyLabel:Dock( TOP )
			emptyLabel:SetText( "Pick a team first." )
			emptyLabel:SetTextColor( Color( 130, 130, 130 ) )
			emptyLabel:SizeToContents()
		end
		for _, eliteClass in ipairs( eliteClasses ) do
			local button = left:Add( "DButton" )
			button:Dock( TOP )
			button:DockMargin( 0, 2, 0, 2 )
			button:SetTall( 28 )
			button:SetText( eliteClass.name .. "  " .. eliteClass.cost .. " Battle Points" )
			button.eliteClassId = eliteClass.id
			button.cost = eliteClass.cost
			button.DoClick = function()
				-- A pending elite selection must not be overwritten by a stale
				-- standard class when the player presses DEPLOY.
				self.selectedClass = nil
				if buildPrimRow then buildPrimRow( eliteClass.id ) end
				if buildGadgetRow then buildGadgetRow( eliteClass.id ) end
				net.Start( "con_elite" )
				net.WriteString( eliteClass.id )
				net.SendToServer()
			end
			table.insert( self.eliteButtons, button )
		end
		local standardButton = left:Add( "DButton" )
		standardButton:Dock( TOP )
		standardButton:DockMargin( 0, 2, 0, 2 )
		standardButton:SetTall( 24 )
		standardButton:SetText( "STANDARD CLASS" )
		standardButton.DoClick = function()
			self.selectedClass = nil
			if buildPrimRow then buildPrimRow( lp:GetNWString( "con_class", "assault" ) ) end
			if buildGadgetRow then buildGadgetRow( lp:GetNWString( "con_class", "assault" ) ) end
			net.Start( "con_elite" )
			net.WriteString( "" )
			net.SendToServer()
		end
		table.insert( self.eliteButtons, standardButton )
	else
		self.battlePointsLabel = nil
		self.eliteButtons = {}
	end

	local spTitle = right:Add( "DLabel" )
	spTitle:Dock( TOP )
	spTitle:SetText( "SPAWN POINTS" )
	spTitle:SetFont( "DermaDefaultBold" )
	spTitle:SizeToContents()

	local scroll = right:Add( "DScrollPanel" )
	scroll:Dock( TOP )
	scroll:SetTall( 280 )

	local list = vgui.Create( "DListLayout", scroll )
	list:Dock( TOP )

	-- Server-driven list: the availability rules live on the server, so a
	-- marker placed in the map editor a second ago appears immediately. The
	-- old client-side copy of the rules kept falling out of sync (live
	-- report).
	self.spawnList = list
	local function refresh()
		list:Clear()
		net.Start( "con_spawnlist" )
		net.SendToServer()
	end
	refresh()

	local refreshBtn = right:Add( "DButton" )
	refreshBtn:Dock( TOP )
	refreshBtn:DockMargin( 0, 4, 0, 4 )
	refreshBtn:SetTall( 24 )
	refreshBtn:SetText( "REFRESH LIST" )
	refreshBtn:SetTextColor( Color( 40, 40, 40 ) )
	refreshBtn.DoClick = refresh

	local deploy = right:Add( "DButton" )
	deploy:Dock( BOTTOM )
	deploy:DockMargin( 0, 8, 0, 0 )
	deploy:DockPadding( 4, 4, 4, 4 )
	deploy:SetTall( 44 )
	deploy:SetFont( "DermaLarge" )
	deploy:SetText( "DEPLOY" )
	deploy:SetTextColor( Color( 40, 40, 40 ) )
	deploy.DoClick = function()
		if self.deployPending then return end
		if self.selectedClass then
			net.Start( "con_class" )
			net.WriteString( self.selectedClass )
			net.SendToServer()
			self.selectedClass = nil
		end
		self.deployPending = true
		deploy:SetEnabled( false )
		deploy:SetText( "DEPLOYING..." )
		net.Start( "con_deploy" )
		net.SendToServer()
		-- If the connection drops or a reply is lost, allow another attempt.
		timer.Simple( 5, function()
			if not IsValid( frame ) or not self.deployPending then return end
			self.deployPending = false
			deploy:SetEnabled( true )
			deploy:SetText( "DEPLOY" )
		end )
	end
	self.deployButton = deploy

	-- Keep the Battle Point total and the elite affordability current while
	-- the menu stays open. The buttons do not rebuild, so the selected row
	-- keeps its position.
	frame.Think = function( pnl )
		if not IsValid( lp ) then return end
		if pnl.nextEliteRefresh and CurTime() < pnl.nextEliteRefresh then return end
		pnl.nextEliteRefresh = CurTime() + 0.5
		local points = lp:GetNWInt( "con_battle_points", 0 )
		if IsValid( self.battlePointsLabel ) then
			self.battlePointsLabel:SetText( "BATTLE POINTS: " .. points )
		end
		local choice = lp:GetNWString( "con_elite_choice", "" )
		for _, button in ipairs( self.eliteButtons or {} ) do
			if button.eliteClassId then
				local affordable = points >= button.cost
				button:SetEnabled( affordable or choice == button.eliteClassId )
				button:SetTextColor( choice == button.eliteClassId and Color( 120, 255, 120 )
					or ( affordable and Color( 40, 40, 40 ) or Color( 130, 130, 130 ) ) )
			else
				button:SetTextColor( choice == "" and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
			end
		end
	end

	-- auto-refresh the spawn list every 2s while open
	timer.Create( "con_deploy_refresh", 2, 0, function()
		if not IsValid( frame ) then
			timer.Remove( "con_deploy_refresh" )
			return
		end
		if not CON.Deploy.open then
			timer.Remove( "con_deploy_refresh" )
			return
		end
		refresh()
	end )
end

-- Server reply: rebuild the spawn rows from authoritative data (kind 1 =
-- spawn marker or capture point, 2 = squad beacon, 3 = squadmate). Rows are
-- addressed by EDICT INDEX, not
-- by entity reference: markers outside the player's PVS never reach the
-- client, so net.ReadEntity there returned NULL and the old code silently
-- dropped every such row (live report: "No available spawn points." while
-- markers were placed all over the map). The server owns validity - a
-- selection is re-checked there before it is applied.
CON.DeployListBuild = function( entries )
	local self = CON.Deploy
	if not IsValid( self.frame ) or not IsValid( self.spawnList ) then return end
	self.spawnList:Clear()

	local count = 0
	self.spawnButtons = {}
	local kindAccent = {
		[ 1 ] = Color( 110, 125, 140 ),
		[ 2 ] = Color( 70, 150, 235 ),
		[ 3 ] = Color( 85, 195, 120 ),
	}
	for _, e in ipairs( entries ) do
		if e.idx and e.idx > 0 and e.label then
			count = count + 1
			local row = self.spawnList:Add( "DButton" )
			row:Dock( TOP )
			row:DockMargin( 0, 2, 0, 2 )
			row:SetTall( 26 )
			row:SetText( e.label )
			row.spawnIdx = e.idx
			local accent = kindAccent[ e.kind ] or kindAccent[ 1 ]
			row.Paint = function( pnl, w, h )
				local selected = self.selectedIdx == pnl.spawnIdx
				local bg = selected and Color( 36, 72, 46 )
					or ( pnl:IsHovered() and Color( 52, 62, 74 ) or Color( 38, 46, 54 ) )
				surface.SetDrawColor( bg )
				surface.DrawRect( 0, 0, w, h )
				surface.SetDrawColor( accent )
				surface.DrawRect( 0, 0, 4, h )
			end
			-- selection feedback survives the 2s auto-refresh rebuilds: the
			-- chosen row stays green (matched by index, the same wire form
			-- the server uses). Without this the highlight blinked off the
			-- moment the refresh reprinted the list.
			row:SetTextColor( ( e.idx == self.selectedIdx ) and Color( 140, 255, 140 ) or Color( 235, 240, 245 ) )
			row.DoClick = function()
				self.selectedIdx = e.idx
				self.selectedSpawnLabel = e.label
				for _, other in ipairs( self.spawnButtons or {} ) do
					if IsValid( other ) then
						other:SetTextColor( other.spawnIdx == e.idx and Color( 140, 255, 140 ) or Color( 235, 240, 245 ) )
					end
				end
				net.Start( "con_spawn_sel" )
				net.WriteUInt( e.idx, 13 )
				net.SendToServer()
			end
			table.insert( self.spawnButtons, row )
		end
	end

	if count == 0 then
		local empty = self.spawnList:Add( "DLabel" )
		empty:Dock( TOP )
		empty:SetText( "No available spawn points." )
		empty:SetTextColor( Color( 40, 40, 40 ) )
		empty:SizeToContents()
	end
end

net.Receive( "con_spawnlist", function()
	local n = net.ReadUInt( 8 )
	local entries = {}
	for _ = 1, n do
		local kind = net.ReadUInt( 2 )
		local idx = net.ReadUInt( 13 )
		local label = net.ReadString()
		table.insert( entries, { idx = idx, label = label, kind = kind } )
	end
	CON.DeployListBuild( entries )
end )

-- Only close after the server confirms that deployment was accepted.
net.Receive( "con_deploy_result", function()
	local accepted = net.ReadBool()
	local message = net.ReadString()
	local self = CON.Deploy
	if not self.deployPending then return end
	self.deployPending = false
	if accepted then
		if IsValid( self.frame ) then self.frame:Remove() end
		self.open = false
		return
	end
	if IsValid( self.deployButton ) then
		self.deployButton:SetEnabled( true )
		self.deployButton:SetText( "DEPLOY" )
	end
	if message ~= "" then
		chat.AddText( Color( 255, 190, 90 ), "[Contention] ", color_white, message )
	end
end )

-- Open once per death after the kill-cam interval, without reopening when
-- the player closes the panel. Team selection opens this menu separately.
local lastDeathOpened = nil
hook.Add( "Think", "contention_death_deploy_menu", function()
	local ply = LocalPlayer()
	if not IsValid( ply ) then return end
	if ply:Alive() then lastDeathOpened = nil; return end
	if not CON.IsCombatTeam( ply:Team() ) then return end
	local diedAt = ply:GetNWFloat( "con_diedat", 0 )
	if diedAt <= 0 or diedAt == lastDeathOpened then return end
	if CurTime() - diedAt < CON.GetConfig( "RespawnMenuDelay", 10 ) then return end
	if CON.TeamSelect and CON.TeamSelect.open then return end
	if CON.EditorClient and CON.EditorClient.open then return end
	lastDeathOpened = diedAt
	if not CON.Deploy.open then CON.Deploy.Build() end
end )

function CON.Deploy.Toggle()
	if CON.Deploy.open then
		CON.Deploy.Close()
	else
		CON.Deploy.Build()
	end
end

-- One F4 press can reach the toggle more than once (a client prediction pass
-- and the server relay can both arrive); the delay stops the menu from
-- opening and immediately closing.
local function ToggleDeploy()
	local now = RealTime()
	if not IsValid( LocalPlayer() ) then return end
	if now - lastToggleAt < 0.15 then return end
	lastToggleAt = now

	-- A live map editor session parks the body in a frozen free camera. The
	-- F4 menu would open over the free camera, and the server would refuse
	-- DEPLOY in any case ("Finish the map edit before deploying"). This check
	-- blocks the toggle for both entry paths (the F4 bind and the con_deploy
	-- console command) at one point.
	if CON.EditorClient and CON.EditorClient.open then
		chat.AddText( Color( 255, 140, 90 ), "[Contention] ", color_white, "Close the map editor first (con_edit)." )
		return
	end

	-- The join menu (`cl_teamselect.lua`) is the condition while no side
	-- exists. The deploy frame would stack over it and let the player select
	-- rows that the server must then reject with `con_team`. The same check
	-- blocks this path.
	if CON.TeamSelect and CON.TeamSelect.open then
		chat.AddText( Color( 255, 140, 90 ), "[Contention] ", color_white, "Pick a team first." )
		return
	end

	CON.Deploy.Toggle()
end

-- The engine delivers F4 through the server-side GM:ShowSpare2 hook. The
-- client realm does not receive PlayerButtonDown in singleplayer, so the
-- server relays the press back and this client owns the deploy UI.
net.Receive( "con_deploy_toggle", function()
	ToggleDeploy()
end )

-- Console fallback: bindable to any key and usable in singleplayer or while
-- the menu is already open (con_deploy toggles).
concommand.Add( "con_deploy", ToggleDeploy )
