AddCSLuaFile()

-- ============================================================================
-- Combine APC (Driver + 4 Passenger pods) - standalone SENT, engine-body rig
-- (build 26: the custom-driven hull was swapped for GMod's own
-- prop_vehicle_apc, same live decision the jeep rides on).
--
-- Architecture:
--   * THIS class is an invisible CONTROLLER STUB: no model draw, no solid.
--     It carries the vehicle-system identity keyed to contention_veh_apc -
--     sv_vehicles' LIVE health/explode registry, the con_vehtype spawn def,
--     the ownership NWs - plus the legacy seat API (self.seats,
--     GetSeat/GetFreeSeat/GetOccupant).
--   * Initialize spawns the REAL drivable body as a prop_vehicle_apc using
--     GMod's own calibration scripts/vehicles/apc_gmod.txt (verified inside
--     garrysmod_dir.vpk: four-wheel car spec with rubber tires, gears,
--     boost, powerslide, dust, and the full apc engine sound states). The
--     stub co-locates on the body (parented child, identity transform) so
--     LocalToWorld, exits, seat spots and the camera pivot keep using the
--     hull frame, and the body reports its damage and seat back to the stub
--     through con_vehicle / CombineVehicleParent NWs.
--   * DRIVER seat = the ENGINE body itself (seat 1 in the legacy numbering).
--     First E on the hull seats the driver via ply:EnterVehicle - the same
--     call the shared router uses for the jeep body; once the driver seat is
--     taken, further Es fill the passenger pods and suppress the engine's
--     own Use handling. Exiting stays engine-side (E when seated), and our
--     outside-hull repositioning still runs for BOTH the engine seat and the
--     pods through the parent NWs.
--   * PASSENGERS ride prop_vehicle_prisoner_pod pods at legacy indexes 2-5
--     (Pods[1] stays empty: seat 1 is the engine driver seat). con_role /
--     con_seatnum / con_vehicle / CombineVehicleParent NWs unchanged.
--   * Weapons fire against the CLIENT crosshair uplink - "con_aim" parked on
--     the SEAT, now the engine body for the driver: top pulse turret
--     (IN_ATTACK) and a dumb rpg_missile (IN_ATTACK2) on cooldown. Muzzles
--     prefer the model's own attachments ("muzzle" for the turret,
--     "cannon_muzzle" for the roof tube - verified in combine_apc.mdl) and
--     fall back to the local offsets if attachments ever fail to resolve.
--   * The visible BARRELS follow the same aim: the CLIENT renderer chases
--     the body's con_gunaim NWAngle per render frame into the model's
--     vehicle_weapon_yaw/pitch pose params, last word before the bones -
--     the pose PARAM netvars are contested by engine C++, so the render
--     never sources from them (the server sweep still streams + heals
--     the params for diagnostics; see the tunables note and the CLIENT
--     block).
--   * Engine audio, wheel and chassis animation come from the engine vehicle
--     controller itself (apc_gmod.txt vehicle_sounds + pose params) - the
--     former Lua sound state machine and Think-authored kinematics are gone.
--   * third-person orbit camera for ALL occupants (client), seat switching on
--     number keys (number keys swap among the passenger pods; the driver
--     stays in the engine seat until he exits), outside-hull exits, all
--     keyed through the parent NWs so the pods and the engine driver seat
--     share one code path.
--
-- Content provenance verified against this install's VPKs:
--   * scripts/vehicles/apc_gmod.txt ships in garrysmod_dir.vpk; the sandbox
--     "Combine APC" menu entry (lua/autorun/base_vehicles.lua) spawns the
--     exact same class/script pair this rig rides.
--   * combine_apc.mdl (hl2_misc_dir.vpk) carries the attachments muzzle,
--     cannon_muzzle, gun_base and the vehicle_weapon yaw/pitch pose params.
--   * the apc engine + weapon sound SCRIPT names (apc_engine_start/idle/stop,
--     PropAPC.FireCannon/FireRocket) live in scripts/sounds/
--     hl2_game_sounds_vehicles.txt; the raw engine loops
--     (vehicles/apc/apc_start_loop3|apc_idle1|apc_cruise_loop3|
--     apc_firstgear_loop1|apc_shutdown.wav) ship in hl2_sound_misc_dir.vpk.
--
-- Edit the offset tables below to re-place passenger seats, exits, camera.
-- ============================================================================

