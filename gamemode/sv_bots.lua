-- Offline-play bots: NextBot players controlled via GM:StartCommand (CUserCmd).
-- Requires a listen server with >1 player slot (bots take player slots).

CON.Bots = {}
-- Bot armies are NOT spawned at game start: desired stays 0/0 until bots are
-- queued from the editor's bot spawner (editor op 13) or the con_bots command.
CON.Bots.desired = { [CON.TEAM_COMBINE] = 0, [CON.TEAM_RESISTANCE] = 0 }
CON.Bots.bots = {}            -- entity -> state
CON.Bots.pendingTeam = nil
CON.Bots.pendingClass = "assault"

local NAME_PREFIX = {
	[CON.TEAM_COMBINE] = { "BC-01", "BC-02", "BC-03", "BC-04", "BC-05", "BC-06", "BC-07", "BC-08" },
	[CON.TEAM_RESISTANCE] = { "Reb-01", "Reb-02", "Reb-03", "Reb-04", "Reb-05", "Reb-06", "Reb-07", "Reb-08" },
}

local CLASS_ROTATION = { "assault", "support", "assault", "sniper", "engineer", "assault", "support", "sniper" }

function CON.BotsTakePending( ply )
	if CON.Bots.pendingTeam then
		local teamId = CON.Bots.pendingTeam
		CON.Bots.pendingTeam = nil
		ply:SetTeam( teamId )
		ply.conClass = CON.Bots.pendingClass
		return teamId
	end
	return nil
end

