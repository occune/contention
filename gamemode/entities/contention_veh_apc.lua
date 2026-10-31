AddCSLuaFile()

-- ============================================================================
-- Combine APC (5 seats: Driver/Gunner + 4 Passengers) - standalone SENT.
--
-- Architecture (per spec):
--   * anim base_gmodentity, spawnable, "Combine Vehicles" category
--   * one base physics prop (models/combine_apc.mdl) with parented
--     prop_vehicle_prisoner_pod seats via ENT:CreateSeat -> self.Pods
--     (seat 1 = driver/gunner, seats 2-5 = passengers)
--   * grounded drive authored in ENTITY:Think (straight SetVelocity/SetAngles
--     kinematics - the live-proven pattern these two shipped with; build 18's
--     motion-controller detour did not command the hull, live report "can't
--     drive"): floor-probe suspension, throttled forward force, steering from
--     IN_MOVELEFT/MOVERIGHT and strong lateral velocity damping.
--     combine_apc.mdl has its wheels baked into the collision mesh, so
--     gmod_ice friction + authored velocities replace a real vehicle script
--     (the spec's hover/suspension option).
--   * driver weapons in ENTITY:Think: top pulse turret (IN_ATTACK) and a dumb
--     rpg_missile (IN_ATTACK2) on cooldown
--   * combine_apc.mdl is authored 90 degrees off the usual +X forward: the
--     mesh nose lies along local +Y (MDL collision extents X 148 / Y 245;
--     the helicopter is the usual +X). The seat/exit/muzzle LOCAL tables
--     below are written in that real frame, so W drives nose-forward and
--     every pod faces the nose (live reports: "when i press W i drive
--     right", "it floats" - the old axes/ride height were authored on the
--     +X assumption)
--   * third-person orbit camera for ALL occupants (client), seat switching on
--     number keys 1-5 (PlayerButtonDown), outside-hull exits
--     (PlayerLeaveVehicle); seated player models are NOT drawn
--
-- Content provenance verified against this install's VPKs:
--   * models/combine_apc.mdl ships in garrysmod_dir.vpk AND hl2_misc_dir.vpk;
--     the model carries the looping "idle" sequence (string-scanned), so
--     ResetSequence( "idle" ) cannot fail here ("spin" also exists - wheel
--     spin - and is deliberately not used, the deck animation stays subtle).
--   * seat script scripts/vehicles/prisoner_pod.txt + model
--     models/vehicles/prisoner_pod_inner.mdl ship in garrysmod_dir.vpk.
--   * the raw engine loops vehicles/apc/apc_idle1.wav and
--     vehicles/apc/apc_cruise_loop3.wav are disk-verified files and play
--     without any sound script; "Weapon_RPG.Single" and "Missile.Ignite" are
--     verified sound script names.
--
-- Edit the offset tables below to re-place seats, exits and the camera.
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

ENT.Model = "models/combine_apc.mdl"

-- keeps the looping "idle" deck animation advancing (Think holds the loop)
ENT.AutomaticFrameAdvance = true

-- Seat placement, LOCAL to the hull in the mesh's real frame: the nose is
-- +Y (see header), so +X is starboard. Every pod faces the nose (yaw +90).
-- Pods[1] is the driver/gunner, Pods[2]..Pods[5] are the passenger bay.
ENT.SeatOffsets = {
	{ pos = Vector( 24, 55, 45 ),	ang = Angle( 0, 90, 0 ) },	-- 1: driver
	{ pos = Vector( -26, 8, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 2: passenger
	{ pos = Vector( 26, 8, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 3: passenger
	{ pos = Vector( -26, -52, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 4: passenger
	{ pos = Vector( 26, -52, 48 ),	ang = Angle( 0, 90, 0 ) },	-- 5: passenger
}

-- Exit points, LOCAL to the hull, OUTSIDE the hull volume so riders never
-- rematerialize inside the physics mesh (index follows the seat).
ENT.ExitOffsets = {
	{ pos = Vector( 95, 95, 18 ) },		-- 1: driver, starboard-front
	{ pos = Vector( -95, 20, 18 ) },	-- 2: port
	{ pos = Vector( 95, 20, 18 ) },		-- 3: starboard
	{ pos = Vector( -95, -85, 18 ) },	-- 4: port-rear
	{ pos = Vector( 95, -85, 18 ) },	-- 5: starboard-rear
}

-- Third-person camera (client), distance/height above the hull center.
ENT.CamDistance = 250
ENT.CamHeight = 62

-- Drive tuning. maxSpeed/reverseMax/accel carry the +25% speed bump from
-- build 22 (live request: "increase the APC driving speed for 25%"); the
-- ride behaviour itself is suspension + wheels-style damping)
local DRIVE = {
	maxSpeed = 300,		-- u/s forward (build 22: was 240)
	reverseMax = 150,	-- u/s backward (build 22: was 120, same +25% scale)
	accel = 250,		-- u/s^2 throttle response (build 22: was 200, scaled so the higher cap still comes up in useful time)
	decel = 260,		-- u/s^2 when the throttle is released (rolling brake)
	latDamp = 320,		-- u/s sideways bleed per second: wheels, not ice
	steerRate = 70,		-- deg/s at full lock
	pivotScale = 0.30,	-- steering authority while (almost) stationary
	rideHeight = 2,		-- target origin-to-ground gap: the APC mesh origin sits
						-- ON the ground-contact plane (MDL hull_min.z = 0),
						-- anything larger floats the hull ("it floats")
	suspension = 5.5,	-- spring gain on ride-height error (1/s)
	suspSnap = 10,		-- vertical convergence toward the spring term
	fallAccel = 640,	-- off-ledge drop acceleration (u/s^2)
}

local SND_IDLE = "vehicles/apc/apc_idle1.wav"
local SND_CRUISE = "vehicles/apc/apc_cruise_loop3.wav"
local CANNON_WAVS = { "weapons/airboat/airboat_gun_energy1.wav", "weapons/airboat/airboat_gun_energy2.wav" }
local ROCKET_WAV = "Weapon_RPG.Single"	-- verified sound script name
local ROCKET_IGNITE = "Missile.Ignite"	-- verified sound script name

-- Turret muzzle, LOCAL to the hull in the mesh's real frame (top turret near
-- the nose, lifted clear of the deck line so a backward shot can never
-- re-enter our own collision mesh).
local MUZZLE = Vector( 0, 28, 100 )

-- Rocket muzzle, separate: the turret src works for FireBullets (bullets
-- self-exclude the shooter) but sits INSIDE the hull AABB (MDL extents end
-- at z 136.8, and x 0 / y 28 is mid-hull) - a physical rpg_missile born
-- there detonates on its own hull, exactly the failure the heli's clung
-- mines proved. z 175 parks the muzzle ~38 units above the roof; steep-down
-- launches can still graze the roof (a roof tube is not a bombing sight).
local ROCKET_MUZZLE = Vector( 0, 55, 175 )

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
-- it on the seat. This channel is shared with the heli file.
if not CONTENTION_VEH_AIM_REGISTERED then
	CONTENTION_VEH_AIM_REGISTERED = true
	util.AddNetworkString( "contention_setvehaim" )
end
net.Receive( "contention_setvehaim", function( _, ply )
	if not IsValid( ply ) or not ply:IsPlayer() then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	seat.con_aim = net.ReadAngle()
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

-- Trace filter that also excludes the hull's own (parented) seat pods, which
-- would otherwise shadow the floor probe.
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
		-- sensible fallback hull sized for combine_apc.mdl
		self:PhysicsInitBox( Vector( -110, -60, -12 ), Vector( 110, 60, 95 ) )
	end
	self:SetSolid( SOLID_VPHYSICS )
	self:SetMoveType( MOVETYPE_VPHYSICS )
	self:SetUseType( SIMPLE_USE )

	local phys = self:GetPhysicsObject()
	if IsValid( phys ) then
		phys:SetMass( 4200 )
		-- The collision mesh carries static "wheels": engine friction would
		-- fight the authored surface velocity every tick, so mute it and let
		-- ENT:Think own rolling resistance (DRIVE.decel).
		phys:SetMaterial( "gmod_ice" )
		phys:EnableDrag( false )
		-- Gravity stays OFF: ENT:Think authors motion directly, its suspension
		-- spring and authored fall acceleration stand in for the engine.
		phys:EnableGravity( false )
		phys:Wake()
	end
end

function ENT:Initialize()
	local model = self.Model
	-- self.Model (not the global ENT): the loader nils ENT after registration,
	-- so methods can only reach class fields through the instance itself.
	if not util.IsValidModel( model ) then
		self:SetModel( "models/hunter/plates/plate2x3.mdl" )
	else
		self:SetModel( model )
	end

	self:InternalPhysicsInit()

	self.Pods = {}
	self.seats = self.Pods -- legacy alias: sv_vehicles' mount router reads .seats
	self.aimYaw = self:GetAngles().yaw
	self.sndState = nil
	self.nextShot = 0
	self.nextRocket = 0
	self.cannonSwap = false

	-- Engine loops bind to THIS hull; raw files, no sound scripts involved.
	self.sndIdle = CreateSound( self, SND_IDLE )
	self.sndCruise = CreateSound( self, SND_CRUISE )

	-- Seats land next tick (spawn physics must settle once first).
	timer.Simple( 0.1, function()
		if not IsValid( self ) then return end
		self:CreateSeats()
		-- Deck animation: combine_apc.mdl carries the looping "idle" sequence;
		-- ResetSequence does not accept a name right after SetModel, hence
		-- this delayed tick.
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
	-- Freelook: the driver's own mouse owns the eye angles. Build 21 briefly
	-- removed this keyvalue and the pod's engine vehicle view took over, so
	-- the driver's thirdperson would not turn (live report: "i cant turn my
	-- thirdperson camera properly while driving the APC"). Safe to restore
	-- here: the APC is steered by keyboard (steerRate) and nothing follows
	-- eye angles, so there is no feedback loop to fear.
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

local SEAT_ROLES = { "driver", "passenger", "passenger", "passenger", "passenger" }

function ENT:CreateSeats()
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

-- First free pod in definition order (also exposed for the mount router).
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

-- E on the hull: first free seat in order (driver, then the passenger bay).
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

-- Per-frame logic: MOVEMENT first (Think-authored kinematics - the pattern
-- this hull shipped with; build 18's motion-controller detour left it deaf
-- to input because returned motion data only applies with a SIM flag above
-- SIM_NOTHING, and manual velocity/angle sets inside PhysicsSimulate never
-- commanded the hull), then engine audio with speed-based loop switching,
-- driver turret (IN_ATTACK) and the rocket launcher (IN_ATTACK2).
function ENT:Think()
	self.AutomaticFrameAdvance = true

	self:NextThink( CurTime() )
	local dt = FrameTime()
	if dt <= 0 then return true end

	local driver = self:GetOccupant( 1 )
	local phys = self:GetPhysicsObject()

	if IsValid( phys ) then
		-- Floor probe: the suspension reference. World brushes only, so
		-- debris, ragdolls and riders can never become the floor.
		local pos = self:GetPos()
		local floor = util.TraceLine( {
			start = pos,
			endpos = pos - Vector( 0, 0, DRIVE.rideHeight + 180 ),
			filter = podFilter( self ),
			mask = MASK_SOLID_BRUSHONLY,
		} )
		local floorDist = floor.Hit and ( pos.z - floor.HitPos.z ) or nil

		-- driver inputs
		local steer = 0
		local drive = 0
		if IsValid( driver ) then
			steer = ( driver:KeyDown( IN_MOVELEFT ) and 1 or 0 ) - ( driver:KeyDown( IN_MOVERIGHT ) and 1 or 0 )
			drive = ( driver:KeyDown( IN_FORWARD ) and 1 or 0 ) - ( driver:KeyDown( IN_BACK ) and 1 or 0 )
		end

		-- Drive axes in the MESH's real frame: the nose is local +Y (see the
		-- header; the helicopter's +X convention does not apply here), the
		-- lateral axis is local +X. Measured and rebuilt on the same basis
		-- vectors, so forward/lateral reconstruction stays exact.
		local fwd = -self:GetRight()	-- mesh nose (local +Y)
		local right = self:GetForward()	-- mesh starboard (local +X)
		local vel = phys:GetVelocity()
		local fwdSpeed = vel:Dot( fwd )
		local latSpeed = vel:Dot( right )

		-- throttle / rolling resistance
		local targetSpeed = 0
		if drive > 0 then targetSpeed = DRIVE.maxSpeed elseif drive < 0 then targetSpeed = -DRIVE.reverseMax end
		local rate = DRIVE.accel
		if drive == 0 then rate = DRIVE.decel end
		fwdSpeed = math.Approach( fwdSpeed, targetSpeed, rate * dt )

		-- lateral damping: this is what turns gmod_ice into "wheels"
		latSpeed = math.Approach( latSpeed, 0, DRIVE.latDamp * dt )
		if math.abs( latSpeed ) < 8 then latSpeed = 0 end

		-- steering: rate input, authority grows with speed; reversing flips
		-- the turn direction like a real car
		local speedFrac = math.min( math.abs( fwdSpeed ) / DRIVE.maxSpeed, 1 )
		local turnRate = DRIVE.steerRate * ( DRIVE.pivotScale + ( 1 - DRIVE.pivotScale ) * speedFrac )
		if steer ~= 0 then
			local turnSign = steer
			if fwdSpeed < -20 then turnSign = -turnSign end
			self.aimYaw = math.NormalizeAngle( self.aimYaw + turnSign * turnRate * dt )
		end

		-- vertical: spring the hull to the ride height over floor, free fall
		-- (authored gravity) when airborne
		local upSpeed
		if floorDist then
			local err = DRIVE.rideHeight - floorDist -- positive = settle lower
			upSpeed = math.Approach( vel.z, math.Clamp( err * DRIVE.suspension, -220, 260 ), DRIVE.suspSnap * dt )
		else
			upSpeed = vel.z - DRIVE.fallAccel * dt
		end

		local newVel = fwd * fwdSpeed + right * latSpeed
		newVel.z = upSpeed
		phys:SetVelocity( newVel )

		-- pitch and roll stay parked flat, so the 4200-unit hull can never
		-- torque over or snag an edge
		phys:SetAngles( Angle( 0, self.aimYaw, 0 ) )

		phys:Wake()
	end

	-- Engine loop: starts when Pods[1] is occupied, stops when empty. Idle
	-- and cruise swap on speed with hysteresis so the border never flickers.
	if not self.sndIdle then self.sndIdle = CreateSound( self, SND_IDLE ) end
	if not self.sndCruise then self.sndCruise = CreateSound( self, SND_CRUISE ) end

	if IsValid( driver ) then
		local speed = math.abs( self:GetVelocity():Dot( -self:GetRight() ) ) -- speed along the mesh nose
		if not self.sndState then
			self.sndState = "idle"
			self.sndIdle:Play()
		elseif self.sndState == "idle" and speed > 150 then
			self.sndState = "cruise"
			self.sndIdle:Stop()
			self.sndCruise:Play()
		elseif self.sndState == "cruise" and speed < 115 then
			self.sndState = "idle"
			self.sndCruise:Stop()
			self.sndIdle:Play()
		end
	elseif self.sndState then
		self.sndIdle:Stop()
		self.sndCruise:Stop()
		self.sndState = nil
	end

	if IsValid( driver ) then
		local now = CurTime()
		if driver:KeyDown( IN_ATTACK ) and now >= self.nextShot then
			self.nextShot = now + 0.14
			self:FireTurret( driver )
		end
		if driver:KeyDown( IN_ATTACK2 ) and now >= self.nextRocket then
			self.nextRocket = now + 4.5
			self:LaunchRocket( driver )
		end
	end

	return true
end

function ENT:FireTurret( shooter )
	local dir = crosshairDir( shooter )
	if dir:Length() < 0.05 then return end

	-- TEMP triage for the live "turret axis" report (one line per ~0.6 s
	-- while firing; remove when the report closes): logs the replicated
	-- eye, the uploaded CAMERA angle (cam) and the hull yaw. Build 24
	-- proved two things at once: the uploaded NW channel read as 0.0
	-- (clientside NW writes do not reach the server), and the replicated
	-- eye is the hull-composed pointer (eye tracked the hull turn with the
	-- mouse provably static). This paste decides whether the net uplink
	-- works and whether the shots track the crosshair.
	if not self.probeNext or CurTime() >= self.probeNext then
		self.probeNext = CurTime() + 0.6
		local a = dir:Angle()
		local la = self:WorldToLocalAngles( a )
		local seat = shooter:GetVehicle()
		local cam = seat.con_aim or Angle( 0, 0, 0 )
		local cla = self:WorldToLocalAngles( cam )
		print( string.format(
			"[Contention] APC turret probe: eye py( %.1f %.1f )  cam py( %.1f %.1f )  hull y( %.1f )  aim-in-hull y( %.1f )  cam-in-hull y( %.1f )",
			a.p, a.y, cam.p, cam.y, self:GetAngles().y, la.y, cla.y ) )
	end
	local src = self:LocalToWorld( MUZZLE )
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
	local src = self:LocalToWorld( ROCKET_MUZZLE )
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

-- Seat switching: number keys 1-5 while seated swap to an EMPTY seat without
-- leaving the vehicle (exit + re-enter in the same tick; the orbit camera is
-- anchored to the hull, so the swap is visually seamless).
hook.Add( "PlayerButtonDown", "contention_apc_seatkeys", function( ply, button )
	local idx = SEAT_KEYS[ button ]
	if not idx then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_apc" then return end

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
hook.Add( "PlayerLeaveVehicle", "contention_apc_exit", function( ply, vehicle )
	if not IsValid( vehicle ) then return end
	local body = vehicle.GetNWEntity and vehicle:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "contention_veh_apc" then return end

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
	if self.sndIdle then
		self.sndIdle:Stop()
		self.sndIdle = nil
	end
	if self.sndCruise then
		self.sndCruise:Stop()
		self.sndCruise = nil
	end
end

end -- SERVER

if CLIENT then

-- Explicit draw: the engine's default draw lives in the base class, and our
-- classes cannot rely on a base at registration time (see the header note).
function ENT:Draw()
	self:DrawModel()
end

-- Third-person orbit for EVERY occupant (driver + passengers): the camera
-- sits behind the player's mouse-aim angles, anchored to the hull center,
-- with an anti-clip trace; mouse look spins the seat's eye angles and this
-- view follows.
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
