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
--
-- FIRST-PASS CURVE (a receipt-calibration round in the build 95 pattern is
-- expected): full-throttle wall slams should carve a real, visible chunk
-- and leave the hull limping - not dead. At the 240 wall gate with
-- 6 hp per u/s, an APC ramming a building flat-out (~300 u/s) pays 360 of
-- its 1500, and the same absolute line against the 700-hp jeep reads just
-- over half its health. Send console receipts and the curve gets retuned
-- like the heli's was.
--
-- THE HELI IS SKIPPED: it already interjects EVERY world contact with its
-- own script (grounding + damage); a second book here would double-charge
-- every heli hit.

local SLAM = {
	wallGate  = 240,	-- u/s: wall arrivals under this are free roll-ins
	floorGate = 320,	-- u/s: floor contact branch (landings, curbs)
	dmgPerU   = 6,		-- hp per u/s of normal impact beyond the gate
	wallMult  = 1.0,	-- the named slam: a wall punch pays in full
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

local function SlamBook( ent, data )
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
	local mult = 1
	if ent:GetUp().z < 0 then mult = SLAM.flopMult end
	mult = mult * ( wall and SLAM.wallMult or SLAM.floorMult )
	local dmg = ( nv - gate ) * SLAM.dmgPerU * mult
	print( string.format(
		"[Contention] %s impact: %.0f u/s vs %s (mult %.2fx), %.0f damage.",
		ent:GetNWString( "con_vehtype", "?" ), nv, wall and "wall" or "floor", mult, dmg ) )
	-- through the engine path so the funnel owns health, prints, effect
	-- and the explode-at-zero: never a direct registry-st.hp write
	ent:TakeDamage( dmg, ent, ent )
end

hook.Add( "ContentionVehicleSpawned", "contention_veh_slam", function( ent, vehKey )
	if not IsValid( ent ) or vehKey == "heli" then return end
	ent:AddCallback( "PhysicsCollide", function( _, data )
		SlamBook( ent, data )
	end )
end )
