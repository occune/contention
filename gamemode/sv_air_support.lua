-- Air support ---------------------------------------------------------------
CON.AirSupport = { active = {}, generation = 0, pending = {}, lastEnded = {}, reservedUntil = {} }

if util and util.AddNetworkString then
	util.AddNetworkString( "con_overwatch_vo" )
end

local FLY_IN_DIST = 3600
local FLY_IN_MIN = 600
local FLY_IN_CLEARANCE = 220
local FLY_IN_SPEED = 900
local FLY_IN_MAX_TIME = 15
local STATION_HEIGHT = 900
local ARRIVAL_DIST = 120
-- A smoke call marks where the caller wants support, but the fight can be
-- across the map. Once the gunship has an enemy, close the horizontal gap so
-- its cannon is not firing through buildings at extreme range.
local FOLLOW_DIST = 600
local FOLLOW_INTERVAL = 1.0
local FOLLOW_GOAL_EPS = 256
-- Do not try to follow an enemy into a room the gunship cannot fit through.
local FOLLOW_MIN_CEILING = 500
-- Leash (build 243 report: "gunship tends to fly away too far when engaging
-- in a fight"). Follow stations stay within FOLLOW_LEASH of the call point.
-- A gunship that the native chase AI drags past LEASH_RETURN is flown back
-- to its station by the same corridor stepping as the fly-in.
local FOLLOW_LEASH = 1500
local LEASH_RETURN = 2100
-- Departure (build 243: "make it fly away and despawn" instead of exploding
-- at the end of its time on station): the gunship stops fighting, climbs
-- and leaves along the longest clear corridor, then is removed quietly.
local LEAVE_DIST = 4000
local LEAVE_CLIMB = 500
local LEAVE_MAX_TIME = 12
-- Bots may only call one gunship per team at a time, and wait this long
-- after their team's last gunship was destroyed or left.
local BOT_CALL_COOLDOWN = 60
local BOT_CALL_RESERVE = 20 -- a thrown smoke reserves the team call slot
local HULL_MINS = Vector( -140, -140, -80 )
local HULL_MAXS = Vector( 140, 140, 80 )

local CALLER_VO = "npc/combine_soldier/vo/overwatchrequestskyshield.wav"
local OVERWATCH_VO = "npc/overwatch/cityvoice/fprison_airwatchdispatched.wav"

local function assetExists( path )
	if file and file.Exists then
		return file.Exists( "sound/" .. path, "GAME" )
	end
	return true
end

local function broadcastOverwatchSound( path )
	if not ( net and net.Start and net.WriteString and net.Broadcast ) then return end
	net.Start( "con_overwatch_vo" )
	net.WriteString( path )
	net.Broadcast()
end

-- The caller's own air-support request line. The smoke weapon plays this on
-- the throw so the call is acknowledged immediately; the delayed gunship
-- deployment skips it to avoid a second request ten seconds later.
local function playCallerVoice( caller )
	if IsValid( caller ) and caller.EmitSound and assetExists( CALLER_VO ) then
		caller:EmitSound( CALLER_VO, 85, 100, 1, CHAN_VOICE )
		return true
	end
	return false
end

CON.AirSupport.PlayCallVoice = playCallerVoice

local function flatDistance( a, b )
	local dx = a.x - b.x
	local dy = a.y - b.y
	local dz = a.z - b.z
	return math.sqrt( dx * dx + dy * dy + dz * dz )
end

local function horizontalDistance( a, b )
	local dx = a.x - b.x
	local dy = a.y - b.y
	return math.sqrt( dx * dx + dy * dy )
end

local function traceCorridor( startPos, endPos )
	if util and util.TraceHull and MASK_SOLID_BRUSHONLY then
		return util.TraceHull( {
			start = startPos,
			endpos = endPos,
			mins = HULL_MINS,
			maxs = HULL_MAXS,
			mask = MASK_SOLID_BRUSHONLY,
		} )
	end
	if util and util.TraceLine and MASK_SOLID_BRUSHONLY then
		return util.TraceLine( {
			start = startPos,
			endpos = endPos,
			mask = MASK_SOLID_BRUSHONLY,
		} )
	end
	return nil
end

local function applyRelations( ent, teamId )
	if not IsValid( ent ) or not ( ent.IsNPC and ent:IsNPC() ) then return end
	if CON.RelateNPCToPlayers then CON.RelateNPCToPlayers( ent, teamId ) end
	if CON.RelateNPCToVehicles then CON.RelateNPCToVehicles( ent, teamId, D_NU ) end
end

local function stationAbove( targetPos )
	local stationPos = targetPos + Vector( 0, 0, STATION_HEIGHT )
	-- Keep the station point below any roof or skybox ceiling.
	local up = traceCorridor( targetPos + Vector( 0, 0, 96 ), stationPos + Vector( 0, 0, 160 ) )
	if up and up.Hit and up.HitPos then
		stationPos = Vector(
			targetPos.x,
			targetPos.y,
			math.max( targetPos.z + 220, up.HitPos.z - 160 )
		)
	end
	return stationPos
end

local function findFlyInRoute( caller, targetPos, maxDist )
	maxDist = math.max( 1, math.min( FLY_IN_DIST, maxDist or FLY_IN_DIST ) )
	local stationPos = stationAbove( targetPos )
	if not ( util and ( util.TraceHull or util.TraceLine ) and MASK_SOLID_BRUSHONLY ) then
		return stationPos, stationPos
	end

	local baseYaw = math.rad( math.random( 0, 359 ) )
	if IsValid( caller ) and caller.GetPos then
		local cPos = caller:GetPos()
		local dx = cPos.x - targetPos.x
		local dy = cPos.y - targetPos.y
		if dx * dx + dy * dy > 1 then
			baseYaw = math.atan2( dy, dx )
		end
	end

	-- Probe hull-sized aerial corridors around the station point and choose the
	-- longest unobstructed approach path inside the playable skybox.
	local offsets = { 0, 0.785398, -0.785398, 1.570796, -1.570796, 2.356194, -2.356194, math.pi }
	local bestYaw, bestDist = baseYaw, 0
	for _, delta in ipairs( offsets ) do
		local yaw = baseYaw + delta
		local dir = Vector( math.cos( yaw ) * maxDist, math.sin( yaw ) * maxDist, 0 )
		local tr = traceCorridor( stationPos, stationPos + dir )
		local clearDist = maxDist
		if tr and ( tr.StartSolid or tr.AllSolid ) then
			clearDist = 0
		elseif tr and tr.Hit then
			clearDist = ( tr.Fraction or 0 ) * maxDist - FLY_IN_CLEARANCE
		end
		if clearDist > bestDist then
			bestDist = clearDist
			bestYaw = yaw
		end
		if bestDist >= maxDist then break end
	end

	if bestDist < FLY_IN_MIN then
		return stationPos, stationPos
	end

	local spawnPos = Vector(
		stationPos.x + math.cos( bestYaw ) * bestDist,
		stationPos.y + math.sin( bestYaw ) * bestDist,
		stationPos.z
	)
	return spawnPos, stationPos
end

local function clampToLeash( home, goal )
	if not home then return goal end
	local dx, dy = goal.x - home.x, goal.y - home.y
	local d = math.sqrt( dx * dx + dy * dy )
	if d <= FOLLOW_LEASH or d < 0.001 then return goal end
	local k = FOLLOW_LEASH / d
	return Vector( home.x + dx * k, home.y + dy * k, goal.z )
end

local function stepFlyIn( ent, curPos, targetPos, speed, dt )
	local dist = flatDistance( curPos, targetPos )
	if dist <= 0.001 or dt <= 0 then return dist, false end
	local step = math.min( dist, speed * dt )
	local inv = 1 / dist
	local dx = ( targetPos.x - curPos.x ) * inv
	local dy = ( targetPos.y - curPos.y ) * inv
	local dz = ( targetPos.z - curPos.z ) * inv
	local nextPos = curPos + Vector( dx * step, dy * step, dz * step )

	local blocked = traceCorridor( curPos, nextPos )
	if blocked and ( blocked.StartSolid or blocked.AllSolid or blocked.Hit ) then
		return dist, true
	end

	ent:SetPos( nextPos )
	return flatDistance( nextPos, targetPos ), false
end

-- The smoke marks where support was requested, not necessarily where the
-- fight is. When the enemy is far from the station, re-anchor the gunship
-- above the enemy so its rounds have a clear line instead of crossing the
-- map through geometry. Only called-in gunships are in this list; map-placed
-- gunships keep their native patrol.
local function followEnemy( entry, ent, now )
	if not entry.arrived or now < ( entry.nextFollowCheck or 0 ) then return end
	entry.nextFollowCheck = now + FOLLOW_INTERVAL

	local enemy = ent.GetEnemy and ent:GetEnemy() or nil
	if not IsValid( enemy ) then return end
	if enemy.IsPlayer and enemy:IsPlayer() and enemy:Team() == entry.team then return end
	local enemyPos = enemy.GetPos and enemy:GetPos() or nil
	if not enemyPos or not ent.GetPos then return end
	if horizontalDistance( ent:GetPos(), enemyPos ) <= FOLLOW_DIST then return end

	local goal = stationAbove( enemyPos )
	-- A target under a low roof is not worth chasing; the gunship cannot get
	-- a firing angle through the ceiling either.
	if goal.z - enemyPos.z < FOLLOW_MIN_CEILING then return end
	goal = clampToLeash( entry.home, goal )
	if entry.followGoal and flatDistance( entry.followGoal, goal ) <= FOLLOW_GOAL_EPS then return end

	entry.followGoal = goal
	entry.stationPos = goal
	if ent.SetSaveValue then
		pcall( ent.SetSaveValue, ent, "m_vecDesiredPosition", goal )
	end
	if ent.Fire then ent:Fire( "StartPatrol", "", 0 ) end
end

-- Fresh round: every gunship dies with the round (live report:
-- con_restart left the last air strike orbiting into the next one).
function CON.AirSupport.Cleanup()
	CON.AirSupport.generation = ( CON.AirSupport.generation or 0 ) + 1
	for _, entry in ipairs( CON.AirSupport.active ) do
		if IsValid( entry.ent ) then entry.ent:Remove() end
	end
	CON.AirSupport.active = {}
	CON.AirSupport.pending = {}
	CON.AirSupport.lastEnded = {}
	CON.AirSupport.reservedUntil = {}
end

-- Team call gate for bots: one gunship per team (on station, inbound, or
-- waiting on a thrown smoke) and a cooldown after the last one ended.
function CON.AirSupport.TeamBusy( teamId )
	for _, entry in ipairs( CON.AirSupport.active ) do
		if entry.team == teamId and IsValid( entry.ent ) and not entry.leaving then return true end
	end
	if ( CON.AirSupport.pending[ teamId ] or 0 ) > 0 then return true end
	return CurTime() < ( CON.AirSupport.reservedUntil[ teamId ] or 0 )
end

function CON.AirSupport.BotCanCall( teamId )
	if CON.AirSupport.TeamBusy( teamId ) then return false end
	local ended = CON.AirSupport.lastEnded[ teamId ]
	return not ended or CurTime() >= ended + BOT_CALL_COOLDOWN
end

function CON.AirSupport.ReserveCall( teamId )
	CON.AirSupport.reservedUntil[ teamId ] = CurTime() + BOT_CALL_RESERVE
end

local function markEnded( entry )
	if entry.ended then return end
	entry.ended = true
	if entry.team then CON.AirSupport.lastEnded[ entry.team ] = CurTime() end
end

-- Stop fighting and pick an exit: the longest clear corridor away from the
-- station, climbing as it goes.
local function startLeaving( entry, ent, now )
	entry.leaving = true
	entry.leaveStarted = now
	markEnded( entry )
	if ent.AddEntityRelationship and player and player.GetAll then
		for _, ply in ipairs( player.GetAll() ) do
			ent:AddEntityRelationship( ply, D_NU, 99 )
		end
	end
	if ent.SetEnemy then pcall( ent.SetEnemy, ent, NULL ) end
	if ent.ClearEnemyMemory then ent:ClearEnemyMemory() end
	local from = ent:GetPos()
	local exitPos = findFlyInRoute( nil, entry.home or from, LEAVE_DIST )
	if not exitPos or flatDistance( exitPos, from ) < FLY_IN_MIN then
		exitPos = from + Vector( 0, 0, LEAVE_CLIMB * 2 )
	else
		exitPos = Vector( exitPos.x, exitPos.y, exitPos.z + LEAVE_CLIMB )
	end
	entry.exitPos = exitPos
	if ent.SetMoveType and MOVETYPE_NONE then ent:SetMoveType( MOVETYPE_NONE ) end
	if ent.SetAngles then
		local yaw = math.deg( math.atan2( exitPos.y - from.y, exitPos.x - from.x ) )
		ent:SetAngles( Angle( 8, yaw, 0 ) )
	end
end

local function deployGunship( caller, teamId, spawnPos, stationPos, flyingIn, cfg )
	local gunship = ents.Create( "npc_combinegunship" )
	if not IsValid( gunship ) then return nil end

	-- Initialize engine home/desired position at stationPos before moving to
	-- the fly-in origin, so native patrol AI anchors at stationPos on arrival.
	gunship:SetPos( stationPos )
	local yaw = flyingIn
		and math.deg( math.atan2( stationPos.y - spawnPos.y, stationPos.x - spawnPos.x ) )
		or math.random( 0, 359 )
	gunship:SetAngles( Angle( flyingIn and 10 or 5, yaw, 0 ) )
	gunship:Spawn()
	gunship:Activate()

	if flyingIn then
		gunship:SetPos( spawnPos )
	end

	local origMoveType = gunship.GetMoveType and gunship:GetMoveType() or MOVETYPE_FLY
	if flyingIn and gunship.SetMoveType and MOVETYPE_NONE then
		-- Hold physics motion during the Lua fly-in so engine hover velocity does
		-- not fight per-tick corridor movement.
		gunship:SetMoveType( MOVETYPE_NONE )
	end

	-- Apply team relations before the first AI think so the gunship never
	-- engages the caller or allied units while waiting for the refresh timer.
	applyRelations( gunship, teamId )
	if gunship.ClearEnemyMemory then gunship:ClearEnemyMemory() end
	if not flyingIn and gunship.Fire then gunship:Fire( "StartPatrol", "", 0 ) end

	if IsValid( caller ) then
		gunship:SetNWEntity( "con_caller", caller )
	end
	-- The owner is needed for damage attribution and the friendly-fire guard
	-- even when the caller disconnects before the delayed smoke arrival.
	gunship:SetNWInt( "con_owner", teamId )

	local now = CurTime()
	table.insert( CON.AirSupport.active, {
		ent = gunship,
		expires = now + cfg + ( flyingIn and FLY_IN_MAX_TIME or 0 ),
		duration = cfg,
		arrived = not flyingIn,
		flyInStarted = now,
		lastFlyThink = now,
		origMoveType = origMoveType,
		stationPos = stationPos,
		home = stationPos,
		team = teamId,
	} )

	return gunship
end

function CON.AirSupport.SpawnGunship( caller, targetPos, arrivalDelay, skipCallerVoice )
	local cfg = CON.GetConfig( "GunshipDuration", 90 )
	local teamId = IsValid( caller ) and caller:Team() or CON.TEAM_COMBINE

	-- Smoke calls want the gunship overhead in a fixed time. Pick a corridor
	-- that fits the delay, then defer the actual spawn by any remainder so the
	-- aircraft never sits visible waiting for its cue.
	local routeDist = FLY_IN_DIST
	if arrivalDelay and arrivalDelay > 0 then
		routeDist = math.min( FLY_IN_DIST, arrivalDelay * FLY_IN_SPEED + ARRIVAL_DIST )
	end
	local spawnPos, stationPos = findFlyInRoute( caller, targetPos, routeDist )
	local travelDist = flatDistance( spawnPos, stationPos )
	local flyingIn = travelDist >= FLY_IN_MIN
	local flightTime = flyingIn and math.max( 0, ( travelDist - ARRIVAL_DIST ) / FLY_IN_SPEED ) or 0
	local holdTime = 0
	if arrivalDelay and arrivalDelay > 0 then
		holdTime = math.max( 0, arrivalDelay - flightTime )
	end
	local generation = CON.AirSupport.generation or 0

	if not skipCallerVoice then
		playCallerVoice( caller )
	end

	if timer and timer.Simple and assetExists( OVERWATCH_VO ) then
		timer.Simple( 2.0, function()
			if generation == ( CON.AirSupport.generation or 0 ) then
				broadcastOverwatchSound( OVERWATCH_VO )
			end
		end )
	end

	if IsValid( caller ) then
		local status
		if arrivalDelay then
			local eta = math.max( 0, math.ceil( arrivalDelay ) )
			status = "arriving on the smoke in " .. eta .. " seconds, then on station for "
		elseif flyingIn then
			status = "inbound to target for "
		else
			status = "on station for "
		end
		CON.Chat( caller, "Air support inbound! Friendly gunship " .. status .. cfg .. " seconds." )
	end
	CON.ChatAll( "The Combine have called in air support!" )

	if holdTime > 0 and timer and timer.Simple then
		CON.AirSupport.pending[ teamId ] = ( CON.AirSupport.pending[ teamId ] or 0 ) + 1
		timer.Simple( holdTime, function()
			if generation ~= ( CON.AirSupport.generation or 0 ) then return end
			CON.AirSupport.pending[ teamId ] = math.max( 0, ( CON.AirSupport.pending[ teamId ] or 1 ) - 1 )
			deployGunship( caller, teamId, spawnPos, stationPos, flyingIn, cfg )
		end )
		return nil
	end

	return deployGunship( caller, teamId, spawnPos, stationPos, flyingIn, cfg )
end

hook.Add( "Think", "contention_airsupport", function()
	local now = CurTime()
	for i = #CON.AirSupport.active, 1, -1 do
		local entry = CON.AirSupport.active[ i ]
		local ent = entry.ent
		if not IsValid( ent ) then
			markEnded( entry )
			table.remove( CON.AirSupport.active, i )
		else
			local dt = math.max( 0, math.min( 0.1, now - ( entry.lastFlyThink or now ) ) )
			entry.lastFlyThink = now

			if entry.leaving then
				-- an interrupted startLeaving must not strand a nil exit
				if not entry.exitPos then
					entry.exitPos = ent:GetPos() + Vector( 0, 0, LEAVE_CLIMB * 2 )
				end
				local dist, blocked = stepFlyIn( ent, ent:GetPos(), entry.exitPos, FLY_IN_SPEED, dt )
				if blocked then
					-- climb straight up out of whatever is in the way
					entry.exitPos = ent:GetPos() + Vector( 0, 0, LEAVE_CLIMB * 2 )
					dist, blocked = stepFlyIn( ent, ent:GetPos(), entry.exitPos, FLY_IN_SPEED, dt )
				end
				if dist <= ARRIVAL_DIST or blocked or now - entry.leaveStarted >= LEAVE_MAX_TIME then
					ent:Remove()
					table.remove( CON.AirSupport.active, i )
				end
			elseif entry.returning then
				local dist, blocked = stepFlyIn( ent, ent:GetPos(), entry.stationPos, FLY_IN_SPEED, dt )
				if dist <= ARRIVAL_DIST or blocked or now - entry.returnStarted >= FLY_IN_MAX_TIME then
					entry.returning = nil
					entry.followGoal = nil
					if ent.SetMoveType then ent:SetMoveType( entry.origMoveType or MOVETYPE_FLY ) end
					if ent.SetSaveValue then
						pcall( ent.SetSaveValue, ent, "m_vecDesiredPosition", entry.stationPos )
					end
					if ent.Fire then ent:Fire( "StartPatrol", "", 0 ) end
				end
				if now >= entry.expires then startLeaving( entry, ent, now ) end
			else
				if not entry.arrived and entry.stationPos and ent.GetPos then
					local dist, blocked = stepFlyIn( ent, ent:GetPos(), entry.stationPos, FLY_IN_SPEED, dt )
					local timedOut = entry.flyInStarted and ( now - entry.flyInStarted >= FLY_IN_MAX_TIME )
					if dist <= ARRIVAL_DIST or blocked or timedOut then
						entry.arrived = true
						entry.expires = now + ( entry.duration or 90 )
						if ent.SetSaveValue then
							pcall( ent.SetSaveValue, ent, "m_vecDesiredPosition", entry.stationPos )
						end
						if ent.SetLocalVelocity then ent:SetLocalVelocity( Vector( 0, 0, 0 ) ) end
						if ent.SetMoveType and ( entry.origMoveType or MOVETYPE_FLY ) then
							ent:SetMoveType( entry.origMoveType or MOVETYPE_FLY )
						end
						if ent.Fire then ent:Fire( "StartPatrol", "", 0 ) end
					end
				end

				followEnemy( entry, ent, now )

				-- Leash: the native chase AI can still drag the gunship away
				-- from its call point; fly it back to its station.
				if entry.arrived and entry.home and ent.GetPos
					and horizontalDistance( ent:GetPos(), entry.home ) > LEASH_RETURN then
					entry.stationPos = clampToLeash( entry.home, entry.stationPos or entry.home )
					entry.returning = true
					entry.returnStarted = now
					if ent.SetMoveType and MOVETYPE_NONE then ent:SetMoveType( MOVETYPE_NONE ) end
				end

				if now >= entry.expires then
					startLeaving( entry, ent, now )
				end

			end
		end
	end
end )

timer.Create( "contention_airsupport_relations", 4, 0, function()
	for _, entry in ipairs( CON.AirSupport.active ) do
		if not entry.leaving then applyRelations( entry.ent, entry.team ) end
	end
end )

hook.Add( "PlayerSpawn", "contention_airsupport_relations", function( ply )
	if not IsValid( ply ) or not CON.IsCombatTeam or not CON.IsCombatTeam( ply:Team() ) then return end
	for _, entry in ipairs( CON.AirSupport.active ) do
		if IsValid( entry.ent ) and entry.ent.AddEntityRelationship then
			entry.ent:AddEntityRelationship( ply, entry.leaving and D_NU or ( ply:Team() == entry.team and D_LI or D_HT ), 99 )
		end
	end
end )

-- The shipped Combine gunship cannon is tuned for the campaign, where the
-- skill values deal only 3 damage per round to players (and the burst caps at
-- five registered hits). A called-in support gunship that hits a target must
-- threaten it, so our gunships guarantee a usable damage floor. The floor is
-- scoped to gunships carrying a combat-team owner, so a map-placed gunship is
-- untouched, and friendly players keep the engine's low damage. The engine's
-- post-cap 1-damage rounds stay at 1, so a burst still cannot delete a
-- full-health player outright.
local GUNSHIP_PLAYER_DAMAGE = 12
local GUNSHIP_NPC_DAMAGE = 40
-- The engine normally fills player damage from sk_npc_dmg_gunship_to_plr.
-- Keep a small nonzero baseline so a server that did not load skill.cfg still
-- produces a damage event the floor can lift.
local GUNSHIP_PLAYER_BASE = 3

local function gunshipOwner( ent )
	if not IsValid( ent ) or not ent.GetClass
		or ent:GetClass() ~= "npc_combinegunship" then return nil end
	local owner = ent.GetNWInt and ent:GetNWInt( "con_owner", 0 ) or 0
	if not CON.IsCombatTeam( owner ) then return nil end
	return owner
end

-- The engine fires each cannon round at m_vecAttackPosition, the trailing
-- start of a stitching run that can sit up to 768 units from the enemy. That
-- reads as a strafing pass in the campaign, but a called-in gunship bursting
-- at a moving target chews the ground. Point our gunship rounds at the
-- enemy's current center so the burst lands; the engine's five-hit cap still
-- applies through the 1-damage rounds it marks after five registered hits.
hook.Add( "EntityFireBullets", "contention_airsupport_aim", function( ent, data )
	local owner = gunshipOwner( ent )
	if not owner then return end
	local enemy = ent.GetEnemy and ent:GetEnemy() or nil
	if not IsValid( enemy ) then return end
	-- Never redirect a confused gunship's rounds onto its own team.
	if enemy.IsPlayer and enemy:IsPlayer() and enemy:Team() == owner then return end
	local src, target = data.Src, enemy.WorldSpaceCenter and enemy:WorldSpaceCenter() or enemy:GetPos()
	if not src or not target then return end
	local dir = target - src
	if dir:LengthSqr() < 1 then return end
	data.Dir = dir:GetNormalized()
	-- A server without the gunship skill values reports zero base damage, so
	-- the floor hook never sees a damage event. Supply a small nonzero base;
	-- the floor then applies the real per-victim value. Do not raise Damage to
	-- the NPC floor here: it also overrides the player round. Leave the
	-- engine's post-cap 1-damage player rounds alone.
	local playerDamage = data.PlayerDamage or 0
	if playerDamage ~= 1 then
		data.PlayerDamage = math.max( playerDamage, GUNSHIP_PLAYER_BASE )
	end
	data.Damage = math.max( data.Damage or 0, GUNSHIP_PLAYER_BASE )
end )

hook.Add( "EntityTakeDamage", "contention_airsupport_damage", function( target, dmginfo )
	-- Only the cannon rounds need the floor. The belly blast and the
	-- self-destruct explosions already carry their own engine damage.
	if not dmginfo:IsDamageType( DMG_BULLET ) then return end
	local attacker = dmginfo:GetAttacker()
	local owner = gunshipOwner( attacker )
	if not owner then return end
	if target:IsPlayer() and target:Team() == owner then return end
	local floor = target:IsPlayer() and GUNSHIP_PLAYER_DAMAGE or GUNSHIP_NPC_DAMAGE
	local damage = dmginfo:GetDamage()
	-- The engine drops cannon rounds to 1 damage after five registered hits
	-- in a burst. Keep that cap, so a single burst cannot delete a full-health
	-- player. Lift the campaign's 3-damage rounds, and also a missing skill
	-- value that reports zero.
	if damage == 1 or damage >= floor then return end
	dmginfo:SetDamage( floor )
end )