ENT.Type = "anim"
-- No ENT.Base: engine base classes (base_gmodentity) reach the scripted_ents
-- registry only when the engine finishes booting - after CON.RegisterClasses
-- runs - so deriving here leaves a broken base link: the class stores, but
-- the default client draw that comes from the base dies with it (same root
-- as the heli's missing models, live "Trying to derive entity ... from
-- non existant entity base_gmodentity!").
ENT.PrintName = "Combine APC (Driver + 4 Passengers)"
ENT.Author = "contention"
ENT.Category = "Combine Vehicles"
ENT.Spawnable = true
ENT.AdminOnly = false

-- Icon/spawn convenience only: the stub itself never renders (NoDraw) -
-- the visible hull is the spawned prop_vehicle_apc body.
ENT.Model = "models/combine_apc.mdl"

-- Seat placement, LOCAL to the hull in the mesh's real frame: the nose is
-- +Y (verified MDL extent basis: X 148 / Y 245), so +X is starboard. Slot 1
-- is the engine driver seat (no pod is built); slots 2-5 are the passenger
-- pods. Every pod faces the nose (yaw +90).
ENT.SeatOffsets = {
	{ pos = Vector( 24, 55, 45 ),	ang = Angle( 0, 90, 0 ) },	-- 1: ENGINE driver seat
	{ pos = Vector( -26, 8, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 2: passenger
	{ pos = Vector( 26, 8, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 3: passenger
	{ pos = Vector( -26, -52, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 4: passenger
	{ pos = Vector( 26, -52, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 5: passenger
}

-- Exit points, LOCAL to the hull, OUTSIDE the hull volume so riders never
-- rematerialize inside the physics mesh. Index 1 serves the ENGINE driver's
-- exit (the client's PlayerLeaveVehicle reads con_seatnum, which defaults
-- to 1 for the engine seat), 2-5 the passenger pods.
ENT.ExitOffsets = {
	{ pos = Vector( 95, 95, 18 ) },		-- 1: driver (engine seat), starboard-front
	{ pos = Vector( -95, 20, 18 ) },	-- 2: port
	{ pos = Vector( 95, 20, 18 ) },		-- 3: starboard
	{ pos = Vector( -95, -85, 18 ) },	-- 4: port-rear
	{ pos = Vector( 95, -85, 18 ) },	-- 5: starboard-rear
}

-- Third-person camera (client), distance/height above the hull center.
ENT.CamDistance = 250
ENT.CamHeight = 62

local CANNON_WAVS = { "weapons/airboat/airboat_gun_energy1.wav", "weapons/airboat/airboat_gun_energy2.wav" }
local ROCKET_WAV = "Weapon_RPG.Single"	-- verified sound script name
local ROCKET_IGNITE = "Missile.Ignite"	-- verified sound script name

-- Muzzles, LOCAL to the hull in the mesh's real frame - resolved with
-- body:LocalToWorld, the same proven sync realm as the seat spots and
-- exit points (the live report "shots are being shot from the 0, 0, 0"
-- says the engine-side attachment data is not dependable on this rig,
-- the attachment preference is OFF entirely). MUZZLE sits at the turret
-- top bar; ROCKET_MUZZLE sits above the roof tube - z 175 clears the
-- hull AABB (extents end at z 136.8): a rocket born INSIDE the hull
-- detonates on its own hull (the heli's clung-mines failure class).
local MUZZLE = Vector( 0, 28, 100 )
local ROCKET_MUZZLE = Vector( 0, 55, 175 )

-- Turret traverse: the CLIENT renders from the CLEAN channel. The pose
-- PARAM netvars are CONTESTED by engine C++ (mid-drive the writers wrap
-- the intent every tick, ON TOP of the spawn/exit park "init -> 90" -
-- proven by the build 43-45 instrument chain), so a smoother chained to
-- that value piped the writer's parks straight into the render. The
-- renderer below instead chases the body's con_gunaim NWAngle -
-- co-writer immune - per RENDER frame, angle-space, written as the last
-- word before the bones: the exact pre-43 chase architecture that
-- testers confirmed tracking across builds 35-38 and through the
-- per-state rosetta of builds 50-51, now fed the same uplink
-- (per-state bases: the driver branch carries the occupancy +90
-- compensation).
--
-- SERVER side: retired. The Think streams nothing into the pose params
-- any more - the client chase is the only render source, and the engine
-- C++ writer is harmless wherever it parks (its values are overwritten
-- every frame before the bones).
--
-- Named enemy, defanged: the engine's own C++ (park +90 at spawn/exit,
-- per-tick writes mid-drive) still owns the params it touches, but the
-- chase is the last word before the bones, so its parks live for one
-- network tick at most. Rates: GUN_YAW_RATE 120 is the traverse pace
-- testers validated across the chase era.
--
-- Named enemy (build 51, TRULY CLOSED): the skin skew is STATE-GATED,
-- not a constant bake. The build-50 retune put the DRIVE half on screen
-- ("barrel faces in the direction the camera is facing" while mounted,
-- with des = alpha - 90) but the tester's spawn/exit read stayed RIGHT -
-- and both facts coexist only if the ENGINE draws the gun skin shifted
-- +90 while the driver seat is OCCUPIED, and by 0 while it is EMPTY.
-- The full stack now says so in one voice: settled rows in BOTH states
-- fit bone = pose - 180 exactly (the bones never lie); the barrel skin
-- then sits pose + 90 off that bone when occupied (ghost + real skews
-- the same - builds 49-50) and pose + 0 when empty (the build-42
-- UNmanned rosetta's identity map, pose 0 = nose, was RIGHT all along
-- for the empty state). Every historical story resolves under this:
--   * "camera front -> left / back -> right" = the occupancy +90 leak:
--     any des = alpha chain drew barrels at alpha + 90 whenever a
--     driver was seated;
--   * the spawn/exit "fronts" reports = the EMPTY law (identity);
--   * build 50's idle regression (the -90 base under the EMPTY law drew
--     the nose park at hull-right) = "barrel faces right at spawn/exit".
-- The fix is the per-state base: the DRIVER branch sends pose = aim - 90
-- (drawn barrel = the camera), the EMPTY branch keeps the identity map
-- with the nose rest at 0: an occupied camera-front sight draws the
-- barrel ON the crosshair at pose -90; an empty hull fronts the barrel
-- at pose 0.
--
-- Rosetta: EMPTY seat = identity (0 front, +90 left, -90 right, 180
-- back - the build-42 map), OCCUPIED seat = +90-shifted skin, which the
-- -90 driver base compensates.
--
-- Second rig fact (build 36, still in force): the desired pose must be
-- normalized INTO the rig's arc AFTER the base shift, and the pursuit
-- travels the SHORTEST signed distance (approachPose in the client
-- chase) - clamping the raw shift pinned a whole 90-deg aim branch onto
-- pose -180, and a wrap-blind pursuit then ground visibly backward
-- across the seam ("turns back").
local GUN_YAW_RATE = 120
local GUN_PITCH_RATE = 70
-- The state-gated skin law (build 51): the engine draws the barrel skin
-- at pose + 90 while the driver seat is OCCUPIED and at pose + 0 while
-- EMPTY, so the des chains split per state - the DRIVER branch shifts
-- -90 (drawn barrel = the camera), the EMPTY branch keeps the identity
-- map with the nose rest at 0.
local GUN_YAW_BASE_DRIVER = -90
local GUN_YAW_BASE_EMPTY = 0
local GUN_PITCH_SIGN = 1

if SERVER then

-- Seat switching key map (shared with PlayerButtonDown below)
local SEAT_KEYS = { [KEY_1] = 1, [KEY_2] = 2, [KEY_3] = 3, [KEY_4] = 4, [KEY_5] = 5 }

-- Aim channel: hull weapons must hit AT the shooter's crosshair, which is
-- what the shooter's CLIENT renders and follows with its orbit camera. The
-- server's replicated eye angle is the hull-composed pointer (both the
-- build 23 and 24 probes) and cannot serve as the crosshair setpoint.
-- Upload path: the client CalcView net-sends the angle it renders through
-- "contention_setvehaim" (clientside networked vars do NOT reach the
-- server - the build 24 probe read 0.0 0.0 back), and the receiver parks
-- it on the seat. The channel is shared with the heli file; the net.Receive
-- itself is owned HERE (single registration - see the note at the receiver).
if not CONTENTION_VEH_AIM_REGISTERED then
	CONTENTION_VEH_AIM_REGISTERED = true
	util.AddNetworkString( "contention_setvehaim" )
end
-- THE shared aim receiver lives HERE and only here: GMod's net.Receive is
-- last-wins, and this file loads BEFORE the heli, so any duplicate
-- registration elsewhere would silently replace this one - the build 33
-- gun hand-off died exactly that way (heli's narrower copy came last; the
-- publish below never ran; heartbeats read "aim p y( 0.0 0.0 )" forever).
-- This one parks seat.con_aim for both vehicles and publishes the gun
-- hand-off for APC engine seats only.
net.Receive( "contention_setvehaim", function( _, ply )
	if not IsValid( ply ) or not ply:IsPlayer() then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	seat.con_aim = net.ReadAngle()
	-- Gun-rig hand-off: for the engine body seat, the smoothed camera also
	-- goes on the body as a replicated NWAngle, which the CLIENT-side gun
	-- sweep (see the CLIENT block) drives the pose params from. Throttled
	-- like the uplink itself, ~0.3 deg deadzone, so sweeping a mouse without
	-- moving it still sends nothing.
	if seat.GetClass and seat:GetClass() == "prop_vehicle_apc" and seat.contentionStub then
		local a = seat.con_aim
		local prev = seat.lastGunAim
		if not prev or math.abs( a.p - prev.p ) > 0.3
			or math.abs( math.NormalizeAngle( a.y - prev.y ) ) > 0.3 then
			seat.lastGunAim = Angle( a.p, a.y, 0 )
			seat:SetNWAngle( "con_gunaim", seat.lastGunAim )
		end
	end
end )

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

function ENT:Initialize()
	self.Pods = {}
	self.seats = self.Pods -- legacy alias: sv_vehicles' mount router reads .seats
	self.nextShot = 0
	self.nextRocket = 0
	self.cannonSwap = false
	self.engine = nil

	-- The stub never renders and never collides: the engine body is the
	-- only solid, visible object of this rig.
	self:SetNoDraw( true )
	self:SetSolid( SOLID_NONE )
	self:SetNotSolid( true )

	-- The real, engine-driven body: GMod ships this class with its own
	-- calibration script and it drives like a four-wheel truck (wheel
	-- physics, engine/gear audio states, dust, powerslide). Mirror the
	-- jeep spawn path in sv_vehicles keyvalue-for-keyvalue.
	local eng = ents.Create( "prop_vehicle_apc" )
	if not IsValid( eng ) then
		-- engine class missing on this install: the swap cannot run
		print( "[Contention] Combine APC: prop_vehicle_apc unavailable - engine-body swap aborted." )
		return
	end
	eng:SetKeyValue( "vehiclescript", "scripts/vehicles/apc_gmod.txt" )
	eng:SetKeyValue( "VehicleLocked", "0" )
	-- Engine-seat freelook attempt: the pods prove limitview 0 hands the eye
	-- angles to the mouse; the sandbox APC menu entry does NOT set it, so the
	-- default engine view is hull-locked (the build 27 probe baseline:
	-- cam y == hull y with the mouse static). If this vehicle class honors
	-- the keyvalue the driver gets the same free orbit the pods have; if not,
	-- the class ignores it and nothing changes.
	eng:SetKeyValue( "limitview", "0" )
	eng:SetModel( "models/combine_apc.mdl" )
	eng:SetPos( self:GetPos() )
	eng:SetAngles( self:GetAngles() )
	eng:Spawn()
	eng:Activate()
	-- Lua-spawned engine vehicles can come up LOCKED on this engine even
	-- with the VehicleLocked keyvalue at 0 (jeep precedent in sv_vehicles).
	eng:Fire( "Unlock", "", 0 )

	-- rig wiring: the stub rides the body (identity transform), and the
	-- body channels its SYSTEM identity (health, lives, mounts, exits,
	-- cameras) back to the stub through the same NWs the pods always used.
	self:SetPos( eng:GetPos() )
	self:SetAngles( eng:GetAngles() )
	self:SetParent( eng )
	self.engine = eng
	eng.contentionStub = self
	eng:SetNWEntity( "con_vehicle", self )
	eng:SetNWEntity( "CombineVehicleParent", self )
	self:DeleteOnRemove( eng )
	print( "[Contention] Combine APC: engine body spawned (prop_vehicle_apc, GMod's apc_gmod.txt calibration)." )

	-- Passenger pods land next tick (the parent transform must settle once).
	timer.Simple( 0.1, function()
		if not IsValid( self ) then return end
		self:CreateSeats()
	end )
end

-- Spec: helper that spawns ONE seat pod. All editing is done by the tables
-- above; this function is generic on purpose (drop-in copy for other hulls).
-- Pods parent to the ENGINE BODY (the moving object), not the stub - the
-- stub is a parented child of the same body either way.
function ENT:CreateSeat( offsetPos, offsetAng, index, role )
	local pod = ents.Create( "prop_vehicle_prisoner_pod" )
	if not IsValid( pod ) then return nil end

	pod:SetKeyValue( "vehiclescript", "scripts/vehicles/prisoner_pod.txt" )
	pod:SetKeyValue( "limitview", "0" )
	pod:SetModel( "models/vehicles/prisoner_pod_inner.mdl" )
	pod:SetPos( self:LocalToWorld( offsetPos ) )
	pod:SetAngles( self:LocalToWorldAngles( offsetAng ) )
	pod:Spawn()
	pod:Fire( "Unlock", "", 0 ) -- Lua-spawned vehicles can come up locked
	if IsValid( self.engine ) then
		pod:SetParent( self.engine )
	else
		pod:SetParent( self )
	end
	pod:SetNoDraw( true ) -- the hull's own interior is the visual seat
	pod:SetCollisionGroup( COLLISION_GROUP_IN_VEHICLE )
	-- camera + seat-switch routing lands here; con_vehicle stays for the
	-- gamemode's vehicle-health/HUD wiring (and points at THIS stub, which
	-- is the LIVE registry entity)
	pod:SetNWEntity( "CombineVehicleParent", self )
	pod:SetNWEntity( "con_vehicle", self )
	pod:SetNWString( "con_role", role )
	pod:SetNWFloat( "con_seatnum", index )
	self:DeleteOnRemove( pod )

	self.Pods[ index ] = pod
	self.seats = self.Pods
	return pod
end

local SEAT_ROLES = { "engine", "passenger", "passenger", "passenger", "passenger" }

function ENT:CreateSeats()
	for i, spot in ipairs( self.SeatOffsets ) do
		local role = SEAT_ROLES[ i ] or "passenger"
		-- slot 1 is the engine driver seat: no pod is built for it
		if role ~= "engine" then
			self:CreateSeat( spot.pos, spot.ang, i, role )
		end
	end
end

-- Seat lookup by role (legacy name used by the gamemode's mount router).
-- Iterate by INDEX, not ipairs: Pods[1] is intentionally nil (engine seat)
-- and ipairs stops on the first hole.
function ENT:GetSeat( role )
	for i = 1, #self.SeatOffsets do
		local pod = self.Pods[ i ]
		if IsValid( pod ) and pod:GetNWString( "con_role" ) == role then return pod end
	end
	return nil
end

-- First free pod in definition order (also exposed for the shared mount
-- router). Skips the engine slot by construction.
function ENT:GetFreeSeat()
	for i = 1, #self.SeatOffsets do
		local pod = self.Pods[ i ]
		if IsValid( pod ) and not IsValid( pod:GetDriver() ) then return pod end
	end
	return nil
end

-- Legacy occupant lookup: seat 1 is now the ENGINE vehicle's driver seat.
function ENT:GetOccupant( index )
	if index == 1 then
		if IsValid( self.engine ) then return self.engine:GetDriver() end
		return nil
	end
	local pod = self.Pods[ index ]
	if IsValid( pod ) then return pod:GetDriver() end
	return nil
end

-- Per-frame logic on the stub: the engine body drives itself (wheel physics,
-- gear audio, dust - all engine-side now), so the stub only has to poll the
-- driver seat for the weapons: top pulse turret (IN_ATTACK) and the dumb
-- rpg_missile (IN_ATTACK2).
function ENT:Think()
	self:NextThink( CurTime() )
	local dt = FrameTime()
	if dt <= 0 then return true end

	local body = self.engine
	if not IsValid( body ) then return true end

	-- con_vhp mirror: the repair welder (and any other hull-trace consumer)
	-- reads the values off the entity the trace hits - the VISIBLE engine
	-- body - so the stub's registry numbers are mirrored onto it. Unchanged
	-- NW values do not produce replication traffic; lastMirroredHp guards
	-- the compare.
	local hp = self:GetNWFloat( "con_vhp", -1 )
	if hp ~= self.lastMirroredHp then
		self.lastMirroredHp = hp
		body:SetNWFloat( "con_vhp", hp )
		body:SetNWFloat( "con_vhpmax", self:GetNWFloat( "con_vhpmax", 1500 ) )
	end

	local driver = body:GetDriver()
	if not IsValid( driver ) then return true end

	-- driver weapons; the hull is the Inflictor-standing STUB (tiny, not
	-- solid), so FireBullets/rockets self-exclude exactly as before
	local now = CurTime()
	if driver:KeyDown( IN_ATTACK ) and now >= self.nextShot then
		self.nextShot = now + 0.14
		self:FireTurret( driver )
	end
	if driver:KeyDown( IN_ATTACK2 ) and now >= self.nextRocket then
		self.nextRocket = now + 4.5
		self:LaunchRocket( driver )
	end

	return true
end

-- Fire-origin slot (build 52): the birth spot fires along the CAMERA aim,
-- not the hull's facing, so an aim backwards (or steeply down) draws the
-- ray straight through the vehicle's own body (the hull AABB tops at
-- z ~136.8 and the born-at-z-100 turret muzzle sits beneath it) and the
-- bullet died at birth against the hull itself - the live report
-- "it would get stuck if the camera is pointed backwards". Slab test in
-- entity-local space: if the forward ray crosses the body's OBB anywhere
-- ahead, re-birth the shot just past the far face; hull meshes live
-- inside the OBB, and a ray that MISSES the OBB cannot graze the hull
-- either, so a kept src is already hull-clean. The muzzle stays
-- hull-fixed on purpose: engine attachment data is proven undependable
-- on this rig (the live "shots from 0, 0, 0" report), and a hull-edge
-- birth along the beam is the trustworthy aim-tracking proxy.
local GUN_MUZZLE_PAD = 6
local function gunMuzzleOut( body, src, dir )
	local mins, maxs = body:OBBMins(), body:OBBMaxs()
	local l0 = body:WorldToLocal( src )
	local d = body:WorldToLocal( src + dir ) - l0
	if d:LengthSqr() <= 0 then return src end
	d:Normalize()
	local tIn, tOut = -math.huge, math.huge
	if d.x == 0 then
		if l0.x < mins.x or l0.x > maxs.x then return src end
	else
		local a, b = ( mins.x - l0.x ) / d.x, ( maxs.x - l0.x ) / d.x
		if a > b then a, b = b, a end
		if a > tIn then tIn = a end
		if b < tOut then tOut = b end
	end
	if d.y == 0 then
		if l0.y < mins.y or l0.y > maxs.y then return src end
	else
		local a, b = ( mins.y - l0.y ) / d.y, ( maxs.y - l0.y ) / d.y
		if a > b then a, b = b, a end
		if a > tIn then tIn = a end
		if b < tOut then tOut = b end
	end
	if d.z == 0 then
		if l0.z < mins.z or l0.z > maxs.z then return src end
	else
		local a, b = ( mins.z - l0.z ) / d.z, ( maxs.z - l0.z ) / d.z
		if a > b then a, b = b, a end
		if a > tIn then tIn = a end
		if b < tOut then tOut = b end
	end
	-- tIn > tOut (miss) or tOut < 0 (the box lies entirely behind the
	-- birth): keep src. Otherwise the beam crosses the hull anywhere
	-- ahead - slot the birth past the far face.
	if tIn > tOut or tOut < 0 then return src end
	return body:LocalToWorld( l0 + d * ( tOut + GUN_MUZZLE_PAD ) )
end

function ENT:FireTurret( shooter )
	local body = IsValid( self.engine ) and self.engine or self
	local dir = crosshairDir( shooter )
	if dir:Length() < 0.05 then return end

	-- the verified local turret spot via LocalToWorld - attachments are
	-- not dependable server-side on this rig (the "shots from 0, 0, 0"
	-- live report) - then slotted outside the hull along the beam (see
	-- gunMuzzleOut above) so backwards/steep aims can never start inside
	-- the hull's own collision and stick
	local src = gunMuzzleOut( body, body:LocalToWorld( MUZZLE ), dir )

	self.cannonSwap = not self.cannonSwap
	-- raw file playback (no sound-script dependency on this install)
	self:EmitSound( CANNON_WAVS[ self.cannonSwap and 2 or 1 ], 100, math.random( 94, 108 ) )

	-- Manual tracer (the live "lmb shoots from 0"): the wiki's
	-- Entity:FireBullets states "Due to how FireBullets is set up
	-- internally, bullet tracers will always originate from the first
	-- attachment/index 1. This can be avoided by supplying your own
	-- tracer effect." This stub has NO attachment 1 at all, so the
	-- engine tracer births the beam at the world origin regardless of
	-- the (probe-proven, non-zero) Src. Fix per the doc: suppress the
	-- engine-side tracer (Bullet.Tracer = "show tracer for every x
	-- bullets", 0 = never; TrueFreq 0 disables - the standard Source
	-- tracerFreq guard) and draw OUR tracer from src to the bullet's
	-- real hitpos in the callback below. Round-two lever if 0 ever
	-- fails to suppress (also documented): the callback can return
	-- { effects = false } - kills every default effect, impact FX
	-- included - plus a manual Impact effect in its place.
	self:FireBullets( {
		Attacker = shooter,
		Inflictor = self,
		Src = src,
		Dir = dir,
		IgnoreEntity = body,
		Spread = Vector( 0.015, 0.015, 0 ),
		Num = 1,
		Damage = 12,
		Force = 55,
		Distance = 6000,
		Tracer = 0,
		TracerName = "AR2Tracer",
		Callback = function( _, tr )
			-- our tracer, from the muzzle this time: Start = muzzle
			-- world pos, Origin = where the bullet actually ended up
			-- (the trace the engine just did), Normal = the fire dir.
			-- The 4th bool ignores the prediction filter - util.Effect's
			-- own note recommends it when dispatching from the server.
			local fx = EffectData()
			fx:SetStart( src )
			fx:SetOrigin( tr.HitPos )
			fx:SetNormal( dir:GetNormalized() )
			fx:SetEntity( body )
			util.Effect( "Tracer", fx, true, true )
			if not isEnemyOf( tr.Entity, shooter, self ) then return { damage = false } end
		end,
	} )
end

function ENT:LaunchRocket( shooter )
	local body = IsValid( self.engine ) and self.engine or self
	-- above the hull's roof tube, LocalToWorld on the verified local spot
	-- (attachments are not dependable server-side on this rig)
	local src = body:LocalToWorld( ROCKET_MUZZLE )

	local dir = crosshairDir( shooter )
	dir:Normalize()

	-- Dumb-fire HL2 rocket: spawn, aim, launch. The engine class handles the
	-- flight/explosion; the smoke trail is the missile's own affair.
	local rocket = ents.Create( "rpg_missile" )
	if not IsValid( rocket ) then
		print( "[Contention] APC: rpg_missile unavailable, shot skipped." )
		return
	end
	rocket:SetPos( src )
	rocket:SetAngles( dir:Angle() )
	rocket:SetOwner( shooter ) -- credit + lets relations check the shooter
	rocket:Spawn()
	rocket:SetVelocity( dir * 3600 )
	rocket:EmitSound( ROCKET_IGNITE, 90, math.random( 98, 106 ) )
	self:EmitSound( ROCKET_WAV, 100, math.random( 92, 100 ) )
end

-- Hull mounting for the engine body: the driver enters the ENGINE seat via
-- EnterVehicle - the same call the shared router makes for the jeep body -
-- and later pressers fill the passenger pods. The engine's own Use is
-- suppressed in both paths so exactly one of the two outcomes can happen
-- (the shared router adds its own idempotence guards the same way).
hook.Add( "PlayerUse", "contention_apc_hullmount", function( ply, ent )
	if not IsValid( ent ) or ent:GetClass() ~= "prop_vehicle_apc" then return end
	local stub = ent.contentionStub
	if not IsValid( stub ) then return end
	if not ply:Alive() or ply:InVehicle() then return end
	if ply:GetNWBool( "con_editing", false ) then return end
	-- honor the exit lock: within half a second of leaving this rig, any
	-- use on the hull is refused - the tail of the very press that ejected
	-- a driver must not find the seat empty and re-mount it (live "i
	-- can't leave only the drivers seat")
	if ply.conExitLock and CurTime() < ply.conExitLock then return false end

	local driver = ent:GetDriver()
	if not IsValid( driver ) then
		-- DEFERRED driver mount: the mounting press is still inside its use
		-- processing when this hook runs. If we EnterVehicle NOW (as every
		-- build up to 29 did), the engine sees a driver appear mid-use and
		-- the SAME E press ejects them immediately (live "upon entering the
		-- APC i get kicked out of it immediately": seven enter/eject loops,
		-- and not one probe row ever printed, so the seat never held for
		-- even 0.6 s). The press tail now finishes while the player is
		-- still standing; the mount lands next tick, out of any use
		-- processing. The lock check above already consumed this press's
		-- verdict; the deferred mount only re-validates.
		timer.Simple( 0, function()
			if not IsValid( ply ) or not ply:Alive() or ply:InVehicle() then return end
			if not IsValid( ent ) or not IsValid( ent.contentionStub ) then return end
			if IsValid( ent:GetDriver() ) then return end
			ply:EnterVehicle( ent )
			print( string.format( "[Contention] %s mounted %s (driver).", ply:Nick(), ent:GetClass() ) )
		end )
		return false
	end

	-- driver seat taken: fill the passenger bay instead
	local pod = stub.GetFreeSeat and stub:GetFreeSeat() or nil
	if IsValid( pod ) then
		ply:EnterVehicle( pod )
		print( string.format( "[Contention] %s mounted %s (passenger).", ply:Nick(), pod:GetClass() ) )
		return false
	end
	ply:ChatPrint( "Vehicle full - every seat is taken." )
	return false
end )

-- Seated interactions on THIS rig, deterministic by key: E exits (both seat
-- kinds - engine-side exit handling has wedged after the driver<->pod swaps,
-- live report "now i cant leave the APC after switching seats forth and
-- back"; the engine's own path still runs when it can, double exit is a
-- no-op), and 1-5 swap seats (seat 1 = the engine driver seat).
hook.Add( "PlayerButtonDown", "contention_apc_seatkeys", function( ply, button )
	if not ply:Alive() or not ply:InVehicle() then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_apc" then return end

	if button == KEY_E then
		-- pods exit natively; the engine driver seat's E goes through the
		-- engine's own handling, which can wedge instead of exiting (live
		-- report "confirmed, i can't leave only the drivers seat" - closed
		-- in build 30: E and F both leave cleanly now) - the exit lock set
		-- on leave turns a wedged press into a no-reseat path
		ply:ExitVehicle()
		return
	end
	if button == KEY_F then
		-- deterministic leave for the whole rig: F is a key the engine
		-- vehicle handling never looks at, so it cannot be wedged. The
		-- flashlight's own F binding may toggle beside it - harmless.
		ply:ExitVehicle()
		return
	end

	local idx = SEAT_KEYS[ button ]
	if not idx then return end

	local target
	if idx == 1 then
		-- engine driver seat: the engine vehicle itself
		target = body.engine
	else
		target = body.Pods and body.Pods[ idx ] or nil
	end
	if not IsValid( target ) or target == seat then return end
	if IsValid( target:GetDriver() ) then
		ply:ChatPrint( "Seat " .. idx .. " is taken." )
		return
	end
	ply:ExitVehicle()
	-- the re-enter takes one tick: same-tick ExitVehicle+EnterVehicle on
	-- engine vehicles has wedged the driver-input state enough to stop
	-- exits for the rest of the session (the same live report); the exit
	-- repositioning on the leave side skips because its delayed SetPos
	-- checks InVehicle after the re-seat has landed
	timer.Simple( 0, function()
		if not IsValid( ply ) or ply:InVehicle() then return end
		ply:EnterVehicle( target )
	end )
end )

-- Exit repositioning: drop exiting players OUTSIDE the hull so they never
-- rematerialize inside the physics mesh. Delayed one tick; skips when the
-- player re-seated within the same frame (seat switching above). Runs for
-- BOTH the engine driver seat and the pods: the engine body carries the
-- CombineVehicleParent stub on purpose, and con_seatnum defaults to 1 (the
-- driver's exit slot) for it.
hook.Add( "PlayerLeaveVehicle", "contention_apc_exit", function( ply, vehicle )
	if not IsValid( vehicle ) then return end
	local body = vehicle.GetNWEntity and vehicle:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_apc" then return end

	-- exit lock (0.5 s), engine seat only: the E press that ejects the
	-- driver keeps travelling and can re-dispatch a mount on the
	-- now-empty hull in the same tick - the lock is what the hull-mount
	-- hook honors to refuse it. Pod leaves stay instant to re-use.
	if vehicle == body.engine then
		ply.conExitLock = CurTime() + 0.5
	end

	local seatIdx = math.floor( vehicle:GetNWFloat( "con_seatnum", 1 ) )
	local exitSpot = body.ExitOffsets and body.ExitOffsets[ seatIdx ] or body.ExitOffsets[ 1 ]
	if not exitSpot then return end

	local seatPos = vehicle:GetPos()
	local desired = body:LocalToWorld( exitSpot.pos )
	-- trace so walls and other hull geometry never block the exit; the
	-- engine body must be in the filter too or the exiting driver wedges
	-- against the hull's own collision (the stub is not solid)
	local eng = body.engine
	local tr = util.TraceLine( { start = seatPos, endpos = desired, filter = { body, vehicle, eng }, mask = MASK_SOLID } )
	local pos = tr.Hit and ( tr.HitPos - tr.Normal * 18 ) or desired

	timer.Simple( 0, function()
		if not IsValid( ply ) or ply:InVehicle() then return end
		ply:SetPos( pos )
	end )
end )

-- Mount note: E exit on the engine driver seat can wedge engine-side (the
-- live reports), so F is the deterministic leave key for the whole rig -
-- teach it exactly when it matters, when a driver takes the engine seat.
hook.Add( "PlayerEnteredVehicle", "contention_apc_exitnote", function( ply, vehicle )
	if not IsValid( vehicle ) then return end
	local stub = vehicle.contentionStub
	if IsValid( stub ) and vehicle == stub.engine then
		ply:ChatPrint( "Press F to leave the APC." )
	end
end )

end -- SERVER

if CLIENT then

-- Explicit draw: the engine's default draw lives in the base class, and our
-- classes cannot rely on a base at registration time (see the header note).
-- The controller stub is NoDraw - only the engine body renders - so bail
-- before DrawModel just in case.
function ENT:Draw()
	if self:GetNoDraw() then return end
	self:DrawModel()
end

-- CLIENT-side gun-rig renderer (build 45; the ramp into it - see the
-- tunables note). The pose PARAM netvars are contested by engine C++, so
-- the render chases the AIM UPLINK (con_gunaim) instead: per render
-- frame, angle-space, written last-word before the bones (build 33's
-- lesson). The 35-38 tester-tracked era did exactly this. Pose READ-BACK
-- client-side is normalized 0-1 (converted through the model's ranges);
-- the never-coherent read-modify-write is avoided by keeping the chase
-- state in Lua (conGunYaw/Pitch). Everything is guarded per the
-- pose-param house rule: an unexpected pose name (the build 26 crash)
-- or a realm-missing method (the build 32 InvalidateBoneCache error)
-- can only degrade this renderer, never kill a frame or a weapon.
local function apcGunRanges( body )
	local cached = body.conGunRanges
	if cached ~= nil then return cached or nil end
	local okY, yMin, yMax = pcall( body.GetPoseParameterRange, body, "vehicle_weapon_yaw" )
	local okP, pMin, pMax = pcall( body.GetPoseParameterRange, body, "vehicle_weapon_pitch" )
	if okY and okP and yMin ~= yMax and pMin ~= pMax then
		body.conGunRanges = { yMin = yMin, yMax = yMax, pMin = pMin, pMax = pMax }
	else
		body.conGunRanges = false
	end
	return body.conGunRanges or nil
end

-- Angle-space pursuit: travel the SHORTEST signed distance between two
-- poses, step-capped, staying in canonical pose space. math.Approach
-- has no wrap awareness - a barrel at pose +179 chasing -179 (the same
-- physical direction across the rig's seam) would grind 358 deg the
-- long way, the visible "turns back" artifact of build 36 rows.
local function approachPose( cur, des, maxStep )
	local diff = math.NormalizeAngle( des - cur )
	if math.abs( diff ) <= maxStep then return des end
	return math.NormalizeAngle( cur + ( diff < 0 and -maxStep or maxStep ) )
end

-- The render-frame gun renderer (build 45 architecture, kept after the
-- build-51 closure): the pose PARAM netvars are CONTESTED by engine C++
-- (per-tick writes on top of the spawn/exit park "init -> 90"), so a
-- smoother chained to the netvar piped the writer's values straight into
-- the render. This renderer renders from OUR channel instead - the
-- body's con_gunaim NWAngle - chased per RENDER frame in angle-space
-- and written as the LAST word before the bones: the pre-43 chase
-- architecture (build 33's lesson), fed by the same uplink the testers
-- validated across builds 35-38 and again through the per-state
-- rosetta of builds 50-51. The chase state lives in Lua (conGunYaw/
-- Pitch); the engine writer's parks can no longer reach the render, and
-- its per-tick stomps are overwritten every frame before the bones.
local function apcRenderGun( body, dt )
	local rng = apcGunRanges( body )
	if not rng then return end

	local driver = body:GetDriver()
	local aim = body:GetNWAngle( "con_gunaim" )
	local desYaw, desPitch = GUN_YAW_BASE_EMPTY, 0
	local yawRate, pitchRate = GUN_YAW_RATE * 0.5, GUN_PITCH_RATE * 0.5
	if IsValid( driver ) and ( aim.p ~= 0 or aim.y ~= 0 ) then
		yawRate, pitchRate = GUN_YAW_RATE, GUN_PITCH_RATE
		-- Normalize AFTER the base shift: the shift lives in angle
		-- space, and clamping the raw shift pinned a full 90-deg aim
		-- branch onto pose -180 (the build 36 branch bug, see the
		-- tunables note). The clamp stays belt-and-braces; on this
		-- full-circle rig it never binds.
		desYaw = math.Clamp( math.NormalizeAngle( math.NormalizeAngle( aim.y - body:GetAngles().y ) + GUN_YAW_BASE_DRIVER ), rng.yMin, rng.yMax )
		desPitch = math.Clamp( GUN_PITCH_SIGN * aim.p, rng.pMin, rng.pMax )
	end
	-- else: empty seat or the aim has not arrived yet - the nose POSE
	-- (EMPTY-law identity: GUN_YAW_BASE_EMPTY = 0 = the drawn barrel
	-- fronts), at half rate.

	-- angle-space chase in our own Lua state, written last before draw;
	-- the first-ever frame adopts the target directly (no sweep-in).
	body.conGunYaw = approachPose( body.conGunYaw or desYaw, desYaw, yawRate * dt )
	body.conGunPitch = approachPose( body.conGunPitch or desPitch, desPitch, pitchRate * dt )
	body:SetPoseParameter( "vehicle_weapon_yaw", body.conGunYaw )
	body:SetPoseParameter( "vehicle_weapon_pitch", body.conGunPitch )
	if body.InvalidateBoneCache then body:InvalidateBoneCache() end
end

hook.Add( "PreDrawOpaqueRenderables", "contention_apc_gunrig", function()
	for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
		if IsValid( body ) and IsValid( body:GetNWEntity( "con_vehicle" ) ) then
			local ok, err = pcall( apcRenderGun, body, FrameTime() )
			if not ok and not body.conGunErrShown then
				body.conGunErrShown = true
				print( "[Contention] APC gun rig client error: " .. tostring( err ) )
			end
		end
	end
end )

-- Third-person orbit for EVERY occupant (engine driver + passengers): the
-- camera sits behind the player's mouse-aim angles, anchored to the hull
-- stub (parented to, and co-located with, the engine body), with an
-- anti-clip trace; mouse look spins the seat's eye angles and this view
-- follows. The seat's con_aim uplink below is what the SERVER aims hull
-- weapons with - see the note in the SERVER block.
local camSmooth = {}

hook.Add( "CalcView", "contention_apc_3rdperson", function( ply, pos, ang, fov )
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_apc" then return end

	local aim = ply:EyeAngles()
	aim = Angle( math.Clamp( aim.p, -58, 62 ), aim.y, 0 )
	local id = body:EntIndex()
	local sm = camSmooth[ id ] or aim
	sm = LerpAngle( math.min( FrameTime() * 8, 1 ), sm, aim )
	sm.r = 0
	camSmooth[ id ] = sm

	-- Upload the angle this seat's client actually renders: the SERVER's
	-- weapons aim with it (crosshairDir, see the shared note in the SERVER
	-- block). GMod networked vars written clientside do NOT reach the
	-- server (build 24 probe proved it), so this travels over net. Sends
	-- only when the smoothed view changed - an idle mouse sends nothing.
	if not seat.conAimSent
		or math.abs( sm.p - seat.conAimSent.p ) > 0.3
		or math.abs( math.NormalizeAngle( sm.y - seat.conAimSent.y ) ) > 0.3 then
		seat.conAimSent = Angle( sm.p, sm.y, sm.r )
		net.Start( "contention_setvehaim" )
		net.WriteAngle( sm )
		net.SendToServer()
	end

	local pivot = body:WorldSpaceCenter()
	local dist = body.CamDistance or 250
	local desired = pivot - sm:Forward() * dist + Vector( 0, 0, body.CamHeight or 62 )

	local tr = util.TraceLine( { start = pivot, endpos = desired, filter = { body, seat }, mask = MASK_SOLID_BRUSHONLY } )
	if tr.Hit then
		desired = tr.HitPos - sm:Forward() * 12
	end

	return { origin = desired, angles = sm, fov = fov }
end )

-- camera cache cleanup when a hull is removed
hook.Add( "EntityRemoved", "contention_apc_camclean", function( ent )
	camSmooth[ ent:EntIndex() ] = nil
end )

end -- CLIENT
