AddCSLuaFile()

-- ============================================================================
-- Combine APC: driver and 4 passenger pods. Standalone engine-body SENT.
-- The project replaced the custom-driven hull with GMod's `prop_vehicle_apc`
-- (the same approach as the jeep). The engine controls driving, audio, and
-- animation.
--
-- Architecture:
--   * This class is an invisible controller stub with no draw and no solid.
--     It carries the vehicle-system identity for `contention_veh_apc`:
--     the health and explosion registry in `sv_vehicles.lua`, the vehicle
--     type spawn definition (`con_vehtype`), and the ownership network
--     variables. It also carries the legacy seat API (`self.seats`,
--     `GetSeat`, `GetFreeSeat`, `GetOccupant`).
--   * `Initialize` spawns the drivable body (`prop_vehicle_apc` with GMod's
--     `scripts/vehicles/apc_gmod.txt`, verified in `garrysmod_dir.vpk`; the
--     sandbox menu APC uses the same class and script pair). The stub is a
--     parented child with an identity transform at the body position. The
--     body sends its system identity back through `con_vehicle` and
--     `CombineVehicleParent`.
--   * Seat 1 is the engine body. Pods 2 to 5 are
--     `prop_vehicle_prisoner_pod` entities (`Pods[1]` stays empty). E enters,
--     the number keys switch pods, and E leaves. All paths use the parent
--     network variables, so both seat types share one mount and exit path.
--   * Known issue 7: pod 2 is the gunner. The turret (`IN_ATTACK`) and the
--     roof rocket (`IN_ATTACK2`) belong to the occupant of seat 2. The driver
--     cannot fire and only drives. An empty gunner seat leaves the turret
--     parked in the neutral position.
--   * Weapons aim at the client crosshair. The orbit camera on the client
--     sends the angle that it renders over `contention_setvehaim`. The
--     receiver stores it on the seat (`con_aim`), and the server weapons read
--     that value. The receiver also sends the gunner aim to the body as
--     `con_gunaim` for the turret renderer.
--   * Muzzles are fixed local offsets on the hull and use
--     `body:LocalToWorld`. Engine attachment data is not reliable on this rig
--     (the live "shots from 0, 0, 0" report), so the attachment preference
--     stays off.
--   * The client renders the turret from `con_gunaim`. The code writes that
--     value immediately before the bones. Engine C++ also writes the pose
--     parameters, so nothing reads from them (see the tunables note and the
--     client renderer).
--
-- Provenance (verified against the VPK files on this installation):
-- `scripts/vehicles/apc_gmod.txt` and `base_vehicles.lua` are in
-- `garrysmod_dir.vpk`. `combine_apc.mdl` (pose parameters and hull extents) is
-- in `hl2_misc_dir.vpk`. The vehicle sound scripts are in
-- `hl2_game_sounds_vehicles.txt`.
-- Edit the offset tables below to move the passenger seats, exits, and camera.
-- ============================================================================

ENT.Type = "anim"
-- No `ENT.Base`: engine base classes (`base_gmodentity`) reach the
-- `scripted_ents` registry only after the engine finishes booting. That moment
-- is after `CON.RegisterClasses` runs. A base link here is therefore broken:
-- the class stores, but the default client draw from the base does not work.
-- This defect also caused the missing helicopter models (live report: "Trying
-- to derive entity ... from non existant entity base_gmodentity!").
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

-- BF4-style heat gauge (live idea, quoted: a hidden 0.0-to-1.0 internal
-- heat gauge where every bullet adds a fixed heat value while a constant
-- background decay vents it; hitting 1.0 locks the gun for the overheat
-- penalty). The 0.14s autocannon rate stays as the IN-BURST cadence -
-- the gauge is the pacing across bursts:
local TURRET_BURST_CADENCE = 0.14
local TURRET_HEAT_PER_SHOT = 0.075	-- receipts: at the 0.14s cadence this
-- RE-TUNED to "locks in about 3.5 seconds of sustained fire (about 25
-- shots)". The decay during the burst removes 0.25 gauge per second, so the
-- per-shot value must include it. The old 0.05 was too low (build 110
-- evidence: the burst felt like "does not overheat at all"; the jeep case
-- already showed this).
local TURRET_HEAT_DECAY = 0.25		-- gauge slots vented per second while unlocked
local TURRET_VENT_LOCKOUT = 3.75	-- overheat penalty, seconds (receipt: +50%)

