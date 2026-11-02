-- Ground-vehicle slam (quirk 10, verbatim: "Vehicles should be affected by
-- geometry, as in slamming the APC into a wall should damage it").
--
-- The heli hull carries its contact book inside the SENT itself
-- (contention_veh_heli ENT:PhysicsCollide, build 95 receipt-calibrated);
-- the ground hulls shipped with NO handler at all, so geometry cost them
-- nothing - a full-throttle ram into a building was consequence-free.
-- This module hangs the heli's doctrine on every OTHER registered hull,
-- wired off the registry's ContentionVehicleSpawned hook with
-- Entity:AddCallback("PhysicsCollide") - sv_vehicles.lua and the per-class
-- SENT files stay untouched and ground hulls keep no grounding authority
-- (they are engine bodies; the solver owns their rest state).
--
-- DOCTRINE (mirrored from the heli's book):
--   * WORLD contacts only: a player/prop/entity accost resolves as pure
--     physics, never as crash damage - the world is the only judge.
--   * Normal impact speed = |incoming velocity . surface normal| read off
--     the PRE-solve velocity, the exact field the heli's calibrated
--     receipts were matched against.
--   * Per-surface gate: wall arrivals (|normal.z| < 0.5) pay over the low
--     gate; floor contacts (curbs, landings) over a higher gate with a
--     relief multiplier, so a ramp landing chips instead of guillotines.
--   * One PAID hit per burst: a multi-contact impact fires several events
--     within a single tick, so a paid hit stamps a short deafness window.
--     Sub-gate taps are free and stamp NOTHING - a graze burst must not
--     mask the hot hit that lands inside it (the heli deafens its free
--     roll-ins too; it must, its under-gate branch grounds the hull - a
--     pure damage book has no reason to).
--   * Damage routes through the engine TakeDamage path into the regular
--     vehicle funnel (contention_vehiclehealth -> ApplyDamage), so a
--     slammed hull rides the exact health/NW/console book, honors the
--     2s fresh-spawn grace it re-checks below, and Explodes itself at
--     zero hp like every other damage channel.
--   * RIDER NET: the funnel's own driver sweep deals its 10000-point kill
--     to the driver WHILE THE DRIVER IS SEATED - engine vehicles channel
--     occupant damage through the vehicle itself (the SDK's occupant
--     damage routing), so that kill can be re-deposited into the hull
--     being torn down and the driver pops out ALIVE (build 101 live on
--     the jeep). The seat book below knows every boarding of a con
--     vehicle body, and the ContentionVehicleDestroyed net re-serves the
--     kill to any survivor AFTER the remove's eject emptied the seat,
--     when damage lands on the player proper.
--
-- FIRST-PASS CURVE, ROUND 2 (build 102 receipts proved the mechanism and
-- set the unshifted band 584-804 u/s; build 103's softer slope was still
-- linear-unbounded: "APC + Shift - two tries before it explodes", "Jeep +
-- Shift - explodes immediately" - boosted rams blow past ~950 u/s and the
-- slope paid 1125-1250 PER CONTACT regardless of hull). The doctrine now
-- bounds the PAID AMOUNT, not just the slope: a single wall contact costs
-- at most hitCap, so ram CADENCE destroys a hull and raw speed cannot
-- one-shot it. dpu down to 1.6 keeps the pre-cheap band honest (584 ->
-- 134, 702 -> 323); from ~719 u/s the cap is the read (350 per hit):
-- 5 boosted rams kill the APC, 2 kill the buggy, and a burst double-tap
-- cannot stack past one cap (deafness still folds bursts into one read)
--
-- THE HELI IS SKIPPED: it already interjects EVERY
-- world contact with its own script (grounding + damage); a second book
-- here would double-charge every heli hit.

local SLAM = {
	wallGate  = 500,	-- u/s: receipt-set for the GROUND band (build 102
						-- live: the hulls ram at 584/702/804 u/s - the heli's
						-- 240 gate sat inside their CRUISE, so every wall
						-- was a death); beyond this ~1.6/u/s, capped at
						-- hitCap per contact
	floorGate = 400,	-- u/s: floor contact branch (landings, curbs)
	dmgPerU   = 1.6,	-- hp per u/s of normal impact beyond the gate
	hitCap    = 350,	-- hp: THE BOUND - one contact never pays more than
						-- this (build 103 live: Shift rams "two tries before
						-- it explodes" / "explodes immediately" - a linear
						-- slope is unbounded in nv, and the boost band
						-- blew every hull off the wall in 1-3 rams; a cap
						-- makes ram cadence the death clock instead)
	armor = {
		-- per-type weight on the shared curve, applied AFTER the cap
		-- (multiplies the capped read): ground hulls all live the same
		-- speed band, so the hp tiers alone scale the fractions and both
		-- read 1.0 - under the cap NO single wall hit can destroy either
		-- hull anymore: cadence (5 rammed walls for the APC, 2 for the
		-- buggy) is the death clock. The knob stays for a future class
		-- that must hit the cap softer/harder than its hp tier says
		apc  = 1.0,
		jeep = 1.0,
	},
	floorMult = 0.4,	-- landings pay less than a standing wall slam
	flopMult  = 2.0,	-- a flipped (roof-first) hull pays double
	deafness  = 0.1,	-- s: multi-contact bursts read as one paid hit
}

-- Deafness book keyed per hull entity; entries clear when the entity is
-- removed so registry churn cannot leak stale keys.
local DEAF = {}
hook.Add( "EntityRemoved", "contention_veh_slam_deaf", function( ent )
	DEAF[ ent ] = nil
end )

local function SlamBook( ent, data, body )
	if not CON.Vehicles.IsLive( ent ) then return end
	if not data.HitEntity:IsWorld() then return end

	local now = CurTime()
	-- the registry entry's own grace stamp read directly: during the 2s
	-- spawn settle the funnel waves off ALL damage, and a paid hit whose
	-- damage would be swallowed must not deafen the hull for its own
	-- later hit - checked before the stamp, never after
	local st = CON.Vehicles.Live[ ent ]
	if not st or ( st.graceUntil and now < st.graceUntil ) then return end
	if now < ( DEAF[ ent ] or 0 ) then return end

	local nv = math.abs( data.OurOldVelocity:Dot( data.HitNormal ) )
	-- wall vs floor split on the contact normal's up fraction, the exact
	-- threshold the heli's calibrated book uses (build 95 receipts 636/444
	-- et al. were wall-branch reads through this same split)
	local wall = math.abs( data.HitNormal.z ) < 0.5
	local gate = wall and SLAM.wallGate or SLAM.floorGate
	if nv < gate then return end

	-- paid: stamp the burst window NOW, before any damage work
	DEAF[ ent ] = now + SLAM.deafness
	-- attitude reads off the BODY that touched (the registry entity of a
	-- composed rig is an inert stub parented to it)
	local mult = 1
	if body:GetUp().z < 0 then mult = SLAM.flopMult end
	if not wall then mult = mult * SLAM.floorMult end
	local armor = SLAM.armor[ ent:GetNWString( "con_vehtype", "?" ) ] or 1
	-- the cap binds BEFORE the attitude/branch scaling: it is a
	-- speed-band property (the cost of one contact), armor and attitude
	-- then shape that bound
	local raw = ( nv - gate ) * SLAM.dmgPerU
	local dmg = math.min( raw, SLAM.hitCap ) * mult * armor
	print( string.format(
		"[Contention] %s impact: %.0f u/s vs %s (mult %.2fx, armor %.2fx), %.0f damage (raw %.0f).",
		ent:GetNWString( "con_vehtype", "?" ), nv, wall and "wall" or "floor", mult, armor, dmg, raw ) )
	-- through the engine path so the funnel owns health, prints, effect
	-- and the explode-at-zero: never a direct registry-st.hp write
	ent:TakeDamage( dmg, ent, ent )
end

hook.Add( "ContentionVehicleSpawned", "contention_veh_slam", function( ent, vehKey )
	if not IsValid( ent ) or vehKey == "heli" then return end
	-- THE SOLID I CONTACT: the registry entity is a bookkeeping STUB for
	-- composed rigs - the APC's stub is SOLID_NONE and not solid at all
	-- (Initialize), so a callback hung ONLY on it can never fire (build
	-- 101 live: "no damage at all"). The touching tree is the engine body
	-- the stub spawned and parents (self.engine), which walkers below
	-- hang the same book on; single-body rigs (the jeep) register under
	-- the registry entity itself
	local bodies = { ent }
	if IsValid( ent.engine ) then
		bodies[ #bodies + 1 ] = ent.engine
	end
	for _, body in ipairs( bodies ) do
		body:AddCallback( "PhysicsCollide", function( _, data )
			SlamBook( ent, data, body )
		end )
	end
end )

-- RIDER NET (see header): books every boarding of a con-vehicle body by
-- PLAYER identity, and re-serves the kill to survivors after the
-- registry's own sweep - the funnel's kill deals its 10000 points to the
-- driver WHILE THE DRIVER IS SEATED, and engine vehicles route seated
-- occupant damage through the vehicle itself, so that kill can vanish
-- into the hull being torn down (build 101 live: "the jeep explodes...
-- also does not kill the driver")
local OCCUPANTS = {}
local function SeatBody( veh )
	-- resolve the boarding to its REGISTRY entity through the con_vehicle
	-- NW that the pods and engine bodies carry; direct engine seats (the
	-- jeep) fall back to the seat itself, which IS the registry entity
	local body = veh.GetNWEntity and veh:GetNWEntity( "con_vehicle" ) or nil
	return IsValid( body ) and body or veh
end
hook.Add( "PlayerEnteredVehicle", "contention_veh_slam_seat", function( ply, veh )
	if IsValid( veh ) then
		OCCUPANTS[ ply ] = SeatBody( veh )
	end
end )
hook.Add( "PlayerLeaveVehicle", "contention_veh_slam_seat", function( ply, veh )
	if not IsValid( veh ) then return end
	if OCCUPANTS[ ply ] ~= SeatBody( veh ) then return end
	-- hold the booking one tick before stamping it out: the seat swap
	-- (leave + enter in the same tick) must not walk away with a dead
	-- book, and the destroy-eject (the engine empties the seat while the
	-- hull is being torn down) must NOT clear it before the rider net's
	-- sweep runs - the remove and that hook fire on the SAME tick, this
	-- timer only lands on the next
	timer.Simple( 0, function()
		if not IsValid( ply ) then return end
		if ply:InVehicle() then
			-- re-book from ground truth: same-tick swaps and the router's
			-- occasional missing PlayerEnteredVehicle both heal here
			local seat = ply:GetVehicle()
			if IsValid( seat ) then
				OCCUPANTS[ ply ] = SeatBody( seat )
			end
			return
		end
		OCCUPANTS[ ply ] = nil
	end )
end )
hook.Add( "ContentionVehicleDestroyed", "contention_veh_slam_ridernet", function( veh )
	-- the hull is ALREADY removed when this fires: match the booking by
	-- identity and serve the kill to survivors - they are unseated now,
	-- so the damage lands on the player proper instead of forwarding
	-- into the dead hull's engine health
	local served = 0
	for ply, body in pairs( OCCUPANTS ) do
		if body == veh and IsValid( ply ) and ply:Alive() then
			OCCUPANTS[ ply ] = nil
			served = served + 1
			CON.Damage( ply, 10000, veh, veh, DMG_BLAST )
		end
	end
	if served > 0 then
		print( string.format(
			"[Contention] Rider net: served the 10000-point kill to %d survivor(s) of a destroyed vehicle (the funnel's sweep missed them).",
			served ) )
	end
end )
