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

	-- editor markers: MUST stay visible at all times while Zeus is open -
	-- through walls, at any distance, from ANY angle. Each marker gets a
	-- solid SPHERE at its base (vertical beams are nearly invisible when
	-- the flycam looks straight down - live report) plus a tall colored
	-- beam. Everything draws in a dedicated IgnoreZ pass.
	if isEditing then
		cam.Start3D()
		cam.IgnoreZ( true )

		for _, sp in ipairs( ents.FindByClass( "contention_spawn_point" ) ) do
			if IsValid( sp ) then
				local fixed = sp:GetNWInt( "con_team", 0 )
				local col = ownerColor( fixed, 190 )
				if fixed == 0 then col = Color( 120, 255, 120, 190 ) end
				local pos = sp:GetPos() + Vector( 0, 0, 10 )
				render.SetColorMaterial()
				render.DrawSphere( pos, 10, 20, 14, col )
				render.SetMaterial( beamMat )
				render.DrawBeam( pos, pos + Vector( 0, 0, 150 ), 8, 0, 1, col )
			end
		end

		for _, vs in ipairs( ents.FindByClass( "contention_vehicle_spawn" ) ) do
			if IsValid( vs ) then
				local pos = vs:GetPos() + Vector( 0, 0, 12 )
				local col = ownerColor( vs:GetNWInt( "con_team", 0 ), 210 )
				render.SetColorMaterial()
				render.DrawSphere( pos, 12, 20, 14, col )
				render.SetMaterial( beamMat )
				render.DrawBeam( pos, pos + Vector( 0, 0, 220 ), 8, 0, 1, col )
			end
		end

		-- capture zones also get a through-wall pass while editing so a
		-- point hidden inside/behind a building shows up in the flycam
		for _, cp in ipairs( ents.FindByClass( "contention_capture_point" ) ) do
			if IsValid( cp ) then
				local pos = cp:GetPos() + Vector( 0, 0, 6 )
				local col = ownerColor( cp:GetNWInt( "con_owner", 0 ), 45 )
				render.SetColorMaterial()
				render.DrawSphere( pos, cp:GetNWFloat( "con_radius", 300 ), 24, 16, col )
			end
		end

		cam.IgnoreZ( false )
		cam.End3D()
	end
end )

-- 3D2D text labels for capture points were superseded by the
-- Battlefield-style objective UI: per-flag icons (diamond + letter +
-- distance counter) and the center capture-burn bar, both drawn in
-- cl_hud.lua. Ownership still shows in the world via the beams/spheres.