-- VERSION BOOT PRINT: every load announces itself - the "which code was
-- live" ambiguity died a build too late; these fillers make it explicit
print( "[Contention] APC heat gauge mounted (build " .. ( CON and CON.BUILD or "?" ) .. ")" )

-- Muzzles, LOCAL to the hull in the mesh's real frame - resolved with
-- body:LocalToWorld, the same proven sync realm as the seat spots and
-- exit points (the live "shots are being shot from the 0, 0, 0" report:
-- engine-side attachment data is not dependable on this rig, so the
-- attachment preference is OFF entirely). MUZZLE sits at the turret top
-- bar.
--
-- Cannon birth law (build 53): the bullet is born at LocalToWorld(
-- MUZZLE ) + dir * GUN_MUZZLE_ARM - a SHORT, FIXED arm along the beam
-- that hugs the turret roof and rides pitch/yaw with the aim, so the
-- tracer reads as leaving the drawn barrel at every angle. Births past
-- the far hull-OBB face instead (build 52's hull-slot law) sat up to
-- tens of units off the rig on steep aims - "tracers flying in the
-- air". Never-stick was never about the birth point: FireBullets'
-- IgnoreEntity = body is what self-excludes the hull.
local MUZZLE = Vector( 0, 28, 100 )
local GUN_MUZZLE_ARM = 24
-- The roof tube is at z 175, above the hull AABB (the extents end at z
-- 136.8). A rocket that spawns inside the hull detonates on its own hull
-- (the same failure as the mines that stayed on the helicopter).
local ROCKET_MUZZLE = Vector( 0, 55, 175 )

-- Turret traverse: the client renders from the clean channel, the body's
-- `con_gunaim` network angle. The code follows it each render frame in angle
-- space and writes it immediately before the bones. Engine C++ also writes
-- the pose parameters (the spawn and exit code writes "init -> 90" and
-- per-tick values during driving, proven by the build 43 to 45 instrument
-- chain), so nothing reads from them. A smoother connected to the network
-- variable passed the engine writes into the render. The server-side
-- parameter stream is removed: `Think` sends nothing, and the chase rewrites
-- the parameters every frame, so an engine write lasts one network tick at
-- most.
--
-- The drawn gun skin depends on the seat state (build 51 rule). The engine
-- draws it at pose + 90 while the gunner seat (pod 2, known issue 7) is
-- occupied, and at pose + 0 while the seat is empty (identity: 0 front, +90
-- left, -90 right, 180 back). The yaw setpoint depends on the state. The
-- aiming branch shifts -90 so the drawn barrel matches the crosshair. The
-- empty branch keeps the identity nose rest at 0.
--
-- Rig facts (build 36): normalize the desired pose after the base shift and
-- follow the shortest signed distance (`approachPose`). Clamping the raw
-- shift put a 90-degree aim branch at pose -180. A pursuit that ignored the
-- wrap moved visibly backward across the seam ("turns back"). Rates 120 and
-- 70 are the tester-validated chase pace. Empty and idle runs use half.
local GUN_YAW_RATE = 120
local GUN_PITCH_RATE = 70
local GUN_YAW_BASE_AIM = -90	-- under the occupied skin's pose + 90
local GUN_YAW_BASE_EMPTY = 0	-- identity map: the drawn nose fronts
local GUN_PITCH_SIGN = 1

if SERVER then

-- Seat switching key map (shared with PlayerButtonDown below)
local SEAT_KEYS = { [KEY_1] = 1, [KEY_2] = 2, [KEY_3] = 3, [KEY_4] = 4, [KEY_5] = 5 }

-- Aim channel: hull weapons must hit at the shooter's crosshair, which the
-- shooter's client renders and follows with its orbit camera. The server's
-- replicated eye angle is the hull-composed pointer (both the build 23 and 24
-- probes) and cannot serve as the crosshair setpoint. The upload path: the
-- client `CalcView` sends the angle that it renders over
-- `contention_setvehaim` (client network variables do not reach the server;
-- the build 24 probe read 0.0 0.0 back), and the receiver stores it on the
-- seat. The channel is shared with the helicopter file. The `net.Receive`
-- handler is owned here (one registration; see the note at the receiver).
if not CONTENTION_VEH_AIM_REGISTERED then
	CONTENTION_VEH_AIM_REGISTERED = true
	util.AddNetworkString( "contention_setvehaim" )
end
-- The shared aim receiver lives here and only here. GMod's `net.Receive` uses
-- the last registered handler, and this file loads before the helicopter, so
-- a duplicate registration elsewhere would replace this one. The build 33 gun
-- hand-off failed in exactly that way (the narrower helicopter copy came last,
-- the publish below never ran, and heartbeats read "aim p y( 0.0 0.0 )"
-- forever). This receiver stores `seat.con_aim` for both vehicles and
-- publishes the gun hand-off for the APC gunner pod only (known issue 7:
-- seat 2 owns the turret).
net.Receive( "contention_setvehaim", function( _, ply )
	if not IsValid( ply ) or not ply:IsPlayer() then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local parent = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	local received = net.ReadAngle()
	if IsValid( parent ) and parent:GetClass() == "contention_veh_heli"
		and seat:GetNWString( "con_role", "" ) == "gunner" then
		-- The TV-guided missile steers with the unclamped camera angle.
		seat.con_tvaim = Angle( received.p, received.y, 0 )
		received = CON.ClampHeliGunnerAim( parent, received )
	end
	seat.con_aim = received
	seat.con_aim_owner = ply
	-- Gun-rig hand-off: seat 2's occupant has the guns, so ONLY that
	-- seat publishes their smoothed camera - the driver's mouse
	-- uploads nothing weapon-related anymore. The angle rides on the APC
	-- ENGINE BODY (the class the CLIENT turret renderer reads back as
	-- con_gunaim), throttled per-sender on the sending seat, ~0.3 deg
	-- deadzone like the uplink itself.
	if seat.GetNWString
		and seat:GetNWString( "con_role" ) == "gunner"
		and IsValid( parent )
		and parent.GetClass and parent:GetClass() == "contention_veh_apc"
		and IsValid( parent.engine ) then
		local a = seat.con_aim
		local prev = seat.lastGunAim
		if not prev or math.abs( a.p - prev.p ) > 0.3
			or math.abs( math.NormalizeAngle( a.y - prev.y ) ) > 0.3 then
			-- first publish of a gunner session: prove the whole chain
			-- (uplink -> role/class filter -> body NWAngle) reached its
			-- end in the console - if this line is absent while the test
			-- sits in pod 2 with the mouse moving, the publish filter is
			-- the broken link, not the renderer
			if not prev then
				print( "[Contention] APC gunner seat: aim channel online." )
			end
			seat.lastGunAim = Angle( a.p, a.y, 0 )
			parent.engine:SetNWAngle( "con_gunaim", seat.lastGunAim )
		end
	end
end )

function ENT:Initialize()
	self.Pods = {}
	self.seats = self.Pods -- legacy alias: sv_vehicles' mount router reads .seats
	self.nextShot = 0
	self.nextRocket = 0
	-- the BF4-style heat gauge (constants block at the top of this file);
	-- turretLockedUntil 0 = barrel unlocked
	self.turretHeat = 0
	self.turretLockedUntil = 0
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

-- Pods follow the physical engine body but point back at this registry hull.
function ENT:CreateSeat( offsetPos, offsetAng, index, role )
	return CON.CreateVehicleSeat( self, self.engine, offsetPos, offsetAng, index, role )
end

local SEAT_ROLES = { "engine", "gunner", "passenger", "passenger", "passenger" }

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
-- gear audio, dust, all engine-side now), so the stub only polls the gunner
-- pod (seat 2, known issue 7) for the weapons: the top pulse turret
-- (`IN_ATTACK`) and the dumb `rpg_missile` (`IN_ATTACK2`). The driver has no
-- fire paths. Driving and aiming the hull use the engine body.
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

	-- Burn band (known issue 6): the hull ignites below 25% health and burns
	-- until it is destroyed or a weld raises health above the band. This
	-- follows the HL2 APC burn-before-death behavior. Health comes from the
	-- mirror read above (-1 default skips in the helper).
	CON.VehicleBurn( body, hp, self:GetNWFloat( "con_vhpmax", 1500 ) )

	-- Gunner poll (known issue 7): the occupant of seat 2 owns both guns. The
	-- inflictor is this stub (small and not solid). The cannon excludes itself
	-- through `FireBullets` `IgnoreEntity = body`, and the rocket spawns above
	-- the hull AABB (see the muzzle cluster).
	local gunner = self:GetOccupant( 2 )
	local gunOcc = IsValid( gunner )
	-- stale-entity armor: vehicles spawned by an older file version can
	-- lack the gauge fields entirely (hot-reload ladders, old sessions);
	-- the fields are built here at Initialize for every fresh spawn, but
	-- a horse from before build 110 must not error the whole poll
	if self.turretHeat == nil then self.turretHeat = 0 end
	if self.turretLockedUntil == nil then self.turretLockedUntil = 0 end
	-- Occupancy beacon: the authoritative server state mirrors to the engine
	-- body for the client pose check (change-guarded like the health mirror,
	-- so a seated gunner costs no extra traffic). The build 79 renderer
	-- trusted `pod:GetDriver()` on the client, and the live report ("turret
	-- does not follow the gunner's camera") had a healthy fire path. That
	-- report points to the client-side seat binding that the old engine-body
	-- check never exercised. The server poll cannot be wrong about who sits in
	-- pod 2.
	if gunOcc ~= self.lastGunOccupied then
		self.lastGunOccupied = gunOcc
		body:SetNWBool( "con_gunoccupied", gunOcc )
		-- Heat-bar cleanup: the departing gunner's pod would keep its last
		-- value, and the next gunner's first eye frames would read a stale
		-- gauge. The mirror clears on the transition.
		if not gunOcc and IsValid( self.heatBookedPod ) then
			self.heatBookedPod:SetNWFloat( "con_veheat", -1 )
			self.heatBookedPod:SetNWBool( "con_veheatlocked", false )
		end
		self.heatBookedPod = nil
		print( "[Contention] APC gunner seat " .. ( gunOcc and "occupied - turret follows the gunner." or "empty - turret parked." ) )
	end

	local now = CurTime()

	-- Cool and expire overheat even while unmanned so the turret never freezes.
	if self.turretLockedUntil ~= 0 and now >= self.turretLockedUntil then
		self.turretLockedUntil = 0
		self.turretHeat = 0
	end
	if self.turretLockedUntil == 0 and self.turretHeat > 0 then
		self.turretHeat = math.max( 0, self.turretHeat - TURRET_HEAT_DECAY * dt )
	end

	if not gunOcc then
		if self.turretHeat <= 0 and self.turretLockedUntil == 0 and not body:IsOnFire() then
			self:NextThink( now + 0.1 )
		end
		return true
	end

	if gunner:KeyDown( IN_ATTACK ) and self.turretLockedUntil == 0 and now >= self.nextShot then
		self.nextShot = now + TURRET_BURST_CADENCE
		self:FireTurret( gunner )
		-- Each shot increases the gauge. A value of 1.0 locks the barrel for
		-- the overheat penalty. The cue is the fire sound at a much lower
		-- pitch. A separate vent sound is a possible future addition.
		self.turretHeat = self.turretHeat + TURRET_HEAT_PER_SHOT
		if self.turretHeat >= 1 then
			self.turretHeat = 1
			self.turretLockedUntil = now + TURRET_VENT_LOCKOUT
			self:EmitSound( CANNON_WAVS[ 1 ], 80, 55 )
			print( "[Contention] APC turret overheated - venting " .. TURRET_VENT_LOCKOUT .. "s." )
		end
	end
	if gunner:KeyDown( IN_ATTACK2 ) and now >= self.nextRocket then
		self.nextRocket = now + 4.5
		self:LaunchRocket( gunner )
		-- The gunner HUD shows the rocket cooldown from the firing pod.
		local firingPod = gunner:GetVehicle()
		if IsValid( firingPod ) then firingPod:SetNWFloat( "con_apc_rockett", self.nextRocket ) end
	end

	-- HEAT NETWORK STATE (client bar): the value is stored on the gunner's own
	-- pod. The gunner's client reads it from `ply:GetVehicle()`, so a pod-2
	-- write stays invisible to the pilot and the passengers (a hull-wide
	-- mirror would show a gun that their seat never fires). This poll runs
	-- only while pod 2 is occupied, so the state stops when the seat empties.
	-- The exit transition above clears the stale mirror.
	local pod = gunner:GetVehicle()
	if IsValid( pod ) then
		self.heatBookedPod = pod
		local q = math.floor( self.turretHeat * 100 + 0.5 ) / 100
		if pod:GetNWFloat( "con_veheat", -1 ) ~= q then
			pod:SetNWFloat( "con_veheat", q )
		end
		local lock = self.turretLockedUntil > now
		if pod:GetNWBool( "con_veheatlocked", false ) ~= lock then
			pod:SetNWBool( "con_veheatlocked", lock )
		end
	end

	return true
end

function ENT:FireTurret( shooter )
	local body = IsValid( self.engine ) and self.engine or self
	local dir = CON.SeatCrosshairDir( shooter )
	if dir:Length() < 0.05 then return end

	-- birth law: verified turret spot + the fixed arm along the beam
	-- (muzzle-cluster note); IgnoreEntity = body keeps any birth
	-- inside the hull's silhouette from self-impacting
	local src = body:LocalToWorld( MUZZLE ) + dir * GUN_MUZZLE_ARM

	self.cannonSwap = not self.cannonSwap
	-- raw file playback (no sound-script dependency on this install)
	self:EmitSound( CANNON_WAVS[ self.cannonSwap and 2 or 1 ], 100, math.random( 94, 108 ) )

	-- Manual tracer (the live "lmb shoots from 0"): per the wiki,
	-- FireBullets tracers always originate from attachment/index 1 -
	-- and this stub has none - so the engine beam births at the world
	-- origin regardless of a (probe-proven, non-zero) Src. Fix per the
	-- doc: Tracer = 0 suppresses the engine tracer, and the callback
	-- draws OUR tracer from src to the bullet's real hitpos. Round-two
	-- lever if 0 ever fails to suppress: the callback can return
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
			-- Our tracer: `Start` is the muzzle world position, `Origin` is
			-- the real bullet hit position, and `Normal` is the fire
			-- direction. The fourth bool skips the prediction filter (the
			-- `util.Effect` note recommends it for server dispatch).
			--
			-- `Scale` is the travel speed for this effect (the client
			-- `TracerCallback` reads `m_flScale` as the bullet velocity,
			-- `fx_tracer.cpp`; SDK `vehicle_jeep.cpp` sends its cannon tracer
			-- at 6500 through `UTIL_Tracer` in the same way). If unset, it
			-- defaults to 5000 units per second. At this turret's 0.14-second
			-- interval and typical ranges, the streak lives 0.2 to 0.6 seconds
			-- and 3 or 4 crawlers stack on screen (known issue 24, live:
			-- "every shot, persist, move really slow"). 12000 puts the streak
			-- at 0.08 to 0.2 seconds: one fast autocannon read, while damage
			-- is already hitscan-instant.
			local fx = EffectData()
			fx:SetStart( src )
			fx:SetOrigin( tr.HitPos )
			fx:SetNormal( dir:GetNormalized() )
			fx:SetEntity( body )
			fx:SetScale( 12000 )
			util.Effect( "Tracer", fx, true, true )
			if not CON.SeatIsEnemyOf( tr.Entity, shooter, self ) then return { damage = false } end
		end,
	} )
