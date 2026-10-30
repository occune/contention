-- HUD: tickets, timer, flag strip, health/ammo, vehicle HP, beams FX, notices.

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
	if bSkybox or #beams == 0 then return end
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

-- notices
local notices = {}
net.Receive( "con_notify", function()
	local msg = net.ReadString()
	local life = net.ReadFloat() or 3
	table.insert( notices, { msg = msg, dieAt = CurTime() + life } )
end )

-- hide stock HL2 HUD pieces; we draw our own
hook.Add( "HUDShouldDraw", "contention_hidehud", function( name )
	if name == "CHudHealth" or name == "CHudAmmo" or name == "CHudBattery" or name == "CHudSecondaryAmmo" then
		return false
	end
end )

local function teamColor( t, a )
	local c = CON.Colors[ t ] or CON.Colors.neutral
	return Color( c.r, c.g, c.b, a or c.a )
end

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

hook.Add( "HUDPaint", "contention_hud", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) then return end
	local w, h = ScrW(), ScrH()

	local roundState = GetGlobalInt( "con_round_state", 0 )

	-- waiting-for-players banner (round global 0)
	if roundState == 0 then
		local need = GetGlobalInt( "con_wait_need", 10 )
		local n1, n2 = 0, 0
		for _, p in ipairs( player.GetAll() ) do
			if p:Team() == CON.TEAM_COMBINE then n1 = n1 + 1 end
			if p:Team() == CON.TEAM_RESISTANCE then n2 = n2 + 1 end
		end
		if n1 < need or n2 < need then
			draw.SimpleText( "WAITING FOR PLAYERS", "DermaLarge", w / 2, h * 0.18, Color( 255, 190, 90 ), TEXT_ALIGN_CENTER )
			draw.SimpleText( string.format( "Combine %d/%d    Resistance %d/%d  -  round timer starts when both sides are filled",
				n1, need, n2, need ), "DermaDefault", w / 2, h * 0.18 + 30, Color( 220, 220, 220 ), TEXT_ALIGN_CENTER )
		end
	end

	-- round over banner
	if roundState == 2 then
		local winner = GetGlobalInt( "con_round_winner", 0 )
		local col = winner == 0 and CON.Colors.neutral or CON.Colors[ winner ]
		draw.SimpleText( winner == 0 and "ROUND OVER" or ( CON.TeamName( winner ) .. " VICTORY" ), "DermaLarge", w / 2, h * 0.18, Color( col.r, col.g, col.b ), TEXT_ALIGN_CENTER )
		draw.SimpleText( "Next round starting soon...", "DermaDefault", w / 2, h * 0.18 + 30, Color( 220, 220, 220 ), TEXT_ALIGN_CENTER )
	end

	-- tickets
	for _, t in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		local tickets = GetGlobalInt( "con_tickets_" .. t, 0 )
		local txt = CON.TeamName( t ) .. ": " .. tickets
		local col = teamColor( t, 255 )
		local y = 14 + ( t - 1 ) * 20
		draw.SimpleText( txt, "DermaDefaultBold", 14, y, col, TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )
		surface.SetDrawColor( col.r, col.g, col.b, 120 )
		surface.DrawRect( 14 + 110, y, math.min( 220, tickets * 0.44 ), 14 )
	end

	-- time left (hidden while the round is held waiting for players)
	local endAt = GetGlobalFloat( "con_round_endat", 0 )
	if roundState == 0 and endAt == 0 then return end
	local left = math.max( endAt - CurTime(), 0 )
	local mm = math.floor( left / 60 )
	local ss = math.floor( left % 60 )
	draw.SimpleText( string.format( "%02d:%02d", mm, ss ), "DermaLarge", w / 2, 8, Color( 230, 230, 230 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )

	-- flag strip
	local points = {}
	for _, cp in ipairs( ents.FindByClass( "contention_capture_point" ) ) do
		table.insert( points, { ent = cp } )
	end
	table.sort( points, function( a, b ) return a.ent:EntIndex() < b.ent:EntIndex() end )

	local startX = w / 2 - ( #points * 26 ) / 2
	for _, item in ipairs( points ) do
		local cp = item.ent
		local owner = cp:GetNWInt( "con_owner", 0 )
		local contested = cp:GetNWBool( "con_contested", false )
		local col = teamColor( owner, 255 )
		local x = startX + 0
		startX = startX + 26
		surface.SetDrawColor( 10, 10, 10, 200 )
		surface.DrawRect( x, 46, 22, 22 )
		if contested then
			surface.SetDrawColor( 255, 80, 80, 160 )
			surface.DrawOutlinedRect( x, 46, 22, 22 )
		else
			surface.SetDrawColor( col.r, col.g, col.b, 220 )
			surface.DrawRect( x + 2, 48, 18, 18 )
		end
	end

	-- class & deploy hint
	local classId = lp:GetNWString( "con_class", "assault" )
	local cls = CON.GetClassOrDefault( classId )
	draw.SimpleText( "Class: " .. cls.name .. "   [F4] Deploy menu", "DermaDefault", 14, h - 44, Color( 200, 200, 200, 180 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_TOP )

	if not lp:Alive() then
		local diedAt = lp:GetNWFloat( "con_diedat", 0 )
		local respawnAfter = CON.GetConfig( "RespawnDelay", 4 )
		local left2 = math.max( respawnAfter - ( CurTime() - diedAt ), 0 )
		if diedAt > 0 and left2 > 0 then
			draw.SimpleText( string.format( "Deploying in %.1f...", left2 ), "DermaLarge", w / 2, h * 0.5, Color( 255, 220, 160 ), TEXT_ALIGN_CENTER )
		else
			draw.SimpleText( "Choose a spawn point and DEPLOY in the [F4] menu", "DermaDefault", w / 2, h * 0.5, Color( 255, 220, 160 ), TEXT_ALIGN_CENTER )
		end
	end

	drawCenterNotices()

	-- ammo / vehicle status
	if lp:InVehicle() then
		local seat = lp:GetVehicle()
		local body = seat:GetNWEntity( "con_vehicle" )
		if not IsValid( body ) then body = seat end
		local hp = body:GetNWFloat( "con_vhp", 0 )
		local maxhp = body:GetNWFloat( "con_vhpmax", 1 )
		if hp > 0 or body:GetClass() ~= "prop_vehicle_jeep" then
			surface.SetDrawColor( 20, 20, 20, 180 )
			surface.DrawRect( w / 2 - 140, h - 108, 280, 20 )
			surface.SetDrawColor( 90, 190, 255, 230 )
			surface.DrawRect( w / 2 - 138, h - 106, 276 * math.Clamp( hp / math.max( maxhp, 1 ), 0, 1 ), 16 )
			draw.SimpleText( "VEHICLE " .. tostring( math.ceil( hp ) ) .. " / " .. tostring( math.ceil( maxhp ) ), "DermaDefault", w / 2, h - 98, Color( 255, 255, 255 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
		end

		if body:GetNWBool( "con_tau", false ) then
			local charge = body:GetNWFloat( "con_taucharge", 0 )
			surface.SetDrawColor( 20, 20, 20, 180 )
			surface.DrawRect( w / 2 - 140, h - 82, 280, 14 )
			surface.SetDrawColor( 130 + 120 * charge, 210, 255, 200 )
			surface.DrawRect( w / 2 - 138, h - 80, 276 * charge, 10 )
		end
	else
		local wep = lp:GetActiveWeapon()
		if IsValid( wep ) and wep.ContentionGun and wep.Primary then
			local clip = wep:Clip1()
			local reserve = lp:GetAmmoCount( wep:GetPrimaryAmmoType() )
			draw.SimpleText( ( clip >= 0 and clip or "— Empty —" ) .. " / " .. reserve, "DermaLarge", w - 20, h - 60, Color( 230, 230, 230 ), TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM )

			-- reload help
			if clip >= 0 and clip <= math.ceil( wep.Primary.ClipSize * 0.25 ) and reserve > 0 then
				draw.SimpleText( "LOW AMMO — press R", "DermaDefaultBold", w / 2, h - 140, Color( 255, 180, 60 ), TEXT_ALIGN_CENTER )
			end
		end

		-- health/armor bars bottom-left
		local hp = lp:Health()
		local MaxHealth = lp:GetMaxHealth()
		local hpCol = hp <= 30 and Color( 255, 70, 70 ) or Color( 140, 230, 120 )
		surface.SetDrawColor( 20, 20, 20, 180 )
		surface.DrawRect( 14, h - 92, 220, 18 )
		surface.SetDrawColor( hpCol.r, hpCol.g, hpCol.b, 230 )
		surface.DrawRect( 16, h - 90, 216 * math.Clamp( hp / math.max( MaxHealth, 1 ), 0, 1 ), 14 )
		draw.SimpleText( "HP " .. hp, "DermaDefault", 24, h - 86, Color( 10, 10, 10 ), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER )

		local armor = lp:Armor()
		if armor > 0 then
			surface.SetDrawColor( 20, 20, 20, 180 )
			surface.DrawRect( 14, h - 68, 220, 14 )
			surface.SetDrawColor( 90, 150, 255, 220 )
			surface.DrawRect( 16, h - 66, 216 * math.Clamp( armor / 100, 0, 1 ), 10 )
		end
	end
end )

-- ready banner when HUD finishes loading
hook.Add( "InitPostEntity", "contention_hud_ready", function()
	print( "[Contention] HUD online." )
end )
