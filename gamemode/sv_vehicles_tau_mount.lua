-- TAU CANNON ON THE JEEP (known issue 8). The engine owns the firing logic.
-- The spawn code enables the cannon with the `enablegun` keyvalue. This module
-- does only the post-spawn bookkeeping that the spawn hook cannot do.
--
-- BACKGROUND:
--   * A post-spawn write to `m_bHasGun` has no effect on this installation.
--     The entity save table does not contain the field ("probe: nil", build
--     106). `SetSaveValue` therefore did nothing, and the `ent_fire` probe
--     never reached a jeep because its `ent_setname` step failed first.
--   * Build 107 removed every Lua write, and the cannon stopped. Native
--     inheritance never existed here. The vehicle without the cannon was the
--     real state.
--   * Revision 4 restored the Lua Tau Cannon and the aim feed. The user then
--     directed the project to use the engine cannon. The missing part was the
--     keyvalue. "enablegun" is `CPropVehicleDriveable`'s
--     `DEFINE_INPUT( m_bHasGun, FIELD_BOOLEAN, "EnableGun" )` (SDK
--     `vehicle_base.cpp`). The engine parses the keyvalue before the `Spawn`
--     body, so `CPropJeep::Spawn` sees `m_bHasGun = true`, sets bodygroup 1
--     (the cannon mesh), and enables the native branch. `Think` aims with
--     `AimGunAt`, and `DriveVehicle` fires. Left click calls `FireCannon`
--     (0.2-second interval). Right click holds `ChargeCannon`, and the
--     release calls `FireChargedCannon` (15 to 250 damage, wall penetration,
--     radius burst, its own sound scripts, and `DrawBeam` tracers). The
--     keyvalue is in the spawn keyvalue block in `sv_vehicles.lua` (the
--     approved one-line exception).
--
-- This module does these tasks:
--   * It sets the bodygroup as a check. A stripped model must not appear as a
--     jeep without the cannon.
--   * It clears the compatibility Tau registry entry at each spawn.
--   * It shows the control hint with the binds that the native path uses.

hook.Add( "ContentionVehicleSpawned", "contention_tau_mount_arm", function( ent )
	if not IsValid( ent ) or ent:GetClass() ~= "prop_vehicle_jeep" then return end
	ent:SetBodygroup( 1, 1 )
	if CON.Vehicles.Tau then
		CON.Vehicles.Tau[ ent ] = nil
	end
end )

-- DISCOVERABILITY: the native cannon has no R mode. Show the actual binds.
hook.Add( "PlayerEnteredVehicle", "contention_tau_mount_hint", function( ply, veh )
	if not IsValid( ply ) then return end
	if not IsValid( veh ) or veh:GetClass() ~= "prop_vehicle_jeep" then return end
	if ply.conTauHinted then return end
	ply.conTauHinted = true
	ply:ChatPrint( "Tau cannon mounted: LEFT CLICK to fire, hold RIGHT CLICK to charge up, release to fire." )
end )

-- HEAT GAUGE (Battlefield 4 style). The design target: a hidden heat gauge
-- from 0.0 to 1.0. Each bullet adds a fixed heat value, and a constant
-- background decay subtracts heat each second. At 1.0 (100%), the weapon
-- locks and applies an Overheat Penalty. The player must wait 2 to 3 seconds
-- for the barrel to vent before the next shot. The APC turret uses the same
-- gauge in its own file.
--
-- The jeep cannon belongs to the engine. This gauge can only control its rate.
-- It reads the engine timing field `m_flCannonTime` (CPropJeep,
-- `vehicle_jeep.cpp`). Each `FireCannon` call writes `curtime + 0.2`. Each
-- `FireChargedCannon` call writes `curtime + 0.5`. The field is
-- `DEFINE_FIELD( m_flCannonTime, FIELD_TIME )` in the DataDesc. A rise above
-- `CurTime` is an engine-fired shot. A normal shot adds heat. A charged
-- release adds the charged weight. The gauge decays in the background. At
-- 1.0, the barrel locks for the vent penalty, and the module holds the same
-- field closed every tick. The engine fire check reads a value greater than
-- `curtime` and refuses to fire or start a charge. The module writes 0 at
-- vent end (a value in the past, so the check opens), and the gauge resets to
-- zero. The weapon does not change in any other way. The engine owns the
-- aim, sounds, charge sound, and wall penetration.
--
-- FEASIBILITY PROBE: the old "m_bHasGun not in the save table" result came
-- from a probe whose `ent_setname` step had already failed. This module
-- proves the field once for each jeep and prints the result. If
-- `m_flCannonTime` is absent on this installation, the gauge does not operate
-- for that jeep. Native pacing continues without change. The module prints a
-- line that records this condition.
--
-- CLOCK MEASUREMENT (build 113): the served value is an offset from
-- `CurTime`, not an absolute time. It decreases by 1.0 per second. It jumps
-- toward +0.2 at each native fire and becomes negative when firing stops.
-- The first detector compared this +/-0.5 offset with an absolute value near
-- 10 seconds, so it could never detect a shot. The detector now uses offsets.
-- A rising jump is one engine-fired shot. A jump of about +0.5 marks a
-- charged release. A one-time write probe identifies the write convention
-- (clock-transformed or raw absolute). The overheat pad then writes the same
-- +0.1 offset under either convention.