end

function ENT:LaunchRocket( shooter )
	local body = IsValid( self.engine ) and self.engine or self
	-- above the hull's roof tube, LocalToWorld on the verified local spot
	-- (attachments are not dependable server-side on this rig)
	local src = body:LocalToWorld( ROCKET_MUZZLE )

	local dir = CON.SeatCrosshairDir( shooter )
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
	-- Set the value after `Spawn`: Lua-spawned `rpg_missile` entities
	-- detonate at zero damage until `m_flDamage` is set (the C++ `CRPG`
	-- seeding path never runs for `ents.Create`; the handheld RPG documented
	-- the same finding in build 64). The APC rockets were as ineffective as
	-- the helicopter rockets (known issue 16).
	rocket:SetSaveValue( "m_flDamage", 200 )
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

	-- driver seat taken: fill the passenger bay instead. The log carries
	-- the pod's real role so gunner-seat fills read as gunners.
	local pod = stub.GetFreeSeat and stub:GetFreeSeat() or nil
	if IsValid( pod ) then
		ply:EnterVehicle( pod )
		print( string.format( "[Contention] %s mounted %s (passenger%s).", ply:Nick(), pod:GetClass(),
			pod:GetNWString( "con_role" ) == "gunner" and " - gunner" or "" ) )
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
		-- pods exit natively; the engine driver seat's E is a direct
		-- ExitVehicle here, so it deterministically leaves even when the
		-- engine's own handling wedges (live report "confirmed, i can't
		-- leave only the drivers seat", closed in build 30) - the exit
		-- lock set on leave turns a wedged press into a no-reseat path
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
	ply.conSeatSwapping = true
	ply:ExitVehicle()
	-- the re-enter takes one tick: same-tick ExitVehicle+EnterVehicle on
	-- engine vehicles has wedged the driver-input state enough to stop
	-- exits for the rest of the session (the same live report); the exit
	-- repositioning on the leave side skips because its delayed SetPos
	-- checks InVehicle after the re-seat has landed
	timer.Simple( 0, function()
		if IsValid( ply ) then ply.conSeatSwapping = nil end
		if not IsValid( ply ) or not ply:Alive() or ply:InVehicle() then return end
		if not IsValid( target ) or IsValid( target:GetDriver() ) then return end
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

	-- exit lock (0.5 s), every seat: the E press that ejects a rider keeps
	-- travelling and can re-dispatch a mount on the hull in the same tick.
	-- From a pod that press found the empty driver seat and re-mounted the
	-- player there (live report: switch to gunner, press E, land back in
	-- the driver seat). The hull-mount hook honors the lock to refuse it;
	-- seat swaps re-enter directly and never pass through that hook.
	ply.conExitLock = CurTime() + 0.5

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
		if not IsValid( ply ) or ply:InVehicle() or ply.conSeatSwapping then return end
		ply:SetPos( pos )
	end )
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

