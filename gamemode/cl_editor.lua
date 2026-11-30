-- In-game editor interface (client).
-- `con_edit` enters a detached free camera: WASD and the mouse control the
-- view, the left mouse button applies the active tool at the crosshair, and
-- LALT frees the mouse to click the tool panel. `con_edit` closes the editor
-- again. The server verifies host or admin permission, or singleplayer.

CON.EditorClient = {
	open = false,
	uiMouse = false,
	tool = "capture",
	selTeam = 0,
	selVeh = "jeep",
	selVehTeam = 0,
	botCount = 8,
	botTeam = 1,
	selIdx = nil,   -- crosshair-selected marker, from the server list
	selKind = nil,  -- 1 capture, 2 spawn, 3 vehicle
	selPos = nil,
	selRadius = nil,
	markers = {},   -- server-streamed editor marker list (see con_markers)
	aimPos = nil,
	cam = { pos = nil, yaw = 0, pitch = 0, prevAttack = false },
}

local TOOL_NAMES = {
	capture = "Capture point",
	spawn = "Spawn point",
	vehicle = "Vehicle spawn",
	delete = "Delete (green marker)",
	move = "Move (green marker)",
	radiusPlus = "Capture radius +",
	radiusMinus = "Capture radius -",
	timePlus = "Capture time +",
	timeMinus = "Capture time -",
}
local TOOL_ORDER = { "capture", "spawn", "vehicle", "delete", "move", "radiusPlus", "radiusMinus", "timePlus", "timeMinus" }

-- Wire numbers come from the shared table (sh_editor_operations.lua) so the
-- client and the server cannot drift apart: a changed number on one side
-- silently called the wrong operation on the other (assessment finding C-8).
-- The server sources the same table (sv_editor.lua); both load the module
-- before this file (see cl_init.lua).
local EditorOperation = CON.EditorOperation

local function toolForward()
	local cam = CON.EditorClient.cam
	return Angle( cam.pitch, cam.yaw, 0 ):Forward()
end

-- Session plumbing -----------------------------------------------------------
local function closeEditor()
	local ec = CON.EditorClient
	ec.open = false
	ec.uiMouse = false
	ec.selIdx = nil
	ec.selKind = nil
	ec.selPos = nil
	ec.selRadius = nil
	ec.aimPos = nil
	if IsValid( ec.frame ) then ec.frame:Remove() end

	-- session op (SESSION, bool): unfreeze the body server-side
	net.Start( "con_editor" )
	net.WriteUInt( EditorOperation.SESSION, 8 )
	net.WriteBool( false )
	net.SendToServer()
end

local function startSession()
	local ec = CON.EditorClient
	if ec.open then return end

	local ply = LocalPlayer()
	local eye = IsValid( ply ) and ply:EyePos() or vector_origin
	local ang = IsValid( ply ) and ply:EyeAngles() or angle_zero
	ec.cam.pos = eye + Vector( 0, 0, 16 )
	ec.cam.yaw = ang.yaw
	ec.cam.pitch = math.Clamp( ang.pitch, -89, 89 )
	ec.open = true

	-- SESSION op, bool true: freeze body + mark session (damage-ignored)
	net.Start( "con_editor" )
	net.WriteUInt( EditorOperation.SESSION, 8 )
	net.WriteBool( true )
	net.SendToServer()

	-- panel builds hidden; LALT shows it
	CON.EditorClient.Build()
end

-- The inline warning line for the editor. It uses one colored chat format
-- for the crosshair checks in `performTool` and the host or admin check.
local function editorWarn( msg )
	chat.AddText( Color( 255, 140, 90 ), "[Contention] ", color_white, msg )
end

