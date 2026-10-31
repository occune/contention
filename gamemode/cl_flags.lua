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

	-- vehicle ownership beam: these bodies can be someone's, or nobody's.
	-- An UNCLAIMED vehicle marker raises a genuinely neutral vehicle (owner
	-- 0) - the old silent def-team promotion read "unteammed marker" as
	-- "Resistance jeep" / "Combine APC" with no way to tell from outside,
	-- so a tester watching bots hunt it called it "the neutral jeep" when
	-- it had actually been enemy-owned all along. White beam = neutral.
	for _, cls in ipairs( { "prop_vehicle_jeep", "contention_veh_apc", "contention_veh_heli" } ) do
		for _, veh in ipairs( ents.FindByClass( cls ) ) do
			if IsValid( veh ) then
				local pos = veh:GetPos() + Vector( 0, 0, 10 )
				local col = ownerColor( veh:GetNWInt( "con_owner", 0 ), 170 )
				render.SetMaterial( beamMat )
				render.DrawBeam( pos, pos + Vector( 0, 0, 130 ), 6, 0, 1, col )
			end
		end
	end

	-- editor markers: MUST stay visible at all times while Zeus is open -
	-- through walls, at any distance, from ANY angle. Drawn from the
	-- SERVER-STREAMED marker list (CON.EditorClient.markers): point-typed
	-- capture/spawn markers are un-networked while outside the body's PVS,
	-- so ents.FindByClass rendered empty there (live report: only vehicle
	-- spheres showed). Each marker gets a solid SPHERE at its base (vertical
	-- beams are nearly invisible when the flycam looks straight down - live
	-- report) plus a tall colored beam; everything draws IgnoreZ.
	if isEditing then
		cam.Start3D()
		cam.IgnoreZ( true )

		local markers = CON.EditorClient and CON.EditorClient.markers or {}
		for _, m in ipairs( markers ) do
			if m.kind == 2 then
				local col = ownerColor( m.team, 190 )
				if m.team == 0 then col = Color( 120, 255, 120, 190 ) end
				local pos = m.pos + Vector( 0, 0, 10 )
				render.SetColorMaterial()
				render.DrawSphere( pos, 10, 20, 14, col )
				render.SetMaterial( beamMat )
				render.DrawBeam( pos, pos + Vector( 0, 0, 150 ), 8, 0, 1, col )
			elseif m.kind == 3 then
				local pos = m.pos + Vector( 0, 0, 12 )
				local col = ownerColor( m.team, 210 )
				render.SetColorMaterial()
				render.DrawSphere( pos, 12, 20, 14, col )
				render.SetMaterial( beamMat )
				render.DrawBeam( pos, pos + Vector( 0, 0, 220 ), 8, 0, 1, col )
			elseif m.kind == 1 then
				local pos = m.pos + Vector( 0, 0, 6 )
				local col = Color( 200, 220, 235, 45 )
				render.SetColorMaterial()
				render.DrawSphere( pos, m.radius or 300, 24, 16, col )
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
