-- TAU CANNON MOUNT (quirk 8, live: "the Tau gun is completely missing.
-- Its just a Jeep."), revision 2. Two live receipts built this revision:
--   * "the cannon faces the wrong side (driver watching front, gun
--     facing right)" - revision 1 computed the aim delta in CHASSIS
--     space. The SDK's AimGunAt (vehicle_jeep.cpp) aims in the gun_ref
--     ATTACHMENT space: it does VectorITransform(point, gunMatrix) and
--     VectorAngles that local point. The buggy's mount exposure equals
--     a constant ~90-degree basis offset the chassis read cannot see,
--     which is exactly the reported rotation. This revision is a
--     line-for-line port of AimGunAt: gun_ref-space point -> VectorAngles
--     (yaw atan2(y,x), pitch atan2(-z, hypot)) -> AngleDiff against zero ->
--     clamp +-90 yaw / +-20 pitch -> Approach( 8 ) per tick -> pose =
--     NEGATIVE of the accumulator (the SDK's mirrored write, no extra
--     sign knobs; if aiming still reads mirrored the bug is elsewhere) ->
--     GetPoseParameter read-back so the accumulator cannot run past the
--     pose parameter's real range.
--   * "you could possibly use the default Jeep and enable everything
--     for it? ent_setname a; ent_fire a enablegun 1" - the probe is
--     REAL SDK ground truth: CPropVehicleDriveable (the jeep's parent,
--     vehicle_base.cpp) declares DEFINE_INPUT( m_bHasGun, FIELD_BOOLEAN,
--     "EnableGun" ). Flipping it hands the hull to the engine: Think
--     aims via the driver's eye (line-for-line the code we port), and
--     DriveVehicle fires - LMB = FireCannon (0.2s cadence, GaussEnergy
--     bullets), RMB hold = ChargeCannon, release = FireChargedCannon
--     (15..250 damage, wall penetration, radius damage). Its sounds
--     are the script names "PropJeep.FireCannon"/"PropJeep.
--     FireChargedCannon"/"Jeep.GaussCharge" - presence on this install
--     is UNKNOWN (receipt to collect). No DisableGun and no Radar input
--     exist on the classic chain, so "ent_fire a enableradar 1" reads
--     unknown-input at worst. COEXISTENCE LAW: while m_bHasGun reads
--     hot, this module's pose feed STANDS DOWN (GetSaveTable probe) -
--     ours and the engine's AimGunAt would fight every tick otherwise.
--     Spawn default stays m_bHasGun false + bodygroup 1, so OUR Lua tau
--     (R toggle + RMB charge, already receipt-approved) is the only
--     live gun until the probe says native wins and we cut the Lua one.

local JEEP_GUN_YAW   = "vehicle_weapon_yaw"		-- SDK JEEP_GUN_YAW
local JEEP_GUN_PITCH = "vehicle_weapon_pitch"	-- SDK JEEP_GUN_PITCH
local JEEP_GUN_SPIN  = "gun_spin"				-- SDK JEEP_GUN_SPIN
local MAX_YAW   = 90	-- deg, SDK CANNON_MAX_LEFT/RIGHT_YAW
local MAX_PITCH = 20	-- deg, SDK CANNON_MAX_UP/DOWN_PITCH
local MOVE_RATE = 8		-- units/tick, SDK AimGunAt's fixed yaw/pitch speed
local SPIN_RATE = 20	-- deg/tick while charging, SDK JEEP_GUN_SPIN_RATE
local MAX_TRACE = 16384	-- MAX_TRACE_LENGTH, SDK Think's eye ray

-- the SDK's m_aimYaw/m_aimPitch accumulator + m_nSpinPos, keyed per jeep;
-- hull teardown clears the entry
local AIM = {}
hook.Add( "EntityRemoved", "contention_tau_mount_aimstate", function( veh )
	AIM[ veh ] = nil
end )

hook.Add( "ContentionVehicleSpawned", "contention_tau_mount_body", function( ent, vehKey )
	if vehKey ~= "jeep" or not IsValid( ent ) then return end
	-- THE VISUAL: bodygroup 1 on buggy.mdl IS the mounted tau (SDK Spawn
	-- under m_bHasGun); the def's chassis is this vehicle entity itself
	ent:SetBodygroup( 1, 1 )
	-- the SDK DriveVehicle cannon branch stays parked: our Lua tau on the
	-- same class is the ONLY gun until the live probe flips EnableGun
	-- (see header). This install's vehicle-cannon sound scripts are of
	-- unknown presence, so a half-fired native branch could be silent
	ent:SetSaveValue( "m_bHasGun", false )
end )

