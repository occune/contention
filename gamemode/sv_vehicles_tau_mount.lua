-- TAU CANNON MOUNT (quirk 8), revision 4.
--
-- THE RECEIPT STATE:
--   * Build 105: our Lua tau was the WORKING gun (R toggles the mounted
--     mode, right-click charges, tauFire beams/damages - receipt-
--     approved) - only the posture read "gun faces right".
--   * Build 106: revision 2's SDK aim feed crashed on its first tick
--     with a driver (line 111: "Vector expected, got table") - THIS
--     build's Entity:GetAttachment returns an attachment TABLE, not
--     Vector, Angle. The feed never wrote a pose.
--   * Build 107: revision 3 handed the hull to the engine "native
--     cannon" and the live report came back "the cannon is inactive -
--     doesnt aim doesnt shoot". That DISPROVES revision 3's theory
--     outright: GMod's prop_vehicle_jeep ships GUNLESS on this install
--     (m_bHasGun is not in the save table - "probe: nil" - so there was
--     never anything live to inherit, and stripping every Lua write
--     left nothing but an inert mesh). Build 106's brief "works like
--     retail" read was OUR gun with the mount mode toggled ON (the
--     probe instruction said "press R to turn our mode off" and R
--     TOGGLES: it turned it on).
--   * The facing bug (build 105) stands proven anyway: revision 1 read
--     the aim in CHASSIS space; the SDK's AimGunAt (vehicle_jeep.cpp)
--     wants the gun_ref ATTACHMENT space via VectorITransform - the
--     mount's basis offset is exactly the reported ~90 degrees.
--
-- SO REVISION 4: our Lua tau stays the gun (sv_vehicles' R-mode book is
-- restored by simply NOT touching the registry - revision 3's nil-ing
-- is undone), bodygroup 1 stays the mesh source, and the SDK aim port
-- comes back TABLE-SAFE: the gun_ref reader accepts both return shapes
-- on record and prints its shape ONCE so the next change reads exactly
-- what this build ships.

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

-- one-time documentation of the attachment return shape (receipts: the
-- line-111 crash only said "table" - name the actual fields)
local attachShapePrinted = false
local function ReadAttachment( veh )
	local att = veh:LookupAttachment( "gun_ref" )
	if not att or att < 1 then return end
	local row = veh:GetAttachment( att )
	local pos, ang
	if istable( row ) then
		pos = row.Pos or row.pos
		ang = row.Ang or row.ang or row.angles
	else
		pos, ang = row
	end
	if pos and istable( pos ) and pos.Pos then pos, ang = pos.Pos, pos.Ang end
	if not attachShapePrinted then
		attachShapePrinted = true
		print( "[Contention] tau mount: GetAttachment( 'gun_ref' ) shape:" )
		if istable( row ) then PrintTable( row ) else
			print( "first return: ", type( row ), tostring( row ) ) end
	end
	return pos, ang
end

hook.Add( "ContentionVehicleSpawned", "contention_tau_mount_body", function( ent, vehKey )
	if vehKey ~= "jeep" or not IsValid( ent ) then return end
	-- THE VISUAL: bodygroup 1 on buggy.mdl IS the mounted tau (the SDK
	-- Spawn sets it only on its own branch; this hull ships "just a Jeep"
	-- without the write). The Lua tau registry is NOT touched: sv_vehicles'
	-- R-mode book stays the gun per the header.
	ent:SetBodygroup( 1, 1 )
end )

hook.Add( "Think", "contention_tau_mount_aim", function()
	for veh in pairs( CON.Vehicles.Tau or {} ) do
		if not IsValid( veh ) then
			AIM[ veh ] = nil
			continue
		end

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

		-- THE AIM FIX: the target in gun_ref ATTACHMENT space (revision 1
		-- read it in chassis space and the mount offset ate it as ~90 deg;
		-- the table-shaped return earlier crashed the whole feed)
		local attPos, attAng = ReadAttachment( veh )
		if not attPos or type( attPos ) ~= "Vector" then continue end
		if not attAng or type( attAng ) ~= "Angle" then continue end
		local localPt = tr.HitPos - attPos
		local lx = localPt:Dot( attAng:Forward() )
		local ly = localPt:Dot( attAng:Right() )
		local lz = localPt:Dot( attAng:Up() )
		-- Source VectorAngles on that local point, then AngleDiff
		-- against zero (SDK's normalize step)
		local yaw = math.NormalizeAngle( math.deg( math.atan2( ly, lx ) ) )
		local pitch = math.NormalizeAngle( math.deg(
			math.atan2( -lz, math.sqrt( lx * lx + ly * ly ) ) ) )

		-- SDK: target = accumulator + local angle (gun_ref rides the
		-- pose-driven gun bone, so the frame already carries the current
		-- aim - the sum is the remaining delta), clamped to the envelope,
		-- then Approach( 8 ) per tick
		local targetYaw = st.yaw + yaw
		local targetPitch = st.pitch + pitch
		targetYaw = math.Clamp( targetYaw, -MAX_YAW, MAX_YAW )
		targetPitch = math.Clamp( targetPitch, -MAX_PITCH, MAX_PITCH )
		st.yaw = st.yaw + math.Clamp( targetYaw - st.yaw, -MOVE_RATE, MOVE_RATE )
		st.pitch = st.pitch + math.Clamp( targetPitch - st.pitch, -MOVE_RATE, MOVE_RATE )

		-- the pose is the NEGATED accumulator (SDK's mirrored write), the
		-- bone cache invalidates like the SDK does so the attachment read
		-- next tick reflects the pose, and the read-back re-bases the
		-- accumulator on the pose parameter's real range
		veh:SetPoseParameter( JEEP_GUN_YAW, -st.yaw )
		veh:SetPoseParameter( JEEP_GUN_PITCH, -st.pitch )
		-- the SDK invalidates the bone cache after pose writes so the
		-- attachment basis reads fresh next tick; guarded because the API
		-- word differs across GMod branches
		if veh.InvalidateBoneCache then veh:InvalidateBoneCache() end
		-- the SDK's GetPoseParameter read-back (re-bases the accumulator on
		-- the pose parameter's real range) is skipped here: the GET form's
		-- key type was never exercised on this install, and every tick-crash
		-- of this feed is a regression of exactly this kind. The target
		-- clamp above already holds the accumulator inside the SDK envelope;
		-- worst case is a small catch-up lag if the model's own range is
		-- tighter than the constants

		-- cylinders roll while the charge builds (SDK Think's
		-- m_bCannonCharging branch); our own charge book is con_taucharge
		local charging = veh:GetNWFloat( "con_taucharge", 0 ) > 0
		if charging then
			st.spin = ( st.spin + SPIN_RATE ) % 360
		end
		veh:SetPoseParameter( JEEP_GUN_SPIN, st.spin )
	end
end )

-- DISCOVERABILITY: the R toggle is invisible UX until it is said; one
-- line per player per session
hook.Add( "PlayerEnteredVehicle", "contention_tau_mount_hint", function( ply, veh )
	if not IsValid( ply ) then return end
	if not IsValid( veh ) or veh:GetClass() ~= "prop_vehicle_jeep" then return end
	if ply.conTauHinted then return end
	ply.conTauHinted = true
	ply:ChatPrint( "Tau cannon mounted: R toggles the fire mode, hold RIGHT CLICK to charge, release to fire." )
end )
