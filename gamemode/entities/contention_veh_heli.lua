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
--   * quirk 9: an UN-PILOTED hull parks - once settled on the floor it
--     Sleeps and the Think authors NOTHING (SetVelocity + SetAngles +
--     Wake every frame is the old never-settling dance, the live "heli is
--     bouncy after spawning/leaving it" report). Boarding, or any outside
--     physics source (explosion, prop, bump) waking the hull, resumes
--     authoring; the hull re-parks once it slows back down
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
	descendCap = -80,	-- empty hull settle speed (u/s), gentle touchdown
	parkSpeed = 140,	-- u/s; a level hull with the floor at hand may pin itself up to this speed (a slower "park on arrival" is waiting for it)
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
		-- Gravity stays OFF: ENT:Think authors motion directly (SetVelocity/
		-- SetAngles kinematics), while the empty hull settles via its own
		-- gentle descent target (FLIGHT.descendCap).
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
	self.conParked = false -- quirk 9: pilotless settled hulls sleep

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

	-- Parked state (quirk #9): pilotless + floor at hand + velocity
	-- converged = the hull SLEEPS and the Think stops commanding the
	-- physics. SetVelocity/SetAngles/Wake every frame on an awake object
	-- is the old never-settling dance (the live "bouncy after spawning /
	-- leaving it" report): the hull cannot idle and geometry contact
	-- reads as jitter. Parked rules:
	--   * a pilot boarding resumes authoring
	--   * an outside physics source (explosion, prop, bump) wakes the
	--     hull naturally; the next Think sees parked-but-awake, re-runs
	--     the brake convergence, and re-parks once it slows down again
	if IsValid( phys ) then
		local pilotValid = IsValid( pilot )

		if self.conParked then
			if pilotValid or not phys:IsAsleep() then
				-- boarded, or woken by something outside this Think -
				-- leave parked mode and resume authoring below
				self.conParked = false
			end
		end

		if not self.conParked then
			local targetVel
			local nearFloor = false

			if not pilotValid then
				-- empty hull: brake, ease down, then rest once the floor is close
				-- (fresh Vector: never write components onto the shared
				-- vector_origin global)
				targetVel = Vector( 0, 0, 0 )
				-- self-righting (build 82 live report "nose dives stay
				-- nosedived"): nobody owns the nose now, so the hull levels
				-- its OWN pitch at the rate the piloted chase uses - a
				-- pilotless hull lands flat instead of freezing at whatever
				-- attitude it was abandoned in. Yaw is just heading: it
				-- keeps whatever direction it was flying when left, and
				-- visRoll already decays for both branches below
				self.aimPitch = math.Approach( self.aimPitch, 0, FLIGHT.pitchRate * dt )
				local pos = self:GetPos()
				-- landing calibration (quirk 9, build 81 live report "no
				-- change - spawned and exited helis still bounce"): the hull
				-- rests on its LANDING GEAR, not its origin - the helicopter
				-- mesh's origin rides far above the gear plane, so the old
				-- fixed 66u band was unreachable for a rested hull. The empty
				-- branch then commanded its -80 descend into the ground
				-- contact FOREVER (drag is off), waking itself every tick:
				-- the bounce. Measure the gear depth once off the collision
				-- mesh (lazy - OBB data is live by first Think), park just a
				-- hair under the gear plane, and probe well past it
				if not self.conFloorBand then
					local gearDepth = math.max( -self:OBBMins().z, 1 )
					self.conFloorBand = gearDepth + 4
					self.conProbeDepth = gearDepth + 120
					print( string.format( "[Contention] Heli landing calibration: gear depth %.0f, park band %.0f, probe %.0f.",
						gearDepth, self.conFloorBand, self.conProbeDepth ) )
				end
				local floor = util.TraceLine( {
					start = pos,
					endpos = pos - Vector( 0, 0, self.conProbeDepth ),
					filter = podFilter( self ),
					mask = MASK_SOLID_BRUSHONLY,
				} )
				nearFloor = floor.Hit and ( pos.z - floor.HitPos.z ) <= self.conFloorBand
				if not nearFloor then
					targetVel.z = FLIGHT.descendCap
				end
			else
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
			end

			local vel = phys:GetVelocity()
			local velNew = LerpVector( math.min( dt * FLIGHT.velGain, 1 ), vel, targetVel )
			if pilotValid
				and math.abs( targetVel.z ) < 20
				and math.abs( vel.z ) < FLIGHT.antiGravity * dt * 8 then
				-- hover hold: gravity is disabled on the phys object, this only
				-- cancels residual sink so a parked hull stops creeping down
				velNew.z = math.Clamp( velNew.z, -FLIGHT.antiGravity * dt * 6, FLIGHT.antiGravity * dt * 6 )
			end
			phys:SetVelocity( velNew )

			-- roll is purely cosmetic; the chase above drives BOTH the yaw
			-- and the actual hull pitch
			self.visRoll = math.Approach( self.visRoll, 0, dt * 26 )
			phys:SetAngles( Angle( self.aimPitch, self.aimYaw, self.visRoll ) )

			if not pilotValid then
				-- settle gate (quirk #9): the hull may pin itself NOW when
				-- the floor is at hand, the pose it will freeze is level,
				-- and its motion is gentle enough for a clean stop
				-- (FLIGHT.parkSpeed) - a pure level descent arrives at
				-- about -80, so a landing parks ON the band's arrival
				-- instead of an extra asymptotic braking wait (the old
				-- 10 u/s threshold could never fire mid-descent: the
				-- authored fall carries -80 by construction). Arrivals
				-- hotter than parkSpeed keep the normal brake flow first.
				-- High air is never a park: with no floor at hand the
				-- hull keeps descending under its own flow until the
				-- band - no mid-air floating statues
				local level = math.abs( self.aimPitch ) < 3 and math.abs( self.visRoll ) < 3
				if nearFloor and level and vel:LengthSqr() <= FLIGHT.parkSpeed * FLIGHT.parkSpeed then
					self.conParked = true
					phys:SetVelocity( Vector( 0, 0, 0 ) )
					phys:Sleep()
					print( "[Contention] Heli parked - pilotless hull asleep (quirk 9)." )
				else
					-- still converging (descending, braking or leveling):
					-- the authoring continues next tick
					phys:Wake()
				end
			else
				-- a piloted hull never parks - it is flying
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
	end )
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