-- CLIENT gun-rig renderer: chases the body's con_gunaim NWAngle per
-- render frame, angle-space, written last-word before the bones - see
-- the tunables note (the pose PARAM netvars are contested by engine
-- C++, and pose READ-BACK is normalized 0-1, so the chase state lives
-- in Lua: conGunYaw/Pitch). Everything below is guarded per the
-- pose-param house rule: an unexpected pose name or a realm-missing
-- method can only degrade this renderer, never kill a frame or a weapon.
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

-- Angle-space pursuit: the SHORTEST signed distance between two poses,
-- step-capped. math.Approach has no wrap awareness - a barrel at pose
-- +179 chasing -179 (the same physical direction across the rig's
-- seam) would grind 358 deg the long way (the "turns back" artifact).
local function approachPose( cur, des, maxStep )
	local diff = math.NormalizeAngle( des - cur )
	if math.abs( diff ) <= maxStep then return des end
	return math.NormalizeAngle( cur + ( diff < 0 and -maxStep or maxStep ) )
end

-- Renders from the clean channel, never the pose netvars (tunables
-- note);  the engine C++ writer's parks are overwritten before the bones.
local function apcRenderGun( body, dt )
	local rng = apcGunRanges( body )
	if not rng then return end

	-- Known issue 7: the aiming pose follows the gunner seat occupancy: the
	-- authoritative server mirror (`con_gunoccupied`, see the stub `Think`)
	-- plus an aim already published on this body's clean channel. The driver
	-- mouse no longer moves any weapon.
	local aim = body:GetNWAngle( "con_gunaim" )
	local desYaw, desPitch = GUN_YAW_BASE_EMPTY, 0
	local yawRate, pitchRate = GUN_YAW_RATE * 0.5, GUN_PITCH_RATE * 0.5
	if body:GetNWBool( "con_gunoccupied", false ) and ( aim.p ~= 0 or aim.y ~= 0 ) then
		yawRate, pitchRate = GUN_YAW_RATE, GUN_PITCH_RATE
		-- Normalize AFTER the base shift: the shift lives in angle
		-- space, and clamping the raw shift pinned a full 90-deg aim
		-- branch onto pose -180 (the build 36 branch bug, see the
		-- tunables note). The clamp stays belt-and-braces; on this
		-- full-circle rig it never binds.
		desYaw = math.Clamp( math.NormalizeAngle( math.NormalizeAngle( aim.y - body:GetAngles().y ) + GUN_YAW_BASE_AIM ), rng.yMin, rng.yMax )
		desPitch = math.Clamp( GUN_PITCH_SIGN * aim.p, rng.pMin, rng.pMax )
	end
	-- else: empty gunner seat or the aim has not arrived yet - the
	-- identity nose pose (GUN_YAW_BASE_EMPTY), at half rate.

	-- Angle-space chase in the Lua state, written immediately before draw.
	-- The first frame adopts the target directly (no gradual approach).
	body.conGunYaw = approachPose( body.conGunYaw or desYaw, desYaw, yawRate * dt )
	body.conGunPitch = approachPose( body.conGunPitch or desPitch, desPitch, pitchRate * dt )
	body:SetPoseParameter( "vehicle_weapon_yaw", body.conGunYaw )
	body:SetPoseParameter( "vehicle_weapon_pitch", body.conGunPitch )
	if body.InvalidateBoneCache then body:InvalidateBoneCache() end
