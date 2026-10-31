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
--   * The visible BARRELS follow the same uplink: the body's con_gunaim
--     NWAngle is swept CLIENT-side into the model's vehicle_weapon_yaw/
--     pitch pose params every frame (the engine parks them at 0 and owns
--     the values per frame, so the client realm is the only honest place
--     to animate - see the tunables note and the CLIENT block).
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

-- Turret traverse (build 43): the model's own gun rig - the pose params
-- vehicle_weapon_yaw / vehicle_weapon_pitch, verified in combine_apc.mdl -
-- is streamed by the STUB THINK, server-side. Build 41's server-channel
-- rosetta scan proved the decisive realm fact: server pose sets replicate
-- to every client and stick (the tester watched the barrel run the whole
-- arc), while client pose writes die inside one network tick under
-- replication (live reports 38-41: the client chase marched its Lua state
-- while the params' readback never left the engine's park - "theater").
-- Build 32's old story (client anim state owns the values) is superseded
-- by its own probes. The uplink stays the same: the receiver writes the
-- seat's con_aim angle and the body's con_gunaim NWAngle; the stub Think
-- chases the hull-relative aim through SetPoseParameter each tick, and
-- keeps con_gunhold stamped TRUE while it streams so the CLIENT sweep
-- below never wakes up to fight replication. Rates are degrees/s of
-- turret traverse.
--
-- Live rosetta (build 42, hull-anchored): contention_apcbase steps gave
-- the rig's axis from one standing spot - pose 0 renders the hull NOSE,
-- +90 the hull LEFT, -90 the hull RIGHT, +/-180 the back. The identity
-- map: the pose value IS the hull-relative bearing, so GUN_YAW_BASE is 0
-- (the build 35-41 rest-axis compensation -90 was carved from the
-- pre-rosetta visual reports and is retired). The one link NOT yet
-- anchored is the entity's angle frame against the hull nose (any
-- model-authored counter-rotation): the drive-round alpha notes (aim at
-- the nose / each side / the back, note the barrel) settle any residual
-- constant in GUN_YAW_BASE alone, and the pitch ask (aim up -> barrels
-- rise?) stays open with GUN_PITCH_SIGN the knob.
--
-- Second rig fact (build 36, still in force): the desired pose must be
-- normalized INTO the rig's arc AFTER the base shift, and the pursuit
-- travels the SHORTEST signed distance (approachPose in the client
-- sweep, srvApproachPose in the Think) - clamping the raw shift pinned a
-- whole 90-deg aim branch onto pose -180, and a wrap-blind pursuit then
-- ground visibly backward across the seam ("turns back").
local GUN_YAW_RATE = 120
local GUN_PITCH_RATE = 70
local GUN_YAW_BASE = 0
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