hook.Add( "Think", "contention_tau_mount_aim", function()
	for veh in pairs( CON.Vehicles.Tau or {} ) do
		if not IsValid( veh ) then
			AIM[ veh ] = nil
			continue
		end
		-- COEXISTENCE LAW: if the live probe turned the native cannon on,
		-- the engine's AimGunAt owns the pose - stand down or jitter
		local save = veh.GetSaveTable and veh:GetSaveTable() or nil
		if save and save.m_bHasGun then continue end

		local st = AIM[ veh ]
		if not st then
			st = { yaw = 0, pitch = 0, spin = 0 }
			AIM[ veh ] = st
		end

		local driver = veh:GetDriver()
		-- SDK home branch: no driver, or overturned - pose goes home and
		-- AimGunAt returns early (its "gun limp" code is dead behind the
		-- early return; the zeroed pose IS the limp)
		if not IsValid( driver ) or veh:GetUp().z < 0 then
			veh:SetPoseParameter( JEEP_GUN_YAW, 0 )
			veh:SetPoseParameter( JEEP_GUN_PITCH, 0 )
			veh:SetPoseParameter( JEEP_GUN_SPIN, 0 )
			st.yaw, st.pitch, st.spin = 0, 0, 0
			continue
		end

		-- SDK Think: trace the driver's eye ray into the world and aim at
		-- the HIT point (the parallax matters for near objects)
		local eye = driver:EyePos()
		local tr = util.TraceLine( {
			start = eye,
			endpos = eye + driver:GetAimVector() * MAX_TRACE,
			filter = { veh, driver },
			mask = MASK_SHOT,
		} )

		-- THE AIM FIX: the enemy point in gun_ref ATTACHMENT space (the
		-- package the chase receipts exposed, see header). VectorITransform
		-- = the point through the attachment basis' transpose: dot with the
		-- attachment's forward/right/up axes
		local att = veh:LookupAttachment( "gun_ref" )
		local attPos, attAng = veh:GetAttachment( att )
		if not attPos then continue end
		local localPt = tr.HitPos - attPos
		local lx = localPt:Dot( attAng:Forward() )
		local ly = localPt:Dot( attAng:Right() )
		local lz = localPt:Dot( attAng:Up() )
		-- Source VectorAngles on that local point, then AngleDiff
		-- against zero (SDK's normalize step)
		local yaw = math.NormalizeAngle( math.deg( math.atan2( ly, lx ) ) )
		local pitch = math.NormalizeAngle( math.deg(
			math.atan2( -lz, math.sqrt( lx * lx + ly * ly ) ) ) )

		-- SDK: target = accumulator + local angle, clamped to the
		-- envelope, then Approach( 8 ) per tick
		local targetYaw = st.yaw + yaw
		local targetPitch = st.pitch + pitch
		targetYaw = math.Clamp( targetYaw, -MAX_YAW, MAX_YAW )
		targetPitch = math.Clamp( targetPitch, -MAX_PITCH, MAX_PITCH )
		st.yaw = st.yaw + math.Clamp( targetYaw - st.yaw, -MOVE_RATE, MOVE_RATE )
		st.pitch = st.pitch + math.Clamp( targetPitch - st.pitch, -MOVE_RATE, MOVE_RATE )

		-- the pose is the NEGATED accumulator (SDK's mirrored write), and
		-- the read-back re-bases the accumulator on what the pose
		-- parameter's own range really allowed
		veh:SetPoseParameter( JEEP_GUN_YAW, -st.yaw )
		veh:SetPoseParameter( JEEP_GUN_PITCH, -st.pitch )
		st.yaw = -veh:GetPoseParameter( JEEP_GUN_YAW )
		st.pitch = -veh:GetPoseParameter( JEEP_GUN_PITCH )

		-- cylinders roll while the charge builds (SDK Think's
		-- m_bCannonCharging branch); our own charge book is con_taucharge
		local charging = veh:GetNWFloat( "con_taucharge", 0 ) > 0
		if charging then
			st.spin = ( st.spin + SPIN_RATE ) % 360
		end
		veh:SetPoseParameter( JEEP_GUN_SPIN, st.spin )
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
