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