-- Creation ------------------------------------------------------------------
function CON.Bots.CreateBot( teamId )
	if game.SinglePlayer() then
		ErrorNoHalt( "[Contention] Bots need a listen server (multiplayer host with >1 slot); not available in singleplayer.\n" )
		return nil
	end
	if player.CreateNextBot == nil then
		ErrorNoHalt( "[Contention] This GMod build lacks player.CreateNextBot - update your server.\n" )
		return nil
	end
	if player.GetCount() >= game.MaxPlayers() then
		CON.ChatAll( "No free player slots for another bot." )
		return nil
	end

	local names = NAME_PREFIX[ teamId ] or NAME_PREFIX[ 1 ]
	local used = {}
	for _, ply in ipairs( player.GetBots() ) do
		used[ ply:Nick() ] = true
	end
	local name = nil
	for _, base in ipairs( names ) do
		if not used[ base ] then
			name = base
			break
		end
	end
	if not name then
		name = ( teamId == CON.TEAM_COMBINE and "BC-" or "Reb-" ) .. math.random( 10, 99 )
	end

	local rotIndex = ( math.random( 1, #CLASS_ROTATION ) )
	CON.Bots.pendingTeam = teamId
	CON.Bots.pendingClass = CLASS_ROTATION[ rotIndex ] or "assault"

	local bot = player.CreateNextBot( name )
	if not IsValid( bot ) then
		CON.Bots.pendingTeam = nil
		return nil
	end

	bot:SetNWString( "con_class", CLASS_ROTATION[ rotIndex ] or "assault" )
	CON.Bots.bots[ bot ] = {
		team = teamId,
		nextThink = CurTime() + math.Rand( 0, 0.5 ),
		goalIdent = nil,
		path = nil,
		pathIdent = nil,
		pathAt = 1,
		target = nil,
		fire = false,
		aimAng = Angle( 0, math.random( 0, 359 ), 0 ),
		stuckSince = nil,
		stuckCount = 0,
		lastPos = nil,
		avoidGoal = nil,
		avoidUntil = 0,
		nextSpecial = CurTime() + math.Rand( 4, 10 ),
		specialCooldown = 0,
		lastSpeed = 0,
	}
	return bot
end

function CON.Bots.CountTeamBots( teamId )
	local n = 0
	for bot in pairs( CON.Bots.bots ) do
		if IsValid( bot ) and bot:Team() == teamId then n = n + 1 end
	end
	return n
end

function CON.Bots.Sync()
	-- a later Sync supersedes the staggered spawn timers queued by an
	-- earlier one (matters for rapidly repeated spawner presses / delete-all)
	CON.Bots.syncGen = ( CON.Bots.syncGen or 0 ) + 1
	local gen = CON.Bots.syncGen

	-- prune dead handles
	for bot, state in pairs( CON.Bots.bots ) do
		if not IsValid( bot ) then CON.Bots.bots[ bot ] = nil end
	end
	for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		local want = CON.Bots.desired[ teamId ] or 0
		local have = CON.Bots.CountTeamBots( teamId )
		if have < want then
			-- only queue as many creations as there are free player slots,
			-- so an oversized target stalls with a console note instead of
			-- spamming "no free player slots" chat for every pending bot
			local need = want - have
			local slack = math.max( game.MaxPlayers() - player.GetCount(), 0 )
			local queued = math.min( need, slack )
			for i = 1, queued do
				timer.Simple( i * 0.4, function()
					if gen ~= CON.Bots.syncGen then return end
					CON.Bots.CreateBot( teamId )
				end )
			end
			if need > queued then
				print( string.format( "[Contention] Bot target %d on %s exceeds free player slots (%d); queue truncated.",
					want, CON.TeamName( teamId ), slack ) )
			end
		elseif have > want then
			local excess = have - want
			for bot, state in pairs( CON.Bots.bots ) do
				if excess <= 0 then break end
				if IsValid( bot ) and bot:Team() == teamId then
					CON.Bots.bots[ bot ] = nil
					bot:Kick( "Bot removed" )
					excess = excess - 1
				end
			end
		end
	end
end

-- Objective selection -------------------------------------------------------
-- `state` is optional; while state.avoidUntil is in the future the bot skips
-- the previously abandoned capture point unless nothing else is available.
function CON.Bots.GoalPoint( ply, state )
	local myTeam = ply:Team()
	local best, bestScore = nil, math.huge
	local bestAvoided, bestAvoidedScore = nil, math.huge
	local pos = ply:GetPos()
	local avoid, avoidUntil = nil, 0

	if state then
		avoid, avoidUntil = state.avoidGoal, state.avoidUntil or 0
	end

	for _, cp in ipairs( CON.GetCapturePoints() ) do
		if IsValid( cp ) then
			local owner = cp:GetNWInt( "con_owner", 0 )
			local progress = cp:GetNWFloat( "con_progress", 0 )
			local score = cp:GetPos():Distance( pos )

			-- prioritize points we do not own; contested captures get extra pull
			if owner == myTeam and progress <= 0 then
				score = score + 2600 -- defend farther away
			elseif owner ~= myTeam and progress > 0 then
				score = score * 0.7
			end

			if cp == avoid and CurTime() < avoidUntil then
				if score < bestAvoidedScore then
					bestAvoided, bestAvoidedScore = cp, score
				end
			elseif score < bestScore then
				best, bestScore = cp, score
			end
		end
	end

	return best or bestAvoided
end

-- Target selection ----------------------------------------------------------
local function canSee( ply, targetPos )
	local tr = util.TraceLine( {
		start = ply:EyePos(),
		endpos = targetPos,
		filter = ply,
		mask = MASK_BLOCKLOS,
	} )
	return not tr.Hit
end

function CON.Bots.FindTarget( ply )
	local myTeam = ply:Team()
	local eye = ply:EyePos()
	local best, bestD = nil, 2200

	for _, e in ipairs( player.GetAll() ) do
		if e ~= ply and not e:GetNWBool( "con_editing", false ) and e:Alive() and CON.IsCombatTeam( e:Team() ) and e:Team() ~= myTeam then
			local tp = e:GetPos()
			local veh = e:InVehicle() and e:GetVehicle() or nil
			if IsValid( veh ) then tp = veh:GetPos() end
			local d = eye:Distance( tp )
			-- point-blank targets never need a line-of-sight check: keeps bots
			-- exchanging fire when both teams collect on a capture point
			if d < 350 then return e end
			if d < bestD and canSee( ply, tp + Vector( 0, 0, 20 ) ) then
				best, bestD = e, d
			end
		end
	end

	if best then return best end

	-- enemy vehicles
	for veh in pairs( CON.Vehicles.Live ) do
		if IsValid( veh ) and veh:GetNWInt( "con_owner", 0 ) ~= myTeam and veh:GetNWInt( "con_owner", 0 ) ~= 0 then
			local tp = veh:WorldSpaceCenter()
			local d = eye:Distance( tp )
			if d < bestD and d < 1400 and canSee( ply, tp ) then
				best, bestD = veh, d
			end
		end
	end
	return best
end

-- Navmesh pathing -----------------------------------------------------------
function CON.Bots.NavPath( from, to )
	if not from or not to then return nil end
	if from == to then return {} end

	local open = { from }
	local parents = { [from] = nil }
	local seen = { [from] = true }

	local head = 1
	while head <= #open do
		local cur = open[ head ]
		head = head + 1
		if cur == to then
			local out = {}
			local n = to
			while n and n ~= from do
				table.insert( out, n )
				n = parents[ n ]
			end
			-- reverse
			local rev = {}
			for i = #out, 1, -1 do table.insert( rev, out[ i ] ) end
			return rev
		end
		for _, nb in ipairs( cur:GetAdjacentAreas() ) do
			if not seen[ nb ] then
				seen[ nb ] = true
				parents[ nb ] = cur
				table.insert( open, nb )
			end
		end
	end
	return nil
end

function CON.Bots.UpdatePath( ply, state )
	local cp = state.goalEnt
	if not IsValid( cp ) then state.path = nil return end

	local goal = cp:GetPos()
	local ident = tostring( math.floor( goal.x / 100 ) ) .. ":" .. tostring( math.floor( goal.y / 100 ) )
	if state.path and state.pathIdent == ident then return end
	state.pathIdent = ident

	local pts = {}
	if navmesh.IsLoaded() then
		local a = navmesh.GetNearestNavArea( ply:GetPos() )
		local b = navmesh.GetNearestNavArea( goal )
		local areas = CON.Bots.NavPath( a, b )
		if areas then
			for _, area in ipairs( areas ) do
				table.insert( pts, area:GetCenter() )
			end
		end
	end
	table.insert( pts, goal )
	state.path = pts
	state.pathAt = 1
end

-- Behavior update (heavy, 0.2s cadence) -------------------------------------
function CON.Bots.UpdateBehavior( ply, state )
	if not ply:Alive() then
		state.target = nil
		state.fire = false
		state.goalEnt = nil
		return
	end

	state.goalEnt = CON.Bots.GoalPoint( ply, state )
	CON.Bots.UpdatePath( ply, state )

	state.target = CON.Bots.FindTarget( ply )

	-- gadget usage via simulated kit presses
	if CurTime() >= state.nextSpecial then
		state.nextSpecial = CurTime() + math.Rand( 8, 16 )
		local cp = state.goalEnt
		if IsValid( cp ) and cp:GetPos():Distance( ply:GetPos() ) < CON.GetConfig( "CaptureRadius", 300 ) * 1.3 then
			local myTeam = ply:Team()
			if ply:HasWeapon( "contention_turret_kit" ) and ply:GetNWInt( "con_turrets", 0 ) < CON.GetConfig( "MaxTurretsPerPlayer", 2 ) then
				local nearbyT = false
				for _, t in ipairs( ents.FindByClass( "contention_turret" ) ) do
					if t:GetNWInt( "con_owner", 0 ) == myTeam and t:GetPos():Distance( ply:GetPos() ) < 500 then nearbyT = true end
				end
				if not nearbyT then
					ply:SelectWeapon( "contention_turret_kit" )
					state.fireKit = true
					state.kitSwapAt = CurTime() + 1.2
				end
			elseif ply:HasWeapon( "contention_beacon_kit" ) and math.random( 3 ) == 1 then
				local haveBeacon = nil
				for _, b in ipairs( ents.FindByClass( "contention_respawn_beacon" ) ) do
					if b:GetNWInt( "con_owner", 0 ) == myTeam then haveBeacon = b end
				end
				ply:SelectWeapon( "contention_beacon_kit" )
				state.fireKit = true
				state.kitSwapAt = CurTime() + 1.2
			end
		end
	end

	if state.kitSwapAt and CurTime() > state.kitSwapAt then
		state.fireKit = nil
		state.kitSwapAt = nil
		local loadout = CON.GetLoadout( ply.conClass or "assault", ply:Team() )
		if loadout[ 1 ] then ply:SelectWeapon( loadout[ 1 ] ) end
	end
end

-- Per-command driving -------------------------------------------------------
function CON.Bots.Drive( ply, cmd )
	local state = CON.Bots.bots[ ply ]
	cmd:ClearButtons()
	cmd:ClearMovement()
	if not state or not ply:Alive() then return end

	local dtAim = 0.45

	-- aim target
	local eye = ply:EyePos()
	local dirAng = nil
	local wantFire = false
	local tPos = nil

	if IsValid( state.target ) then
		local tEnt = state.target
		tPos = tEnt:IsPlayer() and ( tEnt:InVehicle() and tEnt:GetVehicle():GetPos() + Vector( 0, 0, 30 ) or tEnt:WorldSpaceCenter() ) or tEnt:WorldSpaceCenter()
		dirAng = ( tPos - eye ):Angle()
	else
		if state.path and state.pathAt <= #state.path then
			local wp = state.path[ state.pathAt ]
			dirAng = ( wp - eye ):Angle()
		else
			dirAng = state.aimAng
		end
	end

	state.aimAng = LerpAngle( dtAim, state.aimAng, dirAng )
	cmd:SetViewAngles( state.aimAng )

	-- fire gate
	if IsValid( state.target ) and tPos then
		local dYaw = math.abs( math.AngleDifference( state.aimAng.yaw, dirAng.yaw ) )
		local dPitch = math.abs( math.AngleDifference( state.aimAng.pitch, dirAng.pitch ) )
		local wep = ply:GetActiveWeapon()
		local maxRange = 2400
		if IsValid( wep ) and wep.Primary and wep.ContentionGun then
			-- snipers hold distance, shotguns close in
			if wep:GetClass() == "contention_sniper" then maxRange = 2600 end
		end
		if dYaw < 12 and dPitch < 10 and eye:Distance( tPos ) < maxRange then
			wantFire = true
		end
	end
	state.fire = wantFire

	-- movement toward path
	local moveTarget = nil
	if state.path and state.pathAt <= #state.path then
		moveTarget = state.path[ state.pathAt ]
		if ply:GetPos():Distance( moveTarget ) < 76 then
			state.pathAt = math.min( state.pathAt + 1, #state.path )
			moveTarget = state.path[ state.pathAt ]
		end
	end
	if moveTarget then
		-- face movement direction only when not tracking an enemy
		if not IsValid( state.target ) then
			local mvAng = ( moveTarget - ply:EyePos() ):Angle()
			state.aimAng = LerpAngle( 0.5, state.aimAng, mvAng )
		end
		cmd:SetForwardMove( ply:GetRunSpeed() and ply:GetRunSpeed() or 450 )
		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )

		-- Steer against walls instead of grinding into them: direct steering
		-- has no path knowledge, so on maps without a navmesh this sliding
		-- keeps bots moving around corners toward the objective.
		local fwd = ( moveTarget - ply:GetPos() ):GetNormalized()
		local slideTr = util.TraceLine( {
			start = ply:GetPos() + Vector( 0, 0, 44 ),
			endpos = ply:GetPos() + Vector( 0, 0, 44 ) + fwd * 92,
			filter = ply,
			mask = MASK_SOLID_BRUSHONLY,
		} )
		if slideTr.Hit then
			local tangent = slideTr.HitNormal:Cross( Vector( 0, 0, 1 ) )
			if tangent:LengthSqr() > 0.01 then
				tangent:Normalize()
				if tangent:Dot( fwd ) < 0 then tangent = -tangent end
				-- strafe is relative to the command view angles, not the world
				local right = Angle( 0, math.NormalizeAngle( state.aimAng.yaw ), 0 ):Right()
				cmd:SetSideMove( cmd:GetSideMove() + tangent:Dot( right ) * ( ply:GetRunSpeed() or 400 ) )
			end
		end
	end

	-- weapon handling: reload / kit fire / main fire
	local wep = ply:GetActiveWeapon()
	if IsValid( wep ) then
		if state.fireKit then
			cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_ATTACK ) )
		else
			local clip = wep:Clip1()
			if clip >= 0 and clip <= 0 then
				if ply:GetAmmoCount( wep:GetPrimaryAmmoType() or 0 ) > 0 then
					cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_RELOAD ) )
				end
			end
			if state.fire and clip > 0 then
				cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_ATTACK ) )
			end
		end
	end

	-- Stuck handling: charge off on a randomized break bearing instead of
	-- hopping in place, then replan the route, then give up on the objective
	-- for a while if it keeps failing (typical on maps without a navmesh).
	local vel = ply:GetVelocity()
	local hSpeed = Vector( vel.x, vel.y, 0 ):Length()
	if moveTarget and hSpeed < 26 and ply:OnGround() then
		if not state.stuckSince then state.stuckSince = CurTime() end
		local stuckFor = CurTime() - state.stuckSince

		-- lock a break-off yaw once per stuck period; blindly alternating
		-- side-shoves made older bots grind into corners and each other
		if not state.stuckYaw then
			state.stuckYaw = state.aimAng.yaw + math.Rand( -150, 150 )
			state.stuckUntil = CurTime() + 1.1
		end

		local breakAng = Angle( 0, state.stuckYaw, 0 )
		state.aimAng = LerpAngle( 0.4, state.aimAng, breakAng )
		cmd:SetViewAngles( state.aimAng )
		cmd:SetForwardMove( ply:GetRunSpeed() or 400 )
		cmd:SetSideMove( 0 )
		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )
		if stuckFor > 0.8 then
			cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_JUMP ) )
		end

		if CurTime() >= state.stuckUntil then
			-- break granted; normal steering resumes and re-detects if needed
			state.stuckSince = CurTime()
			state.stuckYaw = nil
		end

		if stuckFor > 6 then
			state.stuckSince = CurTime()
			state.stuckCount = state.stuckCount + 1

			-- drop the route so UpdatePath replans from the next behavior tick
			state.path = nil
			state.pathIdent = nil

			if state.stuckCount >= 3 then
				-- this objective is not reachable from here; ignore it for a
				-- while so the bot can find somewhere less obstructed to play
				state.stuckCount = 0
				state.avoidGoal = state.goalEnt
				state.avoidUntil = CurTime() + 25
				state.goalEnt = nil
			end
		end
	else
		state.stuckSince = nil
		state.stuckCount = 0
		state.stuckYaw = nil
	end
