-- TAU CANNON MOUNT (quirk 8), revision 3: the firing brain is the ENGINE's
-- own, and this module only mounts and introduces it.
--
-- HOW THE RECEIPTS FORCED THE HANDOVER:
--   * Build 106's probe printed "probe: nil" - on this install m_bHasGun
--     is NOT in the entity save table, so revision 2's
--     SetSaveValue("m_bHasGun", false) was an inert no-op. The SDK
--     constructor (vehicle_jeep.cpp:156) defaults m_bHasGun = true, the
--     engine offers it to Lua through CPropVehicleDriveable's
--     DEFINE_INPUT( m_bHasGun, FIELD_BOOLEAN, "EnableGun" ), and NOTHING
--     ever turned it off - the native cannon was live from spawn the
--     whole time.
--   * With its crash dead (revision 2's line-111 fell over on
--     GetAttachment's table-shaped returns), OUR aim writer also stood
--     down, and the live report read "everything works like in retail
--     half-life 2": the engine's AimGunAt aiming, LMB = FireCannon
--     (0.2s cadence), RMB hold = ChargeCannon, release =
--     FireChargedCannon (15..250, wall penetration, radius damage),
--     its DrawBeam tracers and its own sounds - exactly retail.
--   * So revision 1's "gun faces right" was a DUAL-WRITING artifact:
--     our chassis-space pose feed fighting the engine's gun_ref-space
--     AimGunAt every tick. Feeding the pose was never needed - it was
--     the bug.
--
-- WHAT THIS MODULE DOES NOW:
--   * bodygroup 1 at every jeep spawn - the cannon MESH (the SDK Spawn
--     sets it only on its own branch; without the write the hull ships
--     "just a Jeep", the original receipt)
--   * clears sv_vehicles' Lua-tau registry entry per spawn (sv_vehicles
--     stays read-only: the entry is removed at the hook point it
--     publishes, AFTER RegisterTau has run): the R-mode Lua gun would
--     duel the engine's LMB/RMB fire path on the same hull
--   * the board hint describes the NATIVE scheme (the old line claimed
--     an R toggle that the engine path does not have)

hook.Add( "ContentionVehicleSpawned", "contention_tau_mount_body", function( ent, vehKey )
	if vehKey ~= "jeep" or not IsValid( ent ) then return end
	-- THE VISUAL: bodygroup 1 on buggy.mdl IS the mounted tau
	ent:SetBodygroup( 1, 1 )
	-- the Lua tau (R toggle / Lua beam) stands down: the engine's own
	-- cannon is the live gun (see header)
	if CON.Vehicles.Tau then
		CON.Vehicles.Tau[ ent ] = nil
	end
end )

-- DISCOVERABILITY: describe what the engine actually binds
hook.Add( "PlayerEnteredVehicle", "contention_tau_mount_hint", function( ply, veh )
	if not IsValid( ply ) then return end
	if not IsValid( veh ) or veh:GetClass() ~= "prop_vehicle_jeep" then return end
	if ply.conTauHinted then return end
	ply.conTauHinted = true
	ply:ChatPrint( "Tau cannon mounted: LEFT CLICK to fire, hold RIGHT CLICK to charge up, release to fire." )
end )
