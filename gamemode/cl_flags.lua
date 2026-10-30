-- World-space visuals: capture zone rings/labels, spawn markers, beacons.

local beamMat = Material( "sprites/physbeam.vmt" )

local function ownerColor( owner, alpha )
	if owner == CON.TEAM_COMBINE then
		return Color( 90, 150, 255, alpha )
	elseif owner == CON.TEAM_RESISTANCE then
		return Color( 255, 150, 50, alpha )
	end
	return Color( 220, 220, 220, alpha )
end

hook.Add( "PostDrawTranslucentRenderables", "contention_flags", function( bDepth, bSkybox )
	if bSkybox then return end

	local isEditing = CON.EditorClient and CON.EditorClient.open or false

	for _, cp in ipairs( ents.FindByClass( "contention_capture_point" ) ) do
		if IsValid( cp ) then
			local owner = cp:GetNWInt( "con_owner", 0 )
			local contested = cp:GetNWBool( "con_contested", false )
			local progress = cp:GetNWFloat( "con_progress", 0 )
			local radius = cp:GetNWFloat( "con_radius", 300 )
			local pos = cp:GetPos() + Vector( 0, 0, 6 )

			local pulse = contested and ( 40 + 45 * math.abs( math.sin( CurTime() * 6 ) ) or 0 ) or 0
			local col = ownerColor( owner, contested and ( 120 + pulse ) or 55 )

			render.SetMaterial( beamMat )
			local a = Color( col.r, col.g, col.b, math.min( col.a + 20, 255 ) )
			render.DrawBeam( pos, pos + Vector( 0, 0, 320 ), 14, 0, 1, a )

			render.SetColorMaterial()
			render.DrawSphere( pos, radius, 28, 20, Color( col.r, col.g, col.b, col.a ) )

			-- progress halo when being captured
			if progress > 0 then
				local capTeam = cp:GetNWInt( "con_capturing", 0 )
				local c2 = ownerColor( capTeam, 90 )
				render.DrawSphere( pos, radius * progress, 28, 20, Color( c2.r, c2.g, c2.b, c2.a ) )
			end
		end
	end

	for _, b in ipairs( ents.FindByClass( "contention_respawn_beacon" ) ) do
		if IsValid( b ) then
			local pos = b:GetPos() + Vector( 0, 0, 4 )
			local col = ownerColor( b:GetNWInt( "con_owner", 0 ), 200 )
			render.SetMaterial( beamMat )
			render.DrawBeam( pos, pos + Vector( 0, 0, 200 ), 8, 0, 1, col )
		end
	end

	-- editor markers
	if isEditing then
		render.SetMaterial( beamMat )
		for _, sp in ipairs( ents.FindByClass( "contention_spawn_point" ) ) do
			if IsValid( sp ) then
				local fixed = sp:GetNWInt( "con_team", 0 )
				local col = ownerColor( fixed, 200 )
				if fixed == 0 then col = Color( 120, 255, 120, 170 ) end
				local pos = sp:GetPos() + Vector( 0, 0, 2 )
				render.DrawBeam( pos, pos + Vector( 0, 0, 80 ), 6, 0, 1, col )
			end
		end
	end
end )

-- 3D2D labels for capture points --------------------------------------------
hook.Add( "PostDrawTranslucentRenderables", "contention_flaglabels", function( bDepth, bSkybox )
	if bDepth or bSkybox then return end

	local lp = LocalPlayer()
	if not IsValid( lp ) then return end

	for _, cp in ipairs( ents.FindByClass( "contention_capture_point" ) ) do
		if IsValid( cp ) then
			local pos = cp:GetPos() + Vector( 0, 0, 130 )
			local toPos = pos - ( lp:EyePos() )
			local yaw = math.atan2( toPos.y, toPos.x ) * 180 / math.pi

			cam.Start3D2D( pos, Angle( 0, yaw, 90 ), 0.1 )
				local name = cp:GetNWString( "con_name", "Point" )
				local owner = cp:GetNWInt( "con_owner", 0 )
				local col = ownerColor( owner, 255 )
				draw.SimpleText( name, "CloseCaption_Bold", 0, -50, col, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM )

				local progress = cp:GetNWFloat( "con_progress", 0 )
				if progress > 0 then
					local capturing = cp:GetNWInt( "con_capturing", 0 )
					local barCol = ownerColor( capturing, 255 )
					surface.SetDrawColor( 20, 20, 20, 180 )
					surface.DrawRect( -60, 10, 120, 14 )
					surface.SetDrawColor( barCol.r, barCol.g, barCol.b, 230 )
					surface.DrawRect( -58, 12, 116 * progress, 10 )
				end

				local contested = cp:GetNWBool( "con_contested", false )
				if contested then
					draw.SimpleText( "CONTESTED", "CloseCaption_Bold", 0, 30, Color( 255, 80, 80 ), TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
				end
			cam.End3D2D()
		end
	end
end )
