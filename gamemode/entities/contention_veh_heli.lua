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
--   * quirk 9, real-life shaped (Frostbite model, per the live spec):
--     a heli ON ITS GEAR is a physics object under gravity - the Think
--     authors NOTHING (the engine rests the skids, sleeps the hull;
--     blasts and props move it like any body). Nobody piloting it
--     mid-air at speed = a REAL rigidbody the engine flies on its own
--     terms (attitude + momentum kept); slower = the authored craft
--     with rotor SPOOL-DOWN: lift decays over FLIGHT.spoolDown, glide
--     on air-drag, slow pendulum nose-over. Impacts are COLLISION MATH
--     (ENT:PhysicsCollide): contacts ground soft arrivals and damage
--     hard ones by NORMAL impact speed x orientation (upright gear-area
--     landings are more forgiving; tilted ~2.5x, flipped ~4x). Takeoff = IN_JUMP under a pilot;
--     boarding again spools the rotor up before full climb returns.
--     Exited riders inherit the hull velocity fully with a short
--     collision grace. A flown hull standing empty FLIGHT.abandonTime
--     blows up to free its spawner
--   * weapons and think services in ENTITY:Think; the pilot has a third-person
--     orbit, the gunner a first-person cannon-mount view; seated player models are
--     NOT drawn (live report: "you dont have to render the playmodels when
--     inside of a vehicle")
--   * weapons: the PILOT fires rockets (IN_ATTACK, rpg_missile off the nose
--     muzzle - live request "swap the heli gun for the pilot for rockets");
--     the gunner keeps the airboat cannon (IN_ATTACK) and the belly mines
--     (IN_ATTACK2, spawned under the deck with full velocity inheritance so
--     they cannot cling to the hull); a solo pilot inherits the mines only
--   * seat switching with number keys 1-2 via GM:PlayerButtonDown
--   * exiting players are repositioned outside the hull (PlayerLeaveVehicle),
--     inherit the FULL hull velocity at the exit frame and hold a short
--     hull-collision grace (ShouldCollide, ~0.4s) so the hull cannot bump
--     its own ejectee midair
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

-- Explicit server frame advancement drives the model's looping idle sequence.
ENT.AutomaticFrameAdvance = false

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

-- Pilot orbit and gunner cannon mount, relative to the hull. The camera and
-- cannon share one anchor so the view tracks the actual weapon position.
ENT.CamDistance = 280
ENT.CamHeight = 46
ENT.CannonMuzzle = Vector( 130, 0, -8 )

-- Flight tuning (piloted = the authored chase; the unpowered state adds
-- spool-down/passive hand-back; arrivals are collision math)
local FLIGHT = {
	maxSpeed = 640,		-- u/s forward
	reverse = 330,		-- u/s backward
	strafe = 340,		-- u/s sideways (IN_MOVELEFT/MOVERIGHT strafe)
	climb = 330,		-- u/s vertical (IN_JUMP / IN_DUCK)
	descendCap = -80,	-- unmanned gentle sink cap, reached AFTER spool-down
	glideDrag = 0.12,	-- 1/s: unmanned air-drag on glide momentum (slow state)
	spoolDown = 3.0,	-- s: rotor lift decay after a bail (Frostbite spool-down)
	spoolUp = 1.2,		-- s: climb throttle ramp on re-boarding
	tipRate = 6,		-- deg/s: unmanned slow-fall nose-over (pendulum effect)
	tipCap = 25,		-- deg: where the nose-over parks
	tipFall = 140,		-- u/s of actual sink before the pendulum engages
	passiveSpeed = 110,	-- u/s: ABOVE this an unmanned hull is a REAL rigidbody
	impactSpeed = 340,	-- u/s: NORMAL (deck) impact speed under which contacts are free (the spec's ~6-8 m/s safe band = 315-420 u/s; 300 sat under it and charged damage to bumps the spec calls landings)
	-- Build 95 live report: building (WALL) brush hits must register
	-- MORE readily but hit SOFTER than deck arrivals - the contact
	-- normal's up-fraction separates the two surfaces (a wall side
	-- reads |n.z| < 0.5, a deck reads near 1)
	impactWallSpeed = 240,	-- u/s: wall-brush free-landing band (below the deck 340: walls charge damage sooner)
	impactWallMult = 0.28,	-- x: wall-hit damage multiplier on top of the attitude multiplier (build 96 calibration from the receipt: two full-speed wall smashes were a kill; a 640 face now pays ~450 of 1000, mid ~260)
	impactSkidMult = 1,	-- x: upright contact outside the gear-landing envelope
	gearLandingSpeed = 480, -- u/s normal speed: upright gear-area touchdown is free below this
	gearLandingDmgPerU = 1.5, -- hp/u above the gear landing threshold; extreme impacts still destroy
	impactTiltMult = 2.5,	-- x: nose / side / tilted impact (0..0.7)
	impactFlopMult = 4,	-- x: upside-down impact (<= 0)
	crashDmgPerU = 4,	-- hp per u/s of NORMAL impact beyond impactSpeed (ratio-matched to the spec: hover pancake ~150hp = light, 400-normal nose/side hit ~1000 = disabled-zone, 550+ dives/wall slams destroy)
	-- BURN LIMP (build 98 live: "flames lit - starts wiggling, actually a
	-- good addition, also restrict the climb speed at that state"): a
	-- burning hull limps by DESIGN. The wiggle is authored - a slow sine
	-- wander added on top of the chase's attitude assert - so the limp
	-- the tester liked happens deterministically instead of leaking from
	-- engine fire-entity behavior (the accidental wobble varied with
	-- map and conditions; this is tunable). The wobble never writes back
	-- into the pilot's aim state, so it cannot feed the chase or the
	-- unmanned dive feed
	burnClimbMult = 0.45,	-- x: IN_JUMP climb up-power while the hull burns (descent keeps full authority)
	burnWobbleDeg = 2.5,	-- deg: limp wobble amplitude on pitch/yaw/roll
	burnWobbleHz = 0.38,	-- Hz walk rate of the wobble phase
	abandonTime = 55,	-- s: an empty flown hull standing here is destroyed
	yawRate = 150,		-- deg/s max rate the yaw follows the pilot's mouse deltas
	pitchRate = 110,	-- deg/s max rate the pitch follows the pilot's look deltas
	pitchMax = 55,		-- deg hull pitch clamp (a hover aircraft, not a looping plane)
	velGain = 2.8,		-- velocity convergence per second
	antiGravity = 640,	-- hover-hold clamp reference (see the airborne authoring)
	visRollMax = 14,
}

local ROTOR_SND = "vehicles/chopper_rotor2.wav"
local CANNON_WAVS = { "weapons/airboat/airboat_gun_energy1.wav", "weapons/airboat/airboat_gun_energy2.wav" }
-- Match the APC's heat, cooling and vent penalty; the helicopter retains its
-- own faster 0.11-second firing cadence.
local CANNON_HEAT_PER_SHOT = 0.075
local CANNON_HEAT_DECAY = 0.25
local CANNON_VENT_LOCKOUT = 3.75
local BOMB_LAUNCH = "weapons/mortar/mortar_fire1.wav"
local BOMBFALL = "weapons/mortar/mortar_shell_incomming1.wav" -- (engine's misspelled name)

-- Pilot rocket audio: verified sound SCRIPT names - "Weapon_RPG.Single" is
-- keyed in scripts/sounds/hl2_game_sounds_weapons.txt and "Missile.Ignite"
-- in scripts/sounds/hl2_game_sounds_items.txt, both shipped in
-- garrysmod_dir.vpk (verified on this install). Same launcher the APC runs.
local ROCKET_WAV = "Weapon_RPG.Single"
local ROCKET_IGNITE = "Missile.Ignite"
-- Detonation damage seed for the Lua-spawned rpg_missile. ents.Create
-- bypasses C++ CRPG::CreateRocket, which is what seeds sk_plr_dmg_rpg, so a
-- missile never handed m_flDamage detonates at ZERO damage - it burns
-- nothing anywhere ("does no damage at all at any object", build 64 live
-- report on the handheld SWEP; THE SAME seed rule governs the hull rigs:
-- the quirk list's "Heli's RPG does not do any damage" (and the runner-up
-- "no damage to the APC" chain, builds 91-94) was this one branch all
-- along - the funnel, the blast carry and the toss all short-circuit on
-- dmg <= 0 before any of them could act). 200 is the engine's own
-- CMissile spawn default and matches the handheld RPG.
local ROCKET_DAMAGE = 200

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

-- Seat switching key map (shared with PlayerButtonDown below). Two keys:
-- this hull has exactly two pods (pilot + gunner); Pods[3..5] never exist,
-- so the old 1-5 map's extra keys were guarded no-ops.
local SEAT_KEYS = { [KEY_1] = 1, [KEY_2] = 2 }

-- EDJECTION no-collide book: keyed per ejecting player, parts = every
-- solid of the rig the ejectee must slip through. Declared HERE so the
-- Think's per-tick pre-arm (below) and the PlayerLeaveVehicle machinery
-- (further down) share ONE book. HELI_EJECT_GRACE 1.4 covers a
-- ballistic hull's descent past its ex-rider; the roadkill quirk stays
-- real after the lapse
local EJECT_GRACE = {}
local HELI_EJECT_GRACE = 1.4

local function RigParts( body, extra )
	-- every solid of the hull rig: the hull + each pod, plus the
	-- caller's extra (usually the seat the exit ran from)
	local parts = { [body] = true }
	for _, pod in ipairs( body.Pods or {} ) do
		parts[ pod ] = true
	end
	if extra then parts[ extra ] = true end
	return parts
end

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
		-- Gravity starts off for AT MOST one tick: gravity is owned from
		-- the first Think on, per state (grounded / passive-unmanned = ON,
		-- piloted / slow-authored = OFF) - SetGrounded no longer toggles
		-- it, so there is no state where it is left staring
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
	self.conBoardT = nil -- last mount REQUEST stamp (the audio bridge reads it)
	self.nextShot = 0
	self.cannonHeat = 0
	self.cannonLockedUntil = 0
	self.heatBookedPod = nil
	self.nextBomb = 0
	self.nextRocket = 0
	self.cannonSwap = false
	self.conGrounded = nil -- set at the first Think: grounded spawn verdict
	self.conHadPilot = false -- last Think's pilot aliveness (bail/board edges read it)
	self.conBailT = nil -- moment the pilot pod emptied (spool-down clock origin)
	self.conSpoolUp = nil -- deadline the climb ramp completes at after a board
	self.conAbandon = nil -- abandonment deadline once armed (nil = not counting)

	-- Seats land next tick (spawn physics must settle once first).
	timer.Simple( 0.1, function()
		if not IsValid( self ) then return end
		self:CreateSeats()
		-- Animation initialization is owned by UpdateRotorAnimation, including
		-- hot-reloaded hulls; don't reset an already advancing sequence here.
	end )
end

-- Helicopter pods follow the hull itself; limitview=0 in the shared helper
-- keeps the freelook camera and server-side aim channel intact.
function ENT:CreateSeat( offsetPos, offsetAng, index, role )
	return CON.CreateVehicleSeat( self, self, offsetPos, offsetAng, index, role )
end

local SEAT_ROLES = { "pilot", "gunner" }

function ENT:CreateSeats()
	-- Initialize already allocated self.Pods (and the .seats alias) and
	-- this is called exactly once, so no re-zero pass (matches the APC's
	-- CreateSeats shape).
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
		-- mount REQUEST stamp for the audio bridge (see the Think audio
		-- block): our call is the earliest ownership point of a boarding
		self.conBoardT = CurTime()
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
	-- GRAVITY IS NOT TOGGLED HERE: ownership moved to the per-tick state
	-- logic in Think (grounded and passive-unmanned = gravity ON; piloted
	-- and slow-unmanned = gravity OFF). Velocity is NOT zeroed either: a
	-- grounding that happens ON a real contact already had the impact
	-- absorbed by the solver, so the engine receives what the ground
	-- leaves (a settling glide, a slide) instead of a pinned statue
	if grounded then
		print( "[Contention] Heli grounded - on the gear, engine physics owns it (quirk 9)." )
	else
		-- re-seat the chase on the REAL pose, yaw AND pitch: the engine
		-- may have rested the hull tilted (dead-wreck attitude, uneven
		-- ground) - sailing aimPitch at 0 would snap the nose level on
		-- its first airborne tick; the chase instead starts from where
		-- the hull physically sits and flies out of it
		self.aimYaw = self:GetAngles().yaw
		self.aimPitch = math.Clamp( math.NormalizeAngle( self:GetAngles().pitch ), -FLIGHT.pitchMax, FLIGHT.pitchMax )
		print( "[Contention] Heli airborne - engine physics or the authored state owns it (quirk 9)." )
	end
	phys:Wake()
end

-- Per-frame logic: MOVEMENT first (Think-authored kinematics - the pattern
-- this hull shipped with; build 18's motion-controller detour left it deaf
-- to input because returned motion data only applies with a SIM flag above
-- SIM_NOTHING, and manual velocity/angle sets inside PhysicsSimulate never
-- commanded the hull), then engine audio and the weapons: the PILOT fires
-- rockets (IN_ATTACK; a solo pilot also keeps the mines on IN_ATTACK2), the
-- gunner keeps the cannon (IN_ATTACK) and the mines (IN_ATTACK2).
function ENT:Think()
	-- Only the explicit server FrameAdvance below owns sequence advancement.
	self.AutomaticFrameAdvance = false

	self:NextThink( CurTime() )
	local dt = FrameTime()
	if dt <= 0 then return true end
	local now = CurTime()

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
	-- aliveness matters: a CORPSE in the pilot pod is not a pilot - the
	-- hull goes unpowered the tick its commander dies (Frostbite: the
	-- engine cuts the moment the seat empties)
	local pilotLive = IsValid( pilot ) and pilot:Alive() or false
	-- burn-band truth for the limp: the limp keys the actual FLAME state
	-- (IsOnFire), not the bare band fraction - a hull welded back above
	-- 25% is extinguished and walks its limp off immediately
	local burning = self:IsOnFire()

	-- EJECTION GRACE KEPT WARM (build 99 live: the bail still collided -
	-- the grant used to open ONLY when the engine's pod exit transaction
	-- finished, leaving the first separation ticks ungraced). Every live
	-- occupant refreshes the grant while seated: the pair is already
	-- granted from the first seated tick, so whenever the unseat lands -
	-- ours (the early KEY_E bail) or the engine's - the separation runs
	-- graced, with no transaction-timing window left. Rules refresh only
	-- at a grant's birth (a seated pair's rules were already flipped on
	-- that grant); every other tick the expiry alone extends
	for _, pod in ipairs( self.Pods or {} ) do
		local occ = IsValid( pod ) and pod:GetDriver() or nil
		if IsValid( occ ) and occ:Alive() then
			local g = EJECT_GRACE[ occ ]
			if not g then
				EJECT_GRACE[ occ ] = { expiry = now + HELI_EJECT_GRACE, parts = RigParts( self ) }
				occ:CollisionRulesChanged()
				self:CollisionRulesChanged()
			else
				g.expiry = now + HELI_EJECT_GRACE
			end
		end
	end

	-- PILOT TRANSITIONS (bail / board). The bail starts the spool-down
	-- clock (lift decays over FLIGHT.spoolDown). The spool-UP window
	-- re-arms ONLY on a genuinely fresh board: the rotor is a HULL
	-- state, not a seat state - a seat swap (build 96 live: pilot ->
	-- gunner -> pilot restarted the audio AND dead-legged the climb)
	-- crosses a 1-tick vacancy and must not re-stamp; only a vacancy
	-- of 0.6s+ (the conOccupiedUntil stamp) reads as a fresh rotor.
	-- The board branch still re-seats the chase onto the REAL pose -
	-- the engine may have rotated the hull while it ran bare
	-- (spool state, blast, uneven deck)
	local anyOccupant = pilotLive or ( IsValid( gunner ) and gunner:Alive() )
	if anyOccupant and not self.conHadOccupant
		and now > ( self.conOccupiedUntil or 0 ) + 0.6 then
		self.conSpoolUp = now + FLIGHT.spoolUp
		self.conBailT = nil
		self.aimYaw = self:GetAngles().yaw
		self.aimPitch = math.Clamp( math.NormalizeAngle( self:GetAngles().pitch ), -FLIGHT.pitchMax, FLIGHT.pitchMax )
	end
	if anyOccupant then
		self.conOccupiedUntil = now
	elseif not pilotLive and self.conHadPilot then
		self.conBailT = now
	end
	self.conHadPilot = pilotLive
	self.conHadOccupant = anyOccupant

	-- abandonment cleanup (Frostbite post-crash rules): a FLOWN hull
	-- standing empty (both seats) and on its gear for FLIGHT.abandonTime
	-- is destroyed so its spawner's respawn cycle continues. Fresh
	-- spawnmarker hulls never start it (conHadPilot gate) and anyone in
	-- either seat keeps it alive
	local bothEmpty = not anyOccupant
	-- flown-ness reads conHadPilot OR the bail clock: on the tick a pilot
	-- DIES the aliveness flag has already flipped (the transition block
	-- above) - conBailT carries the "was flown" truth for the sniped
	-- pilot's grounded hull too
	if bothEmpty and not self.conAbandon and ( self.conHadPilot or self.conBailT ) and self.conGrounded then
		self.conAbandon = now + FLIGHT.abandonTime
	elseif not bothEmpty then
		self.conAbandon = nil
	end
	if self.conAbandon and now >= self.conAbandon then
		print( "[Contention] Heli abandoned - freed its spawner (quirk 9)." )
		CON.Vehicles.Explode( self, "abandoned" )
		return true
	end

	-- GROUNDED / FLIGHT (quirk 9, Frostbite model): a grounded heli is
	-- simply a physics object under gravity - no Lua authoring at any
	-- level; the engine rests the skids and sleeps it, and outside
	-- forces (blasts, props) move it like any body. Gravity ownership
	-- is PER TICK per state below, never in SetGrounded. Airborne:
	-- piloted = the authored flight chase; unmanned = a spool-down
	-- hand-back - fast hulls become REAL rigidbodies (gravity on, zero
	-- authoring), slow hulls stay authored while the rotors die (glide
	-- drag, ramping sink, pendulum nose-over). Impacts are CONTACT
	-- MATH in ENT:PhysicsCollide: contacts GROUND the hull and damage
	-- it by normal impact speed x hull attitude; the old "arrivals
	-- split by speed at the gear band" is gone

	-- Rotor spool clock: conBailT was armed at the pilot-loss edge
	-- above; remaining lift falls 1 -> 0 across FLIGHT.spoolDown. A
	-- hull with NO bail on record is either under a live pilot (rotors
	-- hot; the piloted branch never reads this) or was never piloted
	-- at all - a spawnmarker tossed unmanned fires no bail edge, and
	-- hulls that never spun rotors have no lift left to leak out
	local spoolT, lift
	if self.conBailT then
		spoolT = math.Clamp( ( now - self.conBailT ) / FLIGHT.spoolDown, 0, 1 )
		lift = 1 - spoolT
	else
		spoolT = 1
		lift = 0
	end

	if IsValid( phys ) then
		-- landing-gear calibration (lazied, one print): the gear plane's
		-- depth below the physics origin - fixed bands could never match
		-- a rested hull, and the probe must reach past the landing plane
		-- at any spawn height
		if not self.conFloorBand then
			local gearDepth = math.max( -self:OBBMins().z, 1 )
			self.conGearDepth = gearDepth
			-- ground-band semantics CHANGED (build 90, live "nose keeps
			-- touching the ground and bumping, never lands"): the band is
			-- no longer "origin height above the deck" (that number is
			-- calibrated for a LEVEL hull and any tilt blew straight past
			-- it - a 25-degree nose-down hull touches the deck ~50u above
			-- the level rest plane, grounded one tick and ungrounded the
			-- next, bumping forever). It is now a tiny DECK-GAP
			-- tolerance against the hull's actual lowest world point, so
			-- nearFloor stays true at ANY attitude once the hull really
			-- contacts its ground
			self.conFloorBand = 8
			self.conProbeDepth = gearDepth + 120
			print( string.format( "[Contention] Heli landing calibration: gear depth %.0f, deck-gap band %.0f, probe %.0f.",
				gearDepth, self.conFloorBand, self.conProbeDepth ) )
		end

		local pos = self:GetPos()
		local floor = util.TraceLine( {
			start = pos,
			endpos = pos - Vector( 0, 0, self.conProbeDepth ),
			filter = podFilter( self ),
			mask = MASK_SOLID_BRUSHONLY,
		} )
		-- NEAR the ground reads the hull's ACTUAL lowest world point
		-- (rotated OBB bottom) against the deck: attitude-proof. The old
		-- origin-height band said "floor close" for level hulls only and
		-- evicted every tilted touch from its own grounding one tick
		-- later - the build 89 bump loop
		local hullBottom = self:WorldSpaceAABB()
		local nearFloor = floor.Hit and ( hullBottom.z - floor.HitPos.z ) <= self.conFloorBand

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

		-- grounded upkeep: gravity is OWNED HERE per tick (grounded =
		-- plain resting engine physics; SetGrounded no longer touches
		-- it), climb-under-power (IN_JUMP) is the only authored escape,
		-- and being carried off the ground (blast fling, slope slide)
		-- returns us to the airborne flow
		if self.conGrounded then
			phys:EnableGravity( true )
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
				-- vertical authority spools in: a fresh board (a bail
				-- repented, the gunner seat swap) ramps climb from 0 to
				-- full over FLIGHT.spoolUp - full thrust waits for the
				-- rotor (Frostbite repent window). During the ramp a
				-- JUMP-held departing hull sags at the band without
				-- re-grounding (the contact gate below honors JUMP)
				local spoolFactor = 1
				if self.conSpoolUp then
					spoolFactor = math.Clamp( 1 - ( self.conSpoolUp - now ) / FLIGHT.spoolUp, 0, 1 )
				end
				-- THE BURN LIMP'S CLIMB RESTRICTION (build 98 live: "flames
				-- lit ... also restrict the climb speed at that state"): a
				-- burning hull loses most of its up-power. Descent keeps
				-- full authority on purpose - the limp must not trap the
				-- pilot aloft; the escape down stays unrestricted
				if burning and liftIn > 0 then
					liftIn = liftIn * FLIGHT.burnClimbMult
				end
				targetVel.z = liftIn * FLIGHT.climb * spoolFactor

				-- NO arrival gate here anymore (build 89): deck contact -
				-- however hot - resolves in ENT:PhysicsCollide (its one
				-- funnels grounding AND impact damage for both piloted
				-- and unmanned hulls). IN_JUMP keeps a touch contact-free
				-- (powered out of it), a controlled IN_DUCK descent may
				-- still land hard without crashing
			else
				-- UNMANNED (Frostbite spool-down, build 89): lift falls out
				-- over spoolDown (the clock at the top of Think), and the
				-- state itself is picked on CURRENT speed every tick - a
				-- fast bail hands the ENGINE a real rigidbody, a slow bail
				-- keeps the authored glide until the blade dies
				local speed = vel:Length()

				-- PASSIVE vs GLIDE split (build 97 live: "swapping seats
				-- from pilot to gunner at top speed immediately rotates
				-- the hull into the free falling", and "after doing that
				-- for a couple of times makes the hull wiggle again"):
				-- the raw rigidbody hand-off runs for a GENUINELY
				-- ABANDONED hull only - no live occupant left in either
				-- seat. A swap leaves an occupant aboard (the gunner
				-- seat), and handing THAT hull to the engine made a
				-- 2400 kg fuselage under gravity with no steering tumble
				-- on the exit tick; every return trip then re-entered
				-- from a ballistic gap and snapped the chase's stale
				-- pre-swap setpoint onto the tumbled real pose - snap
				-- and fight each round trip, exactly the returning
				-- wiggle. Health was probed as a suspect and is
				-- UNCOUPLED: con_vhp feeds the burn band (Ignite/
				-- Extinguish + funnel bleed), the rider-death gate and
				-- prints only - no physics reader anywhere. An occupied
				-- hull rides the authored spool-down glide below
				-- instead: gravity off, drag decay, ramping sink - the
				-- same gentle book a hover bail gets - so re-boarding
				-- the pilot seat finds an untumbled, still-authored
				-- hull (no angle snap; the climb clock stays hot)
				if speed > FLIGHT.passiveSpeed and not anyOccupant then
					-- PASSIVE: beyond rotor flight speed this is a plain
					-- rigidbody the ENGINE arbitrates - gravity ON, zero
					-- authoring (targetVel stays nil, which skips the
					-- motion block below entirely: no SetVelocity, no
					-- SetAngles, no steering). Blast arcs and prop shoves
					-- act on it like on any real body, and the dying rotor
					-- lift leaks out as a center impulse while it lasts
					phys:EnableGravity( true )
					self.conPassive = true
					targetVel = nil
					if lift > 0 then
						phys:ApplyForceCenter( Vector( 0, 0, FLIGHT.antiGravity * lift * phys:GetMass() * dt ) )
					end
				else
					-- SLOW: under rotor flight speed the hull is back in the
					-- authored glide, gravity OFF, while the blades run out:
					-- horizontal momentum decays on air-drag, the sink RAMPS
					-- from zero to descendCap across the spool (a hover bail
					-- floats first, then sinks progressively), a diving
					-- attitude feeds its own descent, and a hull with no
					-- stabilizer noses over on a slow pendulum toward tipCap.
					-- (fresh Vector: never write components onto the shared
					-- vector_origin global)
					phys:EnableGravity( false )
					if self.conPassive then
						-- passive -> slow hand-off: the engine may have
						-- TUMBLED the hull on real torque while it flew as
						-- a rigidbody; the authored chase re-seats on the
						-- REAL pose, or the next SetAngles here would snap
						-- the hull from its tumbled attitude to a stale
						-- authored one (instant teleport-rotation)
						self.conPassive = false
						local realAng = self:GetAngles()
						self.aimYaw = realAng.yaw
						self.aimPitch = math.Clamp( math.NormalizeAngle( realAng.pitch ), -FLIGHT.pitchMax, FLIGHT.pitchMax )
					end
					local glide = math.max( 0, 1 - dt * FLIGHT.glideDrag )
					targetVel = Vector( vel.x * glide, vel.y * glide, 0 )
					if not nearFloor then
						targetVel.z = FLIGHT.descendCap * spoolT
						if self.aimPitch > 2 then
							local diveRate = math.sqrt( vel.x * vel.x + vel.y * vel.y )
								* math.sin( math.rad( math.min( self.aimPitch, FLIGHT.pitchMax ) ) )
							targetVel.z = targetVel.z - diveRate * spoolT
						end
						-- the pendulum is a property of a genuinely FALLING
						-- hull: gate it on real sink speed. The authored
						-- gentle ramp never crosses tipFall, so a hover
						-- bail descends LEVEL and settles onto its skids
						-- (Frostbite soft landing) instead of sinking nose-
						-- down and plowing its front corner through the
						-- deck plane; dive-fed and passive-falling hulls
						-- cross the gate and nose over as designed
						if -vel.z > FLIGHT.tipFall and self.aimPitch < FLIGHT.tipCap then
							self.aimPitch = math.Approach( self.aimPitch, FLIGHT.tipCap, FLIGHT.tipRate * dt )
						end
					end
				end

				-- ARRIVALS are contact math now: the gear band probe does not
				-- judge speed anymore, ENT:PhysicsCollide owns grounding AND
				-- impact damage for every arrival. One authored tie-break
				-- survives: a fully spooled-down hull loitering INSIDE the
				-- gear band with no fresh contact (it sank to a stop just
				-- above the rest plane) grounds the honest way instead of
				-- hovering under a dead rotor forever
				if nearFloor and spoolT >= 1 and speed < FLIGHT.impactSpeed then
					self:SetGrounded( true )
				end
			end

			-- authored motion runs only while we are STILL airborne this
			-- tick (the arrival branches above can ground the hull) and
			-- only when the state actually authored a setpoint: the
			-- passive-unmanned hull leaves targetVel nil and skips this
			-- block entirely - the engine owns that body outright
			if not self.conGrounded and targetVel then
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
				-- the yaw and the actual hull pitch. The BURN LIMP adds
				-- its slow sine wander on TOP of the assert: additive
				-- attitude only, it never writes into the pilot's aim
				-- state, so it cannot feed back into the chase, the
				-- velocity authoring or the unmanned dive feed
				self.visRoll = math.Approach( self.visRoll, 0, dt * 26 )
				local wobP, wobY, wobR = 0, 0, 0
				if burning then
					local ph = now * math.pi * 2 * FLIGHT.burnWobbleHz
					wobP = math.sin( ph ) * FLIGHT.burnWobbleDeg
					wobY = math.cos( ph * 0.53 ) * FLIGHT.burnWobbleDeg * 0.6
					wobR = math.sin( ph * 0.71 ) * FLIGHT.burnWobbleDeg
				end
				phys:SetAngles( Angle( self.aimPitch + wobP, self.aimYaw + wobY, self.visRoll + wobR ) )
				phys:Wake()
			end
		end
	end

	-- Engine/rotor loop: starts when ANY live occupant is seated - the old
	-- gate keyed only on the PILOT (live report, quirk list #25: a gunner
	-- boarding a pilotless hull heard NOTHING, and the pilotless hull's
	-- own spool-down had already parked the sound at Stop). The
	-- gunner-only board now runs the same spool-up recovery the pilot's
	-- does; a corpse pod still counts as nobody (not a live occupant);
	-- on a bail it spools DOWN audibly - the pitch falls with the
	-- remaining rotor lift (Frostbite: engine cutoff + spool-down) -
	-- instead of cutting dead on the exit frame, and stops when the
	-- decay finishes or the last live occupant leaves.
	-- seat-change bridge (build 95 live: pilot -> gunner -> pilot
	-- restarted the audio): the loop survives a 0.6s occupancy gap; the
	-- conOccupiedUntil stamp itself now lives in the transitions block
	-- above, shared with the rotor spool-up rule
	-- MOUNT-REQUEST bridge (build 99 live: "newly respawned heli still
	-- sometimes do not produce engine sounds when entering the pilot
	-- seat"): seating is ours, and the Use handler's con_board stamp is
	-- OUR earliest truth of a request, but the engine transaction behind
	-- the seat can lag (the SDK pod class is transactional by design: it
	-- carries enter/exit anim machinery), so GetDriver can be late. The
	-- stamp feeds the same 0.6s bridge the seat swap rides; a mount that
	-- never lands decays out through the existing Stop branch (a fresh
	-- hull has no bail record, lift reads 0, the loop stops itself)
	local audioLive = anyOccupant
		or ( self.conOccupiedUntil and now < self.conOccupiedUntil + 0.6 )
		or ( self.conBoardT and now < self.conBoardT + 0.6 )
	if not self.engineSound then
		self.engineSound = CreateSound( self, ROTOR_SND )
	end
	if audioLive then
		-- board audio follows the ROTOR's own spool-up clock - the same
		-- window the climb authority uses. Build 91 live report: entering
		-- a still-flying bailed hull played NOTHING - the sound object
		-- was alive at its spooled-down pitch (about 40, near-silent)
		-- with no branch to recover it, and a re-board that arrives
		-- after the full Stop() was the only path that restored pitch
		local boardFactor = 1
		if self.conSpoolUp and now < self.conSpoolUp then
			-- audible spool floor 0.3 (build 96 live: fresh boards read
			-- as "no audio at all" - the 0.05 floor kept them near-silent
			-- for the whole 3s ramp; the CLIMB authority keeps its own
			-- full 0->1 window untouched)
			boardFactor = 0.3 + 0.7 * math.Clamp( 1 - ( self.conSpoolUp - now ) / FLIGHT.spoolUp, 0, 1 )
		end
		if not self.engineOn then
			self.engineSound:Play()
			self.engineOn = true
		end
		self.engineSound:ChangePitch( 40 + 60 * boardFactor, 0 )
	elseif self.engineOn then
		if lift > 0 then
			self.engineSound:ChangePitch( 40 + 60 * lift, 0 )
		else
			self.engineSound:Stop()
			self.engineOn = false
		end
	end

	-- The idle sequence contains the main and tail rotor tracks. Its own
	-- cosmetic ramp follows the occupancy bridge, including gunner-only exits
	-- that do not start the flight system's pilot-bail clock.
	self.conRotorRate = math.Approach( self.conRotorRate or 0, audioLive and 1 or 0,
		dt / ( audioLive and FLIGHT.spoolUp or FLIGHT.spoolDown ) )
	self:UpdateRotorAnimation( self.conRotorRate, dt )
	self:UpdateGunnerAim( gunner )

	-- Weapons: the pilot fires rockets on IN_ATTACK (his own weapon pod -
	-- live request: swap the pilot's gun for rockets). The airboat cannon
	-- and the belly mines belong to the gunner seat; a solo pilot still
	-- inherits the mines on IN_ATTACK2.
	if IsValid( pilot ) and pilot:KeyDown( IN_ATTACK ) and now >= self.nextRocket then
		-- FireRocket consumes the cooldown itself ONLY on a real launch, so
		-- a rear-arc-gated attempt stays free to retry.
		self:FireRocket( pilot )
	end

	-- Cool and fire the cannon even across gunner-seat changes; heat belongs
	-- to the helicopter, not to an individual occupant.
	self:UpdateCannonHeat( gunner, now, dt )
	if IsValid( gunner ) then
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

function ENT:UpdateGunnerAim( gunner )
	local seat = IsValid( gunner ) and gunner:Alive() and gunner:GetVehicle() or nil
	local occupied = IsValid( seat ) and seat == ( self.Pods and self.Pods[ 2 ] ) or false
	-- Bots have no client camera to upload; use their actual aim instead.
	if occupied and gunner:IsBot() then
		seat.con_aim = gunner:GetAimVector():Angle()
		seat.con_aim_owner = gunner
	end
	local valid = occupied and seat.con_aim_owner == gunner and seat.con_aim ~= nil or false
	if valid then
		-- Re-clamp as the hull rotates between client packets; the same world
		-- direction is used by the cannon and the external turret rendering.
		local aim = CON.ClampHeliGunnerAim( self, seat.con_aim )
		seat.con_aim = aim
		local prev = self.conLastGunAim
		if not prev or math.abs( math.NormalizeAngle( aim.p - prev.p ) ) > 0.3
			or math.abs( math.NormalizeAngle( aim.y - prev.y ) ) > 0.3 then
			self.conLastGunAim = Angle( aim.p, aim.y, 0 )
			self:SetNWAngle( "con_heli_gunaim", self.conLastGunAim )
		end
	else
		self.conLastGunAim = nil
	end
	if self.conGunnerOccupied ~= occupied then
		self.conGunnerOccupied = occupied
		self:SetNWBool( "con_heli_gunoccupied", occupied )
	end
	if self.conGunnerAimValid ~= valid then
		self.conGunnerAimValid = valid
		self:SetNWBool( "con_heli_aimvalid", valid )
	end
end

function ENT:UpdateRotorAnimation( rate, dt )
	-- A reloaded hull may have missed the deferred sequence initialization.
	if not self.conRotorSequenceReady then
		local seq = self:LookupSequence( "idle" )
		if not seq or seq < 0 then return end
		self:ResetSequence( seq )
		self.conRotorSequenceReady = true
	end
	self:SetPlaybackRate( math.Clamp( rate, 0, 1 ) )
	self:FrameAdvance( dt )
end

function ENT:UpdateCannonHeat( gunner, now, dt )
	-- Older, hot-reloaded hulls may not have been through the new Initialize.
	self.cannonHeat = self.cannonHeat or 0
	self.cannonLockedUntil = self.cannonLockedUntil or 0
	if self.cannonLockedUntil ~= 0 and now >= self.cannonLockedUntil then
		self.cannonLockedUntil = 0
		self.cannonHeat = 0
	end
	if self.cannonLockedUntil == 0 then
		self.cannonHeat = math.max( 0, self.cannonHeat - CANNON_HEAT_DECAY * dt )
	end

	local liveGunner = IsValid( gunner ) and gunner:Alive()
	if liveGunner and gunner:KeyDown( IN_ATTACK ) and self.cannonLockedUntil == 0 and now >= self.nextShot then
		self.nextShot = now + 0.11
		if self:FireCannon( gunner ) then
			self.cannonHeat = self.cannonHeat + CANNON_HEAT_PER_SHOT
			if self.cannonHeat >= 1 then
				self.cannonHeat = 1
				self.cannonLockedUntil = now + CANNON_VENT_LOCKOUT
				self:EmitSound( CANNON_WAVS[ 1 ], 80, 55 )
			end
		end
	end

	local pod = liveGunner and gunner:GetVehicle() or nil
	if not IsValid( pod ) then pod = nil end
	if self.heatBookedPod ~= pod and IsValid( self.heatBookedPod ) then
		self.heatBookedPod:SetNWFloat( "con_veheat", -1 )
		self.heatBookedPod:SetNWBool( "con_veheatlocked", false )
	end
	self.heatBookedPod = pod
	if pod then
		local q = math.floor( self.cannonHeat * 100 + 0.5 ) / 100
		local locked = self.cannonLockedUntil > now
		if pod:GetNWFloat( "con_veheat", -1 ) ~= q then pod:SetNWFloat( "con_veheat", q ) end
		if pod:GetNWBool( "con_veheatlocked", false ) ~= locked then pod:SetNWBool( "con_veheatlocked", locked ) end
	end
end

function ENT:FireCannon( shooter )
	local seat = shooter:GetVehicle()
	if not IsValid( seat ) or seat.con_aim_owner ~= shooter or not seat.con_aim then return false end
	local dir = CON.SeatCrosshairDir( shooter )
	if dir:Length() < 0.05 then return end
	local src = self:LocalToWorld( self.CannonMuzzle )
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
			if not CON.SeatIsEnemyOf( tr.Entity, shooter, self ) then return { damage = false } end
		end,
	} )
	return true
end

function ENT:FireRocket( shooter )
	local dir = CON.SeatCrosshairDir( shooter )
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
	-- m_flDamage must land AFTER Spawn so an engine default can't clobber
	-- it - the same seeded-after-spawn rule the handheld RPG documents
	-- (build 64, Facepunch reproduction identical). Without the seed every
	-- heli rocket detonated at ZERO damage: the funnel, the friendly-blast
	-- carry and the toss all gate on dmg <= 0, so "heli RPG does no
	-- damage" (quirk list #16 and the neutral-heli/APC chain) was THIS
	-- branch, not a damage-routing failure
	rocket:SetSaveValue( "m_flDamage", ROCKET_DAMAGE )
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
	-- EARLY BAIL (build 99 live: "still present... could that be because
	-- pods actually have eject animations that take time?"): the SDK
	-- source (vehicle_prisoner_pod.cpp) finds the class's exit gate, NOT
	-- an animation: CanExitVehicle demands GetLocalAngularVelocity() be
	-- EXACTLY zero, and this hull is SetAngles'd every tick, so a
	-- turning hull denies the engine's USE-exit press after press until
	-- a no-rotation tick happens to land (the deny path even plays the
	-- use-deny sound; a burning hull with the limp wobble could be
	-- denied indefinitely). The bail is OURS now: player:ExitVehicle()
	-- is the direct driver release - the seat keys already prove it
	-- bypasses the gate (their swaps unseat instantly at speed) -
	-- and PlayerLeaveVehicle keeps doing repositioning + inheritance +
	-- the pre-warmed grace. The engine's own same-tick USE-exit is
	-- idempotent once the seat is empty.
	if button == KEY_E then
		local seat = ply:GetVehicle()
		local body = IsValid( seat ) and seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
		if IsValid( body ) and body:GetClass() == "contention_veh_heli" then
			ply:ExitVehicle()
			return
		end
	end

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

-- EDJECTION (Frostbite model): the grace book (EJECT_GRACE /
-- HELI_EJECT_GRACE, shared with the Think pre-arm) makes the ejected
-- pair no-collide for HELI_EJECT_GRACE seconds after a bail - rules
-- only refresh on an explicit CollisionRulesChanged, hence the calls at
-- grace open, at expiry, and at the Think pre-arm's grant birth
-- (report: "after i bail i can see heli bumping into me midair and
-- stopping consecutively"; build 99 live: the grant is now also
-- PRE-WARMED for every seated occupant, so the unseat lands inside an
-- already-graced pair whatever the transaction timing is). The
-- roadkill quirk stays real after the lapse; parts (RigParts) lists
-- every solid of the rig the ejectee must slip through
hook.Add( "ShouldCollide", "contention_heli_eject_grace", function( a, b )
	local g = EJECT_GRACE[ a ] or EJECT_GRACE[ b ]
	if not g or g.expiry <= CurTime() then return end
	local ply = a
	local other = b
	if not EJECT_GRACE[ a ] then
		ply = b
		other = a
	end
	if g.parts[ other ] then return false end
end )

-- Exit repositioning: drop exiting players OUTSIDE the hull so they never
-- rematerialize inside the physics mesh. Delayed one tick; skips when the
-- player re-seated within the same frame (seat switching above).
hook.Add( "PlayerLeaveVehicle", "contention_heli_exit", function( ply, vehicle )
	if not IsValid( vehicle ) then return end
	local body = vehicle.GetNWEntity and vehicle:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return end

	-- Never reuse a previous occupant's uploaded direction on re-entry.
	if vehicle:GetNWString( "con_role", "" ) == "gunner" then
		vehicle.con_aim = nil
		vehicle.con_aim_owner = nil
	end

	local seatIdx = math.floor( vehicle:GetNWFloat( "con_seatnum", 1 ) )
	local exitSpot = body.ExitOffsets and body.ExitOffsets[ seatIdx ] or body.ExitOffsets[ 1 ]
	if not exitSpot then return end

	local seatPos = vehicle:GetPos()
	-- The offsets live in the HULL'S LOCAL frame: a pitched or rolled
	-- hull ROTATES that frame, and the world spot can land half-inside
	-- the collision mesh (live build 91 report: "i feel like the hull
	-- collides with me for a sec" - the no-collide grace then hides
	-- the overlap until expiry (0.4s then, 1.4s now), and the solver POPS the rider out at
	-- grace close instead). Widen the spot along the planar axis it
	-- already leans outside of, by a player capsule radius + slack:
	-- outside in the ROTATED local frame is provably outside the
	-- rotated hull at ANY attitude (the OBB's faces rotate with it)
	local lv = Vector( exitSpot.pos.x, exitSpot.pos.y, exitSpot.pos.z )
	local mins, maxs = body:OBBMins(), body:OBBMaxs()
	local pad = 18
	local exX = lv.x >= 0 and ( lv.x - maxs.x ) or ( mins.x - lv.x )
	local exY = lv.y >= 0 and ( lv.y - maxs.y ) or ( mins.y - lv.y )
	if exY >= exX then
		lv.y = lv.y >= 0 and ( maxs.y + pad ) or ( mins.y - pad )
	else
		lv.x = lv.x >= 0 and ( maxs.x + pad ) or ( mins.x - pad )
	end
	local desired = body:LocalToWorld( lv )
	-- trace so walls and other hull geometry never block the exit
	local tr = util.TraceLine( { start = seatPos, endpos = desired, filter = { body, vehicle }, mask = MASK_SOLID } )
	local pos = tr.Hit and ( tr.HitPos - tr.Normal * 18 ) or desired

	-- The exit-frame hull velocity, read HERE before this Think hands the
	-- hull to its unmanned state: the ejector inherits it all
	local hullVel = vector_origin
	if IsValid( body ) then
		local vphys = body:GetPhysicsObject()
		if IsValid( vphys ) then hullVel = vphys:GetVelocity() end
	end

	-- grace open: this pair stops colliding from the bail frame itself
	-- (usually already pre-warmed by the Think loop - this path stays
	-- authoritative, re-stamping the grant with the FULL RIG parts:
	-- hull + this seat + every other pod aboard; the old {hull, seat}
	-- pair left the second pod solid on the ejectee)
	EJECT_GRACE[ ply ] = { expiry = CurTime() + HELI_EJECT_GRACE, parts = RigParts( body, vehicle ) }
	ply:CollisionRulesChanged()
	body:CollisionRulesChanged()
	-- grace close: flip the rules back for both ends (the seat or the
	-- hull may have died meanwhile - Explode tears hulls away fast).
	-- Seated ex-riders are skipped, never torn down: if this timer
	-- fires while a rider re-seated within the window, their
	-- pre-warmed grant must survive
	timer.Simple( HELI_EJECT_GRACE, function()
		if not IsValid( ply ) or ply:InVehicle() then return end
		EJECT_GRACE[ ply ] = nil
		ply:CollisionRulesChanged()
		if IsValid( body ) then body:CollisionRulesChanged() end
	end )

	timer.Simple( 0, function()
		if not IsValid( ply ) or ply:InVehicle() then return end
		ply:SetPos( pos )
		-- 100% velocity inheritance (Frostbite): an exiting rider leaves
		-- with the hull's speed exactly - no authored up-kick, no damping
		-- (the 0.7x + 120 shape made bail exits feel like catapult shots
		-- and left the hull able to plow the slower ejectee). A calm hull
		-- inherits its near-zero velocity, i.e. the exit is untouched
		ply:SetVelocity( hullVel )
	end )
end )

-- IMPACT MATH (quirk 9, Frostbite model): every WORLD contact the hull
-- makes is interpreted here - a contact GROUNDS the hull and/or DAMAGES
-- it by the NORMAL impact velocity (|velocity . surface normal|) against
-- a per-SURFACE gate: FLIGHT.impactSpeed for deck contacts, the lower
-- FLIGHT.impactWallSpeed for wall-brush (building) sides - split on the
-- contact normal's up fraction (|n.z| < 0.5 reads as a wall) - scaled by
-- the hull's attitude (gear-first deck contacts receive the dedicated landing
-- allowance; tilted = 2.5x, flipped = 4x) times the wall surface multiplier
-- (build 95 report: wall smashes register sooner AND pay less overall). This replaces the old
-- speed-band arrival gate AND ENT:CrashArrive: both were Think-probe
-- fiction that could ground (or refuse to ground) a hull a full band's
-- width away from its real contact. One-shot per burst via the 0.1s
-- impact-deafness window (multi-contact impacts read as several events
-- in a single tick). Damage runs THROUGH the regular vehicle funnel
-- (TakeDamage -> contention_vehiclehealth -> ApplyDamage -> Explode at
-- zero hp), so a hot hull destroys itself on its own contact.
-- Player/prop/entity contacts are skipped entirely: the world is the
-- only judge (entity accosts resolve as physics, never as crash damage)
function ENT:PhysicsCollide( data )
	-- contacts BEFORE the first Think mean nothing: its spawn verdict
	-- owns grounding from there on (and its spawn snap handles the
	-- buried case) - a spawn-settle bump must not pre-ground the hull
	-- and skip that snap
	if self.conGrounded == nil then return end
	if not data.HitEntity:IsWorld() then return end
	local phys = self:GetPhysicsObject()
	if not IsValid( phys ) then return end
	local now = CurTime()
	if self.conLastImpact and now < self.conLastImpact + 0.1 then return end

	local nv = math.abs( data.OurOldVelocity:Dot( data.HitNormal ) )
	local pilot = self:GetOccupant( 1 )
	local pilotLive = IsValid( pilot ) and pilot:Alive() or false
	-- WALL vs DECK: the contact normal's up fraction separates a building
	-- side from a deck slab. Build 95 live report drove the split in BOTH
	-- directions: building smashes must register (the deck threshold sat
	-- too high for wall arrivals) AND wall hits must deal less overall.
	local upFrac = data.HitNormal.z
	local wall = math.abs( upFrac ) < 0.5
	local upDot = self:GetUp().z
	local gearLanding = false
	if math.abs( upFrac ) >= 0.8 and upDot >= 0.85 and data.OurOldVelocity.z < 0 and isvector( data.HitPos ) then
		-- The chopper has one collision mesh rather than wheel hitboxes. Limit
		-- relief to contacts near its lowest world-space surface; a ceiling,
		-- upper hull or steep bank keeps the ordinary crash calculation.
		local mins, maxs = self:WorldSpaceAABB()
		local height = maxs.z - mins.z
		gearLanding = height > 0 and data.HitPos.z >= mins.z - 8
			and data.HitPos.z <= mins.z + height * 0.25
	end
	local gate = gearLanding and FLIGHT.gearLandingSpeed or ( wall and FLIGHT.impactWallSpeed or FLIGHT.impactSpeed )

	-- PILOT AUTHORITY over contacts: a JUMP-held pilot is powering OUT of
	-- a GRAZING touch only. The old gate freed EVERYTHING while the climb
	-- key was down - the report "smashed into buildings a couple of times
	-- with no damage received, damage only showed up after flying for a
	-- prolonged period" was THIS branch eating every hot arrival off a
	-- hand still resting on the climb key; a real hit damages now even
	-- jump-held (the powered-out grace keeps covering grazes)
	local pilotJumps = pilotLive and pilot:KeyDown( IN_JUMP )
	local pilotDucks = pilotLive and pilot:KeyDown( IN_DUCK )
	if pilotJumps and nv < FLIGHT.impactSpeed then return end
	if nv < gate then
		-- free roll-in (under safe-landing speed for the surface, or a
		-- gentle skid): grounding hands the hull to engine physics;
		-- velocity is left exactly as the solver left it after absorbing
		-- the contact
		self.conLastImpact = now
		self:SetGrounded( true )
		return
	end

	-- a DUCK-held pilot owns a hard controlled descent to the DECK - it
	-- may slam the gear plane but does not crash; the waiver is grazed-
	-- scoped now (the old branch also waived hot wall smashes, which is
	-- not a descent)
	if pilotDucks and nv < FLIGHT.impactSpeed then
		self.conLastImpact = now
		self:SetGrounded( true )
		return
	end

	self.conLastImpact = now
	local mult = FLIGHT.impactSkidMult
	if upDot <= 0 then
		mult = FLIGHT.impactFlopMult
	elseif upDot <= 0.7 then
		mult = FLIGHT.impactTiltMult
	end
	-- wall hits pay the extra surface multiplier (their ask: building
	-- brush impacts register but stay softer than a deck pancake)
	if wall then mult = mult * FLIGHT.impactWallMult end
	local dmg = ( nv - gate ) * ( gearLanding and FLIGHT.gearLandingDmgPerU or FLIGHT.crashDmgPerU * mult )
	print( string.format( "[Contention] Heli impact: %.0f u/s vs %s (mult %.2fx), %.0f damage.",
		nv, gearLanding and "gear" or ( wall and "wall" or "deck" ), mult, dmg ) )
	self:TakeDamage( dmg, self, self )
	-- the funnel may have Exploded + removed the hull inside TakeDamage
	if not IsValid( self ) then return end
	self:SetGrounded( true )
end

-- Blast response (build 88, live "blast a parked hull hard - stays in
-- place"): engine explosion impulses are mass-scaled against ~100kg
-- props, so on a 2400 kg hull they read as pokes (the hull genuinely
-- did not move). DMG_BLAST hits on a REGISTERED vehicle get a real
-- toss: the impact force's direction turns into a blast-kick impulse
-- applied AT the damage position (torque included - real detonations
-- tip as well as shove). Kick scales with the damage dealt (u/s of
-- toss per point, capped). Build 91 live report "heli RPG doesn't do
-- any damage": the vehicle funnel (contention_vehiclehealth) RETURNS
-- TRUE on every live-vehicle hit, which ends GMod's EntityTakeDamage
-- chain on the spot - anything registered after it (this hook, once)
-- never ran for OWN-TEAM hits (the funnel's friendly-fire gate) and
-- sometimes not for enemy hits. Registered with a priority so it runs
-- FIRST, and same-team blast damage is carried by the exact mirror of
-- the funnel's own gate (so the funnel can never apply the same hit
-- twice; the funnel's gate-true branch blocks WITHOUT applying).
-- Build 92 report fixed the scope: the carry used to fire on the heli
-- class only - "Heli RPG still does not damage towards OTHER vehicles"
-- - so it now uses the registry (any registered hull: heli, APC, jeep).
-- Build 93 report "neutral heli rockets a Resistance APC, no damage":
-- the carry routed through CON.Vehicles.ApplyDamage, which honors the
-- 2s fresh-spawn grace for EVERYTHING (build 88 parked hull repro made
-- contact-damage during spawn-settle skip, but the code skips any
-- damage) - so a rocket into a just-raised hull died silently. A
-- remote detonation is NOT settle contact: the carry now applies the
-- book directly off the gamemode's own registry table and clears the
-- grace stamp, so later hits route through the funnel normally.
local HELI_BLAST_KICK_VPS = 1.5	-- u/s of toss per point of blast damage
hook.Add( "EntityTakeDamage", "contention_heli_blasttoss", function( target, dmginfo )
	if not IsValid( target ) or not CON.Vehicles.IsLive( target ) then return end
	if not dmginfo:IsDamageType( DMG_BLAST ) then return end
	local phys = target:GetPhysicsObject()
	if not IsValid( phys ) then return end
	local dmg = dmginfo:GetDamage()
	if dmg <= 0 then return end
	local attacker = dmginfo:GetAttacker()
	local st = CON.Vehicles.Live[ target ]
	if CON.IsPlayer( attacker ) and attacker:Team() == target:GetNWInt( "con_owner", 0 ) then
		if st then
			st.graceUntil = nil
			st.hp = st.hp - dmg
			target:SetNWFloat( "con_vhp", math.max( st.hp, 0 ) )
			if st.hp <= 0 then
				print( string.format(
					"[Contention] Vehicle %s destroyed (%.0f dmg from %s, inflictor %s, type %s)",
					tostring( st.type ), dmg, tostring( attacker ),
					tostring( dmginfo:GetInflictor() ), tostring( dmginfo:GetDamageType() ) ) )
				CON.Vehicles.Explode( target, "damage" )
			else
				if dmg >= st.max * 0.25 then
					print( string.format(
						"[Contention] Vehicle %s took a heavy hit (%.0f dmg from %s, type %s)",
						tostring( st.type ), dmg, tostring( attacker ),
						tostring( dmginfo:GetDamageType() ) ) )
				end
				local fx = EffectData()
				fx:SetOrigin( target:WorldSpaceCenter() )
				fx:SetNormal( Vector( 0, 0, 1 ) )
				fx:SetScale( 0.6 )
				util.Effect( "MuzzleFlash", fx )
			end
		end
	end
	local dir = dmginfo:GetDamageForce()
	if dir:LengthSqr() <= 0 then dir = Vector( 0, 0, 1 ) else dir:Normalize() end
	local dv = math.min( HELI_BLAST_KICK_VPS * dmg, 200 )
	phys:ApplyForceOffset( dir * ( phys:GetMass() * dv ), dmginfo:GetDamagePosition() )
end, 100 )

-- Quirk #11 direct guarantee (build 96 live: a wall-smash hull exploded
-- and the PILOT WALKED AWAY, quirk 11 exists precisely so this cannot
-- happen). The hull's death sweep (funnel-side, sv_vehicles) clears the
-- registry and re-hurts its riders through the same EntityTakeDamage
-- chain with THE HULL AS THE ATTACKER and con_vhp already stamped 0 -
-- which link dropped that 10000-dmg call was never pinned (the
-- gamemode's own PlayerShouldTakeDamage rules statically allow a
-- vehicle attacker). The kill is pinned
-- here instead, at the head of the chain, judged by the one marker the
-- sweep cannot fail to leave: hull class + hull hp at 0 + a player
-- target. A live hull's own contact damage lands on the VEHICLE, never
-- on a player, so this cannot false-fire on healthy hulls.
hook.Add( "EntityTakeDamage", "contention_heli_riderdeath", function( target, dmginfo )
	if not SERVER or not IsValid( target ) or not target:IsPlayer() then return end
	local att = dmginfo:GetAttacker()
	if not IsValid( att ) or att:GetClass() ~= "contention_veh_heli" then return end
	if att:GetNWFloat( "con_vhp", -1 ) > 0 then return end
	if dmginfo:GetDamage() < 1000 then return end
	-- the sweep fires per rider; Kill() is deterministic regardless of
	-- what any downstream channel does with the damage. Priority 100:
	-- same head-of-chain placement the blast hook argues for - a hook
	-- that returns true for the rider before us eats this call sight
	-- unseen
	target:Kill()
end, 100 )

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

local function isGunnerSeat( seat )
	return IsValid( seat ) and ( seat:GetNWString( "con_role", "" ) == "gunner"
		or seat:GetNWFloat( "con_seatnum", 0 ) == 2 )
end

-- Apply poses immediately before drawing so hull rotation between network
-- updates is reflected in the turret. Missing pose names are harmless to the
-- engine; the shipped helicopter model defines both parameters.
function ENT:UpdateGunnerPose()
	local pitch, yaw = 0, 0
	if self:GetNWBool( "con_heli_gunoccupied", false ) and self:GetNWBool( "con_heli_aimvalid", false ) then
		local aim = self:WorldToLocalAngles( self:GetNWAngle( "con_heli_gunaim", self:GetAngles() ) )
		pitch = math.Clamp( -math.NormalizeAngle( aim.p ), -90, 20 )
		yaw = math.Clamp( math.NormalizeAngle( aim.y ), -40, 40 )
	end
	self:SetPoseParameter( "weapon_yaw", yaw )
	self:SetPoseParameter( "weapon_pitch", pitch )
	self:InvalidateBoneCache()
end

-- Hide only the occupied helicopter for the local first-person gunner. The
-- server entity and every other viewer continue rendering normally.
function ENT:Draw()
	local ply = LocalPlayer()
	local seat = IsValid( ply ) and ply:GetVehicle() or nil
	if isGunnerSeat( seat ) and seat:GetNWEntity( "CombineVehicleParent" ) == self then return end
	self:UpdateGunnerPose()
	self:DrawModel()
end

-- The pilot keeps the orbit view; the gunner looks from the cannon mount.
-- Both use the same smoothed aim and server uplink as the vehicle weapons.
hook.Add( "CalcView", "contention_heli_3rdperson", function( ply, pos, ang, fov )
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat:GetNWEntity( "CombineVehicleParent" )
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return end
	if isGunnerSeat( seat ) then
		local aim = CON.VehicleViewAim( ply, seat, body )
		return { origin = body:LocalToWorld( body.CannonMuzzle ), angles = aim, fov = fov, drawviewer = false }
	end
	return CON.VehicleOrbitView( ply, "contention_veh_heli", 280, 46, fov )
end )

end -- CLIENT
