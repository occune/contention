-- TAU CANNON MOUNT (quirk 8), revision 5: the firing brain is the ENGINE's,
-- armed at spawn through the enablegun keyvalue. This module only keeps the
-- post-spawn bookkeeping the spawn hook cannot do.
--
-- THE RECEIPT STORY THAT SHAPED THIS:
--   * Post-spawn writes into m_bHasGun are inert on this install: the
--     field is not in the entity save table ("probe: nil", build 106),
--     so SetSaveValue did nothing and the ent_fire probe never landed
--     on a jeep (its ent_setname step failed first).
--   * Build 107 stripped every Lua write and the cannon went inert - so
--     native "inheritance" never existed here; the gun-less hull was the
--     real ship state.
--   * Revision 4 re-armed OUR Lua tau and resurrected the aim feed, and
--     the user redirected: use what the game already made. The missing
--     door was the KEYVALUE: "enablegun" is CPropVehicleDriveable's
--     DEFINE_INPUT( m_bHasGun, FIELD_BOOLEAN, "EnableGun" ) (SDK
--     vehicle_base.cpp), parsed POINTER BEFORE the Spawn body - so
--     CPropJeep::Spawn sees m_bHasGun = true, sets bodygroup 1 itself
--     (the cannon mesh) and arms the native branch: Think aims via
--     AimGunAt, DriveVehicle fires - LMB = FireCannon (0.2s cadence),
--     RMB hold = ChargeCannon, release = FireChargedCannon
--     (15..250 damage, wall penetration, radius burst, its own sound
--     scripts and DrawBeam tracers). The keyvalue now ships in
--     sv_vehicles' spawn KV block (the approved one-line exception).
--
-- What remains HERE:
--   * the bodygroup write as a belt-check (a stripped model must never
--     ship "just a Jeep")
--   * the sv_vehicles Lua-tau registry entry cleared per spawn - the
--     R-mode Lua gun would duel the engine's LMB/RMB fire path on the
--     same hull (sv_vehicles itself stays untouched: the book is removed
--     at the hook it publishes, after RegisterTau has run)
--   * the board hint, with the binds the native path actually has

hook.Add( "ContentionVehicleSpawned", "contention_tau_mount_arm", function( ent, vehKey )
	if vehKey ~= "jeep" or not IsValid( ent ) then return end
	ent:SetBodygroup( 1, 1 )
	if CON.Vehicles.Tau then
		CON.Vehicles.Tau[ ent ] = nil
	end
end )

-- DISCOVERABILITY: the native cannon has no R mode - say the real binds
hook.Add( "PlayerEnteredVehicle", "contention_tau_mount_hint", function( ply, veh )
	if not IsValid( ply ) then return end
	if not IsValid( veh ) or veh:GetClass() ~= "prop_vehicle_jeep" then return end
	if ply.conTauHinted then return end
	ply.conTauHinted = true
	ply:ChatPrint( "Tau cannon mounted: LEFT CLICK to fire, hold RIGHT CLICK to charge up, release to fire." )
end )

-- BF4-STYLE HEAT GAUGE (live idea, quoted: "hidden 0.0 to 1.0 internal
-- heat gauge where every bullet adds a fixed heat value while a constant
-- background decay subtracts heat per second. If the heat gauge hits
-- 1.0 (100%), the weapon locks up and triggers an Overheat Penalty,
-- forcing you to wait 2 to 3 seconds for the barrel to completely vent
-- before firing again."). The APC turret carries the same gauge in its
-- own file. The jeep's stream is the ENGINE'S cannon, so this gauge can
-- only PACE it, never own it - it watches the engine's truth signal:
-- m_flCannonTime, CPropJeep's own cannon timing field (vehicle_jeep.cpp:
-- every FireCannon writes curtime + 0.2, every FireChargedCannon writes
-- curtime + 0.5; DEFINE_FIELD( m_flCannonTime, FIELD_TIME ) in the
-- DataDesc). A rising >CurTime edge on that field is an engine-FIRED
-- shot - normal shots add heat, charged releases (their 0.5 residue)
-- add the charged weight - the gauge decays in the background, and at
-- 1.0 the barrel locks for the vent penalty while the SAME field is
-- padded shut every tick (the engine's own gate reads > curtime and
-- refuses to fire or to start a charge). The pad lifts at vent end
-- (write 0 - in the past, so the gate passes) and the gauge resets
-- empty. Nothing else about the weapon changes: aim, sounds, charge
-- whine, wall penetration all stay engine-owned.
-- FEASIBILITY PROBE: the old "m_bHasGun not in the save table" receipt
-- came from a probe whose ent_setname step had already failed, so the
-- field's presence is re-proven here ONCE per jeep, in print. If
-- m_flCannonTime is absent on this install, the gauge STANDS DOWN for
-- that jeep - native pacing continues untouched, never faked - and the
-- stand-down line itself becomes a receipt on record.

