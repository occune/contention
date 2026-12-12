-- Bot vehicle use: boarding, driving, vehicle weapons, and exit.
-- A bot boards only a friendly or neutral live vehicle. The bot walks to a
-- nearby vehicle when its goal is far away. The bot leaves the vehicle when
-- the vehicle is destroyed, the vehicle is stuck, or the goal is close.
-- Vehicle seats remain the source of truth for occupancy.

CON.BotVehicles = CON.BotVehicles or {}
local BotVehicles = CON.BotVehicles

-- The shipped config keeps bot vehicle use off while the handling is
-- polished. An absent config API (unit tests and early boot) leaves the
-- module enabled so its contracts still run.
function BotVehicles.IsEnabled()
	if CON.GetConfig then
		return CON.GetConfig( "BotVehicles", false ) == true
	end
	return true
end

local SEARCH_RADIUS = 800
local APPROACH_TIMEOUT = 8
local BOARD_RADIUS = 120
local EXIT_RADIUS = 220
local STUCK_SPEED = 30
local STUCK_TIME = 5
local MAXIMUM_RIDE_TIME = 60
local COOLDOWN = 12
local MINIMUM_GOAL_DISTANCE = 900
local MINIMUM_VEHICLE_GOAL_DISTANCE = 500

local function networkInt( entity, key, fallback )
	if entity and entity.GetNWInt then return entity:GetNWInt( key, fallback ) end
	return fallback
end

local function networkFloat( entity, key, fallback )
	if entity and entity.GetNWFloat then return entity:GetNWFloat( key, fallback ) end
	return fallback
end

local function networkString( entity, key, fallback )
	if entity and entity.GetNWString then return entity:GetNWString( key, fallback ) end
	return fallback
end

-- Vehicle kind values. The helicopter value is the saved map key. Keep the
-- saved value until a protocol version can migrate the map data.
local VEHICLE_KIND = {
	jeep = "jeep",
	apc = "apc",
	helicopter = "heli",
}
local LEGACY_JEEP_KIND = "jalopy"

local function vehicleKind( vehicle )
	local kind = networkString( vehicle, "con_vehtype", "" )
	if kind == LEGACY_JEEP_KIND then kind = VEHICLE_KIND.jeep end
	return kind
end

local function vehicleHealthFraction( vehicle )
	local health = networkFloat( vehicle, "con_vhp", -1 )
	local maximumHealth = networkFloat( vehicle, "con_vhpmax", -1 )
	if health < 0 or maximumHealth <= 0 then return 1 end
	return health / maximumHealth
end

local function isUsable( bot, vehicle )
	if not IsValid( vehicle ) or not CON.Vehicles.Live[ vehicle ] then return false end
	local ownerTeam = networkInt( vehicle, "con_owner", 0 )
	if ownerTeam ~= 0 and ownerTeam ~= bot:Team() then return false end
	return vehicleHealthFraction( vehicle ) >= 0.25
end

-- The first free seat in role order. Driver and pilot seats come first so a
-- bot can move the vehicle. Passenger seats remain available for transport.
local function firstFreeSeat( vehicle )
	local kind = vehicleKind( vehicle )
	if kind == VEHICLE_KIND.jeep then
		if not IsValid( vehicle:GetDriver() ) then return vehicle, "driver" end
		local passengerSeat = vehicle.Pods and vehicle.Pods[ 2 ]
		if IsValid( passengerSeat ) and not IsValid( passengerSeat:GetDriver() ) then
			return passengerSeat, "passenger"
		end
		return nil
	end
	if kind == VEHICLE_KIND.apc then
		if IsValid( vehicle.engine ) and not IsValid( vehicle.engine:GetDriver() ) then
			return vehicle.engine, "driver"
		end
		local gunnerSeat = vehicle.Pods and vehicle.Pods[ 2 ]
		if IsValid( gunnerSeat ) and not IsValid( gunnerSeat:GetDriver() ) then
			return gunnerSeat, "gunner"
		end
		for index = 3, 5 do
			local passengerSeat = vehicle.Pods and vehicle.Pods[ index ]
			if IsValid( passengerSeat ) and not IsValid( passengerSeat:GetDriver() ) then
				return passengerSeat, "passenger"
			end
		end
		return nil
	end
	if kind == VEHICLE_KIND.helicopter then
		local pilotSeat = vehicle.Pods and vehicle.Pods[ 1 ]
		if IsValid( pilotSeat ) and not IsValid( pilotSeat:GetDriver() ) then
			return pilotSeat, "pilot"
		end
		local gunnerSeat = vehicle.Pods and vehicle.Pods[ 2 ]
		if IsValid( gunnerSeat ) and not IsValid( gunnerSeat:GetDriver() ) then
			return gunnerSeat, "gunner"
		end
		return nil
	end
	if vehicle.GetFreeSeat then
		local seat = vehicle:GetFreeSeat()
		if IsValid( seat ) then return seat, "passenger" end
	end
	return nil