local JEEP_HEAT_PER_SHOT = 0.11		-- heat for each shot. At the native rate of
-- 5 shots per second, this value locks the cannon after about 3.3 seconds of
-- continuous fire (about 17 shots). The decay during the burst removes 0.25
-- gauge per second, so the per-shot value includes it. Build 110 used 0.07,
-- which was too low: the burst never overheated.
local JEEP_HEAT_DECAY = 0.25		-- gauge units removed per second while the cannon is not locked
local JEEP_VENT_LOCKOUT = 3.75		-- overheat penalty in seconds (build evidence: +50%)
local JEEP_CHARGED_WEIGHT = 2		-- a charged release costs this many shots of heat

local HEAT = {}

local function readCannonTime( veh )
	if veh.GetInternalVariable then
		return veh:GetInternalVariable( "m_flCannonTime" )
	end
	local save = veh.GetSaveTable and veh:GetSaveTable() or nil
	return save and save.m_flCannonTime or nil
end

hook.Add( "ContentionVehicleSpawned", "contention_tau_heat_seed", function( ent )
	if not IsValid( ent ) or ent:GetClass() ~= "prop_vehicle_jeep" then return end
	HEAT[ ent ] = { probe = nil, heat = 0, locked = 0, pad = false, prevRel = nil,
		advisoryPrinted = false, writeProbe = nil }
end )

hook.Add( "EntityRemoved", "contention_tau_heat_state", function( ent )
	HEAT[ ent ] = nil
end )

-- VERSION PRINT: identifies the running build. See the same note in the APC
-- file.
print( "[Contention] tau heat gauge mounted (build " .. ( CON and CON.BUILD or "?" ) .. ")" )

-- HEAT NETWORK STATE (client heat bar): the server value is mirrored on the
-- vehicle. The driver's client reads it from `ply:GetVehicle()`, so no
-- cross-entity binding is necessary. The value is quantized to 2 decimal
-- places and guarded by change, so idle frames cause no network traffic.
local function bookHeat( veh, heat, locked )
	local q = math.floor( heat * 100 + 0.5 ) / 100
	if veh:GetNWFloat( "con_veheat", -1 ) ~= q then
		veh:SetNWFloat( "con_veheat", q )
	end
	if veh:GetNWBool( "con_veheatlocked", false ) ~= locked then
		veh:SetNWBool( "con_veheatlocked", locked )
	end
end

