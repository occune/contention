-- Kill cam ---------------------------------------------------------------
-- While the local player is dead, show the player who killed them. The
-- camera sits behind the killer and looks along the killer's aim. A wall
-- trace pulls the camera forward so it cannot enter geometry.
-- "con_killcam" is the published console variable name. Keep it for
-- compatibility with user configuration and documentation.
local enabled = CreateClientConVar( "con_killcam", "1", true, false,
	"Show the killer view while you are dead", 0, 1 )

CON.KillCam = CON.KillCam or {}

local function validKiller( ply )
	local killer = ply:GetNWEntity( "con_killer" )
	if not IsValid( killer ) or killer == ply then return nil end
	if killer.Alive and not killer:Alive() then return nil end
	return killer
end

function CON.KillCam.GetView( ply, fov )
	if not enabled:GetBool() then return nil end
	if not IsValid( ply ) or ply:Alive() then return nil end
	if ply:GetNWBool( "con_editing", false ) then return nil end
	if CON.EditorClient and CON.EditorClient.open then return nil end
	if CON.Deploy and CON.Deploy.open then return nil end
	local diedAt = ply.GetNWFloat and ply:GetNWFloat( "con_diedat", 0 ) or 0
	if diedAt > 0 and CurTime() - diedAt >= CON.GetConfig( "RespawnMenuDelay", 10 ) then return nil end

	local killer = validKiller( ply )
	if not killer then return nil end

	local eye = killer.EyePos and killer:EyePos() or killer:WorldSpaceCenter()
	local angles = killer.EyeAngles and killer:EyeAngles() or Angle( 0, 0, 0 )
	local forward = angles:Forward()
	local right = angles:Right()
	local desired = eye + forward * -190 + right * 55 + Vector( 0, 0, 60 )

	local filter = { killer }
	if killer.InVehicle and killer:InVehicle() and killer.GetVehicle then
		local seat = killer:GetVehicle()
		if IsValid( seat ) then
			filter[ #filter + 1 ] = seat
			local hull = seat.GetNWEntity and ( seat:GetNWEntity( "con_vehicle" ) or seat:GetNWEntity( "CombineVehicleParent" ) ) or nil
			if IsValid( hull ) then
				filter[ #filter + 1 ] = hull
				if IsValid( hull.engine ) then filter[ #filter + 1 ] = hull.engine end
			end
		end
	end
	local trace = util.TraceLine( {
		start = eye,
		endpos = desired,
		filter = filter,
		mask = MASK_SOLID,
	} )
	local origin = desired
	if trace.Hit then
		origin = trace.HitPos + trace.HitNormal * 8
	end

	local target = eye + forward * 600
	return {
		origin = origin,
		angles = ( target - origin ):Angle(),
		fov = fov,
		drawviewer = false,
	}
end

hook.Add( "CalcView", "contention_kill_cam", function( ply, pos, angles, fov )
	return CON.KillCam.GetView( ply, fov )
end )