end

local function freeSeatCount( vehicle )
	local kind = vehicleKind( vehicle )
	local count = 0
	if kind == VEHICLE_KIND.jeep then
		if not IsValid( vehicle:GetDriver() ) then count = count + 1 end
		local passengerSeat = vehicle.Pods and vehicle.Pods[ 2 ]
		if IsValid( passengerSeat ) and not IsValid( passengerSeat:GetDriver() ) then
			count = count + 1
		end
	elseif kind == VEHICLE_KIND.apc then
		if IsValid( vehicle.engine ) and not IsValid( vehicle.engine:GetDriver() ) then
			count = count + 1
		end
		for index = 2, 5 do
			local seat = vehicle.Pods and vehicle.Pods[ index ]
			if IsValid( seat ) and not IsValid( seat:GetDriver() ) then count = count + 1 end
		end
	elseif kind == VEHICLE_KIND.helicopter then
		for index = 1, 2 do
			local seat = vehicle.Pods and vehicle.Pods[ index ]
			if IsValid( seat ) and not IsValid( seat:GetDriver() ) then count = count + 1 end
		end
	elseif vehicle.GetFreeSeat then
		if IsValid( vehicle:GetFreeSeat() ) then count = 1 end
	end
	return count
end

-- A bot that rides or approaches a vehicle holds a seat reservation. The
-- reservation stops two bots from selecting the same last free seat.
-- Count only approaching bots: seated bots are already excluded from
-- freeSeatCount, so counting them here double-counts occupancy.
local function reservedSeatCount( vehicle )
	local count = 0
	for _, state in pairs( CON.Bots.bots ) do
		if state.vehicleApproach == vehicle then
			count = count + 1
		end
	end
	return count
end

local function findVehicle( bot, state )
	local goal = state.goalEnt
	local bestVehicle, bestDistance = nil, SEARCH_RADIUS
	for vehicle in pairs( CON.Vehicles.Live ) do
		if isUsable( bot, vehicle ) then
			local seat = firstFreeSeat( vehicle )
			if seat and reservedSeatCount( vehicle ) < freeSeatCount( vehicle ) then
				local goalDistance = IsValid( goal )
					and vehicle:GetPos():Distance( goal:GetPos() ) or math.huge
				if goalDistance >= MINIMUM_VEHICLE_GOAL_DISTANCE then
					local distance = bot:GetPos():Distance( vehicle:GetPos() )
					if distance < bestDistance then
						bestVehicle, bestDistance = vehicle, distance
					end
				end
			end
		end
	end
	return bestVehicle
end

-- The APC engine seat has no pod. The engine body carries the stub identity
-- in con_vehicle, so the lookup also checks the live registry for hulls and
-- pods that do not publish that reference.
local function findVehicleBody( seat )
	local body = seat.GetNWEntity and seat:GetNWEntity( "con_vehicle" ) or nil
	if IsValid( body ) then return body end
	for vehicle in pairs( CON.Vehicles.Live ) do
		if vehicle == seat or vehicle.engine == seat then return vehicle end
		if vehicle.Pods then
			for _, pod in pairs( vehicle.Pods ) do
				if pod == seat then return vehicle end
			end
		end
	end
	return seat
end

function BotVehicles.Role( body, seat )
	local kind = vehicleKind( body )
	if kind == VEHICLE_KIND.jeep then
		return seat == body and "driver" or "passenger"
	end
	if kind == VEHICLE_KIND.apc then
		if IsValid( body.engine ) and seat == body.engine then return "driver" end
		local gunnerSeat = body.Pods and body.Pods[ 2 ]
		if seat == gunnerSeat then return "gunner" end
		return "passenger"
	end
	if kind == VEHICLE_KIND.helicopter then
		local pilotSeat = body.Pods and body.Pods[ 1 ]
		if seat == pilotSeat then return "pilot" end
		return "gunner"
	end
	return "passenger"