hook.Add( "Think", "contention_tau_heat_gate", function()
	for veh, st in pairs( HEAT ) do
		if not IsValid( veh ) then
			HEAT[ veh ] = nil
			continue
		end

		-- one-time feasibility probe (see the header)
		if st.probe == nil then
			st.probe = readCannonTime( veh ) ~= nil
			print( "[Contention] tau heat: m_flCannonTime "
				.. ( st.probe and "in the save table - heat gauge is live."
					or "ABSENT - heat gauge stands down (native pacing continues intact)." ) )
			if not st.probe and veh.GetSaveTable then
				local save = veh:GetSaveTable()
				if save then
					local found = {}
					for k in pairs( save ) do
						local lower = k:lower()
						if lower:find( "cannon" ) or lower:find( "gun" ) or lower:find( "charge" )
							or lower:find( "aim" ) or lower:find( "spin" ) then
							found[ #found + 1 ] = k
						end
					end
					print( "[Contention] tau heat: save-table survey (cannon-ish keys): "
						.. ( #found > 0 and table.concat( found, ", " )
							or "NONE - this fork exposes no cannon fields" ) )
				end
			end
		end
		if not st.probe then continue end

		-- Probe with -5 once CurTime >= 0.25 so early-map CurTime < 1 cannot
		-- misclassify raw-absolute (0 -> -CurTime()) as clock-transformed.
		if st.writeProbe == nil then
			st.writeProbe = "unknown"
			if veh.SetSaveValue ~= nil then
				local probeVal = -5
				local probeNow = CurTime()
				veh:SetSaveValue( "m_flCannonTime", probeVal )
				local rel = readCannonTime( veh )
				if rel ~= nil then
					if probeNow < 0.25 then
						st.writeProbe = nil
					elseif math.abs( rel - probeVal ) <= math.abs( rel - ( probeVal - probeNow ) ) then
						st.writeProbe = "clock-transformed"
					else
						st.writeProbe = "raw-absolute"
					end
					veh:SetSaveValue( "m_flCannonTime", 0 )
				end
			end
			if st.writeProbe ~= nil then
				print( "[Contention] tau heat: write probe: " .. st.writeProbe
					.. ( st.writeProbe == "unknown" and " - gauge advisory-only (no suppression possible)" or "" ) )
			end
		end
		if st.writeProbe == nil then continue end

		local now = CurTime()
		if not IsValid( veh:GetDriver() ) and st.heat <= 0 and st.locked == 0 and not st.pad then
			st.prevRel = nil
			continue
		end
		local field = readCannonTime( veh )

		-- Vent service: the penalty expired. The gauge resets to zero, and the
		-- pad lifts.
		if st.locked ~= 0 and now >= st.locked then
			st.locked = 0
			st.heat = 0
		end

		if st.locked ~= 0 then
			-- OVERHEAT: hold the engine fire check closed for every tick. In
			-- the served convention, the check reads a value greater than zero,
			-- so the pad value depends on the write probe. A transformed write
			-- is the 0.1 offset. A raw write is the absolute `curtime + 0.1`.
			-- Both produce the same +0.1 offset in the engine read.
			if st.writeProbe ~= "unknown" then
				veh:SetSaveValue( "m_flCannonTime",
					st.writeProbe == "clock-transformed" and 0.1 or now + 0.1 )
			end
			st.pad = true
			continue
		end

		if st.pad then
			-- Pad lift: write 0 (clock-transformed: absolute = curtime, so the
			-- check opens; raw: absolute 0, so the check opens). The native
			-- check then operates again. Clear the delta baseline so the module
			-- does not count the lift write as a shot.
			st.pad = false
			veh:SetSaveValue( "m_flCannonTime", 0 )
			st.prevRel = nil
			continue
		end

		-- Background decay while the barrel is free.
		st.heat = math.max( 0, st.heat - JEEP_HEAT_DECAY * FrameTime() )

		-- CLOCK FIX: the served value is the offset from `CurTime`. It
		-- decreases by 1.0 per second between fires and jumps toward +0.2 at
		-- each normal shot (or +0.5 for a charged release). A rise above +0.1
		-- is one engine-fired shot. The landing height identifies a charged or
		-- normal shot. The old absolute comparison ("field > now", offset
		-- against about 10 seconds) never detected a shot. That condition
		-- caused the entire "does not overheat" result.
		if field ~= nil and st.writeProbe ~= nil then
			local dtJump = ( st.prevRel ~= nil ) and ( field - st.prevRel ) or 0
			if dtJump > 0.1 then
				-- A charged release lands at about +0.5. A normal shot lands
				-- at about +0.2.
				local weight = field > 0.3 and JEEP_CHARGED_WEIGHT or 1
				st.heat = st.heat + JEEP_HEAT_PER_SHOT * weight
				if st.heat >= 1 then
					if st.writeProbe == "unknown" then
						-- No suppression route. Do not fake a lock. Hold the
						-- gauge just below the trip point and print one message.
						st.heat = 0.99
						if not st.advisoryPrinted then
							st.advisoryPrinted = true
							print( "[Contention] tau heat: no write check - gauge advisory-only (pacing untouched)" )
						end
					else
						st.heat = 1
						st.locked = now + JEEP_VENT_LOCKOUT
						print( "[Contention] jeep tau overheated - venting " .. JEEP_VENT_LOCKOUT .. "s." )
					end
				end
			end
			st.prevRel = field
		end

		-- Heat network state (client heat bar): update at the end of the loop,
		-- so the overheat crossing is recorded on the same tick. The vent pad
		-- and the pad lift above continue before this point. They run only
		-- after a crossing that is already recorded, so their stale mirror
		-- lasts one invisible frame.
		bookHeat( veh, st.heat, st.locked > now )
	end
end )