-- Tool execution at the crosshair --------------------------------------------
local function performTool()
	local ec = CON.EditorClient
	local cam = ec.cam
	local fwd = toolForward()
	if fwd:LengthSqr() < 0.01 then return end

	if ec.tool == "capture" then
		net.Start( "con_editor" )
		net.WriteUInt( EditorOperation.PLACE_CAPTURE, 8 )
		net.WriteVector( cam.pos )
		net.WriteVector( fwd )
		net.SendToServer()
	elseif ec.tool == "spawn" then
		net.Start( "con_editor" )
		net.WriteUInt( EditorOperation.PLACE_SPAWN, 8 )
		net.WriteUInt( ec.selTeam, 3 )
		net.WriteVector( cam.pos )
		net.WriteVector( fwd )
		net.SendToServer()
	elseif ec.tool == "vehicle" then
		net.Start( "con_editor" )
		net.WriteUInt( EditorOperation.PLACE_VEHICLE, 8 )
		net.WriteString( ec.selVeh )
		net.WriteUInt( ec.selVehTeam, 3 )
		net.WriteVector( cam.pos )
		net.WriteVector( fwd )
		net.SendToServer()
	elseif ec.tool == "delete" then
		if not ec.selIdx then
			editorWarn( "Nothing under the crosshair to delete." )
			return
		end
		net.Start( "con_editor" )
		net.WriteUInt( EditorOperation.DELETE, 8 )
		net.WriteUInt( ec.selIdx, 13 )
		net.SendToServer()
	elseif ec.tool == "move" then
		if not ec.selIdx then
			editorWarn( "Nothing under the crosshair to move." )
			return
		end
		net.Start( "con_editor" )
		net.WriteUInt( EditorOperation.MOVE, 8 )
		net.WriteUInt( ec.selIdx, 13 )
		net.WriteVector( cam.pos )
		net.WriteVector( fwd )
		net.SendToServer()
	elseif ec.tool == "radiusPlus" or ec.tool == "radiusMinus" or ec.tool == "timePlus" or ec.tool == "timeMinus" then
		if not ec.selIdx or ec.selKind ~= 1 then
			editorWarn( "Crosshair-select a capture point first (large sphere)." )
			return
		end
		-- the radius pair and the time pair share one payload layout:
		-- ADJ_RADIUS / ADJ_TIME decide which value the bool adjusts
		local op = ( ec.tool == "radiusPlus" or ec.tool == "radiusMinus" ) and EditorOperation.ADJ_RADIUS or EditorOperation.ADJ_TIME
		net.Start( "con_editor" )
		net.WriteUInt( op, 8 )
		net.WriteUInt( ec.selIdx, 13 )
		net.WriteBool( ( ec.tool == "radiusPlus" or ec.tool == "timePlus" ) )
		net.SendToServer()
	end
end

