AddCSLuaFile()

-- ============================================================================
-- Combine Hunter-Chopper (2 seats: pilot and gunner). Standalone SENT.
--
-- Architecture:
--   * The entity is a standalone animated SENT with no `ENT.Base` (see the
--     `ENT.Base` note below). It is spawnable in "Combine Vehicles".
--   * One base physics prop (`models/combine_helicopter.mdl`) parents the
--     `prop_vehicle_prisoner_pod` seats through `ENT:CreateSeat` ->
--     `self.Pods`.
--   * `ENTITY:Think` controls movement with direct `SetVelocity` and
--     `SetAngles` calls on the physics object. This is the pattern that the
--     two shipped vehicles use. Build 18 used a motion controller, but it did
--     not control the hull. The live report was "can't drive / can't fly".
--     The hull yaw and pitch follow the pilot's uploaded camera heading
--     (`seat.con_aim`). The APC-owned `contention_setvehaim` receiver stores
--     that heading. The code never uses the replicated eye. The server eye is
--     the hull-composed pointer, so following it feeds the hull rotation back
--     into itself. The live report was: entering the pilot seat spun the
--     helicopter.
--   * Known issue 9 (Frostbite model): a helicopter on its gear is a physics
--     object under gravity. `Think` does not author movement. The engine
--     rests the skids and sleeps the hull. Explosions and props move it like any
--     other body. If no pilot is present at speed, the hull is a real
--     rigidbody that the engine controls. The engine keeps the attitude and
--     momentum. At lower speed, the authored craft controls the hull with
--     rotor spool-down. Lift decays over `FLIGHT.spoolDown`, the hull glides
--     on air drag, and the nose moves down in a slow pendulum. Impacts use
--     collision math (`ENT:PhysicsCollide`). A contact grounds a soft arrival
--     and damages a hard arrival by normal impact speed times orientation.
--     Upright gear-area landings are more tolerant. A tilted landing costs
--     about 2.5 times more, and a flipped landing costs about 4 times more.
--     Takeoff uses `IN_JUMP` under a pilot. Boarding again spools the rotor
--     up before full climb returns. Exited riders inherit the full hull
--     velocity and receive a short collision grace. A flown hull that stands
--     empty for `FLIGHT.abandonTime` explodes to free its spawner.
--   * `ENTITY:Think` contains the weapons and think services. The pilot has a
--     third-person orbit view. The gunner has a first-person cannon-mount
--     view. The code does not draw seated player models. The live report was:
--     "you dont have to render the playmodels when inside of a vehicle".
--   * Weapons: the pilot fires rockets (`IN_ATTACK`, `rpg_missile` from the
--     nose muzzle). The live request was to replace the pilot's cannon with
--     rockets. The gunner keeps the airboat cannon (`IN_ATTACK`) and fires a
--     TV-guided missile (`IN_ATTACK2`) that the gunner steers with the
--     mouse from the missile's own camera. The belly mines were removed at
--     the user's request (build 243).
--   * Self-repair: a hull that takes no damage for `SELF_REPAIR_DELAY`
--     seconds repairs itself at `SELF_REPAIR_RATE` of its maximum health per
--     second until it is full or hit again.
--   * Number keys 1 and 2 switch seats through `GM:PlayerButtonDown`.
--   * Exiting players move outside the hull (`PlayerLeaveVehicle`). They
--     inherit the full hull velocity at the exit frame and receive a short
--     hull-collision grace (`ShouldCollide`, about 0.4 seconds) so the hull
--     cannot bump its own ejectee in midair.
--
-- Content provenance (verified against the VPK files on this installation):
--   * `models/combine_helicopter.mdl` is in GMod's `hl2_misc_dir.vpk`. The
--     model has the looping "idle" sequence (string scan). `ResetSequence`
--     ("idle") therefore cannot fail here.
--   * The pod script `scripts/vehicles/prisoner_pod.txt` and the model
--     `models/vehicles/prisoner_pod_inner.mdl` are in
--     `garrysmod_dir.vpk`.
--   * Rotor and cannon audio use raw `.wav` paths. The sound scripts for
--     `NPC_Combine_Copter.*` are not in the packs on this installation.
--     `vehicles/chopper_rotor2.wav` and
--     `weapons/airboat/airboat_gun_energyN.wav` are raw files on disk. Raw
--     paths play without sound scripts. The previous loop
--     `"ambient/rotor_blade_loop1.wav"` is not on disk and never played.
--   * Pilot rocket audio uses sound script names, not raw `.wav` calls.
--     "Weapon_RPG.Single" is in
--     `scripts/sounds/hl2_game_sounds_weapons.txt`, and "Missile.Ignite" is
--     in `scripts/sounds/hl2_game_sounds_items.txt`. Both files are in
--     `garrysmod_dir.vpk` (verified on this installation). This is the same
--     launcher that the APC uses.
--
-- Edit the offset tables below to move the seats, exits, and camera.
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

-- Flight tuning. The piloted state uses the authored chase. The unpowered
-- state adds rotor spool-down and passive control. Arrivals use collision
-- calculations.
local FLIGHT = {
	maxSpeed = 640,		-- u/s forward
	reverse = 330,		-- u/s backward
	strafe = 340,		-- u/s sideways (IN_MOVELEFT/MOVERIGHT strafe)
	climb = 330,		-- u/s vertical (IN_JUMP / IN_DUCK)
	descendCap = -80,	-- unmanned gentle sink limit, reached after spool-down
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
	impactWallMult = 0.28,	-- x: wall-hit damage multiplier on top of the attitude multiplier (build 96 calibration from the measurement: two full-speed wall impacts were a kill; a 640 face now costs ~450 of 1000, mid ~260)
	impactSkidMult = 1,	-- x: upright contact outside the gear-landing envelope
	gearLandingSpeed = 480, -- u/s normal speed: upright gear-area touchdown is free below this
	gearLandingDmgPerU = 1.5, -- hp/u above the gear landing threshold; extreme impacts still destroy
	impactTiltMult = 2.5,	-- x: nose / side / tilted impact (0..0.7)
	impactFlopMult = 4,	-- x: upside-down impact (<= 0)
	crashDmgPerU = 4,	-- hp per u/s of NORMAL impact beyond impactSpeed (ratio-matched to the spec: hover pancake ~150hp = light, 400-normal nose/side hit ~1000 = disabled-zone, 550+ dives/wall slams destroy)
	-- BURN CLIMB LIMIT (build 98 live: "flames lit - starts wiggling, actually a
	-- good addition, also restrict the climb speed at that state"): a burning
	-- hull has a deliberate climb limit. The code adds a slow sine wander on
	-- top of the chase attitude. The wander is deterministic and does not
	-- depend on engine fire-entity behavior. The accidental wobble varied with
	-- the map and conditions; this value is tunable. The wander never writes
	-- to the pilot aim state, so it cannot affect the chase or the unmanned
	-- descent.
	burnClimbMult = 0.45,	-- x: IN_JUMP climb power while the hull burns (descent keeps full authority)
	burnWobbleDeg = 2.5,	-- deg: burn wobble amplitude on pitch/yaw/roll
	burnWobbleHz = 0.38,	-- Hz phase rate of the wobble
	abandonTime = 55,	-- s: an empty flown hull standing here is destroyed
	yawRate = 150,		-- deg/s max rate the yaw follows the pilot's mouse deltas
	pitchRate = 110,	-- deg/s max rate the pitch follows the pilot's look deltas
	pitchMax = 55,		-- deg hull pitch clamp (a hover aircraft, not a looping plane)
	velGain = 2.8,		-- velocity convergence per second
	antiGravity = 640,	-- hover-hold clamp reference (see the airborne authoring)
	visRollMax = 14,
}

local ROTOR_SND = "vehicles/chopper_rotor2.wav"
local DAMAGED_ALARM_SND = "npc/attack_helicopter/aheli_damaged_alarm1.wav"
local CRITICAL_ALARM_SND = "npc/attack_helicopter/aheli_crash_alert2.wav"
local DAMAGED_HP_FRAC = 0.50
local CRITICAL_HP_FRAC = 0.25
local CANNON_WAVS = { "weapons/airboat/airboat_gun_energy1.wav", "weapons/airboat/airboat_gun_energy2.wav" }
-- Match the APC's heat, cooling and vent penalty; the helicopter retains its
-- own faster 0.11-second firing cadence.
local CANNON_HEAT_PER_SHOT = 0.075
local CANNON_HEAT_DECAY = 0.25
local CANNON_VENT_LOCKOUT = 3.75

-- TV-guided missile (gunner `IN_ATTACK2`). The gunner's camera rides the
-- missile, and the mouse steers it: the server turns the missile toward the
-- gunner's uploaded camera direction (`seat.con_tvaim`, unclamped by the
-- turret gimbal) at a limited rate. One missile flies at a time; the cooldown
-- starts when it detonates or burns out.
local TV_MISSILE_SPEED = 776	-- u/s, constant (build 247: 647 + 20%)
local TV_MISSILE_TURN = math.rad( 95 )	-- max turn per second
local TV_MISSILE_LIFE = 12	-- s of flight before it self-destructs
local TV_MISSILE_COOLDOWN = 8	-- s after detonation before the next launch
local TV_MISSILE_DAMAGE = 250
local TV_MISSILE_GRACE = 0.35	-- s non-solid after launch so it clears the hull
local TV_MISSILE_MUZZLE = Vector( 150, 0, -105 ) -- under the belly, clear of the mesh

-- Self-repair (build 243 request): no damage for 45 seconds starts it.
local SELF_REPAIR_DELAY = 45
local SELF_REPAIR_RATE = 0.025	-- fraction of max health per second

