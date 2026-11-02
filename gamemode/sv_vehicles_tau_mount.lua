-- TAU CANNON MOUNT (quirk 8, live: "the Tau gun is completely missing.
-- Its just a Jeep."): the firing brain is sv_vehicles' Lua tau (R toggles
-- the mounted-fire mode, right-click charges, tauFire draws the beam and
-- deals the damage) - but NOTHING of it reads on the hull: no gun meshes,
-- no aiming motion, no control discoverability, so the jeep looks like a
-- bare rig. Ground truth from the SDK (vehicle_jeep.cpp): the cannon is
-- NOT a prop - it is BUGGY.MDL BODYGROUP 1, posed live by the
-- "vehicle_weapon_yaw"/"vehicle_weapon_pitch"/"gun_spin" pose parameters
-- (that model carries those params; the SDK shows bodygroup 1 on Spawn
-- and aims it in AimGunAt inside +/-90 deg yaw and +/-20 deg pitch).
-- This module makes the weapon EXIST for the eyes:
--   * bodygroup 1 shown on every spawn (belt-check against builds that
--     ship without it)
--   * the engine's own cannon branch stays INERT (m_bHasGun false, per
--     the class DataDesc) so the native fire/aim pipeline cannot duel
--     our Lua tau, and this install's missing sound scripts cannot
--     half-fire it silently
--   * the pose is OUR feed: the gun eyeballs the driver's crosshair in
--     buggy-local space inside the SDK envelope, home pose with no
--     driver, and the cylinders spin while the Lua charge builds (the
--     SDK spin-rate constant)
--   * first boarding prints the control scheme - the old wiring also
--     failed on discoverability: nothing ever explained R

local JEEP_GUN_YAW   = "vehicle_weapon_yaw"		-- SDK JEEP_GUN_YAW
local JEEP_GUN_PITCH = "vehicle_weapon_pitch"	-- SDK JEEP_GUN_PITCH
local JEEP_GUN_SPIN  = "gun_spin"				-- SDK JEEP_GUN_SPIN
local MAX_YAW   = 90	-- deg, SDK CANNON_MAX_LEFT/RIGHT_YAW
local MAX_PITCH = 20	-- deg, SDK CANNON_MAX_UP/DOWN_PITCH
local SPIN_RATE = 20	-- deg/tick while charging, SDK JEEP_GUN_SPIN_RATE

-- AimGunAt's pose convention: the param value is built from the MIRRORED
-- aim angles (SetPoseParameter( JEEP_GUN_YAW, -m_aimYaw )); this sign
-- pair reproduces that. If a live receipt shows the gun aiming mirrored,
-- these are the two knobs
local YAW_SIGN   = -1
local PITCH_SIGN = -1

-- barrel spin book keyed per jeep; a fresh charge always re-spins from
-- the pose it carries, and the hull teardown clears the entry
local SPIN = {}
hook.Add( "EntityRemoved", "contention_tau_mount_spin", function( veh )
	SPIN[ veh ] = nil
end )

hook.Add( "ContentionVehicleSpawned", "contention_tau_mount_body", function( ent, vehKey )
	if vehKey ~= "jeep" or not IsValid( ent ) then return end
	-- THE VISUAL: bodygroup 1 on buggy.mdl IS the mounted tau (SDK Spawn
	-- under m_bHasGun); the def's chassis is this vehicle entity itself
	ent:SetBodygroup( 1, 1 )
	-- the SDK DriveVehicle cannon branch stays dead: our Lua tau on the
	-- same class is the ONLY gun (no dueling fire modes), and this
	-- install's sound scripts are absent anyway ("raw file playback" is
	-- the established pattern for our vehicle fire)
	ent:SetSaveValue( "m_bHasGun", false )
end )

hook.Add( "Think", "contention_tau_mount_aim", function()
	for veh in pairs( CON.Vehicles.Tau or {} ) do
		if not IsValid( veh ) then continue end
		local driver = veh:GetDriver()
		if not IsValid( driver ) then
			-- nobody driving: barrels home (SDK AimGunAt's gun-limp case)
			SPIN[ veh ] = 0
			veh:SetPoseParameter( JEEP_GUN_YAW, 0 )
			veh:SetPoseParameter( JEEP_GUN_PITCH, 0 )
			veh:SetPoseParameter( JEEP_GUN_SPIN, 0 )
			continue
		end
		-- the crosshair in buggy-local space: WorldToLocal on a point
		-- straight down the aim returns the local direction directly
		local localDir = veh:WorldToLocal( veh:GetPos() + driver:GetAimVector() * 100 )
		if localDir:IsZero() then continue end
		localDir:Normalize()
		-- Source yaw grows to the LEFT (atan2 over the flipped y), pitch
		-- grows UPWARD as a sin read; both then run through the SDK's
		-- mirrored pose convention
		local yaw = math.deg( math.atan2( -localDir.y, localDir.x ) )
		local pitch = math.deg( math.asin( math.Clamp( localDir.z, -1, 1 ) ) )
		veh:SetPoseParameter( JEEP_GUN_YAW, math.Clamp( yaw, -MAX_YAW, MAX_YAW ) * YAW_SIGN )
		veh:SetPoseParameter( JEEP_GUN_PITCH, math.Clamp( pitch, -MAX_PITCH, MAX_PITCH ) * PITCH_SIGN )
		-- spin while the charge builds (sv_vehicles publishes the charge
		-- onto the NW for its own book)
		local charging = veh:GetNWFloat( "con_taucharge", 0 ) > 0
		local spin = SPIN[ veh ] or 0
		if charging then
			spin = ( spin + SPIN_RATE ) % 360
		end
		SPIN[ veh ] = spin
		veh:SetPoseParameter( JEEP_GUN_SPIN, spin )
	end
end )

-- DISCOVERABILITY: the R toggle was invisible UX on top of an invisible
-- gun; one line per player per session is all it takes
hook.Add( "PlayerEnteredVehicle", "contention_tau_mount_hint", function( ply, veh )
	if not IsValid( ply ) then return end
	if not IsValid( veh ) or veh:GetClass() ~= "prop_vehicle_jeep" then return end
	if ply.conTauHinted then return end
	ply.conTauHinted = true
	ply:ChatPrint( "Tau cannon mounted: R toggles the fire mode, hold RIGHT CLICK to charge, release to fire." )
end )
