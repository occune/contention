AddCSLuaFile()

-- ============================================================================
-- Combine Hunter-Chopper (2 seats: Pilot + Gunner) - standalone SENT.
--
-- Architecture (per spec):
--   * standalone anim SENT (no ENT.Base - see the ENT.Base note below),
--     spawnable in "Combine Vehicles"
--   * one base physics prop (models/combine_helicopter.mdl) parented
--     prop_vehicle_prisoner_pod seats via ENT:CreateSeat -> self.Pods
--   * movement authored in ENTITY:Think (straight SetVelocity/SetAngles
--     kinematics on the physics object - the live-proven pattern these two
--     shipped with; build 18's motion-controller detour did not command the
--     hull, live report "can't drive / can't fly"); hull yaw AND pitch
--     rate-cap toward the pilot's UPLOADED camera heading (seat.con_aim,
--     parked by the APC-owned "contention_setvehaim" receiver) - NEVER the
--     replicated eye: the server's eye is the hull-composed pointer, so
--     chasing it feeds the hull's own rotation back into itself (live
--     report: entering the pilot seat spun the heli)
--   * quirk 9, real-life shaped: a heli ON ITS GEAR is a physics object
--     under gravity - the Think authors NOTHING (the engine resolves
--     spawn overlaps, rests the skids, sleeps the hull; blasts and
--     props move it like any physical body = the literal "static, only
--     affected by outside physics sources"). A heli IN THE AIR stays
--     the authored kinematic craft (gravity off): piloted = the flight
--     chase; pilotless = UNPOWERED - it keeps the attitude and speed
--     the pilot left it with, glides and falls, and a hot arrival
--     crash-lands: impact damage through the vehicle funnel, so a fast
--     unmanned hull is destroyed by its own crash, like a real one.
--     Touching the gear band grounds it (below crash speed); leaving
--     it (blast, or takeoff under IN_JUMP power - no rotor thrust, no
--     liftoff) re-enters flight
--   * weapons and think services in ENTITY:Think, third-person orbit camera
--     for ALL occupants (client); seated player models are NOT drawn (live
--     report: "you dont have to render the playmodels when inside of a
--     vehicle")
--   * weapons: the PILOT fires rockets (IN_ATTACK, rpg_missile off the nose
--     muzzle - live request "swap the heli gun for the pilot for rockets");
--     the gunner keeps the airboat cannon (IN_ATTACK) and the belly mines
--     (IN_ATTACK2, spawned under the deck with full velocity inheritance so
--     they cannot cling to the hull); a solo pilot inherits the mines only
--   * seat switching with number keys 1-2 via GM:PlayerButtonDown
--   * exiting players are repositioned outside the hull (PlayerLeaveVehicle)
--
-- Content provenance verified against this install's VPKs:
--   * models/combine_helicopter.mdl -> GMod's hl2_misc_dir.vpk; the model
--     carries the looping "idle" sequence (string-scanned), so ResetSequence
--     ("idle") cannot fail here.
--   * prop pod script scripts/vehicles/prisoner_pod.txt + model
--     models/vehicles/prisoner_pod_inner.mdl ship in garrysmod_dir.vpk.
--   * Rotor + cannon audio uses RAW .wav paths (sound scripts for
--     NPC_Combine_Copter.* are NOT shipped in this install's packs):
--     vehicles/chopper_rotor2.wav and weapons/airboat/airboat_gun_energyN.wav
--     are disk-verified raw files - raw paths play without sound scripts
--     ("ambient/rotor_blade_loop1.wav", the pre-rewrite loop, does not exist
--     on disk and never played).
--   * Pilot rocket audio uses SOUND SCRIPT names, unlike the raw wav calls
--     above: "Weapon_RPG.Single" is keyed in scripts/sounds/
--     hl2_game_sounds_weapons.txt and "Missile.Ignite" in scripts/sounds/
--     hl2_game_sounds_items.txt, both shipped in garrysmod_dir.vpk (verified
--     on this install). Same launcher the APC already runs.
--
-- Edit the offset tables below to re-place seats, exits and the camera.
-- ============================================================================

ENT.Type = "anim"
-- No ENT.Base: engine base classes (base_gmodentity) reach the scripted_ents
-- registry only when the engine finishes booting - after CON.RegisterClasses
-- runs - so deriving here leaves a broken base link: the class stores, but
-- the default client draw that comes from the base dies with it. The direct
-- cause of both "models missing" reports (builds 18 and 20; build 19 drew
-- only because it carried an explicit ENT:Draw). The pre-rewrite files and
-- every sibling SENT in this gamemode set no Base either (sh_register.lua).
ENT.PrintName = "Combine Hunter-Chopper (Pilot + Gunner)"
ENT.Author = "contention"
ENT.Category = "Combine Vehicles"
ENT.Spawnable = true
ENT.AdminOnly = false

ENT.Model = "models/combine_helicopter.mdl"

-- advances the looping "idle" rotor sequence (Think keeps the frame advancing)
ENT.AutomaticFrameAdvance = true

-- Seat placement, LOCAL to the hull (+X = forward, +Y = left). Pods[1] is the
-- pilot, Pods[2] the gunner.
ENT.SeatOffsets = {
	{ pos = Vector( 60, -10, -14 ),	ang = Angle( 0, 0, 0 ) },	-- 1: pilot
	{ pos = Vector( -4, 12, -6 ),	ang = Angle( 0, 0, 0 ) },	-- 2: gunner
}

-- Exit points, LOCAL to the hull, OUTSIDE the hull volume so riders never
-- rematerialize inside the physics mesh.
ENT.ExitOffsets = {
	{ pos = Vector( 80, 85, 20 ) },		-- pilot: nose-starboard
	{ pos = Vector( -110, -80, 4 ) },	-- gunner: tail-port
}

-- Third-person camera (client), distance/height above the hull center.
ENT.CamDistance = 280
ENT.CamHeight = 46

-- Flight tuning
local FLIGHT = {
	maxSpeed = 640,		-- u/s forward
	reverse = 330,		-- u/s backward
	strafe = 340,		-- u/s sideways (IN_MOVELEFT/MOVERIGHT strafe)
	climb = 330,		-- u/s vertical (IN_JUMP / IN_DUCK)
	descendCap = -80,	-- unmanned descent cap (u/s); pitch feeds it extra (dive)
	glideDrag = 0.12,	-- 1/s: unmanned air-drag on glide momentum (was 0.55 - the glide bled out BEFORE the band arrived, so even cruise bails arrived ~120 u/s and could never crash; 0.12 = ~8s e-fold)
	crashSpeed = 140,	-- u/s: impact speed over which an unmanned arrival is a crash, not a landing (soft descents run ~80; our own blast impulses cap ~150, so 240 was unreachable)
	crashDmgPerU = 12,	-- hp per u/s beyond crashSpeed (640 cruise -> ~6000 > full 1500 hp = destroyed)
	yawRate = 150,		-- deg/s max rate the yaw follows the pilot's mouse deltas
	pitchRate = 110,	-- deg/s max rate the pitch follows the pilot's look deltas
	pitchMax = 55,		-- deg hull pitch clamp (a hover aircraft, not a looping plane)
	velGain = 2.8,		-- velocity convergence per second
	antiGravity = 640,	-- hover acceleration (roughly matches source gravity)
	visRollMax = 14,
}

local ROTOR_SND = "vehicles/chopper_rotor2.wav"
local CANNON_WAVS = { "weapons/airboat/airboat_gun_energy1.wav", "weapons/airboat/airboat_gun_energy2.wav" }
local BOMB_LAUNCH = "weapons/mortar/mortar_fire1.wav"
local BOMBFALL = "weapons/mortar/mortar_shell_incomming1.wav" -- (engine's misspelled name)

-- Pilot rocket audio: verified sound SCRIPT names - "Weapon_RPG.Single" is
-- keyed in scripts/sounds/hl2_game_sounds_weapons.txt and "Missile.Ignite"
-- in scripts/sounds/hl2_game_sounds_items.txt, both shipped in
-- garrysmod_dir.vpk (verified on this install). Same launcher the APC runs.
local ROCKET_WAV = "Weapon_RPG.Single"
local ROCKET_IGNITE = "Missile.Ignite"

-- Rocket muzzle, LOCAL to the hull, WELL clear of the physics mesh: parsed
-- combine_helicopter.mdl hull extents end at x 409.5 (the mesh nose), and the
-- old src Vector(170,0,-8) sat ~240 units INSIDE the fuselage - the missile
-- detonated on the hull the instant it spawned (live report "rockets explode
-- right before being shot", same failure class as the clung mines). 470 puts
-- the muzzle ~60 units ahead of the mesh. FireCannon's src needs no such
-- clearance: FireBullets self-excludes the shooter, physical projectiles do
-- not.
local ROCKET_MUZZLE = Vector( 470, 0, -8 )
-- Launch gate: fired into the rear arc the missile would cross the fuselage
-- and detonate on it. A fixed nose tube only serves the forward half-space;
-- steeper launches are skipped and cost no cooldown.
local ROCKET_GATE = 0.4 -- dot( aim, hull nose ) floor (about 66 degrees off the nose)

if SERVER then

-- Seat switching key map (shared with PlayerButtonDown below)
local SEAT_KEYS = { [KEY_1] = 1, [KEY_2] = 2, [KEY_3] = 3, [KEY_4] = 4, [KEY_5] = 5 }

-- Shared camera uplink: the shooter's CLIENT renders the crosshair its own
-- orbit camera follows, so the server must learn the true aim from it.
-- Networked vars written CLIENTSIDE do not reach the server (the build 24
-- probe read 0.0 0.0 back), hence this net channel. THE RECEIVER IS OWNED
-- BY contention_veh_apc - net.Receive is last-wins and the heli loads
-- later, so a duplicate here would silently replace the APC's one (which
-- parks seat.con_aim for BOTH vehicles and publishes the gun-rig aim).
-- One receiver, one owner; this file only parks the AddNetworkString
-- behind the gate, and the flight chase below reads seat.con_aim.
if not CONTENTION_VEH_AIM_REGISTERED then
	CONTENTION_VEH_AIM_REGISTERED = true
	util.AddNetworkString( "contention_setvehaim" )
end

-- Weapons aim through the uploaded CLIENT camera angle. Fallback: the
-- replicated eye angle - the server's own view of the shooter is the
-- hull-composed pointer (build 23/24 probes), which is why guessing the
-- aim here cannot be trusted and the upload is the real channel.
local function crosshairDir( shooter )
	local seat = shooter:GetVehicle()
	if IsValid( seat ) and seat.con_aim then
		return seat.con_aim:Forward()
	end
	return shooter:GetAimVector()
end

local function isEnemyOf( victim, shooter, body )
	if not IsValid( victim ) then return false end
	if victim == body then return false end
	if victim == shooter then return false end
	-- own rider pods: never damage them (the hull is friendly to its seats)
	if victim.GetNWEntity then
		local seatOf = victim:GetNWEntity( "con_vehicle" )
		if IsValid( seatOf ) and seatOf == body then return false end
	end
	-- same team as the vehicle owner (neutral = owner 0 = hurt everyone)
	local ownerTeam = body:GetNWInt( "con_owner", 0 )
	if ownerTeam ~= 0 and victim:IsPlayer() and victim:Team() == ownerTeam then
		return false
	end
	return true
end

-- Trace filter that also excludes the hull's own (parented) seat pods, which
-- would otherwise shadow the floor probes.
local function podFilter( body )
	local filter = { body }
	for i = 1, #body.Pods do
		local pod = body.Pods[ i ]
		if IsValid( pod ) then filter[ #filter + 1 ] = pod end
	end
	return filter
end

function ENT:InternalPhysicsInit()
	local ok = self:PhysicsInit( SOLID_VPHYSICS )
	if not ok then
		-- sensible fallback hull sized for combine_helicopter.mdl
		self:PhysicsInitBox( Vector( -140, -70, -60 ), Vector( 140, 70, 70 ) )
	end
	self:SetSolid( SOLID_VPHYSICS )
	self:SetMoveType( MOVETYPE_VPHYSICS )
	self:SetUseType( SIMPLE_USE )

	local phys = self:GetPhysicsObject()
	if IsValid( phys ) then
		phys:SetMass( 2400 )
		phys:EnableDrag( false )
		-- Gravity starts off only because the first Think's spawn verdict
		-- has not run yet: grounded = engine physics ON (SetGrounded),
		-- flight = authored kinematics with gravity OFF. One tick at most.
		phys:EnableGravity( false )
		phys:Wake()
	end
end

function ENT:Initialize()
	self:SetModel( self.Model )
	self:InternalPhysicsInit()

	self.Pods = {}
	self.seats = self.Pods -- legacy alias: sv_vehicles' mount router reads .seats
	self.aimYaw = self:GetAngles().yaw
	self.aimPitch = 0
	self.visRoll = 0
	self.engineSound = nil
	self.engineOn = false
	self.nextShot = 0
	self.nextBomb = 0
	self.nextRocket = 0
	self.cannonSwap = false
	self.conGrounded = nil -- set at the first Think: grounded spawn verdict

	-- Seats land next tick (spawn physics must settle once first).
	timer.Simple( 0.1, function()
		if not IsValid( self ) then return end
		self:CreateSeats()
		-- Rotor animation: combine_helicopter.mdl carries the looping "idle"
		-- sequence; ResetSequence does not accept a name right after SetModel,
		-- hence this delayed tick.
		local seq = self:LookupSequence( "idle" )
		if seq ~= -1 then
			self:ResetSequence( "idle" )
			self:SetPlaybackRate( 1 )
		end
	end )
end

-- Spec: helper that spawns ONE seat pod. All editing is done by the tables
-- above; this function is generic on purpose (drop-in copy for other hulls).
function ENT:CreateSeat( offsetPos, offsetAng, index, role )
	local pod = ents.Create( "prop_vehicle_prisoner_pod" )
	if not IsValid( pod ) then return nil end

	pod:SetKeyValue( "vehiclescript", "scripts/vehicles/prisoner_pod.txt" )
	pod:SetKeyValue( "limitview", "0" )
	-- Freelook: the rider's own mouse owns the eye angles, and the hull's
	-- server-side yaw follow needs live eye angles to read aim from.
	-- Build 21 briefly removed this keyvalue: the pod's engine vehicle view
	-- then ran the show and the pilot's camera came up ~180 degrees off.
	pod:SetModel( "models/vehicles/prisoner_pod_inner.mdl" )
	pod:SetPos( self:LocalToWorld( offsetPos ) )
	pod:SetAngles( self:LocalToWorldAngles( offsetAng ) )
	pod:Spawn()
	pod:Fire( "Unlock", "", 0 ) -- Lua-spawned vehicles can come up locked
	pod:SetParent( self )
	pod:SetNoDraw( true ) -- the hull's own interior is the visual seat
	pod:SetCollisionGroup( COLLISION_GROUP_IN_VEHICLE )
	-- camera + seat-switch routing lands here; con_vehicle stays for the
	-- gamemode's vehicle-health/HUD wiring
	pod:SetNWEntity( "CombineVehicleParent", self )
	pod:SetNWEntity( "con_vehicle", self )
	pod:SetNWString( "con_role", role )
	pod:SetNWFloat( "con_seatnum", index )
	self:DeleteOnRemove( pod )

	self.Pods[ index ] = pod
	self.seats = self.Pods
	return pod
end

local SEAT_ROLES = { "pilot", "gunner" }

function ENT:CreateSeats()
	self.Pods = {}
	for i, spot in ipairs( self.SeatOffsets ) do
		self:CreateSeat( spot.pos, spot.ang, i, SEAT_ROLES[ i ] or "passenger" )
	end
end

-- Seat lookup by role (legacy name used by the gamemode's mount router).
function ENT:GetSeat( role )
	for _, pod in ipairs( self.Pods ) do
		if IsValid( pod ) and pod:GetNWString( "con_role" ) == role then return pod end
	end
	return nil
end

-- First free pod in definition order (again exposed for the mount router).
function ENT:GetFreeSeat()
	for _, pod in ipairs( self.Pods ) do
		if IsValid( pod ) and not IsValid( pod:GetDriver() ) then return pod end
	end
	return nil
end

function ENT:GetOccupant( index )
	local pod = self.Pods[ index ]
	if IsValid( pod ) then return pod:GetDriver() end
	return nil
end

-- E on the hull: first free seat in order (pilot, then gunner).
function ENT:Use( activator, caller )
	if not IsValid( activator ) or not activator:IsPlayer() then return end
	if not activator:Alive() or activator:InVehicle() then return end
	if not self.Pods or next( self.Pods ) == nil then
		activator:ChatPrint( "Seats still building - try again in a second." )
		return
	end
	local pod = self:GetFreeSeat()
	if pod then
		activator:EnterVehicle( pod )
		return
	end
	activator:ChatPrint( "Vehicle full - every seat is taken." )
end

-- Rider kill (quirk #11): everyone seated in THIS hull's pods is killed
-- when the hull dies - 10000 blast, the exact call CON.Vehicles.Explode
-- uses on the same paths. The pods already carry the con_vehicle
-- backlink (CreateSeat), so sv_vehicles' kill loop ought to catch them;
-- the reported case is riders SURVIVING a destroyed heli and its funnel
-- has three teardown paths, two of which this net covers without
-- touching read-only sv_vehicles:
--   * Think gate: hp reaches 0 through any path that never calls
--     Explode (the NW float is mirrored without the funnel) - idempotent
--     via the alive check, runs every frame while the hull still exists
--   * OnRemove gate: the hull is removed OUT-OF-BAND while still live
--     in the registry (engine-side destruction - the case the gamemode's
--     death watch only logs). Round cleanup is excluded by construction:
--     CON.Vehicles.Cleanup clears the registry entry BEFORE Remove(),
--     so a live entry here is always an unplanned removal
local function KillPodRiders( ent )
	for _, pod in ipairs( ent.Pods or {} ) do
		local occ = IsValid( pod ) and pod:GetDriver() or nil
		if IsValid( occ ) and occ:Alive() then
			CON.Damage( occ, 10000, ent, ent, DMG_BLAST )
		end
	end
end

-- GROUNDED <-> FLIGHT hand-over (quirk 9, real-life shaped). Grounded = a
-- physical resting hull: gravity ON, NOTHING authored - the engine owns
-- rest, overlap resolution (the build 84 spawn-clip trap died here) and
-- its own sleep; outside forces move it like any body. Flight = the
-- authored kinematic craft, gravity off. Entering grounded zeroes the
-- arrival velocity so the engine receives a hull to REST, not a projectile
-- to bounce; leaving it re-seats the authored chase onto the REAL pose
-- because the engine may have rotated the hull while it was physical
-- (uneven deck, slopes, knocks).
function ENT:SetGrounded( grounded )
	if self.conGrounded == grounded then return end
	self.conGrounded = grounded
	local phys = self:GetPhysicsObject()
	if not IsValid( phys ) then return end
	phys:EnableGravity( grounded )
	if grounded then
		phys:SetVelocity( Vector( 0, 0, 0 ) )
		print( "[Contention] Heli grounded - on the gear, engine physics owns it (quirk 9)." )
	else
		-- re-seat the chase on the REAL pose, yaw AND pitch: the engine
		-- may have rested the hull tilted (dead-wreck attitude, uneven
		-- ground) - sailing aimPitch at 0 would snap the nose level on
		-- its first airborne tick; the chase instead starts from where
		-- the hull physically sits and flies out of it
		self.aimYaw = self:GetAngles().yaw
		self.aimPitch = math.Clamp( math.NormalizeAngle( self:GetAngles().pitch ), -FLIGHT.pitchMax, FLIGHT.pitchMax )
		print( "[Contention] Heli airborne - authored flight, gravity off (quirk 9)." )
	end
	phys:Wake()
end

-- CRASH arrival (quirk 9, "crash land to its destruction"): impact damage
-- scales with arrival speed THROUGH the regular vehicle funnel - TakeDamage
-- -> contention_vehiclehealth -> ApplyDamage -> Explode at zero hp - then
-- hands over to the grounded state with a third of the arrival momentum so
-- the engine skids the wreck out under real contact friction instead of
-- freezing it. Callers own the threshold; this is damage + hand-over only,
-- one shot per impact (grounding transitions happen once).
-- Returns true when the hull survived the funnel; false when Explode took
-- it the same call.
function ENT:CrashArrive( speed, vel )
	local dmg = ( speed - FLIGHT.crashSpeed ) * FLIGHT.crashDmgPerU
	print( string.format( "[Contention] Heli crash-landing: impact %.0f u/s, %.0f crash damage.",
		speed, dmg ) )
	self:TakeDamage( dmg, self, self )
	-- the funnel may have Exploded + removed the hull on the spot
	-- (crash damage reached zero hp): nothing left to hand over
	if not IsValid( self ) then return false end
	self:SetGrounded( true )
	-- the wreck slides on what the ground lets it keep (30% of the
	-- arrival momentum), gravity owns the rest of the settle
	local slide = self:GetPhysicsObject()
	if IsValid( slide ) then
		slide:SetVelocity( Vector( vel.x, vel.y, 0 ) * 0.3 )
	end
	return true
end

-- Per-frame logic: MOVEMENT first (Think-authored kinematics - the pattern
-- this hull shipped with; build 18's motion-controller detour left it deaf
-- to input because returned motion data only applies with a SIM flag above
-- SIM_NOTHING, and manual velocity/angle sets inside PhysicsSimulate never
-- commanded the hull), then engine audio and the weapons: the PILOT fires
-- rockets (IN_ATTACK; a solo pilot also keeps the mines on IN_ATTACK2), the
-- gunner keeps the cannon (IN_ATTACK) and the mines (IN_ATTACK2).
function ENT:Think()
	-- spec: AutomaticFrameAdvance enabled on the entity so the rotor "idle"
	-- sequence and pose parameters keep advancing on their own
	self.AutomaticFrameAdvance = true

	self:NextThink( CurTime() )
	local dt = FrameTime()
	if dt <= 0 then return true end

	-- death gate (quirk #11): a hull at/past zero health kills its
	-- riders FIRST - the normal funnel already does this inside Explode,
	-- this only covers the paths that never reach it
	if self:GetNWFloat( "con_vhp", 1 ) <= 0 then
		KillPodRiders( self )
	end

	-- burn band (quirk #6): lights below 25% health, extinguishes when
	-- welded back above it. The flames bleed damage through the vehicle
	-- health hook, so a burning hull keeps losing hp until it dies or is
	-- repaired - no new damage model, no engine fire this hull authored
	CON.VehicleBurn( self, self:GetNWFloat( "con_vhp", -1 ), self:GetNWFloat( "con_vhpmax", 1500 ) )

	local pilot = self:GetOccupant( 1 )
	local gunner = self:GetOccupant( 2 )
	local phys = self:GetPhysicsObject()

	-- GROUNDED / FLIGHT (quirk 9, real-life shaped after the build 84
	-- report "it spawns in the level geometry"): a grounded heli is simply
	-- a physics object under gravity - no Lua authoring at any level; the
	-- engine rests the skids and sleeps it, and outside forces move it
	-- like any physical body. An airborne heli stays the authored
	-- kinematic craft: the piloted flight chase, or the UNPOWERED
	-- pilotless glide/fall (attitude and speed kept; hot arrivals crash).
	-- Arrivals split by speed at the gear band: gentle grounds, hot
	-- crash-lands through the vehicle funnel (ENT:CrashArrive)
	if IsValid( phys ) then
		-- landing-gear calibration (lazied, one print): the gear plane's
		-- depth below the physics origin - fixed bands could never match
		-- a rested hull, and the probe must reach past the landing plane
		-- at any spawn height
		if not self.conFloorBand then
			local gearDepth = math.max( -self:OBBMins().z, 1 )
			self.conGearDepth = gearDepth
			self.conFloorBand = gearDepth + 4
			self.conProbeDepth = gearDepth + 120
			print( string.format( "[Contention] Heli landing calibration: gear depth %.0f, ground band %.0f, probe %.0f.",
				gearDepth, self.conFloorBand, self.conProbeDepth ) )
		end

		local pos = self:GetPos()
		local floor = util.TraceLine( {
			start = pos,
			endpos = pos - Vector( 0, 0, self.conProbeDepth ),
			filter = podFilter( self ),
			mask = MASK_SOLID_BRUSHONLY,
		} )
		local nearFloor = floor.Hit and ( pos.z - floor.HitPos.z ) <= self.conFloorBand

		-- lazy spawn verdict (quirk 9) + SPAWN-SURFACE SNAP (build 88,
		-- live "still spawns in below the map geometry"). The engine owns
		-- a grounded hull, but a hull spawned INTO deck brush wedges -
		-- static contact does not reliably lift a 2400-massed body out,
		-- so right before hand-over the hull is PLACED on the rest plane
		-- measured off the same floor trace (origin = surface + gear
		-- depth): the engine receives a hull KISSING the ground, not a
		-- sunk one. The trace starting INSIDE solid reports the start
		-- point as its hit - in that degenerate case the snap lifts the
		-- hull a full gear depth, which clears any shallow deck overlap
		-- the right way up; a calm marker just needs no correction and
		-- stays exactly where it was
		if self.conGrounded == nil then
			if nearFloor then
				local restZ = floor.HitPos.z + self.conGearDepth
				if pos.z < restZ - 2 then
					self:SetPos( Vector( pos.x, pos.y, restZ ) )
				end
			end
			self:SetGrounded( nearFloor )
		end

		-- grounded upkeep: climb-under-power (IN_JUMP) is the only
		-- authored escape; being carried off the ground (blast fling,
		-- slope slide) returns us to the airborne flow
		if self.conGrounded then
			if not nearFloor then
				self:SetGrounded( false )
			elseif IsValid( pilot ) and pilot:KeyDown( IN_JUMP ) then
				self:SetGrounded( false )
			end
		end

		if not self.conGrounded then
			local vel = phys:GetVelocity()
			local targetVel

			if IsValid( pilot ) then
				-- WASD drives, jump/duck climbs. Hull yaw AND pitch chase the
				-- pilot's UPLOADED camera heading (seat.con_aim over the
				-- "contention_setvehaim" net channel): rate-capped slew, the
				-- nose parks where the camera looks, flick-and-release
				-- completes. The setpoint MUST be the uploaded camera angle,
				-- NOT the replicated eye: the build 24 probe proved the server
				-- eye is the hull-composed pointer (eye delta == hull delta to
				-- 0.1 deg with the mouse provably static, aim-in-hull pinned)
				-- - chasing it manufactures a moving setpoint that feeds the
				-- hull's own rotation back into itself, exactly the build 24
				-- regression ("spins again and yawns towards the ground").
				-- With nothing uploaded yet (freshly mounted seat) the hull
				-- HOLDS its heading: the composed eye is never a fallback,
				-- that shape spun in the build 20 era.
				local seat = pilot:GetVehicle()
				local cam = IsValid( seat ) and seat.con_aim or nil
				if cam then
					self.aimYaw = math.ApproachAngle( self.aimYaw, cam.yaw, FLIGHT.yawRate * dt )
					self.aimPitch = math.Clamp( math.Approach( self.aimPitch, math.Clamp( cam.pitch, -FLIGHT.pitchMax, FLIGHT.pitchMax ), FLIGHT.pitchRate * dt ), -FLIGHT.pitchMax, FLIGHT.pitchMax )
				end

				local fwdIn = ( pilot:KeyDown( IN_FORWARD ) and 1 or 0 ) + ( pilot:KeyDown( IN_BACK ) and -0.52 or 0 )
				local strafeIn = ( pilot:KeyDown( IN_MOVERIGHT ) and 0.55 or 0 ) + ( pilot:KeyDown( IN_MOVELEFT ) and -0.55 or 0 )
				local liftIn = ( pilot:KeyDown( IN_JUMP ) and 1 or 0 ) + ( pilot:KeyDown( IN_DUCK ) and -1 or 0 )

				local dir = Angle( 0, self.aimYaw, 0 )
				targetVel = dir:Forward() * fwdIn * FLIGHT.maxSpeed
				targetVel = targetVel + dir:Right() * strafeIn * FLIGHT.strafe
				targetVel.z = liftIn * FLIGHT.climb

				-- piloted gear contact (build 88, live "nose-dive bails do
				-- nothing"): the old clause grounded at ANY arrival speed,
				-- so a fast dive into the deck band-contacted while the
				-- pilot was still aboard - the hull solidified at 640 and
				-- a bail afterwards found a parked hull (no crash, no
				-- destruction, nothing). Fates now split like the
				-- pilotless branch: a HOT arrival (over FLIGHT.crashSpeed)
				-- that the pilot is NOT actively descending on (IN_DUCK =
				-- controlled descent, still authority) is a crash THROUGH
				-- THE FUNNEL with the pilot aboard - flying a dive into
				-- the deck IS a crash; IN_JUMP climbs away before contact.
				-- A gentle touch (or a duck descent) grounds as before
				if nearFloor and not pilot:KeyDown( IN_JUMP ) then
					local speed = vel:Length()
					if speed > FLIGHT.crashSpeed and not pilot:KeyDown( IN_DUCK ) then
						self:CrashArrive( speed, vel )
						if not IsValid( self ) then return end
					else
						self:SetGrounded( true )
					end
				end
			else
				-- pilotless = UNPOWERED, not "pre-levelled": with the pilot
				-- gone the hull keeps the ATTITUDE and the SPEED it was
				-- abandoned in (build 86 reversal of 83's self-righting,
				-- live rule "unmanned heli should NOT suddenly become fully
				-- horizontal unless the pilot bailed out while the heli was
				-- set horizontal BY the pilot" - a level bail stays level
				-- trivially). No braking either: the throttle is gone, so
				-- what is left is a gliding fall - horizontal momentum
				-- decays on the gentle air-drag rate, the vertical sinks
				-- at the same gentle descent cap (fresh Vector: never
				-- write components onto the shared vector_origin global)
				local glide = math.max( 0, 1 - dt * FLIGHT.glideDrag )
				targetVel = Vector( vel.x * glide, vel.y * glide, 0 )
				if not nearFloor then
					targetVel.z = FLIGHT.descendCap
					-- a dead hull dives WITH its nose: positive pitch feeds
					-- descent in proportion (build 87, live "nose-dive bails
					-- do nothing"). The fall previously never married the
					-- attitude it kept - a 55-degree nose-down hull still
					-- sank at the gentle -80 while LOOKING like a plow. A
					-- diving wreck now plummets and arrives still fast
					if self.aimPitch > 2 then
						local diveRate = math.sqrt( vel.x * vel.x + vel.y * vel.y )
							* math.sin( math.rad( math.min( self.aimPitch, FLIGHT.pitchMax ) ) )
						targetVel.z = targetVel.z - diveRate
					end
				end

				-- arrival - two fates at the gear plane. GENTLE (at or
				-- under FLIGHT.crashSpeed): hand over at ANY attitude -
				-- the engine's contact settles whatever tilt remains,
				-- like a real rough landing (the old level gate read as
				-- the hull "snapping horizontal" on the way in, the same
				-- live complaint). HOT: a crash-landing - impact damage
				-- scales with speed THROUGH THE REGULAR FUNNEL
				-- (TakeDamage -> contention_vehiclehealth -> ApplyDamage
				-- -> Explode at zero hp), so a hull arriving at cruise
				-- speed destroys itself on the crash, just like a real
				-- one. One shot per impact, not per tick: this runs only
				-- on the grounding transition
				if nearFloor then
					local speed = vel:Length()
					if speed > FLIGHT.crashSpeed then
						self:CrashArrive( speed, vel )
						if not IsValid( self ) then return end
					else
						self:SetGrounded( true )
					end
				end
			end

			-- authored motion runs only while we are STILL airborne this
			-- tick (the arrival branches above can ground the hull)
			if not self.conGrounded then
				local velNew = LerpVector( math.min( dt * FLIGHT.velGain, 1 ), vel, targetVel )
				if IsValid( pilot )
					and math.abs( targetVel.z ) < 20
					and math.abs( vel.z ) < FLIGHT.antiGravity * dt * 8 then
					-- hover hold: gravity is disabled on the phys object,
					-- this only cancels residual sink while an AIRBORNE
					-- hull holds a hover - a grounded hull rests under
					-- real engine physics instead
					velNew.z = math.Clamp( velNew.z, -FLIGHT.antiGravity * dt * 6, FLIGHT.antiGravity * dt * 6 )
				end
				phys:SetVelocity( velNew )

				-- roll is purely cosmetic; the chase above drives BOTH
				-- the yaw and the actual hull pitch
				self.visRoll = math.Approach( self.visRoll, 0, dt * 26 )
				phys:SetAngles( Angle( self.aimPitch, self.aimYaw, self.visRoll ) )
				phys:Wake()
			end
		end
	end

	-- Engine/rotor loop: starts when Pods[1] is occupied, stops when empty.
	if not self.engineSound then
		self.engineSound = CreateSound( self, ROTOR_SND )
	end
	if IsValid( pilot ) and not self.engineOn then
		self.engineSound:Play()
		self.engineOn = true
	elseif not IsValid( pilot ) and self.engineOn then
		self.engineSound:Stop()
		self.engineOn = false
	end

	-- Weapons: the pilot fires rockets on IN_ATTACK (his own weapon pod -
	-- live request: swap the pilot's gun for rockets). The airboat cannon
	-- and the belly mines belong to the gunner seat; a solo pilot still
	-- inherits the mines on IN_ATTACK2.
	local now = CurTime()

	if IsValid( pilot ) and pilot:KeyDown( IN_ATTACK ) and now >= self.nextRocket then
		-- FireRocket consumes the cooldown itself ONLY on a real launch, so
		-- a rear-arc-gated attempt stays free to retry.
		self:FireRocket( pilot )
	end

	if IsValid( gunner ) then
		if gunner:KeyDown( IN_ATTACK ) and now >= self.nextShot then
			self.nextShot = now + 0.11
			self:FireCannon( gunner )
		end
		if gunner:KeyDown( IN_ATTACK2 ) and now >= self.nextBomb then
			self.nextBomb = now + 2.5
			self:DropBomb( gunner )
		end
	elseif IsValid( pilot ) then
		if pilot:KeyDown( IN_ATTACK2 ) and now >= self.nextBomb then
			self.nextBomb = now + 2.5
			self:DropBomb( pilot )
		end
	end

	return true
end

function ENT:FireCannon( shooter )
	local dir = crosshairDir( shooter )
	if dir:Length() < 0.05 then return end
	local src = self:LocalToWorld( Vector( 130, 0, -8 ) )
	self.cannonSwap = not self.cannonSwap
	-- raw file playback (no sound-script dependency on this install)
	self:EmitSound( CANNON_WAVS[ self.cannonSwap and 2 or 1 ], 100, math.random( 96, 112 ) )

	self:FireBullets( {
		Attacker = shooter,
		Inflictor = self,
		Src = src,
		Dir = dir,
		Spread = Vector( 0.02, 0.02, 0 ),
		Num = 2,
		Damage = 9,
		Force = 45,
		Distance = 7000,
		TracerName = "AR2Tracer",
		Callback = function( _, tr )
			if not isEnemyOf( tr.Entity, shooter, self ) then return { damage = false } end
		end,
	} )
end

function ENT:FireRocket( shooter )
	local dir = crosshairDir( shooter )
	dir:Normalize()
	-- Gate FIRST, before any side effects: rear-arc attempts cost no
	-- cooldown (the ROCKET_GATE note holds the geometry).
	if dir:Dot( self:GetForward() ) < ROCKET_GATE then return end

	local src = self:LocalToWorld( ROCKET_MUZZLE )

	-- Dumb-fire HL2 rocket: spawn, aim, launch (same launcher the APC
	-- runs; muzzle clearance per the ROCKET_MUZZLE note).
	local rocket = ents.Create( "rpg_missile" )
	if not IsValid( rocket ) then
		print( "[Contention] Hunter-chopper: rpg_missile unavailable, shot skipped." )
		return
	end
	self.nextRocket = CurTime() + 2.5
	rocket:SetPos( src )
	rocket:SetAngles( dir:Angle() )
	rocket:SetOwner( shooter ) -- credit + lets relations check the shooter
	rocket:Spawn()
	rocket:SetVelocity( dir * 3600 )
	rocket:EmitSound( ROCKET_IGNITE, 90, math.random( 98, 106 ) )
	self:EmitSound( ROCKET_WAV, 100, math.random( 92, 100 ) )
end

function ENT:DropBomb( shooter )
	-- Spawn under the deck, not AT it: the old src (z -58) sat at the hull's
	-- bottom plane (hull extends to z -60), so the mine was born touching
	-- the collision mesh, clung to the hull and its contact damage bit the
	-- heli (live report "sometimes the mine could get stuck in the heli and
	-- damage it"). ~50 units of clearance makes the first physics step carry
	-- it away clean.
	local src = self:LocalToWorld( Vector( 0, 0, -110 ) )
	local bomb = ents.Create( "grenade_helicopter" )
	if not IsValid( bomb ) then
		-- engine class unavailable on some builds: fall back to a bare
		-- explosion audio cue so the keypress at least reads correctly
		self:EmitSound( BOMB_LAUNCH, 90, math.random( 80, 100 ) )
		print( "[Contention] Hunter-chopper: grenade_helicopter unavailable, bomb skipped." )
		return
	end
	bomb:SetPos( src )
	bomb:SetAngles( Angle( 0, self:GetAngles().y, 0 ) )
	bomb:SetOwner( shooter )
	bomb:Spawn()
	local phys = self:GetPhysicsObject()
	-- FULL velocity inheritance (was a 0.35x damp): a dampened mine lags
	-- behind the hull's motion and the hull slides over the spawn point.
	-- With full inherit the mine keeps the hull's velocity exactly, so it
	-- simply falls away - the clean launch-channel drop of a real aircraft.
	local inherit = IsValid( phys ) and phys:GetVelocity() or vector_origin
	bomb:SetVelocity( inherit + Vector( 0, 0, -170 ) )
	bomb:EmitSound( BOMBFALL, 80, math.random( 90, 110 ) )
	self:EmitSound( BOMB_LAUNCH, 95, math.random( 85, 100 ) )
end

-- Seat switching: number keys 1-5 while seated swap to an EMPTY seat without
-- leaving the vehicle (exit + re-enter in the same tick; the orbit camera is
-- anchored to the hull, so the swap is visually seamless).
hook.Add( "PlayerButtonDown", "contention_heli_seatkeys", function( ply, button )
	local idx = SEAT_KEYS[ button ]
	if not idx then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return end

	local target = body.Pods and body.Pods[ idx ] or nil
	if not IsValid( target ) or target == seat then return end
	if IsValid( target:GetDriver() ) then
		ply:ChatPrint( "Seat " .. idx .. " is taken." )
		return
	end
	ply:ExitVehicle()
	ply:EnterVehicle( target )
end )

-- Exit repositioning: drop exiting players OUTSIDE the hull so they never
-- rematerialize inside the physics mesh. Delayed one tick; skips when the
-- player re-seated within the same frame (seat switching above).
hook.Add( "PlayerLeaveVehicle", "contention_heli_exit", function( ply, vehicle )
	if not IsValid( vehicle ) then return end
	local body = vehicle.GetNWEntity and vehicle:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return end

	local seatIdx = math.floor( vehicle:GetNWFloat( "con_seatnum", 1 ) )
	local exitSpot = body.ExitOffsets and body.ExitOffsets[ seatIdx ] or body.ExitOffsets[ 1 ]
	if not exitSpot then return end

	local seatPos = vehicle:GetPos()
	local desired = body:LocalToWorld( exitSpot.pos )
	-- trace so walls and other hull geometry never block the exit
	local tr = util.TraceLine( { start = seatPos, endpos = desired, filter = { body, vehicle }, mask = MASK_SOLID } )
	local pos = tr.Hit and ( tr.HitPos - tr.Normal * 18 ) or desired

	timer.Simple( 0, function()
		if not IsValid( ply ) or ply:InVehicle() then return end
		ply:SetPos( pos )
		-- bailout inheritance (live build 86 report "cruise bail low just
		-- kills the pilot - the heli hits them"): a hull still MOVING at
		-- bail-time does not wait for its rider - the ejector inherits
		-- most of the airspeed plus a small up-kick, so the gliding hull
		-- no longer plows them down at the exit spot. Calm hulls leave
		-- the exit as-is
		if IsValid( body ) then
			local vphys = body:GetPhysicsObject()
			local hullVel = IsValid( vphys ) and vphys:GetVelocity() or vector_origin
			if hullVel:Length() > 100 then
				ply:SetVelocity( hullVel * 0.7 + Vector( 0, 0, 120 ) )
			end
		end
	end )
end )

-- Blast response (build 88, live "blast a parked hull hard - stays in
-- place"): engine explosion impulses are mass-scaled against ~100kg
-- props, so on a 2400 kg hull they read as pokes (the hull genuinely
-- did not move). DMG_BLAST hits on THIS hull get a real toss: the
-- impact force's direction turns into a blast-kick impulse applied AT
-- the damage position (torque included - real detonations tip as well
-- as shove). Kick scales with the damage dealt (u/s of toss per point,
-- capped), so a hard hit regularly sends the hull off its band and the
-- mapped-arrival rules decide the landing: a violent knock can end in
-- a crash-landing by the same book.
local HELI_BLAST_KICK_VPS = 1.5	-- u/s of toss per point of blast damage
hook.Add( "EntityTakeDamage", "contention_heli_blasttoss", function( target, dmginfo )
	if not IsValid( target ) or target:GetClass() ~= "contention_veh_heli" then return end
	if not dmginfo:IsDamageType( DMG_BLAST ) then return end
	local phys = target:GetPhysicsObject()
	if not IsValid( phys ) then return end
	local dmg = dmginfo:GetDamage()
	if dmg <= 0 then return end
	local dir = dmginfo:GetDamageForce()
	if dir:LengthSqr() <= 0 then dir = Vector( 0, 0, 1 ) else dir:Normalize() end
	local dv = math.min( HELI_BLAST_KICK_VPS * dmg, 200 )
	phys:ApplyForceOffset( dir * ( phys:GetMass() * dv ), dmginfo:GetDamagePosition() )
end )

function ENT:OnRemove()
	-- out-of-band removal backstop (quirk #11): the system's own teardowns
	-- (Explode, round Cleanup) clear the registry entry BEFORE Remove(),
	-- so a live entry here means engine-side destruction - the case the
	-- death watch only logs aloud. Riders die with the hull instead of
	-- being ejected at the blast site; idempotent with the Explode kill
	-- (they are already dead by then).
	if CON.Vehicles.IsLive( self ) then
		KillPodRiders( self )
	end
	if self.engineSound then
		self.engineSound:Stop()
		self.engineSound = nil
	end
end

end -- SERVER

if CLIENT then

-- Explicit draw: the engine's default draw lives in the base class, and our
-- classes cannot rely on a base at registration time (see the header note)
-- - without this override the hull does not render at all.
function ENT:Draw()
	self:DrawModel()
end

-- Third-person orbit for EVERY occupant (pilot and gunner): the camera sits
-- behind the player's mouse-aim angles, anchored to the hull center, with an
-- anti-clip trace; mouse look spins the seat's eye angles and this view
-- follows.
local camSmooth = {}

hook.Add( "CalcView", "contention_heli_3rdperson", function( ply, pos, ang, fov )
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return end

	local aim = ply:EyeAngles()
	aim = Angle( math.Clamp( aim.p, -58, 62 ), aim.y, 0 )
	local id = body:EntIndex()
	local sm = camSmooth[ id ] or aim
	sm = LerpAngle( math.min( FrameTime() * 8, 1 ), sm, aim )
	sm.r = 0
	camSmooth[ id ] = sm

	-- Upload the angle this seat's client actually renders: the SERVER's
	-- weapons/flight aim with it (crosshairDir / the flight chase). This
	-- travels over net because vars written clientside don't reach the
	-- server. Sends only when the smoothed view changed - an idle mouse
	-- sends nothing.
	if not seat.conAimSent
		or math.abs( sm.p - seat.conAimSent.p ) > 0.3
		or math.abs( math.NormalizeAngle( sm.y - seat.conAimSent.y ) ) > 0.3 then
		seat.conAimSent = Angle( sm.p, sm.y, sm.r )
		net.Start( "contention_setvehaim" )
		net.WriteAngle( sm )
		net.SendToServer()
	end

	local pivot = body:WorldSpaceCenter()
	local dist = body.CamDistance or 280
	local desired = pivot - sm:Forward() * dist + Vector( 0, 0, body.CamHeight or 46 )

	local tr = util.TraceLine( { start = pivot, endpos = desired, filter = { body, seat }, mask = MASK_SOLID_BRUSHONLY } )
	if tr.Hit then
		desired = tr.HitPos - sm:Forward() * 12
	end

	return { origin = desired, angles = sm, fov = fov }
end )

-- camera cache cleanup when a hull is removed
hook.Add( "EntityRemoved", "contention_heli_camclean", function( ent )
	camSmooth[ ent:EntIndex() ] = nil
end )

end -- CLIENT