local JEEP_HEAT_PER_SHOT = 0.11		-- receipts: re-retuned - at the native
-- 5-shots/s cadence this locks in ~3.3s of sustained spray (~17 shots);
-- the during-burst decay eats 0.25 gauge/s, so the per-shot value pays
-- it (build 110's 0.07 was too light - the spray read "never overheats")
local JEEP_HEAT_DECAY = 0.25		-- gauge slots vented per second while unlocked
local JEEP_VENT_LOCKOUT = 3.75		-- overheat penalty, seconds (receipt: +50%)
local JEEP_CHARGED_WEIGHT = 2		-- charged releases cost this many shots' heat

local HEAT = {}

hook.Add( "ContentionVehicleSpawned", "contention_tau_heat_seed", function( ent, vehKey )
	if vehKey ~= "jeep" or not IsValid( ent ) then return end
	HEAT[ ent ] = { probe = nil, heat = 0, locked = 0, armed = true, pad = false,
		diagUsed = false, diagUntil = 0, diagNext = 0 }
end )

hook.Add( "EntityRemoved", "contention_tau_heat_state", function( ent )
	HEAT[ ent ] = nil
end )

-- VERSION BOOT PRINT (see the APC's twin note): kills "which build was
-- running" ambiguity explicitly
print( "[Contention] tau heat gauge mounted (build " .. ( CON and CON.BUILD or "?" ) .. ")" )

hook.Add( "Think", "contention_tau_heat_gate", function()
	for veh, st in pairs( HEAT ) do
		if not IsValid( veh ) then
			HEAT[ veh ] = nil
			continue
		end

		-- one-time feasibility probe (see header)
		if st.probe == nil then
			local save = veh.GetSaveTable and veh:GetSaveTable() or nil
			st.probe = save ~= nil and save.m_flCannonTime ~= nil or false
			print( "[Contention] tau heat: m_flCannonTime "
				.. ( st.probe and "in the save table - heat gauge is live."
					or "ABSENT - heat gauge stands down (native pacing continues intact)." ) )
			if not st.probe and save then
				-- the receipt the next route needs: whether this GMod fork
				-- exposes ANY of the cannon class' fields at all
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
		if not st.probe then continue end

		local now = CurTime()
		local save = veh.GetSaveTable and veh:GetSaveTable() or nil
		local field = save and save.m_flCannonTime or nil

		-- DIAGNOSTIC WINDOW (build 113): the probe proved the field EXISTS,
		-- but the no-lock tickets say heat never accumulates - and the
		-- detector can only be debugged in values, not words. The driver's
		-- first LMB hold opens a 1-second window printing 8 samples: the raw
		-- m_flCannonTime number, its RESIDUE against now, and the gauge.
		--_possible readings: residue ~+0.2 jumping per shot - the route is
		-- sound and the bug is in my logic; field static - this fork's
		-- cannon does not write through this field (route dead); a
		-- non-comparable clock (relative time) - one conversion revives.
		local driver = veh:GetDriver()
		if not st.diagUsed and IsValid( driver ) and driver:KeyDown( IN_ATTACK ) then
			st.diagUsed = true
			st.diagUntil = now + 1
			st.diagNext = 0
			print( "[Contention] tau heat diag window open (1s, 8 samples):" )
		end
		if st.diagUsed and now < st.diagUntil and now >= st.diagNext then
			st.diagNext = now + 0.125
			local residue = ( field ~= nil ) and ( field - now ) or 0
			print( string.format( "[Contention] tau heat diag: now=%.2f field=%s residue=%+.2f heat=%.2f",
				now,
				field ~= nil and string.format( "%.2f", field ) or "nil",
				residue,
				st.heat ) )
		end

		-- vent service: the penalty expired - gauge resets EMPTY, pad lifts
		if st.locked ~= 0 and now >= st.locked then
			st.locked = 0
			st.heat = 0
		end

		if st.locked ~= 0 then
			-- OVERHEAT: hold the engine's own gate shut for every tick
			veh:SetSaveValue( "m_flCannonTime", now + 0.1 )
			st.pad = true
			continue
		end

		if st.pad then
			-- pad lift: write 0 (in the past) so the native gate passes
			st.pad = false
			veh:SetSaveValue( "m_flCannonTime", 0 )
			continue
		end

		-- the BACKGROUND decay while the barrel is free
		st.heat = math.max( 0, st.heat - JEEP_HEAT_DECAY * FrameTime() )

		-- fire detector: the engine's own field crossing above CurTime is
		-- a fired shot (every fire writes the field forward; the engine's
		-- gate guarantees at most one event per edge)
		if field ~= nil then
			if field > now then
				if st.armed then
					st.armed = false
					-- charged releases carry ~0.5 residue, normal ~0.2 - one
					-- comparison weighs them apart
					local weight = ( field - now > 0.3 ) and JEEP_CHARGED_WEIGHT or 1
					st.heat = st.heat + JEEP_HEAT_PER_SHOT * weight
					if st.heat >= 1 then
						st.heat = 1
						st.locked = now + JEEP_VENT_LOCKOUT
						print( "[Contention] jeep tau overheated - venting " .. JEEP_VENT_LOCKOUT .. "s." )
					end
				end
			else
				st.armed = true
			end
		end
	end
end )