end

local function clearMotionState( state )
	state.path = nil
	state.pathIdent = nil
	state.stuckSince = nil
	state.stuckAnchor = nil
	state.stuckCount = 0
	state.stuckGoal = nil
end

function BotVehicles.Reset( bot, state )
	state.vehicle = nil
	state.vehicleApproach = nil
	state.vehicleApproachUntil = nil
	state.vehicleHopAt = nil
end

local function cancelApproach( state )
	state.vehicleApproach = nil
	state.vehicleApproachUntil = nil
	state.vehicleHopAt = nil
	state.vehicleCooldown = CurTime() + COOLDOWN
end

function BotVehicles.Exit( bot, state )
	if IsValid( bot ) and bot:InVehicle() then bot:ExitVehicle() end
	state.vehicle = nil
	state.vehicleApproach = nil
	state.vehicleApproachUntil = nil
	state.vehicleCooldown = CurTime() + COOLDOWN
	clearMotionState( state )
end

local function shouldExit( bot, state )
	local vehicleState = state.vehicle
	if not vehicleState or not IsValid( vehicleState.body )
		or not IsValid( vehicleState.seat ) then return true end
	if not isUsable( bot, vehicleState.body ) then return true end

	local now = CurTime()
	if now - ( vehicleState.enteredAt or now ) > MAXIMUM_RIDE_TIME then return true end

	local goal = state.goalEnt
	if IsValid( goal ) then
		local hull = IsValid( vehicleState.body.engine ) and vehicleState.body.engine or vehicleState.body
		local velocity = hull.GetVelocity and hull:GetVelocity() or Vector( 0, 0, 0 )
		local flatSpeed = Vector( velocity.x, velocity.y, 0 ):Length()
		if bot:GetPos():Distance( goal:GetPos() ) < EXIT_RADIUS and flatSpeed < 80 then
			return true
		end
	elseif not IsValid( state.target ) then
		-- Without a goal or a target, the seat has no purpose. Release it so
		-- the bot can select a new goal on the next behavior pass.
		return true
	end

	if not vehicleState.lastCheck or now - vehicleState.lastCheck >= 1 then
		vehicleState.lastCheck = now
		local moved = vehicleState.lastPosition
			and bot:GetPos():Distance( vehicleState.lastPosition ) or math.huge
		vehicleState.lastPosition = bot:GetPos()
		local driving = vehicleState.role == "driver" or vehicleState.role == "pilot"
		local hasDriver = driving
		if not driving then
			local kind = vehicleKind( vehicleState.body )
			if kind == VEHICLE_KIND.apc then
				hasDriver = IsValid( vehicleState.body.engine ) and IsValid( vehicleState.body.engine:GetDriver() )
			elseif kind == VEHICLE_KIND.helicopter then
				local pilotPod = vehicleState.body.Pods and vehicleState.body.Pods[ 1 ]
				hasDriver = IsValid( pilotPod ) and IsValid( pilotPod:GetDriver() )
			elseif kind == VEHICLE_KIND.jeep then
				hasDriver = IsValid( vehicleState.body:GetDriver() )
			end
		end
		-- Also bail stranded gunners/passengers when nobody is driving.
		if ( driving or not hasDriver ) and moved < STUCK_SPEED then
			vehicleState.stuckSince = vehicleState.stuckSince or now
		else
			vehicleState.stuckSince = nil
		end
	end
	if vehicleState.stuckSince and now - vehicleState.stuckSince > STUCK_TIME then return true end
	return false
end