-- Panel ----------------------------------------------------------------------
local function pickTeamButtons( holder, getter, setter, opts )
	opts = opts or { { "Neutral", 0 }, { "Combine", 1 }, { "Resistance", 2 } }
	local row = holder:Add( "DPanel" )
	row:Dock( TOP )
	row:DockMargin( 0, 2, 0, 2 )
	row:SetTall( 26 )
	local buttons = {}
	for i, item in ipairs( opts ) do
		local b = row:Add( "DButton" )
		b:Dock( LEFT )
		b:SetWide( 100 )
		b:SetText( item[1] )
		b.DoClick = function()
			setter( item[2] )
			for _, other in ipairs( buttons ) do
				other:SetTextColor( other.thinkVal == item[2] and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
			end
		end
		b.thinkVal = item[2]
		buttons[ i ] = b
	end
	for _, b in ipairs( buttons ) do
		b:SetTextColor( b.thinkVal == getter() and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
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
	local ec = CON.EditorClient
	if IsValid( ec.frame ) then ec.frame:Remove() end

	local frame = vgui.Create( "DFrame" )
	frame:SetSize( 330, 600 )
	frame:SetPos( ScrW() - 350, 40 )
	frame:SetTitle( "Contention Map Editor" )
	-- Closing the panel window must not end the map editor session. It only
	-- returns the mouse to the free camera. Only `con_edit` ends the session.
	frame:SetDeleteOnClose( false )
	frame.OnClose = function( pnl )
		ec.uiMouse = false
		pnl:Hide()
	end
	-- PlayerButtonDown does not fire while MakePopup holds keyboard focus.
	frame.OnKeyCodePressed = function( pnl, code )
		if code == KEY_LALT then
			ec.uiMouse = false
			pnl:Hide()
		end
	end
	-- Required for the panel to receive mouse input once shown. While hidden,
	-- the camera is in free-look mode and the mouse drives the view instead.
	frame:MakePopup()
	frame:Hide()
	ec.frame = frame

	local scroll = frame:Add( "DScrollPanel" )
	scroll:Dock( FILL )

	local list = vgui.Create( "DListLayout", scroll )
	list:Dock( TOP )
	list:DockPadding( 6, 6, 6, 6 )

	local function btn( text, click )
		local b = list:Add( "DButton" )
		b:Dock( TOP )
		b:DockMargin( 0, 3, 0, 3 )
		b:SetTall( 28 )
		b:SetText( text )
		b:SetTextColor( Color( 40, 40, 40 ) )
		b.DoClick = click
		return b
	end

	header( list, "CROSSHAIR TOOL (LMB to use)" )
	local toolButtons = {}

	-- Single update point, so the settings rows (spawn team and vehicle
	-- type or team) can activate their own tool as a tool button click does.
	local function setTool( t )
		ec.tool = t
		for _, other in ipairs( toolButtons ) do
			other:SetTextColor( other.toolId == t and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
		end
	end

	for _, t in ipairs( TOOL_ORDER ) do
		local b = list:Add( "DButton" )
		b:Dock( TOP )
		b:DockMargin( 0, 3, 0, 3 )
		b:SetTall( 26 )
		b:SetText( TOOL_NAMES[ t ] or t )
		b.toolId = t
		b:SetTextColor( ( ec.tool == t ) and Color( 120, 255, 120 ) or Color( 40, 40, 40 ) )
		b.DoClick = function()
			setTool( t )
		end
		table.insert( toolButtons, b )
	end

	header( list, "SPAWN TOOL — TEAM" )
	pickTeamButtons( list, function() return ec.selTeam end, function( v )
		ec.selTeam = v
		setTool( "spawn" )
	end )

	header( list, "VEHICLE TOOL — TYPE + TEAM" )
	local combo = list:Add( "DComboBox" )
	combo:Dock( TOP )
	combo:DockMargin( 0, 3, 0, 3 )
	combo:SetTall( 26 )
	combo:AddChoice( "Jeep (Tau Cannon)", "jeep", true )
	combo:AddChoice( "Combine APC", "apc" )
	combo:AddChoice( "Combat Helicopter", "heli" )
	combo.OnSelect = function( _, _, _, val )
		ec.selVeh = val
		setTool( "vehicle" )
	end
	pickTeamButtons( list, function() return ec.selVehTeam end, function( v )
		ec.selVehTeam = v
		setTool( "vehicle" )
	end )

	header( list, "MAP FILE" )
	local function sendOp( op )
		net.Start( "con_editor" )
		net.WriteUInt( op, 8 )
		net.SendToServer()
	end
	btn( "SAVE to data/contention/maps/<map>.json", function() sendOp( EditorOperation.SAVE ) end )
	btn( "LOAD from file", function() sendOp( EditorOperation.LOAD ) end )
	btn( "WIPE all placements (unsaved)", function() sendOp( EditorOperation.WIPE ) end )
	btn( "Re-letter capture points", function() sendOp( EditorOperation.RENUMBER ) end )

	header( list, "BOT SPAWNER" )
	pickTeamButtons( list, function() return ec.botTeam end, function( v ) ec.botTeam = v end,
		{ { "Combine", 1 }, { "Resistance", 2 } } )
	local slider = list:Add( "DNumSlider" )
	slider:Dock( TOP )
	slider:SetTall( 26 )
	slider:SetText( "Bots to queue on that team" )
	slider:SetMin( 0 )
	slider:SetMax( 32 )
	slider:SetDecimals( 0 )
	slider:SetValue( ec.botCount )
	slider.OnValueChanged = function( _, val )
		ec.botCount = math.Round( math.Clamp( tonumber( val ) or 0, 0, 32 ) )
	end
	btn( "SPAWN BOTS", function()
		net.Start( "con_editor" )
		net.WriteUInt( EditorOperation.SPAWN_BOTS, 8 )
		net.WriteUInt( math.max( 0, math.floor( ec.botCount or 0 ) ), 6 )
		net.WriteUInt( ec.botTeam, 3 )
		net.SendToServer()
	end )
	btn( "DELETE ALL BOTS", function()
		net.Start( "con_editor" )
		net.WriteUInt( EditorOperation.DELETE_BOTS, 8 )
		net.SendToServer()
	end )

	local note = list:Add( "DLabel" )
	note:Dock( TOP )
	note:SetTextColor( Color( 40, 40, 40 ) )
	note:SetText( "Controls:\nWASD fly, SHIFT fast, SPACE/CTRL up-down\nMouse freelook, LMB uses the active tool\nLALT release mouse (this panel)\ncon_edit again to leave\nGreen highlight = crosshair selection (streamed markers).\nNeutral spawns bind to the nearest capture point.\nBase spawns always belong to their team.\nVehicle marker team = ownership; unclaimed = neutral vehicle." )
	note:SizeToContents()
end

net.Receive( "con_editor_perm_res", function()
	local allowed = net.ReadBool()
	if not allowed then
		editorWarn( "The in-game editor is host/admin only in this configuration." )
		return
	end
	startSession()
end )

concommand.Add( "con_edit", function()
	local ec = CON.EditorClient
	if ec.open then
		closeEditor()
		return
	end
	net.Start( "con_editor_perm" )
	net.SendToServer()
end )

-- LALT toggles between mouse panel mode and free camera mode.
hook.Add( "PlayerButtonDown", "con_editor_alt", function( ply, btn )
	if ply ~= LocalPlayer() then return end
	if not IsFirstTimePredicted() then return end
	local ec = CON.EditorClient
	if not ec.open then return end
	if btn ~= KEY_LALT then return end

	ec.uiMouse = not ec.uiMouse
	if IsValid( ec.frame ) then
		if ec.uiMouse then ec.frame:Show() else ec.frame:Hide() end
	end
end )

-- Free camera input -----------------------------------------------------------
-- CreateMove keeps the mouse deltas alive even while the movement itself is
-- swallowed, which is what lets a local camera fly while the player stands.
hook.Add( "CreateMove", "con_editor_fly", function( cmd )
	local ec = CON.EditorClient
	if not ec.open or ec.uiMouse then return end

	local cam = ec.cam
	cam.yaw = math.NormalizeAngle( cam.yaw - cmd:GetMouseX() * 0.0022 )
	-- mouse up must look UP: the OS delta is positive-down and pitch is
	-- positive-down too, so the raw delta carries over in the same sign
	cam.pitch = math.Clamp( cam.pitch + cmd:GetMouseY() * 0.0022, -89, 89 )

	local btn = cmd:GetButtons()
	local fwd = Angle( 0, cam.yaw, 0 ):Forward()
	local right = Angle( 0, cam.yaw, 0 ):Right()
	local move = Vector()
	if bit.band( btn, IN_FORWARD ) ~= 0 then move = move + fwd end
	if bit.band( btn, IN_BACK ) ~= 0 then move = move - fwd end
	if bit.band( btn, IN_MOVELEFT ) ~= 0 then move = move - right end
	if bit.band( btn, IN_MOVERIGHT ) ~= 0 then move = move + right end
	if bit.band( btn, IN_JUMP ) ~= 0 then move = move + Vector( 0, 0, 1 ) end
	if bit.band( btn, IN_DUCK ) ~= 0 then move = move - Vector( 0, 0, 1 ) end

	if move:LengthSqr() > 0 then move:Normalize() end
	local speed = 480
	if bit.band( btn, IN_SPEED ) ~= 0 then speed = speed * 3 end
	cam.pos = cam.pos + move * speed * FrameTime()

	-- primary released -> perform the active tool at the crosshair
	local attack = bit.band( btn, IN_ATTACK ) ~= 0
	if cam.prevAttack and not attack then
		performTool()
	end
	cam.prevAttack = attack

	cmd:SetViewAngles( Angle( cam.pitch, cam.yaw, 0 ) )
	cmd:ClearButtons()
	cmd:ClearMovement()
	return true
end )

-- Camera rendering ------------------------------------------------------------
hook.Add( "CalcView", "con_editor_flycam", function( ply, origin, angles, fov )
	if not CON.EditorClient.open then return end
	local cam = CON.EditorClient.cam
	return {
		origin = cam.pos,
		angles = Angle( cam.pitch, cam.yaw, 0 ),
		fov = fov,
		drawviewer = false,
	}
end )

hook.Add( "ShouldDrawLocalPlayer", "con_editor_hidebody", function()
	if CON.EditorClient.open then return false end
end )

-- Crosshair selection preview -------------------------------------------------
-- Selection now comes from the server-streamed marker list (see the
-- con_markers receiver): point-typed capture/spawn markers outside the
-- body's PVS are never networked, so ents.FindByClass found nothing there -
-- spheres were invisible and move/delete/radius tools silently refused
-- while aiming at them.
hook.Add( "Think", "con_editor_select", function()
	local ec = CON.EditorClient
	if not ec.open then return end

	local tr = util.TraceLine( {
		start = ec.cam.pos,
		endpos = ec.cam.pos + toolForward() * 1400,
		mask = MASK_SOLID,
	} )

	local best, bestDist = nil, 300
	for _, m in ipairs( ec.markers ) do
		local d = tr.HitPos:Distance( m.pos )
		if d < bestDist then
			best, bestDist = m, d
		end
	end
	ec.selIdx = best and best.idx or nil
	ec.selKind = best and best.kind or nil
	ec.selPos = best and best.pos or nil
	ec.selRadius = best and best.radius or nil
	ec.aimPos = tr.HitPos
end )

hook.Add( "PostDrawTranslucentRenderables", "con_editor_render", function( bDepth, bSkybox )
	if bDepth or bSkybox or not CON.EditorClient.open then return end

	local ec = CON.EditorClient
	if ec.aimPos then
		render.SetColorMaterial()
		render.DrawSphere( ec.aimPos + Vector( 0, 0, 2 ), 10, 12, 12, Color( 90, 150, 255, 130 ) )
	end

	if ec.selIdx and ec.selPos then
		render.SetColorMaterial()
		if ec.selKind == 1 then
			render.DrawSphere( ec.selPos, ec.selRadius or 300, 24, 16, Color( 120, 255, 120, 60 ) )
		else
			render.DrawSphere( ec.selPos, 26, 14, 12, Color( 120, 255, 120, 160 ) )
		end
	end
end )

-- Server stream of editor markers: kind 1 capture (radius attached), 2 spawn,
-- 3 vehicle (team attached). This is the ONLY data the editor needs to render
-- and select - the marker entities themselves may not exist client-side at
-- all when the free camera is far from the parked body.
net.Receive( "con_markers", function()
	local n = net.ReadUInt( 8 )
	local markers = {}
	for _ = 1, n do
		local kind = net.ReadUInt( 2 )
		local idx = net.ReadUInt( 13 )
		local pos = net.ReadVector()
		local team, radius = 0, 0
		if kind == 1 then
			radius = net.ReadFloat()
		else
			team = net.ReadUInt( 3 )
		end
		table.insert( markers, { kind = kind, idx = idx, pos = pos, team = team, radius = radius } )
	end
	CON.EditorClient.markers = markers
end )

-- Reticle + status line -------------------------------------------------------
hook.Add( "HUDPaint", "con_editor_hud", function()
	local ec = CON.EditorClient
	if not ec.open then return end

	if not ec.uiMouse then
		local cx, cy = ScrW() / 2, ScrH() / 2
		surface.SetDrawColor( 80, 220, 120, 220 )
		surface.DrawRect( cx - 2, cy - 2, 4, 4 )
	end

	-- The status block anchors top-RIGHT and sizes to its own text: the
	-- game's ticket bar sits top-left and the round timer / flag strip sit
	-- centre-top, so neither the full-width strip nor a left strip avoids
	-- covering them. Auto-width keeps it out of both on any resolution.
	local toolLine = "Tool: " .. ( TOOL_NAMES[ ec.tool ] or ec.tool )
	local altText = ec.uiMouse and "LALT fly again" or "LALT panel"
	local hintLine = "WASD fly · SHIFT fast · SPACE/CTRL up-down · LMB tool · " .. altText .. " · con_edit quit"

	surface.SetFont( "DermaDefaultBold" )
	local wTool = surface.GetTextSize( toolLine )
	surface.SetFont( "DermaDefault" )
	local wHint = surface.GetTextSize( hintLine )

	-- dark block so the hints read against bright maps
	local bw = math.max( wTool, wHint ) + 24
	surface.SetDrawColor( 0, 0, 0, 150 )
	surface.DrawRect( ScrW() - bw, 0, bw, 44 )

	draw.SimpleText( toolLine, "DermaDefaultBold", ScrW() - 12, 6, Color( 160, 255, 170 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP )
	draw.SimpleText( hintLine, "DermaDefault", ScrW() - 12, 24, Color( 210, 220, 230 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP )
end )