-- Pilot rocket audio: verified sound SCRIPT names - "Weapon_RPG.Single" is
-- keyed in scripts/sounds/hl2_game_sounds_weapons.txt and "Missile.Ignite"
-- in scripts/sounds/hl2_game_sounds_items.txt, both shipped in
-- garrysmod_dir.vpk (verified on this install). Same launcher the APC runs.
local ROCKET_WAV = "Weapon_RPG.Single"
local ROCKET_IGNITE = "Missile.Ignite"
-- Detonation damage seed for the Lua-spawned `rpg_missile`. `ents.Create`
-- bypasses `C++ CRPG::CreateRocket`, which seeds `sk_plr_dmg_rpg`. A missile
-- without `m_flDamage` detonates at zero damage. It then causes no damage to
-- any object ("does no damage at all at any object", build 64 live report on
-- the handheld SWEP). The same seed rule applies to the vehicle rigs. The
-- known-issue entry for the helicopter RPG and the related "no damage to the
-- APC" chain (builds 91 to 94) came from this branch. The damage handler, the
-- blast movement, and the knockback all stop on `dmg <= 0` before they act.
-- 200 is the engine default for `CMissile` and matches the handheld RPG.
local ROCKET_DAMAGE = 200

-- Rocket muzzle, LOCAL to the hull, clear of the physics mesh. The parsed
-- `combine_helicopter.mdl` hull extents end at x 409.5 (the mesh nose). The
-- old source `Vector(170,0,-8)` was about 240 units inside the fuselage, so
-- the missile detonated on the hull at spawn (live report "rockets explode
-- right before being shot", the same failure as the mines that stayed on the
-- hull). 470 puts the muzzle about 60 units ahead of the mesh. `FireCannon`'s
-- source needs no such clearance because `FireBullets` excludes the shooter,
-- but physical projectiles do not.
local ROCKET_MUZZLE = Vector( 470, 0, -8 )
-- Launch limit: a missile fired into the rear arc would cross the fuselage and
-- detonate on it. A fixed nose tube only serves the forward half-space. The
-- code skips steeper launches and does not start the cooldown.
local ROCKET_GATE = 0.4 -- dot( aim, hull nose ) floor (about 66 degrees off the nose)

if SERVER then

-- Seat switching key map (shared with PlayerButtonDown below). Two keys:
-- this hull has exactly two pods (pilot + gunner); Pods[3..5] never exist,
-- so the old 1-5 map's extra keys were guarded no-ops.
local SEAT_KEYS = { [KEY_1] = 1, [KEY_2] = 2 }

-- Ejection no-collide table: the key is the ejecting player. `parts` is every
-- solid of the rig that the ejectee must pass through. The table is declared
-- here so the Think pre-arm below and the `PlayerLeaveVehicle` code further
-- down use one table. `HELI_EJECT_GRACE` (1.4 seconds) covers the descent of a
-- ballistic hull past its former rider. The vehicle can hit the rider after
-- the grace period.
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

-- Shared camera uplink: the shooter's client renders the crosshair that its
-- orbit camera follows, so the server must receive the true aim from the
-- client. Networked variables written on the client do not reach the server
-- (the build 24 probe read 0.0 0.0 back). This network channel therefore
-- carries the aim. The receiver belongs to `contention_veh_apc`.
-- `net.Receive` uses the last registered handler, and the helicopter loads
-- later, so a duplicate receiver here would replace the APC receiver. That
-- receiver stores `seat.con_aim` for both vehicles and publishes the gun-rig
-- aim. One receiver has one owner. This file only registers the network
-- string after the check, and the flight chase below reads `seat.con_aim`.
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
		-- Gravity starts off for at most one tick. The first Think owns
		-- gravity for each state: grounded and passive-unmanned use gravity
		-- ON; piloted and slow-authored use gravity OFF. `SetGrounded` no
		-- longer changes gravity, so no state leaves it unset.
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
	self.criticalAlarmSound = nil
	self.criticalAlarmOn = false
	self.nextDamageAlarm = 0
	self.conBoardT = nil -- last mount REQUEST stamp (the audio bridge reads it)
	self.nextShot = 0
	self.cannonHeat = 0
	self.cannonLockedUntil = 0
	self.heatBookedPod = nil
	self.nextTV = 0
	self.tvMissile = nil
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
		-- hot-reloaded hulls; do not reset a sequence that already advances here.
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

-- Rider kill (known issue 11): every player seated in this hull's pods dies
-- when the hull dies. The call is 10000 blast damage, the same call that
-- `CON.Vehicles.Explode` uses on the same paths. The pods already carry the
-- `con_vehicle` backlink (`CreateSeat`), so the kill loop in `sv_vehicles.lua`
-- should catch them. The reported case is riders that survive a destroyed
-- helicopter. The damage handler has three removal paths, and this network
-- handler covers two of them without changes to the read-only
-- `sv_vehicles.lua`:
--   * Think check: health reaches 0 through a path that never calls
--     `Explode` (the network float is mirrored without the damage handler).
--     The alive check makes this path idempotent, and it runs every frame
--     while the hull exists.
--   * OnRemove check: the hull is removed out-of-band while it is still live
--     in the registry (engine-side destruction, the case that the gamemode
--     death watch only logs). Round cleanup is excluded by design:
--     `CON.Vehicles.Cleanup` clears the registry entry before `Remove()`, so a
--     live entry here is always an unplanned removal.
local function KillPodRiders( ent )
	for _, pod in ipairs( ent.Pods or {} ) do
		local occ = IsValid( pod ) and pod:GetDriver() or nil
		if IsValid( occ ) and occ:Alive() then
			CON.Damage( occ, 10000, ent, ent, DMG_BLAST )
		end
	end
end

-- GROUNDED <-> FLIGHT transition (known issue 9, Frostbite model). A grounded
-- hull is a physical resting hull: gravity ON, and the code does not author
-- movement. The engine controls rest, overlap resolution (the build 84
-- spawn-clip defect ended here), and sleep. Outside forces move it like any
-- body. A flight hull is the authored kinematic craft with gravity OFF.
-- Entering the grounded state sets the arrival velocity to zero, so the engine
-- receives a hull to rest, not a projectile to bounce. Leaving the grounded
-- state applies the authored chase to the real pose, because the engine may
-- have rotated the hull while it was physical (uneven deck, slopes, knocks).
function ENT:SetGrounded( grounded )
	if self.conGrounded == grounded then return end
	self.conGrounded = grounded
	local phys = self:GetPhysicsObject()
	if not IsValid( phys ) then return end
	-- Gravity is not changed here. The per-tick state logic in `Think` owns it:
	-- grounded and passive-unmanned use gravity ON; piloted and slow-unmanned
	-- use gravity OFF. Velocity is not set to zero either. A grounding that
	-- occurs on a real contact already had the impact absorbed by the solver,
	-- so the engine receives the remaining motion (a settling glide or a
	-- slide), not a fixed body.
	if grounded then
		print( "[Contention] Helicopter grounded - on the gear, engine physics owns it (known issue 9)." )
	else
		-- Apply the chase to the real pose, yaw and pitch. The engine may
		-- have rested the hull at a tilt (dead-wreck attitude, uneven ground).
		-- An `aimPitch` of 0 would set the nose level on the first airborne
		-- tick. The chase instead starts from the physical pose of the hull
		-- and continues from there.
		self.aimYaw = self:GetAngles().yaw
		self.aimPitch = math.Clamp( math.NormalizeAngle( self:GetAngles().pitch ), -FLIGHT.pitchMax, FLIGHT.pitchMax )
		print( "[Contention] Helicopter airborne - engine physics or the authored state owns it (known issue 9)." )
	end
	phys:Wake()
end