-- Angle-space pursuit, server mirror of the client sweep's approachPose
-- (the wrap fix of build 36, still in force): travel the SHORTEST signed
-- distance between two poses, step-capped. math.Approach has no wrap
-- awareness - a turret at +179 chasing -179 (the same physical spot
-- across the rig's seam) would grind 358 deg the long way.
local function srvApproachPose( cur, des, maxStep )
	local diff = math.NormalizeAngle( des - cur )
	if math.abs( diff ) <= maxStep then return des end
	return math.NormalizeAngle( cur + ( diff < 0 and -maxStep or maxStep ) )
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

	-- TEMP srv gun-fact probe (~every 2 s per body; removed with the
	-- idle-state report): pose params, driver's SERVER eye angles, and
	-- the uplinked crosshair parked here. Prints on CHANGE plus a ~10 s
	-- keepalive: whether the vanilla machinery STREAM-follows the gun
	-- pose or only parks it once is the distinction every fix depends
	-- on. pcall'd per the house rule.
	if not self.conSrvGunProbe or CurTime() >= self.conSrvGunProbe then
		self.conSrvGunProbe = CurTime() + 2
		local okY, syaw = pcall( body.GetPoseParameter, body, "vehicle_weapon_yaw" )
		local okP, spitch = pcall( body.GetPoseParameter, body, "vehicle_weapon_pitch" )
		if okY and okP then
			local moved = self.conLastSrvYaw == nil
				or math.abs( syaw - self.conLastSrvYaw ) > 0.05
				or math.abs( spitch - ( self.conLastSrvPitch or 0 ) ) > 0.05
			if moved then
				print( string.format( "[Contention] APC srv gun: pose yaw %s -> %g  pitch %s -> %g.",
					self.conLastSrvYaw and string.format( "%g", self.conLastSrvYaw ) or "init",
					syaw,
					self.conLastSrvPitch and string.format( "%g", self.conLastSrvPitch ) or "init",
					spitch ) )
			end
			self.conLastSrvYaw, self.conLastSrvPitch = syaw, spitch
			self.conSrvGunTicks = ( self.conSrvGunTicks or 0 ) + 1
			if self.conSrvGunTicks % 5 == 0 then
				local hullYaw = body:GetAngles().y
				local parts = {}
				local pls = player.GetAll()
				for i = 1, #pls do
					local p = pls[ i ]
					parts[ #parts + 1 ] = string.format( "%s: eye y( %.0f ) hull-rel( %.0f )",
						p:Nick(), p:EyeAngles().y, math.NormalizeAngle( p:EyeAngles().y - hullYaw ) )
				end
				local drv = body:GetDriver()
				local seat = ( IsValid( drv ) and drv:GetVehicle() ) or nil
				print( string.format( "[Contention] APC srv gun keepalive: pose y p( %g %g )  hull y( %.0f )  aim y( %.0f )  | %s.",
					syaw, spitch, hullYaw,
					( IsValid( seat ) and seat.con_aim ) and seat.con_aim.y or 0,
					( #parts > 0 and table.concat( parts, " | " ) ) or "no players" ) )
			end
		end
	end

	-- THE fix the whole investigation converged on (build 43): the
	-- server realm owns the pose channel. Client pose writes die inside
	-- one network tick under replication (live 38-41), while SERVER
	-- sets stream to every client and stick: build 41's rosetta scan
	-- walked the barrel through the full arc unmanned, and the build 42
	-- decider runs held every angle exactly for its 6 s stamp. This
	-- stub Think therefore streams the rig itself - chase the
	-- hull-relative aim bearing at the traverse rate, relax to the
	-- nose pose when the seat is empty. con_gunhold stays stamped TRUE
	-- for as long as this streams, so the (theater) client sweep never
	-- wakes to fight the replication. All names are proven on this
	-- rig: the pose params (scan/decider readbacks), GetAngles (the
	-- keepalive prints), con_aim (the receiver's own channel).
	local srvRanges = body.conSrvRanges
	if srvRanges == nil then
		local okY, yMin, yMax = pcall( body.GetPoseParameterRange, body, "vehicle_weapon_yaw" )
		local okP, pMin, pMax = pcall( body.GetPoseParameterRange, body, "vehicle_weapon_pitch" )
		if okY and okP and yMin ~= yMax and pMin ~= pMax then
			srvRanges = { yMin = yMin, yMax = yMax, pMin = pMin, pMax = pMax }
			print( string.format( "[Contention] APC srv gun ranges: yaw( %g..%g ) pitch( %g..%g ).",
				yMin, yMax, pMin, pMax ) )
		else
			srvRanges = false
			-- GetPoseParameterRange has only been verified client-side
			-- so far (the house rule: no unverified API ride-alongs).
			-- A failure here disables the sweep and says so, once.
			print( "[Contention] APC srv gun ranges: unavailable server-side - srv sweep disabled. PASTE THIS." )
		end
		body.conSrvRanges = srvRanges
	end
	if srvRanges then
		if not body:GetNWBool( "con_gunhold", false ) then
			body:SetNWBool( "con_gunhold", true )
		end
		local driver = body:GetDriver()
		local seat = ( IsValid( driver ) and driver:GetVehicle() ) or nil
		local aim = ( IsValid( seat ) and seat.con_aim ) or angle_zero
		local alpha = math.NormalizeAngle( aim.y - body:GetAngles().y )
		-- TEMP srv yoke hold: the rosetta commands stamp this server-local
		-- timer so an explicit set can live its 6 s unchased.
		local hold = body.conSrvHold and CurTime() < body.conSrvHold
		local mode, desYaw, desPitch = "relax", GUN_YAW_BASE, 0
		local yawRate, pitchRate = GUN_YAW_RATE * 0.5, GUN_PITCH_RATE * 0.5
		if hold then
			mode = "hold"
		elseif IsValid( driver ) and ( aim.p ~= 0 or aim.y ~= 0 ) then
			mode = "drive"
			yawRate, pitchRate = GUN_YAW_RATE, GUN_PITCH_RATE
			-- Normalize AFTER the base shift (the build 36 branch bug,
			-- same fix the client sweep carries), then clamp belt-and-
			-- braces: this rig's arc is the full circle, the clamp
			-- never binds on -180..180.
			desYaw = math.Clamp( math.NormalizeAngle( alpha + GUN_YAW_BASE ), srvRanges.yMin, srvRanges.yMax )
			desPitch = math.Clamp( GUN_PITCH_SIGN * aim.p, srvRanges.pMin, srvRanges.pMax )
		end
		if not hold then
			-- per-tick stream; the tiny deadzone keeps a settled turret
			-- from spamming unchanged pose values into replication and
			-- into the change-log probe below.
			local curYaw, curPitch = body.conSrvGunYaw or 0, body.conSrvGunPitch or 0
			local nextYaw = srvApproachPose( curYaw, desYaw, yawRate * dt )
			local nextPitch = srvApproachPose( curPitch, desPitch, pitchRate * dt )
			if math.abs( math.NormalizeAngle( nextYaw - curYaw ) ) > 0.05
				or math.abs( nextPitch - curPitch ) > 0.05 then
				body:SetPoseParameter( "vehicle_weapon_yaw", nextYaw )
				body:SetPoseParameter( "vehicle_weapon_pitch", nextPitch )
			end
			body.conSrvGunYaw, body.conSrvGunPitch = nextYaw, nextPitch
		end
		if not body.conSrvGunHeart or CurTime() >= body.conSrvGunHeart then
			body.conSrvGunHeart = CurTime() + 2
			local okY, ryaw = pcall( body.GetPoseParameter, body, "vehicle_weapon_yaw" )
			local okP, rpitch = pcall( body.GetPoseParameter, body, "vehicle_weapon_pitch" )
			print( string.format(
				"[Contention] APC srv sweep: %s  aim y p( %.1f %.1f )  alpha %g  des y p( %.2f %.2f )  pose y p( %g %g ).",
				mode, aim.y, aim.p, alpha, desYaw, desPitch,
				okY and ryaw or -999, okP and rpitch or -999 ) )
		end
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

function ENT:FireTurret( shooter )
	local body = IsValid( self.engine ) and self.engine or self
	local dir = crosshairDir( shooter )
	if dir:Length() < 0.05 then return end

	-- the verified local turret spot via LocalToWorld - attachments are
	-- not dependable server-side on this rig (the "shots from 0, 0, 0"
	-- live report)
	local src = body:LocalToWorld( MUZZLE )

	-- TEMP muzzle probe (~0.6 s cadence; removed when the origin-births
	-- report closes): prints the src actually handed to FireBullets.
	-- Non-zero rows + still origin-born visuals = the fault is upstream
	-- (the tracer FX start), not this math; zero rows = satisfy both.
	if not shooter.conMuzzleProbeLMB or CurTime() >= shooter.conMuzzleProbeLMB then
		shooter.conMuzzleProbeLMB = CurTime() + 0.6
		print( string.format( "[Contention] APC muzzle probe: LMB src world( %.0f %.0f %.0f ).",
			src.x, src.y, src.z ) )
	end

	self.cannonSwap = not self.cannonSwap
	-- raw file playback (no sound-script dependency on this install)
	self:EmitSound( CANNON_WAVS[ self.cannonSwap and 2 or 1 ], 100, math.random( 94, 108 ) )

	self:FireBullets( {
		Attacker = shooter,
		Inflictor = self,
		Src = src,
		Dir = dir,
		Spread = Vector( 0.015, 0.015, 0 ),
		Num = 1,
		Damage = 12,
		Force = 55,
		Distance = 6000,
		TracerName = "AR2Tracer",
		Callback = function( _, tr )
			if not isEnemyOf( tr.Entity, shooter, self ) then return { damage = false } end
		end,
	} )
end

function ENT:LaunchRocket( shooter )
	local body = IsValid( self.engine ) and self.engine or self
	-- above the hull's roof tube, LocalToWorld on the verified local spot
	-- (attachments are not dependable server-side on this rig)
	local src = body:LocalToWorld( ROCKET_MUZZLE )

	-- TEMP muzzle probe, RMB analog (~0.6 s cadence; same closure as the
	-- LMB probe above).
	if not shooter.conMuzzleProbeRMB or CurTime() >= shooter.conMuzzleProbeRMB then
		shooter.conMuzzleProbeRMB = CurTime() + 0.6
		print( string.format( "[Contention] APC muzzle probe: RMB src world( %.0f %.0f %.0f ).",
			src.x, src.y, src.z ) )
	end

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

-- TEMP srv-channel rosetta kit (remove with the idle-state report):
-- the networked pose parameter is the ONE sticky channel here - the
-- vanilla turret machinery's own writes stream to every client (the
-- mysteriously parked +90), while client writes die inside a network
-- tick. So the rosetta (pose value -> barrel direction) must be taken
-- through server sets. These console commands run server-side from
-- the tester's console: they stamp the SWEEP's own hold (conSrvHold,
-- server-local Lua state) so the streamed chase above stands down while
-- an explicit set must live visibly - the con_gunhold NWBool belongs to
-- the server sweep itself (its owner-stamp) from build 43 on.
-- contention_apcsrvscan: the full -180..180 arc in 45-deg steps, 2.2 s
-- per step, one printed marker per step for the notepad.
-- contention_apcsrv <yaw> <pitch>: single explicit set + readback.
-- contention_apcbase <yaw>: rest-axis decider - one explicit set held
-- 6 s + a printed prompt to name the barrel in HULL terms; the notes
-- from 0 / +90 / -90 / 180 tuned GUN_YAW_BASE for the server sweep.
-- (Server concommand callbacks receive (ply, cmd, args): naming the
-- third slot wrong reads the command-name STRING instead of numbers -
-- the "every yoke ran as 0 0" trap.)
local function rosettaStep( body, yawDegrees, index, total )
	if not IsValid( body ) then return end
	body:SetPoseParameter( "vehicle_weapon_yaw", yawDegrees )
	body:SetPoseParameter( "vehicle_weapon_pitch", 0 )
	local okY, syaw = pcall( body.GetPoseParameter, body, "vehicle_weapon_yaw" )
	print( string.format( "[Contention] APC srv scan step %d/%d: yaw %g (srv readback %s).",
		index, total, yawDegrees, okY and string.format( "%g", syaw ) or "n/a" ) )
end

concommand.Add( "contention_apcsrvscan", function( _, _ )
	local steps = { -180, -135, -90, -45, 0, 45, 90, 135, 180 }
	local bodies = {}
	for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
		if IsValid( body ) then
			body.conSrvHold = CurTime() + 22
			bodies[ #bodies + 1 ] = body
		end
	end
	for _, body in ipairs( bodies ) do
		for i, v in ipairs( steps ) do
			timer.Simple( ( i - 1 ) * 2.2, function()
				rosettaStep( body, v, i, #steps )
			end )
		end
	end
end )

concommand.Add( "contention_apcsrv", function( _, _, args )
	local argtable = args or {}
	local yaw, pitch = tonumber( argtable[ 1 ] ) or 0, tonumber( argtable[ 2 ] ) or 0
	for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
		if IsValid( body ) then
			body.conSrvHold = CurTime() + 6
			body:SetPoseParameter( "vehicle_weapon_yaw", yaw )
			body:SetPoseParameter( "vehicle_weapon_pitch", pitch )
			local okY, syaw = pcall( body.GetPoseParameter, body, "vehicle_weapon_yaw" )
			print( string.format( "[Contention] APC srv yoke y p ->( %g %g )  srv readback %g.",
				yaw, pitch, okY and syaw or -999 ) )
		end
	end
end )

-- TEMP rest-axis decider (same lifecycle as the other rosetta tools;
-- remove with the idle-state report): contention_apcbase <deg> snaps
-- the turret to ONE explicit angle through the sticky server channel
-- and holds it 6 s (the sweep's conSrvHold stands the streamed chase
-- down), then asks the tester to name the barrel's direction in HULL
-- terms from one fixed standing spot. Notes taken at 0 / +90 / -90 /
-- 180 anchor pose -> visual against the hull itself - the last datum
-- GUN_YAW_BASE needs before the server-side sweep ships.
concommand.Add( "contention_apcbase", function( _, _, args )
	local argtable = args or {}
	local yaw = math.NormalizeAngle( tonumber( argtable[ 1 ] ) or 0 )
	for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
		if IsValid( body ) then
			body.conSrvHold = CurTime() + 6
			body:SetPoseParameter( "vehicle_weapon_yaw", yaw )
			body:SetPoseParameter( "vehicle_weapon_pitch", 0 )
			local okY, syaw = pcall( body.GetPoseParameter, body, "vehicle_weapon_yaw" )
			print( string.format(
				"[Contention] APC base decider: pose set to %g (srv readback %s), held 6 s." ..
				" STAND IN ONE FIXED SPOT and name the barrel in HULL terms:" ..
				" nose, 90deg right of nose, 90deg left of nose, or back.",
				yaw, okY and string.format( "%g", syaw ) or "n/a" ) )
		end
	end
end )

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

-- CLIENT-side gun rig sweep (the realm where pose params actually live -
-- see the tunables note at the top). Every client follows the body's
-- replicated con_gunaim NWAngle through the same rate-limited pursuit the
-- weapons use, so passengers and bystanders see the barrels swing with
-- the driver's aim too. Pose values are maintained in Lua-side state
-- (conGunYaw/Pitch): client pose READ-BACK is normalized 0-1 and the
-- engine itself re-writes these params every frame, so no read-modify-
-- write on the entity is ever coherent. When the driver seat is empty
-- the pursuit target is the nose at half rate. Everything here is
-- guarded per the pose-param house rule: an unexpected pose name (the
-- build 26 crash) or a realm-missing method (the build 32
-- InvalidateBoneCache error) can only degrade this sweep, never kill a
-- Think or weapons.
local function apcGunRanges( body )
	local cached = body.conGunRanges
	if cached ~= nil then return cached or nil end
	local okY, yMin, yMax = pcall( body.GetPoseParameterRange, body, "vehicle_weapon_yaw" )
	local okP, pMin, pMax = pcall( body.GetPoseParameterRange, body, "vehicle_weapon_pitch" )
	if okY and okP and yMin ~= yMax and pMin ~= pMax then
		body.conGunRanges = { yMin = yMin, yMax = yMax, pMin = pMin, pMax = pMax }
		-- the reported range IS the barrel's mechanical traverse arc
		print( string.format( "[Contention] APC gun rig ranges: yaw( %g..%g ) pitch( %g..%g ).",
			yMin, yMax, pMin, pMax ) )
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

local function apcDriveGun( body, dt )
	local rng = apcGunRanges( body )
	if not rng then return end

	local driver = body:GetDriver()
	local aim = body:GetNWAngle( "con_gunaim" )
	-- TEMP pose-yoke hold: while a CLIENT yoke command stamps it (the
	-- contention_apcpose / apcscan commands), the sweep stands down -
	-- no chase, no writes - so the yoked pose value can live in the
	-- params; the heartbeat keeps printing for that case.
	-- build 43: when the hold comes only from the SERVER flag, the
	-- server sweep owns the channel and this chase is proven
	-- replication theater next to it - stand down SILENTLY (no second
	-- heartbeat doubling the srv sweep's line-for-line).
	local hold = false
	if body.conGunHold and CurTime() < body.conGunHold then
		hold = true
	elseif body:GetNWBool( "con_gunhold", false ) then
		return
	end
	local yawRate, pitchRate = GUN_YAW_RATE, GUN_PITCH_RATE
	local desYaw, desPitch = GUN_YAW_BASE, 0
	if not hold and IsValid( driver ) and ( aim.p ~= 0 or aim.y ~= 0 ) then
		-- Normalize AFTER the base shift: the shift lives in angle
		-- space, and clamping the raw shift pinned the whole "more than
		-- 90 deg right of the nose" aim branch onto pose -180 (build
		-- 36's "tries to turn left, turns back" report - the same
		-- direction described as 190 deg left wants pose +100, not the
		-- -180 pin). The clamp stays as belt-and-braces against
		-- narrower future rigs; on this full-circle rig it never binds.
		desYaw = math.NormalizeAngle( math.NormalizeAngle( aim.y - body:GetAngles().y ) + GUN_YAW_BASE )
		desYaw = math.Clamp( desYaw, rng.yMin, rng.yMax )
		desPitch = math.Clamp( GUN_PITCH_SIGN * aim.p, rng.pMin, rng.pMax )
	else
		-- empty driver seat (or the aim has not arrived yet): the nose
		-- POSE under the current rest-axis fact (des h=0 == the base,
		-- i.e. -90 puts the barrels on the hull nose, not 90 left),
		-- at half rate
		yawRate, pitchRate = GUN_YAW_RATE * 0.5, GUN_PITCH_RATE * 0.5
	end

	-- TEMP sweep heartbeat (one line per ~0.6 s per rig while visible;
	-- remove when the gun-rig report closes): the replicated aim as this
	-- client sees it, the branch (drive vs idle relax), the desired pose,
	-- the pose values the sweep is maintaining, AND the live pose-param
	-- readback remapped 0-1 -> range units (the wiki's client GET
	-- semantics). A row whose readback disagrees with the maintained
	-- pose means ANOTHER writer owns the params between our write and
	-- the draw - the idle-state smoking gun. NOTE: all pairs here print
	-- in (yaw, pitch) order, labels included.
	local mode = "relax"
	if hold then
		mode = "hold"
	elseif IsValid( driver ) and ( aim.p ~= 0 or aim.y ~= 0 ) then
		mode = "drive"
	end
	if not body.conGunHeart or CurTime() >= body.conGunHeart then
		body.conGunHeart = CurTime() + 0.6
		local ryaw, rpitch = body:GetPoseParameter( "vehicle_weapon_yaw" ), body:GetPoseParameter( "vehicle_weapon_pitch" )
		print( string.format(
			"[Contention] APC gun sweep: %s  aim y p( %.1f %.1f )  des y p( %.2f %.2f )  pose y p( %.2f %.2f )  read y p( %.1f %.1f )",
			mode, aim.y, aim.p, desYaw, desPitch, body.conGunYaw, body.conGunPitch,
			rng.yMin + ryaw * ( rng.yMax - rng.yMin ), rng.pMin + rpitch * ( rng.pMax - rng.pMin ) ) )
	end
	if hold then return end

	body.conGunYaw = approachPose( body.conGunYaw or 0, desYaw, yawRate * dt )
	body.conGunPitch = approachPose( body.conGunPitch or 0, desPitch, pitchRate * dt )
	body:SetPoseParameter( "vehicle_weapon_yaw", body.conGunYaw )
	body:SetPoseParameter( "vehicle_weapon_pitch", body.conGunPitch )
	body:InvalidateBoneCache()
end

-- At the START of the opaque pass: after the clientside engine vehicle
-- controller has already written its per-frame pose params, so this sweep
-- is the last word on the values before the bones are drawn. Build 33's
-- Think-time sweep lost that race - by render time the controller's
-- parked zeros had won again (the live "the barrel doesn't move").
-- TEMP pose yoke (remove with the idle-state report; WRAPS the CLIENT
-- block on purpose so the tester's console command can never be routed
-- to a server-side duplicate): snaps every gated APC's gun-rig pose
-- params to explicit angles through the SAME call the sweep uses, prints
-- the IMMEDIATE readback (raw 0-1 plus remapped degrees), and stamps a
-- 4 s hold so the sweep's chase doesn't eat the yoked value. Whatever
-- the idle mystery is, this interrogates the render path directly: a
-- barrel that obeys the yoke at all = the render follows pose params;
-- a barrel that ignores it (especially while driving) = another channel
-- owns the visuals and the whole pose-param campaign was camo.
if CLIENT then
	concommand.Add( "contention_apcpose", function( _, _, args )
		local yaw, pitch = tonumber( args[ 1 ] ) or 0, tonumber( args[ 2 ] ) or 0
		for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
			if IsValid( body ) and IsValid( body:GetNWEntity( "con_vehicle" ) ) then
				body.conGunHold = CurTime() + 4
				body:SetPoseParameter( "vehicle_weapon_yaw", yaw )
				body:SetPoseParameter( "vehicle_weapon_pitch", pitch )
				if body.InvalidateBoneCache then body:InvalidateBoneCache() end
				local ryaw, rpitch = body:GetPoseParameter( "vehicle_weapon_yaw" ), body:GetPoseParameter( "vehicle_weapon_pitch" )
				local crng = body.conGunRanges
				local decY, decP = "?", "?"
				if crng then
					decY = string.format( "%g", crng.yMin + ryaw * ( crng.yMax - crng.yMin ) )
					decP = string.format( "%g", crng.pMin + rpitch * ( crng.pMax - crng.pMin ) )
				end
				print( string.format( "[Contention] APC pose yoke y p ->( %g %g )  instant readback raw( %.3f %.3f )  deg( %s %s ). sweep resumes in 4 s.",
					yaw, pitch, ryaw, rpitch, decY, decP ) )
			end
		end
	end )
end

-- TEMP anchored rig scan (same lifecycle as the yoke; remove with the
-- idle-state report; CLIENT block on purpose): slews the yaw pose
-- through the full modeled arc in 45-deg steps with holds, printing one
-- marker per step for the tester to note the barrel's world direction
-- at. Notes taken FROM ONE FIXED STANDING SPOT pin left/right/back to
-- the hull once and for all, and map every pose value to a visual - the
-- rig's rosetta, whatever mechanism fights the writes. Also probes the
-- +/-180 seam (pose +180 vs -180 are the same machine direction).
if CLIENT then
	concommand.Add( "contention_apcscan", function()
		local steps = { -180, -135, -90, -45, 0, 45, 90, 135, 180 }
		for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
			if IsValid( body ) and IsValid( body:GetNWEntity( "con_vehicle" ) ) then
				body.conGunHold = CurTime() + 21
				for i, v in ipairs( steps ) do
					timer.Simple( ( i - 1 ) * 2.2, function()
						if not IsValid( body ) then return end
						body:SetPoseParameter( "vehicle_weapon_yaw", v )
						body:SetPoseParameter( "vehicle_weapon_pitch", 0 )
						if body.InvalidateBoneCache then body:InvalidateBoneCache() end
						print( string.format(
							"[Contention] APC scan step %d/%d: yaw %g - LOOK AND NOTE the barrel direction.",
							i, #steps, v ) )
					end )
				end
			end
		end
	end )
end

hook.Add( "PreDrawOpaqueRenderables", "contention_apc_gunrig", function()
	for _, body in ipairs( ents.FindByClass( "prop_vehicle_apc" ) ) do
		if IsValid( body ) then
			if IsValid( body:GetNWEntity( "con_vehicle" ) ) then
				-- TEMP spawn-state readback (once per body; remove with
				-- the idle-state report's closure): the pose params as the
				-- ENGINE left them, read on this client BEFORE our first
				-- write (raw 0-1 remapped into range units per the wiki's
				-- client GET semantics). Decides whether the reported
				-- "spawned with the barrel turned right" state lives in
				-- the engine's own pose values or appears later.
				if not body.conSpawnProbeShown then
					body.conSpawnProbeShown = true
					local grng = apcGunRanges( body )
					if grng then
						local rawY = body:GetPoseParameter( "vehicle_weapon_yaw" )
						local rawP = body:GetPoseParameter( "vehicle_weapon_pitch" )
						print( string.format(
							"[Contention] APC rig spawn readback: raw 0-1 yaw( %.3f => %g deg ) pitch( %.3f => %g deg ).",
							rawY, grng.yMin + rawY * ( grng.yMax - grng.yMin ),
							rawP, grng.pMin + rawP * ( grng.pMax - grng.pMin ) ) )
					end
				end
				local ok, err = pcall( apcDriveGun, body, FrameTime() )
				if not ok and not body.conGunErrShown then
					body.conGunErrShown = true
					print( "[Contention] APC gun rig client error: " .. tostring( err ) )
				end
			elseif not body.conGateProbeShown then
				body.conGateProbeShown = true
				print( "[Contention] APC rig: body visible but its con_vehicle NW is not set on this client yet - sweep idle-gated." )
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
