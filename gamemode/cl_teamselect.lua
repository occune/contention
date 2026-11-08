-- Join menu: the team choice is shown the moment a player spawns in without
-- a combat team. Layout follows the user prototype verbatim: two split
-- character cards (left rebel, right combine soldier, "standing and holding
-- a gun"), a thick black center divider, and a full-width footer band with
-- "PLAY AS RESISTANCE / PLAY AS COMBINE". Cards are clickable too - the two
-- footer captions stay the canonical buttons.
-- con_team resolves the pick server-side (fresh-pick branch in sv_gamemode);
-- this file adds no net channel of its own: the menu closes when the
-- LocalPlayer's networked team actually changes, which also covers a server
-- refusal (round state == 2 rejects the pick) through the 5s re-arm below.

CON.TeamSelect = {
	open = false,
	picked = nil,  -- team id of an in-flight pick, nil when idle/re-armed
	pickedAt = 0,
	refs = {},     -- clientside attachments owned by the open menu (weapons)
}

local COL_BG    = Color( 16, 18, 22, 255 )
local COL_CARD  = Color( 23, 27, 34, 255 )
local COL_HOVER = Color( 34, 40, 50, 255 )
local COL_LINE  = Color( 8, 8, 8, 255 )
local COL_TXT   = Color( 235, 235, 235, 255 )

local FOOT_H = 128
local LINE_H = 8
local DIV_W = 10

-- Character + rifle per prototype ("REBEL STANDING AND HOLDING A GUN" /
-- "COMBINE STANDING AND HOLDING A GUN"): stock HL2 assets on every install;
-- the AR2 doubles as the kit's primary shape on both sides.
local CARD_MODEL = {
	[ CON.TEAM_RESISTANCE ] = "models/player/group01/male_07.mdl",
	[ CON.TEAM_COMBINE ] = "models/player/combine_soldier.mdl",
}
local CARD_WEAPON = "models/weapons/w_rif_ar2.mdl"

local function cardHoverPaint( bg, hov )
	if hov then bg = COL_HOVER end
	surface.SetDrawColor( bg.r, bg.g, bg.b, bg.a )
end

local function makeCard( root, teamId, yaw )
	local mdl = vgui.Create( "DModelPanel", root )
	mdl:SetPaintBackground( false )
	mdl:SetModel( CARD_MODEL[ teamId ] )
	mdl:SetMouseInputEnabled( false ) -- clicks fall through to the root half
	mdl:SetFOV( 62 )

	local ent = mdl.Entity
	if IsValid( ent ) then
		table.insert( CON.TeamSelect.refs, ent ) -- panel teardown cleans the CSEnt too
		local camPos = Vector( 92, -30, 60 )
		mdl:SetCamPos( camPos )
		mdl:SetLookAng( ( Vector( 0, 0, 52 ) - camPos ):GetNormalized():Angle() )
		mdl:SetAmbientLight( Color( 150, 150, 155 ) )
		mdl:SetDirectionalLight( TOP, Color( 255, 250, 240 ) )

		-- pinned stance, no drag-spin: the prototype poses the two factions
		-- statically, facing the camera
		mdl.LayoutEntity = function( pnl, e )
			e:SetAngles( Angle( 0, yaw, 0 ) )
		end

		local seq = ent:LookupSequence( "pose_standing_01" )
		if not seq or seq < 0 then seq = ent:LookupSequence( "pose_standing_02" ) end
		if seq and seq >= 0 then
			ent:SetSequence( seq )
			ent:SetCycle( 0 )
			ent:SetPlaybackRate( 0 )
		end

		-- rifle rides the real hand bone inside the panel camera. NoDraw keeps
		-- the ClientsideModel out of the live world (a plain ClientsideModel
		-- would float where the card entity parks near origin); the manual
		-- PostDrawModel draw fires only inside the panel's own 3D context.
		local hand = ent:LookupBone( "ValveBiped.Bip01_R_Hand" )
		if hand then
			local wep = ClientsideModel( CARD_WEAPON, RENDERGROUP_OPAQUE )
			if IsValid( wep ) then
				wep:SetNoDraw( true )
				wep:SetPos( ent:GetPos() + Vector( 26, -12, 54 ) )
				wep:SetAngles( ent:GetAngles() )
				wep:FollowBone( ent, hand )
				mdl.PostDrawModel = function( pnl, e )
					if IsValid( wep ) then wep:DrawModel() end
				end
				table.insert( CON.TeamSelect.refs, wep )
			end
		end
	end
	return mdl
end

local function pickTeam( teamId )
	local self = CON.TeamSelect
	if self.picked then return end -- one pick in flight; re-armed by the Think timeout
	self.picked = teamId
	self.pickedAt = RealTime()
	net.Start( "con_team" )
	net.WriteUInt( teamId, 3 )
	net.SendToServer()
end

local function footerButton( root, teamId, label, col )
	local b = root:Add( "DButton" )
	b:SetText( label )
	b:SetFont( "DermaLarge" )
	b:SetTextColor( COL_TXT )
	b.DoClick = function()
		if CON.TeamSelect.picked then return end
		pickTeam( teamId )
	end
	-- flat plate matching the HUD's dark tiles; the team tint lands only on
	-- hover/press so the warmup picker stays part of the same restrained
	-- world as the rest of the HUD
	b.Paint = function( pnl, w, h )
		local step = ( pnl:IsHovered() and 1 or 0 ) + ( pnl:IsDown() and 1 or 0 )
		local bg = Color( 23, 27, 34 )
		local tint = col
		if step == 1 then
			bg = Color( math.floor( ( bg.r + tint.r ) / 3 ), math.floor( ( bg.g + tint.g ) / 3 ), math.floor( ( bg.b + tint.b ) / 3 ) )
		elseif step >= 2 then
			bg = Color( math.floor( bg.r * 0.6 + tint.r * 0.4 ), math.floor( bg.g * 0.6 + tint.g * 0.4 ), math.floor( bg.b * 0.6 + tint.b * 0.4 ) )
		end
		surface.SetDrawColor( bg.r, bg.g, bg.b )
		surface.DrawRect( 0, 0, w, h )
		if CON.TeamSelect.picked then
			surface.SetDrawColor( 10, 10, 10, 120 )
			surface.DrawRect( 0, 0, w, h )
		end
	end
	return b
end

function CON.TeamSelect.Close()
	local self = CON.TeamSelect
	self.picked = nil
	if IsValid( self.root ) then self.root:Remove() end -- OnRemove clears refs + open flag
	self.open = false
end

function CON.TeamSelect.Open()
	local self = CON.TeamSelect
	if self.open then return end
	if not IsValid( LocalPlayer() ) then return end

	local W, H = ScrW(), ScrH()
	local root = vgui.Create( "DPanel" )
	root:SetPos( 0, 0 )
	root:SetSize( W, H )
	root:MakePopup()
	root:SetPaintBackground( false )
	self.root = root
	self.open = true
	self.picked = nil

	root.curs = { x = W / 2, y = H / 2 }
	root.OnCursorMoved = function( pnl, x, y )
		pnl.curs = { x = x, y = y }
	end

	-- the two card halves double as click targets (the prototype captions
	-- stay the canonical buttons; clicking a character is the usual
	-- "obvious" gesture for this menu shape)
	root.OnMousePressed = function( pnl, code )
		if code ~= MOUSE_LEFT then return end
		local x, y = pnl:ScreenToLocal( gui.MousePos() )
		local w, cardH = pnl:GetWide(), pnl.cardH or 0
		if y > cardH then return end -- footer band: the buttons own it
		if math.abs( x - w / 2 ) < DIV_W / 2 then return end -- on the divider
		pickTeam( x < w / 2 and CON.TEAM_RESISTANCE or CON.TEAM_COMBINE )
	end

	root.OnRemove = function()
		for _, ref in ipairs( self.refs ) do
			if IsValid( ref ) then ref:Remove() end
		end
		self.refs = {}
		self.open = false
	end

	-- close on the server-confirmed team change; round-ending refusals
	-- re-arm the buttons so the menu can never wedge without a dev command
	root.Think = function( pnl )
		local lp = LocalPlayer()
		if IsValid( lp ) and CON.IsCombatTeam( lp:Team() ) then
			CON.TeamSelect.Close()
			return
		end
		if self.picked and RealTime() - self.pickedAt > 5 then
			self.picked = nil
		end
	end

	-- cards + footer live in one layout: cards fill the top, separator line
	-- and footer band sit at the bottom (prototype proportions)
	root.cardL = makeCard( root, CON.TEAM_RESISTANCE, -18 )
	root.cardR = makeCard( root, CON.TEAM_COMBINE, 18 )
	root.btnRes = footerButton( root, CON.TEAM_RESISTANCE, "PLAY AS RESISTANCE", Color( 255, 150, 50 ) ) -- cl_flags ownerColor hues
	root.btnCom = footerButton( root, CON.TEAM_COMBINE, "PLAY AS COMBINE", Color( 90, 150, 255 ) )

	root.PerformLayout = function( pnl, w, h )
		local cardH = h - FOOT_H - LINE_H
		pnl.cardH = cardH
		if IsValid( pnl.cardL ) then
			pnl.cardL:SetPos( 0, 0 )
			pnl.cardL:SetSize( math.floor( ( w - DIV_W ) / 2 ), cardH )
		end
		if IsValid( pnl.cardR ) then
			pnl.cardR:SetPos( math.ceil( ( w + DIV_W ) / 2 ), 0 )
			pnl.cardR:SetSize( math.floor( ( w - DIV_W ) / 2 ), cardH )
		end
		if IsValid( pnl.btnRes ) then
			pnl.btnRes:SetPos( 0, cardH + LINE_H )
			pnl.btnRes:SetSize( math.floor( ( w - DIV_W ) / 2 ), FOOT_H )
		end
		if IsValid( pnl.btnCom ) then
			pnl.btnCom:SetPos( math.ceil( ( w + DIV_W ) / 2 ), cardH + LINE_H )
			pnl.btnCom:SetSize( math.floor( ( w - DIV_W ) / 2 ), FOOT_H )
		end
	end

	root.Paint = function( pnl, w, h )
		local cardH = pnl.cardH or 0
		local mx = w / 2

		-- base + card backdrops (the model panels themselves paint nothing)
		surface.SetDrawColor( COL_BG.r, COL_BG.g, COL_BG.b, COL_BG.a )
		surface.DrawRect( 0, 0, w, h )
		local hoverRes = pnl.curs.y <= cardH and pnl.curs.x < mx - DIV_W / 2
		local hoverCom = pnl.curs.y <= cardH and pnl.curs.x > mx + DIV_W / 2
		cardHoverPaint( COL_CARD, hoverRes )
		surface.DrawRect( 0, 0, mx - DIV_W / 2, cardH )
		cardHoverPaint( COL_CARD, hoverCom )
		surface.DrawRect( mx + DIV_W / 2, 0, mx - DIV_W / 2, cardH )

		-- thick divider column + separator line + center footer strip
		-- (the prototype's black framework)
		surface.SetDrawColor( COL_LINE.r, COL_LINE.g, COL_LINE.b, COL_LINE.a )
		surface.DrawRect( mx - DIV_W / 2, 0, DIV_W, cardH + LINE_H + FOOT_H )
		surface.DrawRect( 0, cardH, w, LINE_H )

		-- faction captions on the cards (small, the art carries the card)
		local colRes, colCom = Color( 255, 150, 50, 240 ), Color( 90, 150, 255, 240 )
		draw.SimpleText( "RESISTANCE", "DermaDefaultBold", 14, 12, colRes )
		draw.SimpleText( "COMBINE", "DermaDefaultBold", w - 14, 12, colCom, TEXT_ALIGN_RIGHT )

		-- server is winding a finished round down: con_team is refused for
		-- exactly this window, so say so instead of failing silently
		if GetGlobalInt( "con_round_state", 0 ) == 2 then
			draw.SimpleText( "ROUND ENDING - PICK AGAIN IN A MOMENT", "DermaDefaultBold", mx, cardH - 24, Color( 255, 190, 90 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM )
		end
	end
end

-- Opener: 0.25s-throttled patrol. Opens while the LocalPlayer exists and has
-- no combat team; closes as soon as any side exists (also as a safety net
-- after console-side team sets).
local nextCheck = 0
hook.Add( "Think", "contention_joinmenu_alive", function()
	local now = CurTime()
	if now < nextCheck then return end
	nextCheck = now + 0.25

	local lp = LocalPlayer()
	if not IsValid( lp ) then return end

	if CON.IsCombatTeam( lp:Team() ) then
		if CON.TeamSelect.open then CON.TeamSelect.Close() end
		return
	end

	-- a live Zeus flycam needs the cursor for placement, not a modal menu
	if CON.EditorClient and CON.EditorClient.open then return end

	CON.TeamSelect.Open()
end )

-- Dev/escape hatch: reopen the join menu while teamless (a wedged or
-- force-closed menu never leaves a player team-less with no UI available).
concommand.Add( "con_teamselect", function()
	local lp = LocalPlayer()
	if IsValid( lp ) and not CON.IsCombatTeam( lp:Team() ) then
		CON.TeamSelect.Open()
	end
end )