end

hook.Add( "PreDrawOpaqueRenderables", "contention_apc_gunrig", function( bDepth, bSkybox )
	if bDepth or bSkybox then return end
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

-- Seat views (build 243 request): the driver and the gunner look in first
-- person; the passengers keep the shared third-person orbit
-- (`CON.VehicleOrbitView`, sh_util CLIENT block). Every view runs the same
-- smoothed aim and `con_aim` uplink (`CON.VehicleViewAim`), so the turret
-- still follows the gunner's camera.
local GUNNER_EYE = Vector( 0, 28, 118 )	-- above the turret top bar (MUZZLE)
local DRIVER_EYE_FALLBACK = Vector( 24, 62, 92 )

local function apcSeatInfo( ply )
	local seat = IsValid( ply ) and ply:GetVehicle() or nil
	if not IsValid( seat ) then return nil end
	local stub = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( stub ) or stub:GetClass() ~= "contention_veh_apc" then return nil end
	local role
	if seat:GetClass() == "prop_vehicle_apc" then
		role = "driver"
	elseif seat:GetNWString( "con_role", "" ) == "gunner" or seat:GetNWFloat( "con_seatnum", 0 ) == 2 then
		role = "gunner"
	else
		role = "passenger"
	end
	local body = role == "driver" and seat or seat:GetParent()
	if not IsValid( body ) then body = stub:GetParent() end
	return seat, stub, body, role
end
CON.APCSeatInfo = apcSeatInfo

hook.Add( "CalcView", "contention_apc_3rdperson", function( ply, pos, ang, fov )
	local seat, stub, body, role = apcSeatInfo( ply )
	if not seat then return end
	if role == "passenger" or not IsValid( body ) then
		return CON.VehicleOrbitView( ply, "contention_veh_apc", 250, 62, fov )
	end
	local aim = CON.VehicleViewAim( ply, seat, stub )
	local origin
	if role == "driver" then
		local att = body.LookupAttachment and body:LookupAttachment( "vehicle_driver_eyes" ) or 0
		local data = att and att > 0 and body:GetAttachment( att ) or nil
		origin = data and data.Pos or body:LocalToWorld( DRIVER_EYE_FALLBACK )
	else
		origin = body:LocalToWorld( GUNNER_EYE )
	end
	return { origin = origin, angles = aim, fov = fov, drawviewer = false }
end )

-- The local gunner's own hull would fill the first-person turret view; hide
-- it for that viewer only. Every other viewer still renders the APC.
local function hideHull() end
hook.Add( "Think", "contention_apc_gunner_hull", function()
	local _, _, gunnerBody, role = apcSeatInfo( LocalPlayer() )
	local hidden = role == "gunner" and IsValid( gunnerBody ) and gunnerBody or nil
	for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
		if body == hidden then
			if body.RenderOverride ~= hideHull then body.RenderOverride = hideHull end
		elseif body.RenderOverride == hideHull then
			body.RenderOverride = nil
		end
	end
end )

-- Basic gunner HUD (build 243): the helicopter gunner frame and reticle
-- without telemetry or optics layers. Hull health and gun heat stay on the
-- shared vehicle meters in cl_hud.
hook.Add( "HUDPaint", "contention_apc_gunner_hud", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) or not lp:Alive() or lp:GetNWBool( "con_editing", false ) then return end
	local seat, _, _, role = apcSeatInfo( lp )
	if role ~= "gunner" then return end
	local w, h = ScrW(), ScrH()
	local cx, cy = w / 2, h / 2
	local hudCol = Color( 220, 245, 240, 230 )
	local dimCol = Color( 220, 245, 240, 130 )

	local m, arm = 36, 26
	surface.SetDrawColor( dimCol )
	surface.DrawLine( m, m, m + arm, m ); surface.DrawLine( m, m, m, m + arm )
	surface.DrawLine( w - m, m, w - m - arm, m ); surface.DrawLine( w - m, m, w - m, m + arm )
	surface.DrawLine( m, h - m, m + arm, h - m ); surface.DrawLine( m, h - m, m, h - m - arm )
	surface.DrawLine( w - m, h - m, w - m - arm, h - m ); surface.DrawLine( w - m, h - m, w - m, h - m - arm )

	surface.SetDrawColor( hudCol )
	surface.DrawLine( cx - 18, cy, cx - 6, cy ); surface.DrawLine( cx + 6, cy, cx + 18, cy )
	surface.DrawLine( cx, cy - 18, cx, cy - 6 ); surface.DrawLine( cx, cy + 6, cx, cy + 18 )

	local lx, ly = 48, h * 0.30
	draw.SimpleText( "AUTOCANNON  [LMB]", "DermaDefaultBold", lx, ly, hudCol, TEXT_ALIGN_LEFT )
	local left = math.max( 0, seat:GetNWFloat( "con_apc_rockett", 0 ) - CurTime() )
	draw.SimpleText( left > 0 and string.format( "ROCKET %.1fs", left ) or "ROCKET READY  [RMB]",
		"DermaDefaultBold", lx, ly + 24, left > 0 and dimCol or hudCol, TEXT_ALIGN_LEFT )
end )

end -- CLIENT