-- The behavior pass calls Update before route planning. A true return means
-- the module owns the bot this tick.
function BotVehicles.Update( bot, state )
	if not BotVehicles.IsEnabled() then
		if bot:InVehicle() then BotVehicles.Exit( bot, state ) end
		if state.vehicle or state.vehicleApproach then BotVehicles.Reset( bot, state ) end
		return false
	end

	if bot:InVehicle() then
		local seat = bot:GetVehicle()
		if not IsValid( seat ) then BotVehicles.Reset( bot, state ); return false end
		local body = findVehicleBody( seat )
		if not state.vehicle or state.vehicle.body ~= body or state.vehicle.seat ~= seat then
			state.vehicle = {
				body = body,
				seat = seat,
				role = BotVehicles.Role( body, seat ),
				enteredAt = CurTime(),
				lastPosition = bot:GetPos(),
				lastCheck = CurTime(),
			}
		end
		state.vehicleApproach = nil
		state.vehicleApproachUntil = nil
		state.target = CON.Bots.FindTarget( bot )
		if shouldExit( bot, state ) then
			BotVehicles.Exit( bot, state )
			return true
		end
		return true
	end

	if state.vehicle then BotVehicles.Reset( bot, state ) end

	if state.vehicleApproach then
		if not isUsable( bot, state.vehicleApproach )
			or CurTime() > ( state.vehicleApproachUntil or 0 ) then
			cancelApproach( state )
			return false
		end
		-- A goal that moved close removes the reason to board. Walk the
		-- remaining distance instead of spending the approach time.
		if IsValid( state.goalEnt )
			and bot:GetPos():Distance( state.goalEnt:GetPos() ) < MINIMUM_GOAL_DISTANCE then
			cancelApproach( state )
			return false
		end
		if CON.Bots and CON.Bots.UpdatePath then
			CON.Bots.UpdatePath( bot, state, state.vehicleApproach )
		end
		state.target = CON.Bots.FindTarget( bot )
		return true
	end

	if CurTime() < ( state.vehicleCooldown or 0 ) then return false end
	if not IsValid( state.goalEnt ) then return false end
	if bot:GetPos():Distance( state.goalEnt:GetPos() ) < MINIMUM_GOAL_DISTANCE then return false end

	local vehicle = findVehicle( bot, state )
	if not vehicle then return false end
	state.vehicleApproach = vehicle
	state.vehicleApproachUntil = CurTime() + APPROACH_TIMEOUT
	state.vehicleHopAt = nil
	if CON.Bots and CON.Bots.UpdatePath then
		CON.Bots.UpdatePath( bot, state, vehicle )
	end
	state.target = CON.Bots.FindTarget( bot )
	return true
end

-- Walk to the selected vehicle (following the navigation mesh when available)
-- and enter the first free seat.
function BotVehicles.DriveApproach( bot, cmd, state )
	if not BotVehicles.IsEnabled() then
		cancelApproach( state )
		return false
	end

	local vehicle = state.vehicleApproach
	if not IsValid( vehicle ) then cancelApproach( state ); return false end

	local position = bot:GetPos()
	local targetPosition = vehicle:GetPos()
	local flat = Vector( targetPosition.x - position.x, targetPosition.y - position.y, 0 )

	if flat:Length() <= BOARD_RADIUS and math.abs( targetPosition.z - position.z ) <= BOARD_RADIUS then
		local seat, role = firstFreeSeat( vehicle )
		if seat then
			bot:EnterVehicle( seat )
			if bot:InVehicle() then
				local enteredSeat = bot:GetVehicle()
				state.vehicle = {
					body = vehicle,
					seat = IsValid( enteredSeat ) and enteredSeat or seat,
					role = role,
					enteredAt = CurTime(),
					lastPosition = position,
					lastCheck = CurTime(),
				}
				state.vehicleApproach = nil
				state.vehicleApproachUntil = nil
				clearMotionState( state )
				return true
			end
		end
		cancelApproach( state )
		return false
	end

	local moveTarget = targetPosition
	local jumpLeg = false
	if state.path and #state.path > 0 then
		state.pathAt = math.Clamp and math.Clamp( state.pathAt or 1, 1, #state.path ) or math.min( math.max( state.pathAt or 1, 1 ), #state.path )
		local wp = state.path[ state.pathAt ]
		jumpLeg = ( state.pathJumps and state.pathJumps[ state.pathAt ] ) or false
		if jumpLeg then
			local dx, dy = wp.x - position.x, wp.y - position.y
			if math.sqrt( dx * dx + dy * dy ) < 40 and position.z >= wp.z - 22 and state.pathAt < #state.path then
				state.pathAt = state.pathAt + 1
				wp = state.path[ state.pathAt ]
				jumpLeg = ( state.pathJumps and state.pathJumps[ state.pathAt ] ) or false
			end
		elseif position:Distance( wp ) < 76 and state.pathAt < #state.path then
			state.pathAt = state.pathAt + 1
			wp = state.path[ state.pathAt ]
			jumpLeg = ( state.pathJumps and state.pathJumps[ state.pathAt ] ) or false
		end
		moveTarget = wp
	end

	local moveFlat = Vector( moveTarget.x - position.x, moveTarget.y - position.y, 0 )
	if moveFlat:Length() < 1 then moveFlat = flat end
	state.aimAng = LerpAngle( 0.5, state.aimAng, moveFlat:Angle() )
	cmd:SetViewAngles( state.aimAng )
	bot:SetEyeAngles( state.aimAng )
	local speed = bot:GetRunSpeed() or 400
	cmd:SetForwardMove( speed )
	cmd:SetSideMove( 0 )
	cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_FORWARD, IN_SPEED ) )

	if jumpLeg and bot:OnGround() and CurTime() > ( state.vehicleHopAt or 0 ) then
		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_JUMP ) )
		state.vehicleHopAt = CurTime() + 0.85
	elseif bot:OnGround() and CurTime() >= ( state.vehicleTraceAt or 0 ) and util and util.TraceLine and MASK_SOLID_BRUSHONLY then
		state.vehicleTraceAt = CurTime() + 0.1
		local normal = moveFlat:GetNormalized()
		local trace = util.TraceLine( {
			start = position + Vector( 0, 0, 44 ),
			endpos = position + Vector( 0, 0, 44 ) + normal * 80,
			filter = bot,
			mask = MASK_SOLID_BRUSHONLY,
		} )
		if trace.Hit and CurTime() > ( state.vehicleHopAt or 0 ) then
			cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_JUMP ) )
			state.vehicleHopAt = CurTime() + 1
		end
	end
	return true
