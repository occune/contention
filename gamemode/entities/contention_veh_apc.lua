AddCSLuaFile()

-- ============================================================================
-- Combine APC: driver + 4 passenger pods - standalone engine-body SENT.
-- The custom-driven hull was swapped for GMod's prop_vehicle_apc (the jeep
-- precedent), so the driving, audio and animation are the engine's own.
--
-- Architecture:
--   * This class is an invisible controller stub (no draw, no solid). It
--     carries the vehicle-system identity keyed to contention_veh_apc -
--     sv_vehicles' health/explode registry, the con_vehtype spawn def, the
--     ownership NWs - plus the legacy seat API (self.seats,
--     GetSeat/GetFreeSeat/GetOccupant).
--   * Initialize spawns the real drivable body (prop_vehicle_apc on GMod's
--     scripts/vehicles/apc_gmod.txt, verified in garrysmod_dir.vpk; the
--     sandbox menu APC is the same class+script pair). The stub co-locates
--     on the body (parented child, identity transform); the body channels
--     its system identity back through con_vehicle / CombineVehicleParent.
--   * Seat 1 IS the engine body; pods 2-5 are prop_vehicle_prisoner_pods
--     (Pods[1] stays empty). E enters, number keys swap pods, E leaves;
--     everything keys through the parent NWs so both seat kinds share one
--     mount/exit path.
--   * Quirk 7: pod 2 is the GUNNER. The turret (IN_ATTACK) and the roof
--     rocket (IN_ATTACK2) belong to seat 2's occupant; the driver cannot
--     fire anything and only drives. Empty gunner seat = neutral parked
--     turret.
--   * Weapons aim at the CLIENT crosshair: the orbit camera (CLIENT, below)
--     net-uplinks the angle it renders ("contention_setvehaim"), the
--     receiver parks it on the seat (con_aim, server weapons read that)
--     and replicates the GUNNER's aim as the body's con_gunaim for the
--     turret renderer.
--   * Muzzles are HULL-FIXED local offsets resolved with body:LocalToWorld.
--     Engine attachment data is undependable on this rig (the live "shots
--     from 0, 0, 0" report), so the attachment preference stays OFF.
--   * The drawn turret is rendered by the CLIENT chase from con_gunaim,
--     written last-word before the bones - the pose PARAM netvars are
--     contested by engine C++, so nothing sources from them (tunables
--     note + the CLIENT renderer).
--
-- Provenance verified against this install's VPKs: scripts/vehicles/
-- apc_gmod.txt + base_vehicles.lua in garrysmod_dir.vpk, combine_apc.mdl
-- (pose params, hull extents) in hl2_misc_dir.vpk, vehicle sound scripts
-- in hl2_game_sounds_vehicles.txt.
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

-- BF4-style heat gauge (live idea, quoted: a hidden 0.0-to-1.0 internal
-- heat gauge where every bullet adds a fixed heat value while a constant
-- background decay vents it; hitting 1.0 locks the gun for the overheat
-- penalty). The 0.14s autocannon rate stays as the IN-BURST cadence -
-- the gauge is the pacing across bursts:
local TURRET_BURST_CADENCE = 0.14
local TURRET_HEAT_PER_SHOT = 0.075	-- receipts: at the 0.14s cadence this
-- RE-RETUNES to "locks in ~3.5s of sustained spray (~25 shots)" - the
-- during-burst decay eats 0.25 gauge-per-second, so the per-shot value
-- must pay it; the old 0.05 was too light (build 110 receipt: burst feel
-- = "does not overheat at all" was pre-fixed by the jeep case)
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
-- above the roof tube: z 175 clears the hull AABB (extents end at z
-- 136.8) - a rocket born INSIDE the hull detonates on its own hull
-- (the heli's clung-mines failure class).
local ROCKET_MUZZLE = Vector( 0, 55, 175 )

-- Turret traverse: the CLIENT renders from the CLEAN channel - the
-- body's con_gunaim NWAngle, chased per render frame, angle-space,
-- written as the LAST word before the bones. The pose PARAM netvars are
-- CONTESTED by engine C++ (the spawn/exit park "init -> 90" plus
-- per-tick writes mid-drive, proven by the build 43-45 instrument
-- chain), so nothing chains to them: a smoother wired to the netvar
-- piped the writer's parks straight into the render, and the
-- server-side param streaming is retired entirely (Think streams
-- nothing - the chase rewrites the params every frame, so the engine
-- writer's parks live for one network tick at most).
--
-- The drawn gun skin is STATE-GATED (build 51 law): the ENGINE draws it
-- at pose + 90 while the GUNNER seat (pod 2, quirk 7) is OCCUPIED and at
-- pose + 0 while EMPTY (identity: 0 front / +90 left / -90 right / 180
-- back). The yaw setpoints split per state - the AIMING branch shifts -90
-- so the drawn barrel = the crosshair, the EMPTY branch keeps the
-- identity nose rest at 0.
--
-- Rig facts in force (build 36): normalize the desired pose AFTER the
-- base shift and pursue the SHORTEST signed distance (approachPose) -
-- clamping the raw shift pinned a 90-deg aim branch onto pose -180,
-- and a wrap-blind pursuit ground visibly backward across the seam
-- ("turns back"). Rates 120/70 are the tester-validated chase pace;
-- empty/idle runs both at half.
local GUN_YAW_RATE = 120
local GUN_PITCH_RATE = 70
local GUN_YAW_BASE_AIM = -90	-- under the occupied skin's pose + 90
local GUN_YAW_BASE_EMPTY = 0	-- identity map: the drawn nose fronts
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
-- hand-off for the APC GUNNER pod only (quirk 7: seat 2 owns the turret).
net.Receive( "contention_setvehaim", function( _, ply )
	if not IsValid( ply ) or not ply:IsPlayer() then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	seat.con_aim = net.ReadAngle()
	-- Gun-rig hand-off: seat 2's occupant has the guns, so ONLY that
	-- seat publishes their smoothed camera - the driver's mouse
	-- uploads nothing weapon-related anymore. The angle rides on the APC
	-- ENGINE BODY (the class the CLIENT turret renderer reads back as
	-- con_gunaim), throttled per-sender on the sending seat, ~0.3 deg
	-- deadzone like the uplink itself.
	local parent = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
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
-- gear audio, dust - all engine-side now), so the stub only has to poll the
-- GUNNER pod (seat 2, quirk 7) for the weapons: top pulse turret (IN_ATTACK)
-- and the dumb rpg_missile (IN_ATTACK2). The driver has no fire paths at
-- all - driving AND aiming the hull happen through the engine body.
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

	-- burn band (quirk #6): the hull lights below 25% health and burns
	-- until destroyed or welded back above the band - following the HL2
	-- APC's burn-before-death behavior. hp comes off the mirror read
	-- above (-1 default skips in the helper)
	CON.VehicleBurn( body, hp, self:GetNWFloat( "con_vhpmax", 1500 ) )

	-- gunner poll (quirk 7): seat 2's occupant owns BOTH guns - the
	-- Inflictor is THIS stub (tiny, not solid): the cannon self-excludes
	-- via FireBullets IgnoreEntity = body, the rocket is born above the
	-- hull AABB (see the muzzle cluster)
	local gunner = self:GetOccupant( 2 )
	local gunOcc = IsValid( gunner )
	-- stale-entity armor: vehicles spawned by an older file version can
	-- lack the gauge fields entirely (hot-reload ladders, old sessions);
	-- the fields are built here at Initialize for every fresh spawn, but
	-- a horse from before build 110 must not error the whole poll
	if self.turretHeat == nil then self.turretHeat = 0 end
	if self.turretLockedUntil == nil then self.turretLockedUntil = 0 end
	-- occupancy beacon: the authoritative SERVER state mirrors to the
	-- engine body for the CLIENT pose gate (change-guarded like the hp
	-- mirror - a seated gunner costs zero extra traffic). The build 79
	-- renderer instead trusted pod:GetDriver() CLIENTSIDE, and the live
	-- report ("turret does not follow the gunner's camera") has the fire
	-- path healthy - which brackets the break to that client-side seat
	-- binding the old engine-body gate never exercised. The server poll
	-- cannot be wrong about who is sitting in pod 2
	if gunOcc ~= self.lastGunOccupied then
		self.lastGunOccupied = gunOcc
		body:SetNWBool( "con_gunoccupied", gunOcc )
		-- heat-bar hygiene: the departing gunner's pod would otherwise
		-- keep its last book, and the NEXT gunner's first eye-frames
		-- would read a stale gauge - the mirror clears on the transition
		if not gunOcc and IsValid( self.heatBookedPod ) then
			self.heatBookedPod:SetNWFloat( "con_veheat", -1 )
			self.heatBookedPod:SetNWBool( "con_veheatlocked", false )
		end
		self.heatBookedPod = nil
		print( "[Contention] APC gunner seat " .. ( gunOcc and "occupied - turret follows the gunner." or "empty - turret parked." ) )
	end
	if not gunOcc then return true end

	local now = CurTime()

	-- heat gauge service: while unlocked it vents at the background rate;
	-- when the overheat penalty expires the gauge resets EMPTY (BF4: the
	-- vent ends with a cold barrel, not a partial gauge)
	if self.turretLockedUntil ~= 0 and now >= self.turretLockedUntil then
		self.turretLockedUntil = 0
		self.turretHeat = 0
	end
	if self.turretLockedUntil == 0 then
		self.turretHeat = math.max( 0, self.turretHeat - TURRET_HEAT_DECAY * FrameTime() )
	end

	if gunner:KeyDown( IN_ATTACK ) and self.turretLockedUntil == 0 and now >= self.nextShot then
		self.nextShot = now + TURRET_BURST_CADENCE
		self:FireTurret( gunner )
		-- every shot climbs the gauge; crossing 1.0 locks the barrel for
		-- the overheat penalty (the cue: our own fire wav pitched far
		-- down - a distinct vent hiss is a receipt ask if wanted)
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
	end

	-- NW HEAT BOOK (client bar): booked on the GUNNER'S OWN POD - their
	-- client reads it off ply:GetVehicle(), so a pod-2 write stays
	-- invisible to the pilot and the passengers (a hull-wide mirror
	-- would dress a gun their seat never fires). This whole poll only
	-- runs while pod 2 is occupied, so the book stops when it empties -
	-- the exit transition above clears the stale mirror.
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
	local dir = crosshairDir( shooter )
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
			-- our tracer: Start = muzzle world pos, Origin = the
			-- bullet's real hitpos, Normal = the fire dir; the 4th
			-- bool skips the prediction filter (util.Effect's
			-- own note recommends it when dispatching from the server)
			--
			-- Scale IS the travel speed for this effect (the client
			-- TracerCallback reads m_flScale as the bullet velocity,
			-- fx_tracer.cpp; SDK vehicle_jeep.cpp feeds its own
			-- cannon tracer 6500 through UTIL_Tracer the same way).
			-- Unset it defaults to 5000 u/s - at this turret's 0.14s
			-- cadence and typical ranges the streak lives
			-- 0.2-0.6s and 3-4 crawlers stack on screen (quirk 24,
			-- live: "every shot, persist, move really slow"). 12000
			-- lands the streak in 0.08-0.2s: one fast autocannon
			-- read, damage already hitscan-instant
			local fx = EffectData()
			fx:SetStart( src )
			fx:SetOrigin( tr.HitPos )
			fx:SetNormal( dir:GetNormalized() )
			fx:SetEntity( body )
			fx:SetScale( 12000 )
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
	-- Seed AFTER Spawn: Lua-spawned rpg_missiles detonate at ZERO damage
	-- until m_flDamage lands (the C++ CRPG seeding path never runs for
	-- ents.Create - the same finding class the handheld RPG documented in
	-- build 64, and the APC's own rockets were every bit as dead as the
	-- heli's, quirk list #16)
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

	-- quirk 7: the aiming pose follows the GUNNER seat's occupancy - the
	-- authoritative server mirror (con_gunoccupied, see the stub's Think)
	-- plus an aim already published on this body's clean channel. The
	-- driver's mouse moves nothing weapon-related anymore.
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