-- Per-frame logic: movement first (`Think` kinematics, the pattern that this
-- hull uses). Build 18 used a motion controller, but the hull did not respond
-- to input because returned motion data applies only with a SIM flag above
-- `SIM_NOTHING`, and manual velocity and angle changes inside
-- `PhysicsSimulate` never controlled the hull. Then engine audio and the
-- weapons: the pilot fires rockets (`IN_ATTACK`), and the gunner keeps the
-- cannon (`IN_ATTACK`) and the TV-guided missile (`IN_ATTACK2`).
function ENT:Think()
	-- Only the explicit server FrameAdvance below owns sequence advancement.
	self.AutomaticFrameAdvance = false

	self:NextThink( CurTime() )
	local dt = FrameTime()
	if dt <= 0 then return true end
	local now = CurTime()

	-- Death check (known issue 11): a hull at or below zero health kills its
	-- riders first. The normal damage handler already does this inside
	-- `Explode`; this code covers only the paths that never reach `Explode`.
	if self:GetNWFloat( "con_vhp", 1 ) <= 0 then
		KillPodRiders( self )
	end

	-- Burn band (known issue 6): the hull ignites below 25% health and
	-- extinguishes when a weld raises health above that value. The flames
	-- apply damage through the vehicle health hook, so a burning hull loses
	-- health until it dies or is repaired. This hull does not add a new damage
	-- model or an engine fire.
	CON.VehicleBurn( self, self:GetNWFloat( "con_vhp", -1 ), self:GetNWFloat( "con_vhpmax", 1500 ) )
	self:UpdateSelfRepair( now, dt )

	local pilot = self:GetOccupant( 1 )
	local gunner = self:GetOccupant( 2 )
	local phys = self:GetPhysicsObject()
	-- Alive state matters: a dead player in the pilot pod is not a pilot. The
	-- hull loses power on the tick that its pilot dies (Frostbite: the engine
	-- stops when the seat is empty).
	local pilotLive = IsValid( pilot ) and pilot:Alive() or false
	-- Burn state for the climb limit: the limit uses the actual flame state
	-- (`IsOnFire`), not the health fraction. A hull welded above 25% is
	-- extinguished and immediately loses the climb limit.
	local burning = self:IsOnFire()

	-- EJECTION GRACE PRE-ARM (build 99 live: the ejected player still
	-- collided). The grace used to start only when the engine pod exit
	-- transaction finished, so the first separation ticks had no grace. Every
	-- live occupant now refreshes the grace while seated. The pair has the
	-- grace from the first seated tick, so the unseat (our early `KEY_E` bail
	-- or the engine exit) starts with the grace active. The rules refresh only
	-- when a grace starts (a seated pair already had the rules changed on that
	-- grace). On every other tick, only the expiry extends.
	for _, pod in ipairs( self.Pods or {} ) do
		local occ = IsValid( pod ) and pod:GetDriver() or nil
		if IsValid( occ ) and occ:Alive() then
			local g = EJECT_GRACE[ occ ]
			if not g or g.body ~= self then
				EJECT_GRACE[ occ ] = { body = self, expiry = now + HELI_EJECT_GRACE, parts = RigParts( self ) }
				occ:CollisionRulesChanged()
				self:CollisionRulesChanged()
			else
				g.expiry = now + HELI_EJECT_GRACE
			end
		end
	end

	-- PILOT TRANSITIONS (bail and board). The bail starts the spool-down
	-- clock (lift decays over `FLIGHT.spoolDown`). The spool-up window starts
	-- again only after a real board. The rotor is a hull state, not a seat
	-- state. A seat swap (build 96 live: pilot -> gunner -> pilot restarted
	-- the audio and removed the climb) crosses a 1-tick vacancy and must not
	-- restart the window. Only a vacancy of 0.6 seconds or more (the
	-- `conOccupiedUntil` stamp) is a new rotor start. The board branch also
	-- applies the chase to the real pose, because the engine may have rotated
	-- the hull while it ran without a pilot (spool state, blast, uneven deck).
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

	-- Abandonment cleanup (Frostbite post-crash rules): a flown hull that
	-- stands empty (both seats) and on its gear for `FLIGHT.abandonTime` is
	-- destroyed so its spawner can continue the respawn cycle. A fresh
	-- spawn-marker hull never starts this timer (`conHadPilot` check), and an
	-- occupant in either seat keeps the hull alive.
	local bothEmpty = not anyOccupant
	-- The flown state uses `conHadPilot` or the bail clock. On the tick that a
	-- pilot dies, the alive flag has already changed (the transition block
	-- above). `conBailT` records the flown state for the grounded hull of a
	-- sniped pilot.
	if bothEmpty and not self.conAbandon and ( self.conHadPilot or self.conBailT ) and self.conGrounded then
		self.conAbandon = now + FLIGHT.abandonTime
	elseif not bothEmpty then
		self.conAbandon = nil
	end
	if self.conAbandon and now >= self.conAbandon then
		print( "[Contention] Helicopter abandoned - freed its spawner (known issue 9)." )
		CON.Vehicles.Explode( self, "abandoned" )
		return true
	end

	-- GROUNDED / FLIGHT (known issue 9, Frostbite model). A grounded
	-- helicopter is a physics object under gravity with no Lua authoring. The
	-- engine rests the skids and sleeps the hull. Outside forces (explosions,
	-- props) move it like any body. The code owns gravity per tick and per
	-- state below, never in `SetGrounded`. In the air, a piloted hull uses the
	-- authored flight chase. An unmanned hull uses rotor spool-down: a fast
	-- hull becomes a real rigidbody (gravity on, no authoring), and a slow
	-- hull stays authored while the rotor slows (glide drag, increasing sink,
	-- pendulum nose-over). Impacts use contact calculations in
	-- `ENT:PhysicsCollide`: a contact grounds the hull and applies damage by
	-- normal impact speed times hull attitude. The old arrival split by speed
	-- at the gear band is gone.

	-- Rotor spool clock: `conBailT` starts at the pilot-loss edge above.
	-- Remaining lift falls from 1 to 0 across `FLIGHT.spoolDown`. A hull with
	-- no bail record is either under a live pilot (rotor at full power; the
	-- piloted branch never reads this value) or was never piloted. A
	-- spawn-marker hull that moves without a pilot does not start a bail edge,
	-- and a hull that never turned its rotor has no lift to lose.
	local spoolT, lift
	if self.conBailT then
		spoolT = math.Clamp( ( now - self.conBailT ) / FLIGHT.spoolDown, 0, 1 )
		lift = 1 - spoolT
	else
		spoolT = 1
		lift = 0
	end

	if IsValid( phys ) then
		-- Landing gear calibration (one print): the gear plane depth below the
		-- physics origin. Fixed bands could not match a rested hull, and the
		-- probe must reach past the landing plane at any spawn height.
		if not self.conFloorBand then
			local gearDepth = math.max( -self:OBBMins().z, 1 )
			self.conGearDepth = gearDepth
			-- The ground band changed in build 90 (live: "nose keeps touching
			-- the ground and bumping, never lands"). The band is no longer the
			-- origin height above the deck. That value is correct only for a
			-- level hull, and any tilt passed it. A 25-degree nose-down hull
			-- touches the deck about 50 units above the level rest plane, so it
			-- grounded for one tick and ungrounded the next and bumped without
			-- end. The band is now a small deck-gap tolerance against the
			-- actual lowest world point of the hull. `nearFloor` therefore
			-- stays true at any attitude after the hull touches its ground.
			self.conFloorBand = 8
			self.conProbeDepth = gearDepth + 120
			print( string.format( "[Contention] Helicopter landing calibration: gear depth %.0f, deck-gap band %.0f, probe %.0f.",
				gearDepth, self.conFloorBand, self.conProbeDepth ) )
		end

		local pos = self:GetPos()
		local floor = util.TraceLine( {
			start = pos,
			endpos = pos - Vector( 0, 0, self.conProbeDepth ),
			filter = podFilter( self ),
			mask = MASK_SOLID_BRUSHONLY,
		} )
		-- The near-ground check uses the actual lowest world point of the
		-- hull (the bottom of the rotated OBB) against the deck. This value is
		-- correct at any attitude. The old origin-height band reported "floor
		-- close" only for level hulls and removed every tilted contact from its
		-- own grounding one tick later (the build 89 bump loop).
		local hullBottom = self:WorldSpaceAABB()
		local nearFloor = floor.Hit and ( hullBottom.z - floor.HitPos.z ) <= self.conFloorBand

		-- Spawn check (known issue 9) and spawn-surface snap (build 88, live
		-- "still spawns in below the map geometry"). The engine owns a
		-- grounded hull, but a hull that spawns into deck brush can become
		-- stuck. Static contact does not reliably lift a 2400-mass body out.
		-- Before hand-over, the code places the hull on the rest plane measured
		-- from the same floor trace (origin = surface + gear depth). The engine
		-- therefore receives a hull that touches the ground, not a hull that is
		-- below it. A trace that starts inside solid reports the start point as
		-- its hit. In that case, the snap lifts the hull by one full gear depth,
		-- which clears a shallow deck overlap in the correct direction. A
		-- marker on clear ground needs no correction and stays in place.
		if self.conGrounded == nil then
			if nearFloor then
				local restZ = floor.HitPos.z + self.conGearDepth
				if pos.z < restZ - 2 then
					self:SetPos( Vector( pos.x, pos.y, restZ ) )
				end
			end
			self:SetGrounded( nearFloor )
		end

		-- Grounded upkeep: the code owns gravity here for each tick (grounded =
		-- normal resting engine physics; `SetGrounded` no longer changes it).
		-- Climb under power (`IN_JUMP`) is the only authored exit. If the hull
		-- leaves the ground (blast movement, slope slide), the airborne flow
		-- continues.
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
				-- WASD drives, and jump or duck climbs. Hull yaw and pitch
				-- follow the pilot's uploaded camera heading (`seat.con_aim`
				-- over the `contention_setvehaim` network channel). The code
				-- limits the turn rate, and the nose stops where the camera
				-- looks. A quick turn and release completes the movement. The
				-- setpoint must be the uploaded camera angle, not the
				-- replicated eye. The build 24 probe proved that the server eye
				-- is the hull-composed pointer (eye delta equals hull delta to
				-- 0.1 degree with the mouse static and aim-in-hull pinned).
				-- Following it creates a moving setpoint that feeds the hull
				-- rotation back into itself (the build 24 regression: "spins
				-- again and turns toward the ground"). With no upload yet (a
				-- freshly mounted seat), the hull holds its heading. The code
				-- never uses the composed eye as a fallback; that shape spun in
				-- the build 20 era.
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
				-- Vertical authority increases: a new board (a bail that
				-- reverses, the gunner seat swap) increases climb from 0 to
				-- full over `FLIGHT.spoolUp`. Full thrust waits for the rotor
				-- (Frostbite spool-up window). During the ramp, a departing
				-- hull with `JUMP` held loses altitude at the band without
				-- re-grounding (the contact check below accepts `JUMP`).
				local spoolFactor = 1
				if self.conSpoolUp then
					spoolFactor = math.Clamp( 1 - ( self.conSpoolUp - now ) / FLIGHT.spoolUp, 0, 1 )
				end
				-- BURN CLIMB LIMIT (build 98 live: "flames lit ... also
				-- restrict the climb speed at that state"): a burning hull
				-- loses most of its climb power. Descent keeps full authority
				-- on purpose so the limit does not trap the pilot in the air.
				-- The descent escape stays unrestricted.
				if burning and liftIn > 0 then
					liftIn = liftIn * FLIGHT.burnClimbMult
				end
				targetVel.z = liftIn * FLIGHT.climb * spoolFactor

				-- There is no arrival check here (build 89). Deck contact,
				-- however fast, resolves in `ENT:PhysicsCollide`, which
				-- applies grounding and impact damage for piloted and unmanned
				-- hulls. `IN_JUMP` keeps a touch contact-free (the hull powers
				-- out of it), and a controlled `IN_DUCK` descent can still land
				-- hard without a crash.
			else
				-- UNMANNED (Frostbite spool-down, build 89): lift decreases
				-- over `spoolDown` (the clock at the top of `Think`). The code
				-- selects the state from the current speed every tick. A fast
				-- bail gives the engine a real rigidbody. A slow bail keeps the
				-- authored glide until the rotor stops.
				local speed = vel:Length()

				-- PASSIVE vs GLIDE (build 97 live: "swapping seats from pilot
				-- to gunner at top speed immediately rotates the hull into the
				-- free falling", and "after doing that for a couple of times
				-- makes the hull wiggle again"). The raw rigidbody hand-off
				-- runs only for a hull with no live occupant in either seat. A
				-- seat swap leaves an occupant in the gunner seat. If that hull
				-- goes to the engine, a 2400 kg fuselage under gravity with no
				-- steering tumbles on the exit tick. Every return trip then
				-- starts from a ballistic gap and applies the stale pre-swap
				-- setpoint to the tumbled real pose. The result is a snap and
				-- fight on each round trip (the returning wiggle). Health was a
				-- suspect and is not connected: `con_vhp` feeds the burn band
				-- (`Ignite`/`Extinguish` and damage), the rider-death check, and
				-- messages only. No physics code reads it. An occupied hull uses
				-- the authored spool-down glide below instead: gravity off, drag
				-- decay, increasing sink. This is the same gentle descent that a
				-- hover bail gets, so a pilot who re-boards finds an untumbled,
				-- still-authored hull (no angle snap, and the climb clock stays
				-- at full power).
				if speed > FLIGHT.passiveSpeed and not anyOccupant then
					-- PASSIVE: above rotor flight speed, this is a plain
					-- rigidbody that the engine controls. Gravity is ON, and
					-- the code does not author movement (`targetVel` stays nil,
					-- which skips the motion block below: no `SetVelocity`, no
					-- `SetAngles`, no steering). Blast movement and prop pushes
					-- act on it like any real body, and the remaining rotor lift
					-- applies as a center impulse while it lasts.
					phys:EnableGravity( true )
					self.conPassive = true
					targetVel = nil
					if lift > 0 then
						phys:ApplyForceCenter( Vector( 0, 0, FLIGHT.antiGravity * lift * phys:GetMass() * dt ) )
					end
				else
					-- SLOW: below rotor flight speed, the hull returns to the
					-- authored glide with gravity OFF while the rotor slows.
					-- Horizontal momentum decays on air drag. The sink increases
					-- from zero to `descendCap` across the spool (a hover bail
					-- floats first, then sinks gradually). A diving attitude adds
					-- its own descent, and a hull with no stabilizer moves its
					-- nose down in a slow pendulum toward `tipCap`. (Use a fresh
					-- `Vector`; never write components to the shared
					-- `vector_origin` global.)
					phys:EnableGravity( false )
					if self.conPassive then
						-- Passive -> slow hand-off: the engine may have tumbled
						-- the hull with real torque while it flew as a
						-- rigidbody. The authored chase applies to the real
						-- pose; otherwise the next `SetAngles` here would move
						-- the hull from its tumbled attitude to a stale authored
						-- attitude (an instant rotation).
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
						-- The pendulum applies only to a hull that is actually
						-- falling: use the real sink speed as the condition.
						-- The authored gentle ramp never crosses `tipFall`, so a
						-- hover bail descends level and lands on its skids
						-- (Frostbite soft landing) instead of sinking nose-down
						-- and pushing its front corner through the deck plane.
						-- Dive-fed and passive-falling hulls cross the threshold
						-- and move the nose down as designed.
						if -vel.z > FLIGHT.tipFall and self.aimPitch < FLIGHT.tipCap then
							self.aimPitch = math.Approach( self.aimPitch, FLIGHT.tipCap, FLIGHT.tipRate * dt )
						end
					end
				end

				-- ARRIVALS use contact calculations now. The gear band probe
				-- does not measure speed. `ENT:PhysicsCollide` applies
				-- grounding and impact damage for every arrival. One authored
				-- tie-break remains: a fully spooled-down hull that stays inside
				-- the gear band with no new contact (it sank to a stop just
				-- above the rest plane) grounds normally instead of hovering
				-- under a dead rotor.
				if nearFloor and spoolT >= 1 and speed < FLIGHT.impactSpeed then
					self:SetGrounded( true )
				end
			end

			-- Authored motion runs only while the hull is still airborne this
			-- tick (the arrival branches above can ground the hull) and only
			-- when the state authored a setpoint. The passive-unmanned hull
			-- leaves `targetVel` nil and skips this block because the engine
			-- owns that body.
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

				-- Roll is cosmetic. The chase above controls both yaw and the
				-- actual hull pitch. The burn climb limit adds a slow sine
				-- wander on top of the attitude. The wander is additive and
				-- never writes to the pilot aim state, so it cannot affect the
				-- chase, the velocity authoring, or the unmanned descent.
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

	-- Engine and rotor loop: starts when any live occupant is seated. The old
	-- check used only the pilot (live report, known issue 25: a gunner who
	-- boarded a pilotless hull heard nothing, and the pilotless hull's
	-- spool-down had already stopped the sound). A gunner-only board now runs
	-- the same spool-up recovery as a pilot board. A dead player in a pod
	-- counts as no occupant. On a bail, the sound spools down: the pitch falls
	-- with the remaining rotor lift (Frostbite engine cutoff and spool-down)
	-- instead of stopping on the exit frame. The sound stops when the decay
	-- finishes or the last live occupant leaves.
	-- Seat-change bridge (build 95 live: pilot -> gunner -> pilot restarted
	-- the audio): the loop continues through a 0.6-second occupancy gap. The
	-- `conOccupiedUntil` stamp is in the transitions block above and is shared
	-- with the rotor spool-up rule.
	-- MOUNT-REQUEST bridge (build 99 live report: a newly respawned helicopter
	-- sometimes did not produce engine sounds when a player entered the pilot
	-- seat). The gamemode owns the seating, and the Use handler's `con_board`
	-- stamp is the earliest request record. The engine seat transaction can be
	-- late because the SDK pod class is transactional by design (it has enter
	-- and exit animation code), so `GetDriver` can be late. The stamp feeds the
	-- same 0.6-second bridge that the seat swap uses. A mount that never
	-- completes decays through the existing Stop branch (a fresh hull has no
	-- bail record, lift is 0, and the loop stops).
	local audioLive = anyOccupant
		or ( self.conOccupiedUntil and now < self.conOccupiedUntil + 0.6 )
		or ( self.conBoardT and now < self.conBoardT + 0.6 )
	if not self.engineSound then
		self.engineSound = CreateSound( self, ROTOR_SND )
	end
	if audioLive then
		-- Board audio follows the rotor spool-up clock, the same window that
		-- the climb authority uses. Build 91 live report: entering a
		-- still-flying bailed hull played nothing. The sound object was alive at
		-- its spooled-down pitch (about 40, near silent) with no branch to
		-- recover it. Only a re-board after the full `Stop()` restored the
		-- pitch.
		local boardFactor = 1
		if self.conSpoolUp and now < self.conSpoolUp then
			-- Audible spool floor 0.3 (build 96 live: new boards read as "no
			-- audio at all"). The 0.05 floor kept them near silent for the
			-- whole 3-second ramp. The climb authority keeps its own full 0 to 1
			-- window.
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

	-- Cockpit damage alarms: one-shot klaxon between 25% and 50% health, and
	-- looped crash alert at or below 25% health while an occupant is aboard.
	local curHp = self:GetNWFloat( "con_vhp", -1 )
	local maxHp = math.max( self:GetNWFloat( "con_vhpmax", 1000 ), 1 )
	local hpFrac = curHp >= 0 and ( curHp / maxHp ) or 1
	local alarmLive = audioLive and curHp > 0
	local isCritical = alarmLive and ( burning or hpFrac <= CRITICAL_HP_FRAC )
	local isDamaged = alarmLive and not isCritical and hpFrac <= DAMAGED_HP_FRAC

	if not self.criticalAlarmSound and CreateSound then
		self.criticalAlarmSound = CreateSound( self, CRITICAL_ALARM_SND )
	end
	if isCritical then
		if self.criticalAlarmSound and not self.criticalAlarmOn then
			self.criticalAlarmSound:Play()
			self.criticalAlarmOn = true
		end
	elseif self.criticalAlarmOn then
		if self.criticalAlarmSound then self.criticalAlarmSound:Stop() end
		self.criticalAlarmOn = false
	end

	if isDamaged and now >= ( self.nextDamageAlarm or 0 ) then
		self.nextDamageAlarm = now + 1.8
		if self.EmitSound then self:EmitSound( DAMAGED_ALARM_SND, 78, 100 ) end
	end

	-- The idle sequence contains the main and tail rotor tracks. Its own
	-- cosmetic ramp follows the occupancy bridge, including gunner-only exits
	-- that do not start the flight system's pilot-bail clock.
	self.conRotorRate = math.Approach( self.conRotorRate or 0, audioLive and 1 or 0,
		dt / ( audioLive and FLIGHT.spoolUp or FLIGHT.spoolDown ) )
	self:UpdateRotorAnimation( self.conRotorRate, dt )
	self:UpdateGunnerAim( gunner )

	-- Weapons: the pilot fires rockets on `IN_ATTACK` from the pilot weapon
	-- pod (live request: replace the pilot cannon with rockets). The airboat
	-- cannon (`IN_ATTACK`) and the TV-guided missile (`IN_ATTACK2`) belong to
	-- the gunner seat.
	if IsValid( pilot ) and pilot:KeyDown( IN_ATTACK ) and now >= self.nextRocket then
		-- `FireRocket` consumes the cooldown only on a real launch, so an
		-- attempt into the rear arc costs no cooldown and can retry.
		self:FireRocket( pilot )
	end

	-- Cool and fire the cannon even across gunner-seat changes; heat belongs
	-- to the helicopter, not to an individual occupant.
	self:UpdateCannonHeat( gunner, now, dt )
	if IsValid( gunner ) and gunner:Alive() and gunner:KeyDown( IN_ATTACK2 )
		and now >= ( self.nextTV or 0 ) and not IsValid( self.tvMissile ) then
		self:FireTVMissile( gunner )
	end
	self:UpdateTVMissile( gunner, now, dt )

	if self.conGrounded and not anyOccupant and not burning and not self.engineOn
		and not self.criticalAlarmOn
		and ( self.conRotorRate or 0 ) <= 0 and ( self.cannonHeat or 0 ) <= 0
		and ( self.cannonLockedUntil or 0 ) == 0 and not IsValid( self.tvMissile )
		and not self.conRepairing then
		self:NextThink( now + 0.1 )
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
	-- The gunner flies the TV missile from its camera; the cannon holds fire
	-- until the missile ends (build 246 request).
	if liveGunner and gunner:KeyDown( IN_ATTACK ) and self.cannonLockedUntil == 0 and now >= self.nextShot
		and not IsValid( self.tvMissile ) then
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
	-- Check the launch arc first, before any side effects. Rear-arc attempts
	-- cost no cooldown (the `ROCKET_GATE` note has the geometry).
	if dir:Dot( self:GetForward() ) < ROCKET_GATE then return end

	local src = self:LocalToWorld( ROCKET_MUZZLE )

	-- Dumb-fire HL2 rocket: spawn, aim, launch. This is the same launcher that
	-- the APC uses; muzzle clearance follows the `ROCKET_MUZZLE` note.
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
	-- `m_flDamage` must be set after `Spawn` so an engine default cannot
	-- replace it. This is the same after-spawn rule that the handheld RPG
	-- documents (build 64, identical Facepunch reproduction). Without the
	-- value, every helicopter rocket detonated at zero damage. The damage
	-- handler, the friendly-blast movement, and the knockback all stop on
	-- `dmg <= 0`, so the known-issue entry for the helicopter RPG and the
	-- neutral-helicopter/APC chain came from this branch, not from a damage
	-- routing failure.
	rocket:SetSaveValue( "m_flDamage", ROCKET_DAMAGE )
	rocket:SetVelocity( dir * 3600 )
	rocket:EmitSound( ROCKET_IGNITE, 90, math.random( 98, 106 ) )
	self:EmitSound( ROCKET_WAV, 100, math.random( 92, 100 ) )
end

-- Self-repair: health that drops records the damage moment (every source,
-- including burn and crash damage, lowers `con_vhp`). After
-- `SELF_REPAIR_DELAY` quiet seconds the hull repairs itself through the
-- registry (`CON.Vehicles.Repair`, the welder's path) until it is full.
function ENT:UpdateSelfRepair( now, dt )
	local hp = self:GetNWFloat( "con_vhp", -1 )
	local maxHp = self:GetNWFloat( "con_vhpmax", 1 )
	if hp < 0 then return end
	if self.conRepairLastHp and hp < self.conRepairLastHp - 0.001 then
		self.conLastDamageAt = now
	end
	if self.conLastDamageAt == nil then self.conLastDamageAt = now end
	local repairing = hp > 0 and hp < maxHp and not self:IsOnFire()
		and now - self.conLastDamageAt >= SELF_REPAIR_DELAY
	if repairing and CON.Vehicles and CON.Vehicles.Repair then
		CON.Vehicles.Repair( self, maxHp * SELF_REPAIR_RATE * dt )
		hp = self:GetNWFloat( "con_vhp", hp )
	end
	self.conRepairLastHp = hp
	if self.conRepairing ~= repairing then
		self.conRepairing = repairing
		self:SetNWBool( "con_heli_repairing", repairing )
	end
end

-- Drive the missile's real flight velocity. `Entity:SetVelocity` on an
-- `rpg_missile` only feeds base velocity: the build 245 srcds probe saw it
-- fly off at 3500 u/s along its ignition heading and ignore every steer.
-- `SetLocalVelocity` (no parent, so the absolute velocity) held 575 u/s and
-- turned on command. The base velocity is cleared in the same call.
local function driveTVMissile( rocket, dir )
	rocket:SetAngles( dir:Angle() )
	rocket:SetVelocity( vector_origin )
	rocket:SetLocalVelocity( dir * TV_MISSILE_SPEED )
end

local function steerToward( cur, want, maxRad )
	local dot = math.Clamp( cur:Dot( want ), -1, 1 )
	local ang = math.acos( dot )
	if ang <= maxRad or ang < 0.0001 then return want end
	local t = maxRad / ang
	local v = cur * ( 1 - t ) + want * t
	if v:LengthSqr() < 0.0001 then return cur end
	v:Normalize()
	return v
end

function ENT:FireTVMissile( shooter )
	local dir = CON.SeatCrosshairDir( shooter )
	dir:Normalize()
	local rocket = ents.Create( "rpg_missile" )
	if not IsValid( rocket ) then
		print( "[Contention] Hunter-chopper: rpg_missile unavailable, TV missile skipped." )
		return false
	end
	local now = CurTime()
	rocket:SetPos( self:LocalToWorld( TV_MISSILE_MUZZLE ) )
	rocket:SetAngles( dir:Angle() )
	rocket:SetOwner( shooter ) -- kill credit
	rocket:Spawn()
	-- Same after-spawn damage seed as the pilot rockets (`ROCKET_DAMAGE`).
	rocket:SetSaveValue( "m_flDamage", TV_MISSILE_DAMAGE )
	-- Launch grace: the missile passes through its own hull for a moment.
	rocket:AddSolidFlags( FSOLID_NOT_SOLID )
	driveTVMissile( rocket, dir )
	rocket.conTVDir = dir
	rocket.conTVHeli = self
	self.tvMissile = rocket
	self.tvMissileOwner = shooter
	self.tvMissileDies = now + TV_MISSILE_LIFE
	self.tvMissileSolidAt = now + TV_MISSILE_GRACE
	self:SetNWEntity( "con_heli_tvmissile", rocket )
	self:SetNWFloat( "con_heli_tvt", 0 )
	self:SetNWFloat( "con_heli_tvdies", self.tvMissileDies )
	rocket:EmitSound( ROCKET_IGNITE, 90, math.random( 92, 100 ) )
	self:EmitSound( ROCKET_WAV, 100, math.random( 80, 88 ) )
	return true
end

function ENT:EndTVMissile( now )
	self.tvMissile = nil
	self.tvMissileOwner = nil
	self.nextTV = now + TV_MISSILE_COOLDOWN
	self:SetNWEntity( "con_heli_tvmissile", NULL )
	self:SetNWFloat( "con_heli_tvt", self.nextTV )
end

-- Guidance: the missile turns toward the gunner's camera direction at a
-- limited rate and keeps a constant speed. A gunner who leaves the seat
-- leaves the missile flying straight. Past its life the missile detonates
-- in the air.
function ENT:UpdateTVMissile( gunner, now, dt )
	local rocket = self.tvMissile
	if rocket == nil then return end
	if not IsValid( rocket ) then
		self:EndTVMissile( now )
		return
	end
	if now >= ( self.tvMissileDies or 0 ) then
		local pos = rocket:GetPos()
		local attacker = IsValid( self.tvMissileOwner ) and self.tvMissileOwner or self
		self:EndTVMissile( now )
		rocket:Remove()
		if CON.Explosion then CON.Explosion( pos, 220, TV_MISSILE_DAMAGE * 0.5, attacker, self ) end
		return
	end
	if self.tvMissileSolidAt and now >= self.tvMissileSolidAt then
		self.tvMissileSolidAt = nil
		rocket:RemoveSolidFlags( FSOLID_NOT_SOLID )
	end
	local dir = rocket.conTVDir or rocket:GetForward()
	local seat = IsValid( gunner ) and gunner:Alive() and gunner:GetVehicle() or nil
	if IsValid( seat ) and seat == ( self.Pods and self.Pods[ 2 ] ) and seat.con_aim_owner == gunner then
		local aim = seat.con_tvaim or seat.con_aim
		if aim then dir = steerToward( dir, aim:Forward(), TV_MISSILE_TURN * dt ) end
	end
	rocket.conTVDir = dir
	driveTVMissile( rocket, dir )
end

-- The gunner's camera rides the missile, which can fly beyond the gunner's
-- own visibility set; keep the missile area networked to that gunner.
hook.Add( "SetupPlayerVisibility", "contention_heli_tvmissile_pvs", function( ply )
	if not ply:InVehicle() then return end
	local seat = ply:GetVehicle()
	local body = IsValid( seat ) and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return end
	if body.tvMissileOwner == ply and IsValid( body.tvMissile ) then
		AddOriginToPVS( body.tvMissile:GetPos() )
	end
end )

-- Seat switching: number keys 1 and 2 while seated move to an empty seat
-- without leaving the vehicle (exit and re-enter in the same tick). The orbit
-- camera is anchored to the hull, so the swap is visually seamless.
hook.Add( "PlayerButtonDown", "contention_heli_seatkeys", function( ply, button )
	if not IsValid( ply ) or not ply:Alive() or not ply:InVehicle() then return end
	-- EARLY BAIL (build 99 live: "still present... could that be because
	-- pods actually have eject animations that take time?"). The SDK source
	-- (`vehicle_prisoner_pod.cpp`) finds the class exit condition, not an
	-- animation. `CanExitVehicle` requires `GetLocalAngularVelocity()` to be
	-- exactly zero, and this hull calls `SetAngles` every tick. A turning hull
	-- therefore denies the engine USE-exit press after press until a tick with
	-- no rotation occurs (the deny path also plays the use-deny sound, so a
	-- burning hull with the climb-limit wobble can be denied indefinitely).
	-- The bail is now the gamemode's: `player:ExitVehicle()` is the direct
	-- driver release. The seat keys prove that it bypasses the condition
	-- (their swaps unseat instantly at speed). `PlayerLeaveVehicle` still does
	-- the repositioning, the inheritance, and the pre-armed grace. The engine
	-- same-tick USE-exit is idempotent after the seat is empty.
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

-- EJECTION (Frostbite model): the grace table (`EJECT_GRACE` /
-- `HELI_EJECT_GRACE`, shared with the Think pre-arm) makes the ejected pair
-- no-collide for `HELI_EJECT_GRACE` seconds after a bail. The rules refresh
-- only on an explicit `CollisionRulesChanged`, so the code calls it at grace
-- start, at expiry, and at the Think pre-arm grant start. (Report: "after i
-- bail i can see the helicopter bumping into me midair and stopping
-- consecutively"; build 99 live: the grace is also pre-armed for every seated
-- occupant, so the unseat starts inside an active grace pair whatever the
-- transaction timing is.) The vehicle can hit the rider after the grace
-- period. `parts` (`RigParts`) lists every solid of the rig that the ejectee
-- must pass through.
hook.Add( "ShouldCollide", "contention_heli_eject_grace", function( a, b )
	local g = EJECT_GRACE[ a ] or EJECT_GRACE[ b ]
	if not g or g.expiry <= CurTime() then return end
	local other = EJECT_GRACE[ a ] and b or a
	if g.parts[ other ] then return false end
end )

hook.Add( "PlayerDisconnected", "contention_heli_eject_cleanup", function( ply )
	EJECT_GRACE[ ply ] = nil
end )

hook.Add( "PlayerDeath", "contention_heli_eject_death", function( ply )
	EJECT_GRACE[ ply ] = nil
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
		vehicle.con_tvaim = nil
		vehicle.con_aim_owner = nil
	end

	local seatIdx = math.floor( vehicle:GetNWFloat( "con_seatnum", 1 ) )
	local exitSpot = body.ExitOffsets and body.ExitOffsets[ seatIdx ] or body.ExitOffsets[ 1 ]
	if not exitSpot then return end

	local seatPos = vehicle:GetPos()
	-- The offsets are in the hull local frame. A pitched or rolled hull
	-- rotates that frame, and the world position can land partly inside the
	-- collision mesh (live build 91 report: "i feel like the hull collides with
	-- me for a sec"). The no-collide grace then hides the overlap until expiry
	-- (0.4 seconds then, 1.4 seconds now), and the solver pushes the rider out
	-- when the grace ends. Widen the position along the planar axis where it
	-- already leans outside, by a player capsule radius plus slack. A point
	-- outside the rotated local frame is outside the rotated hull at any
	-- attitude because the OBB faces rotate with it.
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

	-- Grace start: this pair stops colliding from the bail frame (usually
	-- already pre-armed by the Think loop; this path remains authoritative and
	-- sets the grant with the full rig parts: hull, this seat, and every other
	-- pod aboard. The old `{hull, seat}` pair left the second pod solid to the
	-- ejectee).
	EJECT_GRACE[ ply ] = { body = body, expiry = CurTime() + HELI_EJECT_GRACE, parts = RigParts( body, vehicle ) }
	ply:CollisionRulesChanged()
	body:CollisionRulesChanged()
	-- Grace end: restore the collision rules for both ends. The seat or the
	-- hull may have died in the meantime; `Explode` removes hulls quickly.
	-- Seated former riders are skipped, not removed: if this timer fires after
	-- a rider re-seated within the window, the pre-armed grace must survive.
	timer.Simple( HELI_EJECT_GRACE, function()
		if not IsValid( ply ) or ply:InVehicle() then return end
		EJECT_GRACE[ ply ] = nil
		ply:CollisionRulesChanged()
		if IsValid( body ) then body:CollisionRulesChanged() end
	end )

	timer.Simple( 0, function()
		if not IsValid( ply ) or ply:InVehicle() then return end
		ply:SetPos( pos )
		-- 100% velocity inheritance (Frostbite): an exiting rider leaves with
		-- the exact hull speed. There is no added upward velocity and no
		-- damping. The old 0.7x plus 120 shape made bail exits feel like
		-- catapult launches and let the hull hit the slower ejectee. A calm
		-- hull passes its near-zero velocity, so the exit is unchanged.
		ply:SetVelocity( hullVel )
	end )
end )

-- IMPACT MATH (known issue 9, Frostbite model). Every world contact that the
-- hull makes is interpreted here. A contact grounds the hull and/or damages it
-- by the normal impact velocity (`|velocity . surface normal|`) against a
-- per-surface threshold: `FLIGHT.impactSpeed` for deck contacts and the lower
-- `FLIGHT.impactWallSpeed` for wall contacts (building sides). The code splits
-- the two surface types by the vertical component of the contact normal
-- (`|n.z| < 0.5` is a wall). The damage is scaled by hull attitude: gear-first
-- deck contacts receive the landing allowance; tilted contacts cost 2.5 times
-- more, and flipped contacts cost 4 times more. The wall surface multiplier
-- also applies (build 95 report: wall impacts register sooner and cost less
-- overall). This replaces the old speed-band arrival check and
-- `ENT:CrashArrive`; both used `Think` probes that could ground or refuse to
-- ground a hull a full band width from its real contact. The code applies one
-- hit for each burst through the 0.1-second impact ignore window (a
-- multi-contact impact sends several events in one tick). Damage goes through
-- the standard vehicle damage handler (`TakeDamage` ->
-- `contention_vehiclehealth` -> `ApplyDamage` -> `Explode` at zero health), so
-- a fast hull destroys itself on its own contact. Player, prop, and entity
-- contacts are skipped: the world is the only source of crash damage, and
-- entity contacts use physics only.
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
	-- WALL vs DECK: the vertical component of the contact normal separates a
	-- building side from a deck slab. Build 95 live report required the split
	-- in both directions: building impacts must register (the deck threshold
	-- was too high for wall arrivals), and wall hits must cause less damage.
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

	-- PILOT AUTHORITY over contacts: a pilot who holds `JUMP` is powering out
	-- of a light touch only. The old check released everything while the climb
	-- key was down. The report "smashed into buildings a couple of times with
	-- no damage received, damage only showed up after flying for a prolonged
	-- period" came from this branch, which ignored every fast arrival while a
	-- hand rested on the climb key. A real hit now causes damage even with
	-- `JUMP` held (the powered-out grace still covers light touches).
	local pilotJumps = pilotLive and pilot:KeyDown( IN_JUMP )
	if pilotJumps and nv < FLIGHT.impactSpeed then return end
	if nv < gate then
		-- Light touch (below the safe landing speed for the surface, or a
		-- gentle skid): grounding gives the hull to engine physics. The
		-- velocity stays as the solver left it after the contact.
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
	-- Wall hits use the extra surface multiplier (the requirement: building
	-- impacts register but cause less damage than a deck impact).
	if wall then mult = mult * FLIGHT.impactWallMult end
	local dmg = ( nv - gate ) * ( gearLanding and FLIGHT.gearLandingDmgPerU or FLIGHT.crashDmgPerU * mult )
	print( string.format( "[Contention] Helicopter impact: %.0f u/s vs %s (mult %.2fx), %.0f damage.",
		nv, gearLanding and "gear" or ( wall and "wall" or "deck" ), mult, dmg ) )
	self:TakeDamage( dmg, self, self )
	-- The damage handler may have called `Explode` and removed the hull inside
	-- `TakeDamage`.
	if not IsValid( self ) then return end
	self:SetGrounded( true )
end

-- Apply blast knockback on PostEntityTakeDamage so it never races
-- contention_vehiclehealth's return true and respects friendly-fire rules.
local HELI_BLAST_KICK_VPS = 1.5	-- u/s of toss per point of blast damage
hook.Add( "PostEntityTakeDamage", "contention_heli_blasttoss", function( target, dmginfo )
	if not IsValid( target ) or not dmginfo:IsDamageType( DMG_BLAST ) then return end
	local veh = CON.Vehicles.IsLive( target ) and target or nil
	if not veh and target.GetNWEntity then
		local parent = target:GetNWEntity( "con_vehicle" )
		if IsValid( parent ) and CON.Vehicles.IsLive( parent ) then veh = parent end
	end
	if not veh then return end
	local attacker = dmginfo:GetAttacker()
	local owner = veh:GetNWInt( "con_owner", 0 )
	if owner ~= 0 and CON.IsPlayer( attacker ) and attacker:Team() == owner then return end
	local physEnt = IsValid( veh.engine ) and veh.engine or target
	local phys = physEnt:GetPhysicsObject()
	if not IsValid( phys ) then return end
	local dmg = dmginfo:GetDamage()
	if dmg <= 0 then return end
	local dir = dmginfo:GetDamageForce()
	if dir:LengthSqr() <= 0 then dir = Vector( 0, 0, 1 ) else dir:Normalize() end
	local dv = math.min( HELI_BLAST_KICK_VPS * dmg, 200 )
	phys:ApplyForceOffset( dir * ( phys:GetMass() * dv ), dmginfo:GetDamagePosition() )
end )

function ENT:OnRemove()
	-- Out-of-band removal backstop (known issue 11): the system's own removals
	-- (`Explode`, round `Cleanup`) clear the registry entry before `Remove()`.
	-- A live entry here therefore means engine-side destruction, the case that
	-- the death watch only logs. Riders die with the hull instead of being
	-- ejected at the blast site. The check is idempotent with the `Explode`
	-- kill (they are already dead at that point).
	if CON.Vehicles.IsLive( self ) then
		KillPodRiders( self )
	end
	if self.engineSound then
		self.engineSound:Stop()
		self.engineSound = nil
	end
	if self.criticalAlarmSound then
		self.criticalAlarmSound:Stop()
		self.criticalAlarmSound = nil
		self.criticalAlarmOn = false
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

-- The gunner's TV-guided missile while it flies (nil otherwise).
local function activeTVMissile( body )
	if not IsValid( body ) or not body.GetNWEntity then return nil end
	local rocket = body:GetNWEntity( "con_heli_tvmissile" )
	if IsValid( rocket ) and not rocket:IsDormant() then return rocket end
	return nil
end

-- The pilot keeps the orbit view; the gunner looks from the cannon mount,
-- or from the nose of the TV-guided missile while it flies. All use the same
-- smoothed aim and server uplink as the vehicle weapons.
hook.Add( "CalcView", "contention_heli_3rdperson", function( ply, pos, ang, fov )
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat:GetNWEntity( "CombineVehicleParent" )
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return end
	if isGunnerSeat( seat ) then
		local rocket = activeTVMissile( body )
		if rocket then
			local aim = CON.VehicleViewAim( ply, seat, body, true )
			return { origin = rocket:GetPos() + rocket:GetForward() * 24, angles = aim, fov = fov * 0.6, drawviewer = false }
		end
		local aim = CON.VehicleViewAim( ply, seat, body )
		local outFov = CON.HeliGunnerZoom and ( fov * 0.45 ) or fov
		return { origin = body:LocalToWorld( body.CannonMuzzle ), angles = aim, fov = outFov, drawviewer = false }
	end
	return CON.VehicleOrbitView( ply, "contention_veh_heli", 280, 46, fov )
end )

-- BF4-style FPV gunner optics shader and HUD (Reference: Update 12).
local gunnerShaderEnabled = CreateClientConVar( "con_heli_gunner_shader", "1", true, false,
	"Enable FPV optics shader in the helicopter gunner seat", 0, 1 )
local OPTIC_MODES = {
	{ id = "thermal", label = "FLIR THERMAL", colour = 0, contrast = 1.22, brightness = -0.08, mulr = 1, mulg = 1, mulb = 1, addg = 0 },
	{ id = "irnv", label = "IRNV", colour = 0.22, contrast = 1.15, brightness = -0.02, mulr = 0.35, mulg = 0.90, mulb = 0.50, addg = 0.02 },
	{ id = "optic", label = "STD OPTIC", colour = 1.0, contrast = 1.04, brightness = 0, mulr = 1, mulg = 1, mulb = 1, addg = 0, overlay = "effects/combine_binocoverlay" },
}
CON.HeliOpticMode = CON.HeliOpticMode or 1
CON.HeliGunnerZoom = false

local function activeHeliGunner()
	local lp = LocalPlayer()
	if not IsValid( lp ) then return nil, nil, nil end
	if not IsValid( lp ) or not lp:Alive() or lp:GetNWBool( "con_editing", false ) or not lp:InVehicle() then
		return nil, nil, nil
	end
	local seat = lp:GetVehicle()
	if not isGunnerSeat( seat ) then return nil, nil, nil end
	local body = seat:GetNWEntity( "CombineVehicleParent" )
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_heli" then return nil, nil, nil end
	return lp, seat, body
end

hook.Add( "Think", "contention_heli_gunner_reset", function()
	local _, seat = activeHeliGunner()
	if not seat then
		CON.HeliGunnerZoom = false
	end
end )

hook.Add( "PlayerButtonDown", "contention_heli_gunner_optics", function( ply, button )
	if ply ~= LocalPlayer() or not IsFirstTimePredicted() then return end
	local _, seat = activeHeliGunner()
	if not seat then return end
	if KEY_R and button == KEY_R then
		CON.HeliOpticMode = ( ( CON.HeliOpticMode or 1 ) % #OPTIC_MODES ) + 1
		if surface and surface.PlaySound then surface.PlaySound( "buttons/button14.wav" ) end
	elseif KEY_LSHIFT and button == KEY_LSHIFT then
		CON.HeliGunnerZoom = not CON.HeliGunnerZoom
		if surface and surface.PlaySound then surface.PlaySound( "buttons/button16.wav" ) end
	end
end )

local heatMat = Material and Material( "models/debug/debugwhite" ) or nil
hook.Add( "PostDrawOpaqueRenderables", "contention_heli_gunner_thermal", function( bDepth, bSkybox )
	if bDepth or bSkybox or not gunnerShaderEnabled:GetBool() then return end
	local lp, seat, body = activeHeliGunner()
	if not lp or activeTVMissile( body ) then return end
	local mode = OPTIC_MODES[ CON.HeliOpticMode or 1 ]
	if not mode or ( mode.id ~= "thermal" and mode.id ~= "irnv" ) or not heatMat then return end

	local eye = body:LocalToWorld( body.CannonMuzzle )
	local maxRangeSqr = 5000 * 5000
	local r, g, b = 1, 0.98, 0.92
	if mode.id == "irnv" then
		r, g, b = 0.55, 1.0, 0.72
	end

	render.SuppressEngineLighting( true )
	render.MaterialOverride( heatMat )
	render.SetColorModulation( r, g, b )

	for _, other in ipairs( player.GetAll() ) do
		if IsValid( other ) and other ~= lp and other:Alive()
			and CON.IsCombatTeam( other:Team() )
			and not other:GetNWBool( "con_editing", false )
			and other:GetPos():DistToSqr( eye ) <= maxRangeSqr then
			other:DrawModel()
		end
	end
	for _, cls in ipairs( { "prop_vehicle_jeep", "prop_vehicle_apc", "contention_veh_heli" } ) do
		for _, veh in ipairs( ents.FindByClass( cls ) ) do
			if IsValid( veh ) and veh ~= body and veh:GetPos():DistToSqr( eye ) <= maxRangeSqr then
				veh:DrawModel()
			end
		end
	end

	render.SetColorModulation( 1, 1, 1 )
	render.MaterialOverride( nil )
	render.SuppressEngineLighting( false )
end )

hook.Add( "RenderScreenspaceEffects", "contention_heli_gunner_shader", function()
	local lp, _, body = activeHeliGunner()
	if not lp then return end
	if activeTVMissile( body ) then
		-- TV seeker look: monochrome, high contrast, always on.
		if DrawColorModify then
			DrawColorModify( {
				["$pp_colour_addr"] = 0, ["$pp_colour_addg"] = 0, ["$pp_colour_addb"] = 0,
				["$pp_colour_brightness"] = -0.04, ["$pp_colour_contrast"] = 1.3,
				["$pp_colour_colour"] = 0, ["$pp_colour_mulr"] = 0, ["$pp_colour_mulg"] = 0, ["$pp_colour_mulb"] = 0,
			} )
		end
		return
	end
	if not gunnerShaderEnabled:GetBool() then return end
	local mode = OPTIC_MODES[ CON.HeliOpticMode or 1 ] or OPTIC_MODES[ 1 ]

	if DrawColorModify then
		DrawColorModify( {
			["$pp_colour_addr"] = 0,
			["$pp_colour_addg"] = mode.addg or 0,
			["$pp_colour_addb"] = 0,
			["$pp_colour_brightness"] = mode.brightness or 0,
			["$pp_colour_contrast"] = mode.contrast or 1,
			["$pp_colour_colour"] = mode.colour or 1,
			["$pp_colour_mulr"] = mode.mulr or 1,
			["$pp_colour_mulg"] = mode.mulg or 1,
			["$pp_colour_mulb"] = mode.mulb or 1,
		} )
	end
	if DrawMaterialOverlay and mode.overlay then
		DrawMaterialOverlay( mode.overlay, 0.04 )
	end
end )

-- TV missile HUD: the gunner HUD's frame, heading tape and reticle language
-- around the missile seeker, plus flight time and range to the aim point.
local function drawTVMissileHud( lp, seat, body, rocket )
	local w, h = ScrW(), ScrH()
	local cx, cy = w / 2, h / 2
	local hudCol = Color( 235, 240, 238, 235 )
	local dimCol = Color( 235, 240, 238, 130 )
	local warnCol = Color( 255, 80, 70, 235 )

	surface.SetDrawColor( 0, 0, 0, 14 )
	for sy = 0, h, 4 do surface.DrawRect( 0, sy, w, 1 ) end

	local m, arm = 36, 26
	surface.SetDrawColor( dimCol )
	surface.DrawLine( m, m, m + arm, m ); surface.DrawLine( m, m, m, m + arm )
	surface.DrawLine( w - m, m, w - m - arm, m ); surface.DrawLine( w - m, m, w - m, m + arm )
	surface.DrawLine( m, h - m, m + arm, h - m ); surface.DrawLine( m, h - m, m, h - m - arm )
	surface.DrawLine( w - m, h - m, w - m - arm, h - m ); surface.DrawLine( w - m, h - m, w - m, h - m - arm )

	local aimAng = CON.VehicleViewAim( lp, seat, body, true )
	local heading = ( 90 - aimAng.y ) % 360
	local tapeW, tapeY = math.min( 440, w * 0.40 ), 76
	surface.SetDrawColor( dimCol )
	surface.DrawLine( cx - tapeW / 2, tapeY + 18, cx + tapeW / 2, tapeY + 18 )
	for deg = 0, 355, 5 do
		local delta = ( deg - heading + 180 ) % 360 - 180
		if math.abs( delta ) <= 45 then
			local tx = cx + delta * ( tapeW / 90 )
			local major = deg % 15 == 0
			surface.SetDrawColor( major and hudCol or dimCol )
			surface.DrawLine( tx, tapeY + ( major and 10 or 14 ), tx, tapeY + 18 )
			if major then
				draw.SimpleText( string.format( "%03d", deg ), "DermaDefault", tx, tapeY, hudCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
			end
		end
	end
	draw.SimpleText( "V", "DermaDefaultBold", cx, tapeY + 19, hudCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )

	-- Seeker box with a centre cross, the gunner reticle at missile scale.
	local box = 60
	surface.SetDrawColor( hudCol )
	surface.DrawOutlinedRect( cx - box, cy - box, box * 2, box * 2 )
	surface.DrawLine( cx - box - 30, cy, cx - box, cy ); surface.DrawLine( cx + box, cy, cx + box + 30, cy )
	surface.DrawLine( cx, cy - box - 30, cx, cy - box ); surface.DrawLine( cx, cy + box, cx, cy + box + 30 )
	surface.DrawLine( cx - 8, cy, cx + 8, cy ); surface.DrawLine( cx, cy - 8, cx, cy + 8 )

	local left = math.max( 0, body:GetNWFloat( "con_heli_tvdies", 0 ) - CurTime() )
	local lx, ly = 48, h * 0.30
	draw.SimpleText( "TV MISSILE", "DermaDefaultBold", lx, ly, hudCol, TEXT_ALIGN_LEFT )
	draw.SimpleText( "MOUSE STEERS", "DermaDefault", lx, ly + 18, dimCol, TEXT_ALIGN_LEFT )
	draw.SimpleText( string.format( "FUEL %.1fs", left ), "DermaDefaultBold", lx, ly + 42,
		left <= 3 and warnCol or hudCol, TEXT_ALIGN_LEFT )
	local pos = rocket:GetPos()
	local tr = util.TraceLine( { start = pos, endpos = pos + aimAng:Forward() * 12000, filter = { rocket, body, seat, lp }, mask = MASK_SHOT } )
	local rangeM = tr.Hit and math.floor( pos:Distance( tr.HitPos ) / 52.49 + 0.5 ) or nil
	draw.SimpleText( rangeM and ( "RANGE " .. rangeM .. "m" ) or "RANGE ---m", "DermaDefaultBold", lx, ly + 66, hudCol, TEXT_ALIGN_LEFT )
	draw.SimpleText( rangeM and ( rangeM .. "m" ) or "---m", "DermaDefault", cx, cy + box + 36, hudCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
	if math.sin( CurTime() * 6 ) > 0 then
		draw.SimpleText( "LIVE", "DermaDefaultBold", w - 48, ly, warnCol, TEXT_ALIGN_RIGHT )
	end
end

hook.Add( "HUDPaint", "contention_heli_gunner_hud", function()
	local lp, seat, body = activeHeliGunner()
	if not lp then return end
	local rocket = activeTVMissile( body )
	if rocket then
		drawTVMissileHud( lp, seat, body, rocket )
		return
	end

	local w, h = ScrW(), ScrH()
	local cx, cy = w / 2, h / 2
	local mode = OPTIC_MODES[ CON.HeliOpticMode or 1 ] or OPTIC_MODES[ 1 ]
	local hudCol = mode.id == "thermal" and Color( 220, 245, 240, 230 ) or Color( 135, 245, 215, 230 )
	local dimCol = Color( hudCol.r, hudCol.g, hudCol.b, 130 )
	local warnCol = Color( 255, 80, 70, 235 )

	-- Very subtle scanlines in thermal/IRNV modes without distracting bars.
	if gunnerShaderEnabled:GetBool() and mode.id ~= "optic" then
		surface.SetDrawColor( 0, 0, 0, 8 )
		for sy = 0, h, 6 do
			surface.DrawRect( 0, sy, w, 1 )
		end
	end

	-- Outer camera frame brackets.
	local m, arm = 36, 26
	surface.SetDrawColor( dimCol )
	surface.DrawLine( m, m, m + arm, m ); surface.DrawLine( m, m, m, m + arm )
	surface.DrawLine( w - m, m, w - m - arm, m ); surface.DrawLine( w - m, m, w - m, m + arm )
	surface.DrawLine( m, h - m, m + arm, h - m ); surface.DrawLine( m, h - m, m, h - m - arm )
	surface.DrawLine( w - m, h - m, w - m - arm, h - m ); surface.DrawLine( w - m, h - m, w - m, h - m - arm )

	-- 1. Top degree heading tape (BF4 style, below timer).
	local aimAng = CON.VehicleViewAim( lp, seat, body )
	local heading = ( 90 - aimAng.y ) % 360
	local tapeW, tapeY = math.min( 440, w * 0.40 ), 76
	surface.SetDrawColor( dimCol )
	surface.DrawLine( cx - tapeW / 2, tapeY + 18, cx + tapeW / 2, tapeY + 18 )
	for deg = 0, 355, 5 do
		local delta = ( deg - heading + 180 ) % 360 - 180
		if math.abs( delta ) <= 45 then
			local tx = cx + delta * ( tapeW / 90 )
			local major = deg % 15 == 0
			surface.SetDrawColor( major and hudCol or dimCol )
			surface.DrawLine( tx, tapeY + ( major and 10 or 14 ), tx, tapeY + 18 )
			if major then
				draw.SimpleText( string.format( "%03d", deg ), "DermaDefault", tx, tapeY, hudCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )
			end
		end
	end
	draw.SimpleText( "V", "DermaDefaultBold", cx, tapeY + 19, hudCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )

	-- 2. Left optics & weapon telemetry.
	local hp = body:GetNWFloat( "con_vhp", 1000 )
	local maxHp = math.max( body:GetNWFloat( "con_vhpmax", 1000 ), 1 )
	local hpFrac = math.Clamp( hp / maxHp, 0, 1 )
	local lx, ly = 48, h * 0.30
	draw.SimpleText( mode.label, "DermaDefaultBold", lx, ly, hudCol, TEXT_ALIGN_LEFT )
	draw.SimpleText( "[R] OPTICS", "DermaDefault", lx, ly + 18, dimCol, TEXT_ALIGN_LEFT )
	draw.SimpleText( CON.HeliGunnerZoom and "ZOOM 2.2X  [SHIFT]" or "ZOOM 1.0X  [SHIFT]", "DermaDefaultBold", lx, ly + 42, hudCol, TEXT_ALIGN_LEFT )
	local tvReadyAt = body:GetNWFloat( "con_heli_tvt", 0 )
	local tvLeft = math.max( 0, tvReadyAt - CurTime() )
	draw.SimpleText( tvLeft > 0 and string.format( "TV MISSILE %.1fs", tvLeft ) or "TV MISSILE READY  [RMB]",
		"DermaDefaultBold", lx, ly + 66, tvLeft > 0 and dimCol or hudCol, TEXT_ALIGN_LEFT )
	draw.SimpleText( string.format( "HULL %d%%", math.ceil( hpFrac * 100 ) ),
		"DermaDefaultBold", lx, ly + 90, hpFrac <= 0.5 and warnCol or hudCol, TEXT_ALIGN_LEFT )
	if body:GetNWBool( "con_heli_repairing", false ) then
		draw.SimpleText( "SELF-REPAIR", "DermaDefaultBold", lx, ly + 114, hudCol, TEXT_ALIGN_LEFT )
	end

	-- 4. Center roll/horizon arc.
	local rollRad = math.rad( body:GetAngles().r )
	local arcR = 96
	for a = -50, 50, 10 do
		local rad = math.rad( a - 90 ) + rollRad
		local x1 = cx + math.cos( rad ) * arcR
		local y1 = cy + math.sin( rad ) * arcR
		local x2 = cx + math.cos( rad ) * ( arcR + ( a == 0 and 12 or 7 ) )
		local y2 = cy + math.sin( rad ) * ( arcR + ( a == 0 and 12 or 7 ) )
		surface.SetDrawColor( a == 0 and hudCol or dimCol )
		surface.DrawLine( x1, y1, x2, y2 )
	end

	-- 6. Right vertical altitude ladder (ground-relative).
	local bodyPos = body:GetPos()
	local altTr = util.TraceLine( { start = bodyPos, endpos = bodyPos - Vector( 0, 0, 12000 ), filter = body, mask = MASK_SOLID_BRUSHONLY } )
	local altMeters = math.floor( ( altTr.Hit and ( bodyPos.z - altTr.HitPos.z ) or 0 ) / 52.49 + 0.5 )
	local rx, ryTop, ryH = w - 74, h * 0.30, h * 0.34
	surface.SetDrawColor( dimCol )
	surface.DrawLine( rx, ryTop, rx, ryTop + ryH )
	for step = 0, 8 do
		local ty = ryTop + step * ( ryH / 8 )
		surface.DrawLine( rx, ty, rx + ( step % 2 == 0 and 10 or 6 ), ty )
	end
	local markerY = ryTop + ryH * ( 1 - math.Clamp( altMeters / 120, 0, 1 ) )
	surface.SetDrawColor( hudCol )
	surface.DrawOutlinedRect( rx - 52, markerY - 10, 46, 20 )
	draw.SimpleText( altMeters .. "m", "DermaDefaultBold", rx - 29, markerY, hudCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )

	-- 8. Center reticle + laser rangefinder.
	local muzzle = body:LocalToWorld( body.CannonMuzzle )
	local rangeTr = util.TraceLine( { start = muzzle, endpos = muzzle + aimAng:Forward() * 8000, filter = { body, seat, lp }, mask = MASK_SHOT } )
	local rangeM = rangeTr.Hit and math.floor( muzzle:Distance( rangeTr.HitPos ) / 52.49 + 0.5 ) or nil
	surface.SetDrawColor( hudCol )
	surface.DrawLine( cx - 18, cy, cx - 6, cy ); surface.DrawLine( cx + 6, cy, cx + 18, cy )
	surface.DrawLine( cx, cy - 18, cx, cy - 6 ); surface.DrawLine( cx, cy + 6, cx, cy + 18 )
	draw.SimpleText( rangeM and ( rangeM .. "m" ) or "---m", "DermaDefault", cx, cy + 24, hudCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP )

	-- 7. Damage warning indicator.
	if hpFrac <= 0.50 and hp > 0 then
		local flash = math.sin( CurTime() * 10 ) > 0
		if flash then
			local label = hpFrac <= 0.25 and "CRITICAL" or "WARNING"
			draw.SimpleText( label, "Trebuchet24", cx, h * 0.62, warnCol, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER )
		end
	end

	-- 9. Bottom turret traverse gimbal box (yaw [-40, 40], pitch [-90, 20]).
	local localAim = body:WorldToLocalAngles( aimAng )
	local yawFrac = math.Clamp( -math.NormalizeAngle( localAim.y ) / 40, -1, 1 )
	local pitchFrac = math.Clamp( ( math.NormalizeAngle( localAim.p ) + 35 ) / 55, -1, 1 )
	local boxW, boxH = 124, 52
	local bx, by = cx - boxW / 2, h - 220
	surface.SetDrawColor( dimCol )
	surface.DrawOutlinedRect( bx, by, boxW, boxH )
	local pipX = cx + yawFrac * ( boxW * 0.42 )
	local pipY = by + boxH / 2 + pitchFrac * ( boxH * 0.38 )
	surface.SetDrawColor( hudCol )
	surface.DrawOutlinedRect( pipX - 5, pipY - 4, 10, 8 )
end )

end -- CLIENT
