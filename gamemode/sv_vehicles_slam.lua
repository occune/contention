-- Collision damage for ground vehicles (known issue 10: "Vehicles should be
-- affected by geometry, as in slamming the APC into a wall should damage it").
--
-- The helicopter entity has its own collision handler in the SENT
-- (`contention_veh_heli`, `ENT:PhysicsCollide`). The ground vehicle entities
-- had no handler, so a collision with geometry caused no damage. This module
-- adds the same behavior to every other registered vehicle. It uses the
-- `ContentionVehicleSpawned` hook and `Entity:AddCallback("PhysicsCollide")`.
-- The vehicle definitions and the per-class SENT files do not change.
--
-- RULES:
--   * The module processes world contacts only. A contact with a player, a
--     prop, or another entity is a physics event, not crash damage.
--   * The normal impact speed is the absolute value of the dot product of the
--     incoming velocity and the surface normal. The module reads the velocity
--     before the physics solver runs.
--   * The module uses a different speed threshold for each surface type. A
--     wall contact uses the low threshold. A floor contact (a curb or a
--     landing) uses the high threshold and a reduced multiplier.
--   * The module applies one damage event for each impact burst. A burst can
--     send several contact events in one tick. After a paid hit, the module
--     ignores contacts for a short time. A contact below the threshold costs
--     no damage and does not start the ignore period.
--   * Damage goes through the engine `TakeDamage` path and the standard
--     vehicle damage handler (`contention_vehiclehealth` -> `ApplyDamage`).
--     The vehicle therefore uses the normal health, network, and console
--     behavior. It also uses the fresh-spawn grace period and explodes at zero
--     health.
--   * `CON.Vehicles.Explode` removes every occupant before it applies fatal
--     damage. The kill therefore applies to the player, not to the vehicle
--     that is being removed.
--
-- CALIBRATION:
-- Build 102 proved the mechanism and measured the unboosted range at 584 to
-- 804 units per second. Build 103 used a softer linear slope, but the damage
-- had no upper bound. A boosted APC ram exploded after two attempts, and a
-- boosted jeep ram exploded immediately. The module now limits the damage
-- from one contact to `hitCap`. A vehicle therefore needs several ram
-- contacts to explode. The `dmgPerU` value of 1.6 keeps the low range
-- accurate. From about 719 units per second, the limit applies: 5 boosted ram
-- contacts destroy the APC, and 2 destroy the jeep. A burst cannot apply more
-- than one limit because the ignore period merges the contacts into one read.
--
-- The module does not process the helicopter. The helicopter SENT already
-- handles every world contact and applies grounding and damage.

local SLAM = {
	wallGate  = 500,	-- units per second: threshold for the ground range.
						-- Build 102 measured 584, 702, and 804 units per
						-- second. The helicopter threshold of 240 was
						-- below the normal cruise speed, so every wall
						-- contact caused a fatal hit. Above this threshold
						-- the module applies 1.6 damage for each unit per
						-- second, up to `hitCap` for each contact.
	floorGate = 400,	-- units per second: threshold for floor contacts
	dmgPerU   = 1.6,	-- health points for each unit per second above the threshold
	hitCap    = 350,	-- health points: maximum damage from one contact.
						-- Build 103 showed that a linear slope has no
						-- upper bound. A limit makes the number of ram
						-- contacts the limit, not the speed.
	armor = {
		-- Per-type weight on the shared curve. The module applies the
		-- weight after the limit. Both ground vehicles use the same speed
		-- range, so the health tiers set the fractions. Both values are
		-- 1.0: below the limit, one wall contact cannot destroy either
		-- vehicle. The APC needs 5 ram contacts and the jeep needs 2.
		-- Keep the table for a future class that needs a different
		-- weight.
		apc  = 1.0,
		jeep = 1.0,
	},
	floorMult = 0.4,	-- floor contacts apply less damage than wall contacts
	flopMult  = 2.0,	-- a vehicle that touches the wall with its roof applies double damage
	deafness  = 0.1,	-- seconds: merges the contacts in one burst into one paid hit
}

-- Ignore-period table. The key is the vehicle entity. The entry clears when
-- the entity is removed, so the table cannot keep stale keys.
local DEAF = {}
hook.Add( "EntityRemoved", "contention_veh_slam_deaf", function( ent )
	DEAF[ ent ] = nil
end )

local function SlamBook( ent, data, body )
	if not CON.Vehicles.IsLive( ent ) then return end
	if not data.HitEntity:IsWorld() then return end

	local now = CurTime()
	-- Read the grace period directly from the registry entry. During the
	-- 2-second spawn grace period, the damage handler ignores all damage.
	-- A paid hit that the handler would ignore must not start the ignore
	-- period for a later hit. Check the grace period before the stamp.
	local st = CON.Vehicles.Live[ ent ]
	if not st or ( st.graceUntil and now < st.graceUntil ) then return end
	if now < ( DEAF[ ent ] or 0 ) then return end

	local nv = math.abs( data.OurOldVelocity:Dot( data.HitNormal ) )
	-- Split wall and floor contacts by the vertical component of the
	-- contact normal. The helicopter handler uses the same threshold.
	local wall = math.abs( data.HitNormal.z ) < 0.5
	local gate = wall and SLAM.wallGate or SLAM.floorGate
	if nv < gate then return end

	-- Paid hit: start the burst ignore period before any damage work.
	DEAF[ ent ] = now + SLAM.deafness
	-- Read the orientation from the body that touched the surface. The
	-- registry entity of a composed rig is an inactive stub that is
	-- parented to the body.
	local mult = 1
	if body:GetUp().z < 0 then mult = SLAM.flopMult end
	if not wall then mult = mult * SLAM.floorMult end
	local vehType = ent:GetNWString( "con_vehtype", "?" )
	if vehType == "jalopy" then vehType = "jeep" end
	local armor = SLAM.armor[ vehType ] or 1
	-- The limit applies before the orientation and branch multipliers. The
	-- limit is a property of the speed range. The orientation and armor
	-- values then scale that limit.
	local raw = ( nv - gate ) * SLAM.dmgPerU
	local dmg = math.min( raw, SLAM.hitCap ) * mult * armor
	print( string.format(
		"[Contention] %s impact: %.0f u/s vs %s (mult %.2fx, armor %.2fx), %.0f damage (raw %.0f).",
		ent:GetNWString( "con_vehtype", "?" ), nv, wall and "wall" or "floor", mult, armor, dmg, raw ) )
	-- Use the engine path so the damage handler controls health, messages,
	-- effects, and the explosion at zero health. Do not write to the
	-- registry state directly.
	ent:TakeDamage( dmg, ent, ent )
end

hook.Add( "ContentionVehicleSpawned", "contention_veh_slam", function( ent, vehKey )
	if not IsValid( ent ) or vehKey == "heli" then return end
	-- The solid contact: the registry entity is a bookkeeping stub for
	-- composed rigs. The APC stub is `SOLID_NONE` and is not solid (see
	-- `Initialize`). A callback on the stub alone can never fire. The
	-- touching object is the engine body that the stub spawns and parents
	-- (`self.engine`). Single-body rigs such as the jeep register on the
	-- registry entity itself.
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

-- `CON.Vehicles.Explode` in `sv_vehicles.lua` enforces rider death. It removes
-- the occupants before it applies fatal damage.