end

-- Vehicle driving and vehicle weapons. The driver or pilot steers toward the
-- next target or goal. The gunner aims and fires the seat weapon.
function BotVehicles.Drive( bot, cmd, state )
	if not BotVehicles.IsEnabled() then
		BotVehicles.Exit( bot, state )
		return
	end

	local vehicleState = state.vehicle
	if not vehicleState or not IsValid( vehicleState.body )
		or not IsValid( vehicleState.seat ) or not bot:InVehicle() then
		BotVehicles.Reset( bot, state )
		return
	end

	local role = vehicleState.role or "passenger"
	local eyePosition = bot:EyePos()
	local aim = state.aimAng or Angle( 0, 0, 0 )
	local target = state.target
	local goal = state.goalEnt

	if target and ( not IsValid( target ) or ( target.Alive and not target:Alive() ) ) then
		state.target = nil
		target = nil
	end

	local function aimPoint()
		if IsValid( target ) then
			if target.WorldSpaceCenter then return target:WorldSpaceCenter() end
			return target:GetPos()
		end
		if IsValid( goal ) then return goal:GetPos() end
		return nil
	end

	local aimPosition = aimPoint()

	if role == "driver" or role == "pilot" then
		-- The driver keeps the objective as the steering reference. The
		-- gunner owns target engagement. A driver fires only when the target
		-- happens to align with the driving direction.
		local drivePosition = nil
		if IsValid( goal ) then
			drivePosition = goal:GetPos()
		elseif IsValid( target ) and aimPosition then
			drivePosition = aimPosition
		end
		if drivePosition then
			local driveAngle = ( drivePosition - eyePosition ):Angle()
			if role == "pilot" then driveAngle = Angle( 0, driveAngle.yaw, 0 ) end
			aim = LerpAngle( 0.35, aim, driveAngle )
		end
		state.aimAng = aim
		cmd:SetViewAngles( aim )
		bot:SetEyeAngles( aim )
		vehicleState.seat.con_aim = aim
		vehicleState.seat.con_aim_owner = bot

		-- Stop the throttle near the goal so the exit check can release the
		-- seat. Without this the vehicle keeps rolling and the bot stays in.
		local nearGoal = IsValid( goal ) and bot:GetPos():Distance( goal:GetPos() ) < EXIT_RADIUS
		if not drivePosition then
			cmd:SetForwardMove( 0 )
			cmd:SetSideMove( 0 )
		elseif nearGoal then
			cmd:SetForwardMove( 0 )
			cmd:SetSideMove( 0 )
		else
			local speed = bot:GetRunSpeed() or 300
			local steerButtons = bit.bor( cmd:GetButtons(), IN_FORWARD, IN_SPEED )
			local sideMove = 0
			if role == "driver" and IN_MOVELEFT and IN_MOVERIGHT then
				local hull = IsValid( vehicleState.body.engine ) and vehicleState.body.engine or vehicleState.body
				if IsValid( hull ) and hull.GetAngles then
					-- The HL2 jeep and Combine APC mesh noses point along +Y
					-- (+90 yaw).
					local hullYaw = math.NormalizeAngle( hull:GetAngles().y + 90 )
					local targetYaw = ( drivePosition - eyePosition ):Angle().yaw
					if util and util.TraceLine and MASK_SOLID_BRUSHONLY and hull.WorldSpaceCenter then
						local hullCenter = hull:WorldSpaceCenter() + Vector( 0, 0, 32 )
						local function whiskerFrac( yawDeg, range )
							local rad = math.rad( yawDeg )
							local dir = Vector( math.cos( rad ), math.sin( rad ), 0 )
							local tr = util.TraceLine( {
								start = hullCenter,
								endpos = hullCenter + dir * range,
								filter = { bot, vehicleState.seat, vehicleState.body, hull },
								mask = MASK_SOLID_BRUSHONLY,
							} )
							return tr.Hit and ( tr.Fraction or 0 ) or 1
						end
						local fwdClear = whiskerFrac( hullYaw, 240 )
						if fwdClear < 0.85 then
							local leftClear = whiskerFrac( hullYaw + 35, 220 )
							local rightClear = whiskerFrac( hullYaw - 35, 220 )
							targetYaw = math.NormalizeAngle( hullYaw + ( leftClear >= rightClear and 45 or -45 ) )
						end
					end
					local yawErr = math.AngleDifference( targetYaw, hullYaw )
					if yawErr > 12 then
						steerButtons = bit.bor( steerButtons, IN_MOVELEFT )
						sideMove = -speed
					elseif yawErr < -12 then
						steerButtons = bit.bor( steerButtons, IN_MOVERIGHT )
						sideMove = speed
					end
				end
			end

			if role == "pilot" then
				local climbForObstacle = false
				local groundClose = false
				if util and util.TraceLine and MASK_SOLID_BRUSHONLY then
					local hull = vehicleState.body
					local origin = hull.WorldSpaceCenter and hull:WorldSpaceCenter() or bot:GetPos()
					local flatDir = Vector( drivePosition.x - origin.x, drivePosition.y - origin.y, 0 )
					if flatDir:Length() > 1 then
						local norm = flatDir:GetNormalized()
						local probeFilter = { bot, vehicleState.seat, hull }
						local fwdHigh = util.TraceLine( {
							start = origin,
							endpos = origin + norm * 550,
							filter = probeFilter,
							mask = MASK_SOLID_BRUSHONLY,
						} )
						local fwdLow = util.TraceLine( {
							start = origin - Vector( 0, 0, 60 ),
							endpos = origin - Vector( 0, 0, 60 ) + norm * 550,
							filter = probeFilter,
							mask = MASK_SOLID_BRUSHONLY,
						} )
						if fwdHigh.Hit or fwdLow.Hit then
							climbForObstacle = true
							local minFrac = math.min(
								fwdHigh.Hit and ( fwdHigh.Fraction or 1 ) or 1,
								fwdLow.Hit and ( fwdLow.Fraction or 1 ) or 1
							)
							speed = minFrac < 0.35 and 0 or ( speed * 0.45 )
						end
					end
					local downTr = util.TraceLine( {
						start = origin,
						endpos = origin - Vector( 0, 0, 140 ),
						filter = { bot, vehicleState.seat, hull },
						mask = MASK_SOLID_BRUSHONLY,
					} )
					groundClose = downTr.Hit
				end

				if climbForObstacle then
					steerButtons = bit.bor( steerButtons, IN_JUMP )
				elseif IsValid( goal ) then
					local height = goal:GetPos().z - bot:GetPos().z
					if vehicleState.body.conGrounded or height > 150 then
						steerButtons = bit.bor( steerButtons, IN_JUMP )
					elseif height < -250 and not groundClose then
						steerButtons = bit.bor( steerButtons, IN_DUCK )
					end
				end
			end

			cmd:SetForwardMove( speed )
			cmd:SetSideMove( sideMove )
			cmd:SetButtons( steerButtons )
		end

		if IsValid( target ) and aimPosition then
			local desired = ( aimPosition - eyePosition ):Angle()
			local yawDifference = math.abs( math.AngleDifference( aim.yaw, desired.yaw ) )
			local pitchDifference = math.abs( math.AngleDifference( aim.pitch, desired.pitch ) )
			if yawDifference < 10 and pitchDifference < 10
				and eyePosition:Distance( aimPosition ) < 2400 then
				cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_ATTACK ) )
			end
		end
		return
	end

	if role ~= "gunner" then
		if vehicleKind( vehicleState.body ) == VEHICLE_KIND.jeep and IsValid( target ) and aimPosition then
			local desired = ( aimPosition - eyePosition ):Angle()
			aim = LerpAngle( 0.5, aim, desired )
			state.aimAng = aim
			cmd:SetViewAngles( aim )
			bot:SetEyeAngles( aim )

			local yawDifference = math.abs( math.AngleDifference( aim.yaw, desired.yaw ) )
			local pitchDifference = math.abs( math.AngleDifference( aim.pitch, desired.pitch ) )
			local clearLos = true
			if MASK_SHOT and util and util.TraceLine then
				local tr = util.TraceLine( {
					start = eyePosition,
					endpos = aimPosition,
					filter = { bot, vehicleState.seat, vehicleState.body },
					mask = MASK_SHOT,
				} )
				clearLos = not tr.Hit or tr.Entity == target or ( IsValid( target.engine ) and tr.Entity == target.engine )
			end

			local wep = bot.GetActiveWeapon and bot:GetActiveWeapon() or nil
			local clip = ( IsValid( wep ) and wep.Clip1 ) and wep:Clip1() or 1
			if clip == 0 and IN_RELOAD and wep and wep.GetPrimaryAmmoType and bot.GetAmmoCount then
				local ammoType = wep:GetPrimaryAmmoType()
				if type( ammoType ) == "number" and ammoType >= 0 and bot:GetAmmoCount( ammoType ) > 0 then
					cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_RELOAD ) )
				end
			elseif clearLos and clip > 0 and yawDifference < 10 and pitchDifference < 10
				and eyePosition:Distance( aimPosition ) < 2400 then
				cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_ATTACK ) )
			end
			return
		end
		cmd:SetViewAngles( aim )
		bot:SetEyeAngles( aim )
		return
	end

	if IsValid( target ) and aimPosition then
		local desired = ( aimPosition - eyePosition ):Angle()
		aim = LerpAngle( 0.5, aim, desired )
		if CON.ClampHeliGunnerAim and vehicleKind( vehicleState.body ) == VEHICLE_KIND.helicopter then
			aim = CON.ClampHeliGunnerAim( vehicleState.body, aim )
		end
		state.aimAng = aim
		cmd:SetViewAngles( aim )
		bot:SetEyeAngles( aim )
		vehicleState.seat.con_aim = aim
		vehicleState.seat.con_aim_owner = bot
		-- The APC turret renderer reads con_gunaim from the engine body.
		-- Publish the bot gunner aim with the same 0.3 degree deadzone.
		if IsValid( vehicleState.body.engine ) then
			local previousAim = vehicleState.lastPublishedAim
			if not previousAim
				or math.abs( math.NormalizeAngle( aim.pitch - previousAim.pitch ) ) > 0.3
				or math.abs( math.NormalizeAngle( aim.yaw - previousAim.yaw ) ) > 0.3 then
				vehicleState.lastPublishedAim = Angle( aim.pitch, aim.yaw, 0 )
				vehicleState.body.engine:SetNWAngle( "con_gunaim", vehicleState.lastPublishedAim )
			end
		end
		local yawDifference = math.abs( math.AngleDifference( aim.yaw, desired.yaw ) )
		local pitchDifference = math.abs( math.AngleDifference( aim.pitch, desired.pitch ) )
		local clearLos = true
		if MASK_SHOT and util and util.TraceLine then
			local filter = { bot, vehicleState.seat, vehicleState.body }
			if IsValid( vehicleState.body.engine ) then filter[ #filter + 1 ] = vehicleState.body.engine end
			local tr = util.TraceLine( {
				start = eyePosition,
				endpos = aimPosition,
				filter = filter,
				mask = MASK_SHOT,
			} )
			clearLos = not tr.Hit or tr.Entity == target or ( IsValid( target.engine ) and tr.Entity == target.engine )
		end
		if clearLos and yawDifference < 8 and pitchDifference < 8
			and eyePosition:Distance( aimPosition ) < 2600 then
			cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_ATTACK ) )
		end
	else
		cmd:SetViewAngles( aim )
		bot:SetEyeAngles( aim )
	end
end