end

function GM:StartCommand( ply, cmd )
	if ply:IsBot() then
		CON.Bots.Drive( ply, cmd )
	end
end

-- Heavy behavioral tick -----------------------------------------------------
hook.Add( "Think", "contention_botthink", function()
	local now = CurTime()
	for bot, state in pairs( CON.Bots.bots ) do
		if not IsValid( bot ) then
			CON.Bots.bots[ bot ] = nil
		else
			if now >= state.nextThink then
				state.nextThink = now + 0.25
				CON.Bots.UpdateBehavior( bot, state )
			end
		end
	end
end )

-- Console command -----------------------------------------------------------
concommand.Add( "con_bots", function( ply, _, args )
	if IsValid( ply ) and not ply:IsAdmin() and not game.SinglePlayer() then return end
	local a = tonumber( args[ 1 ] or "" )
	local b = tonumber( args[ 2 ] or "" )
	if not a then
		print( "Usage: con_bots <perTeam> [combine resistance] - current: " ..
			CON.Bots.desired[ CON.TEAM_COMBINE ] .. " combine / " ..
			CON.Bots.desired[ CON.TEAM_RESISTANCE ] .. " resistance" )
		return
	end
	if b then
		CON.Bots.desired[ CON.TEAM_COMBINE ] = math.max( a, 0 )
		CON.Bots.desired[ CON.TEAM_RESISTANCE ] = math.max( b, 0 )
	else
		CON.Bots.desired[ CON.TEAM_COMBINE ] = math.max( a, 0 )
		CON.Bots.desired[ CON.TEAM_RESISTANCE ] = math.max( a, 0 )
	end
	CON.Bots.Sync()
end )
