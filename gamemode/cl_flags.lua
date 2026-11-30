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

local cachedCaptures, cachedBeacons, cachedVehicles = {}, {}, {}
local nextWorldScan = 0

local function refreshWorldVisuals()
	local now = CurTime()
	if now < nextWorldScan then return end
	nextWorldScan = now + 0.25
	cachedCaptures = ents.FindByClass( "contention_capture_point" )
	cachedBeacons = ents.FindByClass( "contention_respawn_beacon" )
	local vehicles = {}
	for _, cls in ipairs( { "prop_vehicle_jeep", "contention_veh_apc", "contention_veh_heli" } ) do
		for _, veh in ipairs( ents.FindByClass( cls ) ) do
			vehicles[ #vehicles + 1 ] = veh
		end
	end
	cachedVehicles = vehicles
end

hook.Add( "PostDrawTranslucentRenderables", "contention_flags", function( bDepth, bSkybox )
	if bDepth or bSkybox then return end

	refreshWorldVisuals()
	local isEditing = CON.EditorClient and CON.EditorClient.open or false

	for _, cp in ipairs( cachedCaptures ) do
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

	for _, b in ipairs( cachedBeacons ) do
		if IsValid( b ) then
			local pos = b:GetPos() + Vector( 0, 0, 4 )
			local col = ownerColor( b:GetNWInt( "con_owner", 0 ), 200 )
			render.SetMaterial( beamMat )
			render.DrawBeam( pos, pos + Vector( 0, 0, 200 ), 8, 0, 1, col )
		end
	end

	-- vehicle ownership beam: these bodies can be someone's, or nobody's.
	-- An unclaimed vehicle marker raises a neutral vehicle (owner 0). The
	-- old silent default-team promotion read "unteamed marker" as "Resistance
	-- jeep" or "Combine APC" with no external indication. A tester who
	-- watched bots attack it called it "the neutral jeep" when the vehicle
	-- had been enemy-owned the whole time. A white beam means neutral.
	for _, veh in ipairs( cachedVehicles ) do
		if IsValid( veh ) then
			local pos = veh:GetPos() + Vector( 0, 0, 10 )
			local col = ownerColor( veh:GetNWInt( "con_owner", 0 ), 170 )
			render.SetMaterial( beamMat )
			render.DrawBeam( pos, pos + Vector( 0, 0, 130 ), 6, 0, 1, col )
		end
	end

	-- Editor markers must stay visible at all times while the map editor is
	-- open: through walls, at any distance, and from any angle. The code draws
	-- them from the server stream in `CON.EditorClient.markers`. Capture and
	-- spawn markers have no network presence while they are outside the PVS
	-- of the player body, so `ents.FindByClass` rendered nothing there (live
	-- report: only the vehicle spheres appeared). Each marker receives a solid
	-- sphere at its base and a tall colored beam. A vertical beam is nearly
	-- invisible when the free camera looks straight down (live report).
	-- Everything draws with `IgnoreZ`.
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
