-- Offline-play bots: NextBot players controlled via GM:StartCommand (CUserCmd).
-- Requires a listen server with >1 player slot (bots take player slots).

CON.Bots = {}
-- Bot armies do not spawn at game start. `desired` stays 0/0 until bots are
-- queued from the editor bot spawner (editor op 13) or the `con_bots`
-- command.
CON.Bots.desired = { [CON.TEAM_COMBINE] = 0, [CON.TEAM_RESISTANCE] = 0 }
CON.Bots.bots = {}            -- entity -> state
CON.Bots.RouteCache = {}      -- "start-area-id>goal-cell" -> shared route
local routeCacheCount = 0
CON.Bots.pendingTeam = nil
CON.Bots.pendingClass = "assault"

-- Opt-in profiling for live listen-server measurements. Disabled by default:
-- no SysTime calls in the hot paths unless con_bot_profile is enabled.
local botProfile = CreateConVar( "con_bot_profile", "0", FCVAR_ARCHIVE,
	"Log bot AI, command-driving and navmesh pathfinding timings", 0, 1 )
local botProfileInterval = CreateConVar( "con_bot_profile_interval", "10", FCVAR_ARCHIVE,
	"Bot profiler reporting window in seconds", 1, 60 )

local function newBotProfileWindow()
	return {
		started = SysTime(),
		behaviorCalls = 0, behaviorTotalMs = 0, behaviorMaxMs = 0,
		driveCalls = 0, driveTotalMs = 0, driveMaxMs = 0,
		navCalls = 0, navTotalMs = 0, navMaxMs = 0,
		navExpandedTotal = 0, navExpandedMax = 0, navFound = 0, navFailed = 0,
		cacheHits = 0, directFallbacks = 0,
	}
end

local botProfileStats = newBotProfileWindow()
local botProfileWasEnabled = false

local function botProfileClock()
	if not botProfile:GetBool() then
		botProfileWasEnabled = false
		return nil
	end
	if not botProfileWasEnabled then
		botProfileStats = newBotProfileWindow()
		botProfileWasEnabled = true
	end
	return SysTime()
end

local function recordBotProfile( kind, started )
	if not started then return end
	local elapsed = ( SysTime() - started ) * 1000
	local callsKey, totalKey, maxKey = kind .. "Calls", kind .. "TotalMs", kind .. "MaxMs"
	botProfileStats[ callsKey ] = botProfileStats[ callsKey ] + 1
	botProfileStats[ totalKey ] = botProfileStats[ totalKey ] + elapsed
	botProfileStats[ maxKey ] = math.max( botProfileStats[ maxKey ], elapsed )
end

local function recordBotNavProfile( started, expanded, found )
	if not started then return end
	local elapsed = ( SysTime() - started ) * 1000
	botProfileStats.navCalls = botProfileStats.navCalls + 1
	botProfileStats.navTotalMs = botProfileStats.navTotalMs + elapsed
	botProfileStats.navMaxMs = math.max( botProfileStats.navMaxMs, elapsed )
	botProfileStats.navExpandedTotal = botProfileStats.navExpandedTotal + expanded
	botProfileStats.navExpandedMax = math.max( botProfileStats.navExpandedMax, expanded )
	if found then
		botProfileStats.navFound = botProfileStats.navFound + 1
	else
		botProfileStats.navFailed = botProfileStats.navFailed + 1
	end
end

-- Read-only snapshot for regression tests and local diagnostics.
function CON.Bots.GetProfileSnapshot()
	local out = {}
	for key, value in pairs( botProfileStats ) do out[ key ] = value end
	out.enabled = botProfile:GetBool()
	return out
end

local function maybeDumpBotProfile()
	if not botProfile:GetBool() then
		botProfileWasEnabled = false
		return
	end
	if not botProfileWasEnabled then
		botProfileStats = newBotProfileWindow()
		botProfileWasEnabled = true
	end

	local now = SysTime()
	local window = now - botProfileStats.started
	if window < botProfileInterval:GetFloat() then return end

	local bots = 0
	for bot in pairs( CON.Bots.bots ) do
		if IsValid( bot ) then bots = bots + 1 end
	end
	local function average( total, count )
		return count > 0 and total / count or 0
	end

	print( string.format(
		"[Contention][BotPerf] window=%.1fs bots=%d | behavior=%d avg/max=%.3f/%.3fms | StartCommand=%d avg/max=%.3f/%.3fms | A*=%d found/failed=%d/%d avg/max=%.3f/%.3fms expansions avg/max=%.1f/%d | routeCacheHits=%d directFallbacks=%d",
		window, bots,
		botProfileStats.behaviorCalls,
		average( botProfileStats.behaviorTotalMs, botProfileStats.behaviorCalls ), botProfileStats.behaviorMaxMs,
		botProfileStats.driveCalls,
		average( botProfileStats.driveTotalMs, botProfileStats.driveCalls ), botProfileStats.driveMaxMs,
		botProfileStats.navCalls, botProfileStats.navFound, botProfileStats.navFailed,
		average( botProfileStats.navTotalMs, botProfileStats.navCalls ), botProfileStats.navMaxMs,
		average( botProfileStats.navExpandedTotal, botProfileStats.navCalls ), botProfileStats.navExpandedMax,
		botProfileStats.cacheHits, botProfileStats.directFallbacks
	) )

	botProfileStats = newBotProfileWindow()
end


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
	-- Finding C-6: enforce the `BotAllowed` configuration. The editor bot
	-- spawner and the `con_bots` command both queue their creation through
	-- this entry point. The check blocks creation only: existing bots stay in
	-- play, and removals continue to work.
	local allowCreation = CON.GetConfig( "BotAllowed", true ) ~= false
	-- a later Sync supersedes the staggered spawn timers queued by an
	-- earlier one (matters for rapidly repeated spawner presses / delete-all)
	CON.Bots.syncGen = ( CON.Bots.syncGen or 0 ) + 1
	local gen = CON.Bots.syncGen

	-- prune dead handles
	for bot in pairs( CON.Bots.bots ) do
		if not IsValid( bot ) then CON.Bots.bots[ bot ] = nil end
	end
	-- Share remaining free slots across both teams so deferred timers cannot overbook.
	local slack = math.max( game.MaxPlayers() - player.GetCount(), 0 )
	local staggerIndex = 0
	for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		local want = CON.Bots.desired[ teamId ] or 0
		local have = CON.Bots.CountTeamBots( teamId )
		if have < want and not allowCreation then
			print( string.format( "[Contention] Bot creation on %s refused: BotAllowed is false in sh_config.lua.",
				CON.TeamName( teamId ) ) )
		elseif have < want then
			-- Only queue as many creations as there are free player slots.
			-- An oversized target then stalls with a console note instead of
			-- repeated "no free player slots" chat messages for every pending
			-- bot.
			local need = want - have
			local queued = math.min( need, slack )
			slack = slack - queued
			for _ = 1, queued do
				staggerIndex = staggerIndex + 1
				timer.Simple( staggerIndex * 0.4, function()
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
	local bestAttack, bestAttackScore = nil, math.huge
	local bestHold, bestHoldScore = nil, math.huge
	local bestAvoided, bestAvoidedScore = nil, math.huge
	local pos = ply:GetPos()
	local avoid, avoidUntil = nil, 0

	if state then
		avoid, avoidUntil = state.avoidGoal, state.avoidUntil or 0
	end

	local order = CON.Squads and CON.Squads.GetOrder and CON.Squads.GetOrder( ply ) or nil
	if order and IsValid( order.point ) then
		if order.point ~= avoid or CurTime() >= avoidUntil then
			return order.point
		end
	end

	for _, cp in ipairs( CON.GetCapturePoints() ) do
		if IsValid( cp ) then
			local owner = cp:GetNWInt( "con_owner", 0 )
			local progress = cp:GetNWFloat( "con_progress", 0 )
			local score = cp:GetPos():Distance( pos )

			-- Goal priority uses ownership state first and distance second. A
			-- point that is not fully ours outranks holding owned ground. Live
			-- report: five points placed, both teams' bots captured the point
			-- nearest them and stayed there. The old flat +2600 defend penalty
			-- is measured from the bots standing on the captured point. Every
			-- remaining point beyond about 2600 units therefore lost, and the
			-- whole squad stayed on the first capture point. Contest pulls
			-- stay: a running fill bar (either side) needs finishers there, and
			-- the loss of our ground is the most urgent condition.
			local hold = owner == myTeam and progress <= 0
			if owner == myTeam and progress > 0 then
				score = score * 0.5 -- our point is being flipped: backup
			elseif owner ~= myTeam and progress > 0 then
				score = score * 0.7 -- a capture bar is running: finish it
			end

			if cp == avoid and CurTime() < avoidUntil then
				if score < bestAvoidedScore then
					bestAvoided, bestAvoidedScore = cp, score
				end
			elseif hold then
				if score < bestHoldScore then
					bestHold, bestHoldScore = cp, score
				end
			elseif score < bestAttackScore then
				bestAttack, bestAttackScore = cp, score
			end
		end
	end

	return bestAttack or bestHold or bestAvoided
end

-- Target selection ----------------------------------------------------------
local function targetSeat( target )
	if target:IsPlayer() and target:InVehicle() then
		local seat = target:GetVehicle()
		if IsValid( seat ) then return seat end
	end
end

local function targetPosition( target )
	local seat = targetSeat( target )
	if IsValid( seat ) then return seat:GetPos() + Vector( 0, 0, 30 ) end
	-- The APC registry entity is a small invisible stub. The engine body is
	-- the visible, shootable hull, and it may be the entity that the trace
	-- hits.
	if IsValid( target.engine ) then return target.engine:WorldSpaceCenter() end
	return target:WorldSpaceCenter()
end

local function isFeralSwarmNPC( target )
	return CON.Swarm and CON.Swarm.IsFeral and CON.Swarm.IsFeral( target ) == true
end

local function eligibleTarget( ply, target )
	if not IsValid( target ) or target == ply then return false end
	if target:IsPlayer() then
		return target:Alive() and not target:GetNWBool( "con_editing", false )
			and CON.IsCombatTeam( target:Team() ) and target:Team() ~= ply:Team()
	end
	-- Every Contention support NPC (canister headcrab, deployed turret,
	-- called gunship, summoned antlion) publishes con_owner. Feral canister
	-- crabs keep their caller's owner, so they need the explicit check.
	if target.IsNPC and target:IsNPC() then
		local owner = target.GetNWInt and target:GetNWInt( "con_owner", 0 ) or 0
		if CON.IsCombatTeam( owner ) and owner ~= ply:Team() then return true end
		return isFeralSwarmNPC( target )
	end
	if not CON.Vehicles.Live[ target ] then return false end
	local owner = target:GetNWInt( "con_owner", 0 )
	return CON.IsCombatTeam( owner ) and owner ~= ply:Team()
end

local function canSee( ply, target, targetPos )
	local tr = util.TraceLine( {
		start = ply:EyePos(), endpos = targetPos, filter = ply, mask = MASK_SHOT,
	} )
	if not tr.Hit or tr.Entity == target then return true end
	local seat = targetSeat( target )
	if IsValid( seat ) then
		local hull = seat:GetNWEntity( "con_vehicle" )
		if tr.Entity == seat or ( IsValid( hull ) and ( tr.Entity == hull or ( IsValid( hull.engine ) and tr.Entity == hull.engine ) ) ) then return true end
	end
	return IsValid( target.engine ) and tr.Entity == target.engine
end

function CON.Bots.FindTarget( ply )
	local eye = ply:EyePos()
	local best, bestD = nil, 2200
	local function consider( target, limit )
		if not eligibleTarget( ply, target ) then return end
		local pos = targetPosition( target )
		local distance = eye:Distance( pos )
		if distance < limit and distance < bestD and canSee( ply, target, pos ) then
			best, bestD = target, distance
		end
	end
	for _, target in ipairs( player.GetAll() ) do consider( target, 2200 ) end
	for veh in pairs( CON.Vehicles.Live ) do consider( veh, 1400 ) end
	-- Support NPCs are real entities outside the vehicle registry. The wildcard
	-- keeps canister headcrabs, deployed turrets, gunships, and antlions in one
	-- pass; eligibleTarget ignores anything without an enemy con_owner.
	if ents and ents.FindByClass then
		for _, target in ipairs( ents.FindByClass( "npc_*" ) ) do consider( target, 2200 ) end
	end
	return best
end

-- Navmesh pathing ------------------------------------------------------------
-- Reworked for the live-test report "bots still cannot pathfind around the
-- map properly despite the navmeshes being present". Root causes:
--   * `GetAdjacentAreas()` does not link the bottom of a ladder to the top
--     areas. Where ladders or stairs are the only connection, the search
--     fails, and bots steer in a direct line into walls
--   * routes were built once and cached by goal-cell hash forever. A bot
--     that was pushed aside or respawned kept an out-of-date route
--   * a failed search used direct steering and never retried
--   * climb edges (a route leg that goes up) need a hop. The old steering
--     never gave that hop
local LADDER = nil
local LADDER_FAILED = false

local function validNavArea( a )
	if a == nil then return nil end
	local ok, id = pcall( a.GetID, a )
	if not ok then return nil end
	return a, id
end

local function pushLink( dict, from, to )
	if from == nil or to == nil or from == to then return end
	local list = dict[ from ] or {}
	table.insert( list, to )
	dict[ from ] = list
end

-- navmesh ladders connect bottom <-> top areas as EXTRA graph edges that
-- GetAdjacentAreas() alone never exposes; index them once per mesh load
function CON.Bots.BuildLadders()
	-- Finding C-5: a call before the mesh exists used to store an empty
	-- index. LADDER was not nil, so the lazy rebuild in NavPath never ran.
	-- LADDER_FAILED never reset, so bots lost ladder links for the whole
	-- session. Keep the value nil while the mesh is unloaded. Clear the
	-- failure flag on every build attempt.
	LADDER_FAILED = false
	if not navmesh.IsLoaded() then
		LADDER = nil
		return
	end
	LADDER = { up = {}, down = {} }
	local seenLadders = {}
	local function indexLadder( lad )
		if not lad or seenLadders[ lad ] then return end
		seenLadders[ lad ] = true
		local bottom = ( lad.GetBottomArea and lad:GetBottomArea() ) or lad.m_bottomArea
		if not bottom then return end
		local tops = {
			( lad.GetTopForwardArea and lad:GetTopForwardArea() ) or lad.m_topForwardArea,
			( lad.GetTopBehindArea and lad:GetTopBehindArea() ) or lad.m_topBehindArea,
			( lad.GetTopLeftArea and lad:GetTopLeftArea() ) or lad.m_topLeftArea,
			( lad.GetTopRightArea and lad:GetTopRightArea() ) or lad.m_topRightArea,
		}
		for _, top in ipairs( tops ) do
			pushLink( LADDER.up, bottom, top )
			pushLink( LADDER.down, top, bottom )
		end
	end
	local ok, err = pcall( function()
		-- Real GMod API exposes ladders through CNavArea:GetLadders(); retain
		-- GetNavLadderCount as a fallback for legacy mocks.
		if navmesh.GetAllNavAreas then
			for _, area in ipairs( navmesh.GetAllNavAreas() or {} ) do
				if area and area.GetLadders then
					for _, lad in ipairs( area:GetLadders() or {} ) do
						indexLadder( lad )
					end
				end
			end
		end
		if navmesh.GetNavLadderCount and navmesh.GetNavLadder then
			local n = navmesh.GetNavLadderCount()
			for i = 1, n do
				indexLadder( navmesh.GetNavLadder( i ) )
			end
		end
	end )
	if not ok then LADDER_FAILED = true print( "[Contention] nav ladder indexing skipped: " .. tostring( err ) ) end
end

-- Finding C-5: the mesh can finish loading after the first searches already
-- ran. Map load order is not guaranteed. Re-index the ladder edges when the
-- mesh loads.
hook.Add( "OnNavMeshLoad", "contention_bots_nav_ladders", function()
	CON.Bots.BuildLadders()
end )

-- A* over nav areas, heuristic = straight distance to the goal point. The
-- closed-set/parent tables hash on the area values themselves.
function CON.Bots.NavPath( from, to, goalPos, bans )
	local profileStarted = botProfileClock()
	local expanded = 0
	local function finish( route )
		recordBotNavProfile( profileStarted, expanded, route ~= nil )
		return route
	end

	if not from or not to or not goalPos then return finish( nil ) end
	if from == to then return finish( {} ) end
	if LADDER == nil then CON.Bots.BuildLadders() end

	-- Binary min-heap keyed by f-score with O(log N) decrease-key.
	local open = { { area = from, f = 0 } }
	local openIdx = { [ from ] = 1 }
	local gScore = { [ from ] = 0 }
	local closed = {}
	local parent = {}
	local nowSearch = CurTime()

	local function siftUp( i )
		while i > 1 do
			local p = math.floor( i * 0.5 )
			if open[ i ].f >= open[ p ].f then break end
			open[ i ], open[ p ] = open[ p ], open[ i ]
			openIdx[ open[ i ].area ] = i
			openIdx[ open[ p ].area ] = p
			i = p
		end
	end

	local function popMin()
		local top = open[ 1 ]
		local n = #open
		openIdx[ top.area ] = nil
		if n == 1 then
			open[ 1 ] = nil
			return top
		end
		open[ 1 ] = open[ n ]
		open[ n ] = nil
		openIdx[ open[ 1 ].area ] = 1
		local i = 1
		n = n - 1
		while true do
			local l, r = i * 2, i * 2 + 1
			local best = i
			if l <= n and open[ l ].f < open[ best ].f then best = l end
			if r <= n and open[ r ].f < open[ best ].f then best = r end
			if best == i then break end
			open[ i ], open[ best ] = open[ best ], open[ i ]
			openIdx[ open[ i ].area ] = i
			openIdx[ open[ best ].area ] = best
			i = best
		end
		return top
	end

	while #open > 0 do
		local node = popMin()
		local cur = node.area
		expanded = expanded + 1
		if cur == to then
			local out = {}
			local n = to
			while n and n ~= from do
				table.insert( out, n )
				n = parent[ n ]
			end
			local rev = {}
			for i = #out, 1, -1 do table.insert( rev, out[ i ] ) end
			return finish( rev )
		end
		closed[ cur ] = true

		local curG = gScore[ cur ] or 0
		local curPos = cur:GetCenter()
		local curId = cur.GetID and cur:GetID() or nil
		local function relax( nb, viaLadder )
			if nb == nil or closed[ nb ] then return end
			local aId = nb.GetID and nb:GetID() or nil
			if aId == nil then return end
			-- Per-bot banned climb leg: an edge that failed to mount
			-- repeatedly is skipped for a while. The route then reroutes
			-- elsewhere instead of looping back into the same ledge.
			if bans and curId then
				local exp = bans[ curId .. ">" .. aId ]
				if exp and exp > nowSearch then return end
			end
			local aPos = nb:GetCenter()
			local dx, dy = aPos.x - curPos.x, aPos.y - curPos.y
			if not viaLadder
				and ( aPos.z - curPos.z ) > 40
				and ( dx * dx + dy * dy ) < 14400 then
				return
			end
			local g = curG + curPos:Distance( aPos )
			local oldG = gScore[ nb ]
			if oldG == nil or g < oldG then
				gScore[ nb ] = g
				parent[ nb ] = cur
				local f = g + aPos:Distance( goalPos )
				local idx = openIdx[ nb ]
				if idx then
					open[ idx ].f = f
					siftUp( idx )
				else
					local newIdx = #open + 1
					open[ newIdx ] = { area = nb, f = f }
					openIdx[ nb ] = newIdx
					siftUp( newIdx )
				end
			end
		end

		for _, nb in ipairs( cur:GetAdjacentAreas() ) do
			relax( nb )
		end
		-- Finding C-5: LADDER stays nil until the mesh loads. A failed build
		-- leaves an empty index. Both cases skip the ladder edges, so the
		-- next attempt can rebuild them.
		if LADDER and not LADDER_FAILED then
			local upList = LADDER.up[ cur ]
			if upList then
				for _, nb in ipairs( upList ) do relax( nb, true ) end
			end
			local downList = LADDER.down[ cur ]
			if downList then
				for _, nb in ipairs( downList ) do relax( nb, true ) end
			end
		end
	end

	return finish( nil )
end

function CON.Bots.UpdatePath( ply, state, targetOverride )
	local cp = targetOverride or state.goalEnt
	if not IsValid( cp ) then
		state.path = nil
		state.pathIdent = nil
		state.pathGoal = nil
		return
	end

	local goal = cp:GetPos()
	-- Captured objectives are held from a dispersal ring instead of being
	-- swarmed into the exact center. Live report: bots captured a point and
	-- then stood in its center jumping. Every bot's final waypoint was the
	-- center itself, so the whole squad crowded into one point. Each bot
	-- keeps one stable slot on a ring inside the zone. An enemy that works
	-- the point cancels the hold, and everyone moves to the center again.
	if not targetOverride and cp:GetNWInt( "con_owner", 0 ) == ply:Team() and cp:GetNWFloat( "con_progress", 0 ) <= 0 then
		if state.ringGoal ~= cp or not state.ringPos or not state.ringBase
			or cp:GetPos():Distance( state.ringBase ) > 50 then
			state.ringGoal = cp
			state.ringBase = cp:GetPos()
			state.ringPos = CON.Bots.RingSlot( cp, ply:EntIndex() )
		end
		goal = state.ringPos
	end
	-- Exact position and entity identity distinguish stacked objectives and
	-- individual hold slots, even when they share the same coarse XY cell.
	local goalIdent = string.format( "%.4f:%.4f:%.4f", goal.x, goal.y, goal.z )
	local now = CurTime()
	local goalChanged = state.pathGoal ~= cp or state.pathIdent ~= goalIdent

	-- expire stale per-bot edge bans so the shared route cache stays usable
	if state.edgeBans then
		local anyLive = false
		for k, exp in pairs( state.edgeBans ) do
			if exp < now then state.edgeBans[ k ] = nil else anyLive = true end
		end
		if not anyLive then state.edgeBans = nil end
	end

	-- Where is the bot actually standing on the mesh? `GetNavArea`'s second
	-- argument (how far below the query point to search) is mandatory. A
	-- missing argument sent repeated errors to the movement hook when the
	-- first capture
	-- point appeared after the bots were already alive)
	local startArea, startId = validNavArea( navmesh.GetNavArea( ply:GetPos() + Vector( 0, 0, 2 ), 120 ) )
	if not startArea then
		startArea, startId = validNavArea( navmesh.GetNearestNavArea( ply:GetPos() + Vector( 0, 0, 2 ), true ) )
	end

	-- Rebuild on goal changes or when the bot leaves the current route.
	local offRoute = false
	if state.path == nil or goalChanged or state.pathFallback then
		offRoute = true
	elseif startId then
		offRoute = not ( state.pathAt == 1 and startId == state.pathStartId )
		local ids = state.pathAreaIds or {}
		for i = math.max( state.pathAt, 1 ), #ids do
			if ids[ i ] == startId then
				offRoute = false
				break
			end
		end
	end
	if not offRoute then return end

	-- Goal switches must not inherit a failed route's retry delay or climb hops.
	if goalChanged then state.climbHops = nil end
	if not goalChanged and now < ( state.nextRouteAttempt or 0 ) then return end
	state.nextRouteAttempt = now + 1.5
	state.pathAt = 1

	if startId then
		local bans = state.edgeBans
		-- bot-local banned legs make the route state-specific: never read
		-- or poison the SHARED route cache while a ban is active
		local endArea, endId = validNavArea( navmesh.GetNearestNavArea( goal + Vector( 0, 0, 24 ) ) )
		if not endArea then
			endArea, endId = validNavArea( navmesh.GetNearestNavArea( goal, true ) )
		end
		local cacheKey = startId .. ">" .. tostring( endId ) .. ">" .. goalIdent
		local cached = endId and ( not bans ) and CON.Bots.RouteCache[ cacheKey ] or nil
		if cached then
			if botProfileClock() then botProfileStats.cacheHits = botProfileStats.cacheHits + 1 end
			-- Arrays belong to this bot; neither route progress nor the final
			-- waypoint can mutate the route retained for another bot.
			state.path, state.pathAreaIds, state.pathJumps = {}, {}, {}
			for i, point in ipairs( cached.pts ) do state.path[ i ] = point end
			for i, id in ipairs( cached.ids ) do state.pathAreaIds[ i ] = id end
			for i, jump in ipairs( cached.jumps ) do state.pathJumps[ i ] = jump end
			local first = state.path[ 1 ]
			local start = ply:GetPos()
			state.pathJumps[ 1 ] = ( first.z - start.z > 24 )
				and ( Vector( first.x, first.y, 0 ):Distance( Vector( start.x, start.y, 0 ) ) < 150 )
			state.pathIdent, state.pathGoal, state.pathStartId = goalIdent, cp, startId
			state.pathFallback = false
			state.pathAt = 1
			state.nextRouteAttempt = nil
			return
		end

		if endArea then
			local route = CON.Bots.NavPath( startArea, endArea, goal, state.edgeBans )
			if route and #route > 0 then
				local pts, ids, jumps = {}, {}, {}
				local prev = ply:GetPos()
				local okAll = true
				for _, area in ipairs( route ) do
					local okA, c, cid = pcall( function() return area:GetCenter(), area:GetID() end )
					if not okA then
						okAll = false
						break
					end
					-- leg climbs >24u over a short horizontal span: the bot
					-- must hop to mount it (ledge / stairs step / ladder base)
					local jump = ( c.z - prev.z > 24 )
						and ( Vector( c.x, c.y, 0 ):Distance( Vector( prev.x, prev.y, 0 ) ) < 150 )
					table.insert( pts, c )
					table.insert( ids, cid )
					table.insert( jumps, jump or false )
					prev = c
				end
				if okAll then
					table.insert( pts, goal )
					table.insert( ids, endId )
					table.insert( jumps, false )

					state.path = pts
					state.pathAreaIds = ids
					state.pathJumps = jumps
					state.pathIdent, state.pathGoal, state.pathStartId = goalIdent, cp, startId
					state.pathFallback = false
					state.pathAt = 1

					-- routes are shared: bots with the same start/goal chain
					-- reuse them instead of re-searching the mesh. A bot with
					-- active edge bans keeps its route PRIVATE (its cacheKey
					-- would poison everyone else with a detour route).
					if not bans then
						if routeCacheCount > 512 then
							CON.Bots.RouteCache = {}
							routeCacheCount = 0
						end
						local cachePts, cacheIds, cacheJumps = {}, {}, {}
						for i, point in ipairs( pts ) do cachePts[ i ] = point end
						for i, id in ipairs( ids ) do cacheIds[ i ] = id end
						for i, jump in ipairs( jumps ) do cacheJumps[ i ] = jump end
						CON.Bots.RouteCache[ cacheKey ] = { pts = cachePts, ids = cacheIds, jumps = cacheJumps }
						routeCacheCount = routeCacheCount + 1
					end
					state.nextRouteAttempt = nil
					return
				end
			end
		end
	end

	-- no mesh coverage or unreachable objective: beeline legacy behaviour,
	-- the throttled trigger brings the search back around
	if botProfileClock() then botProfileStats.directFallbacks = botProfileStats.directFallbacks + 1 end
	state.path = { goal }
	state.pathAreaIds = {}
	state.pathJumps = {}
	state.pathIdent, state.pathGoal, state.pathStartId = goalIdent, cp, startId
	state.pathFallback = true
	state.pathAt = 1
end

-- One dispersal slot per bot on a ring inside an owned capture point.
-- Golden-angle spacing keeps neighbors apart. The radius keeps every slot
-- inside the zone. Occupancy still counts while the squad spreads around
-- the capture point instead of stacking on the exact center. The code probes
-- the ground for each slot (down 200 units). Basin and void floors are
-- rejected in favor of the next surface.
function CON.Bots.RingSlot( cp, entIndex )
	local base = cp:GetPos()
	local r = math.max( cp:GetNWFloat( "con_radius", 300 ) * 0.62, 100 )
	local ang = ( entIndex * 2.399963 ) % ( math.pi * 2 )
	local probes = {
		{ ang, r }, { ang + 0.9, r * 0.8 }, { ang - 0.9, r * 0.8 },
		{ ang + 1.9, r * 0.6 }, { ang - 1.9, r * 0.6 }, { 0, 0 },
	}
	for _, p in ipairs( probes ) do
		local a = p[ 1 ] % ( math.pi * 2 )
		local rad = p[ 2 ]
		local x, y = base.x + math.cos( a ) * rad, base.y + math.sin( a ) * rad
		local tr = util.TraceLine( {
			start = Vector( x, y, base.z + 64 ),
			endpos = Vector( x, y, base.z - 200 ),
			mask = MASK_SOLID_BRUSHONLY,
		} )
		if tr.Hit and not tr.StartSolid then
			return Vector( x, y, tr.HitPos.z + 4 )
		end
	end
	return base
end

-- Behavior update (heavy, 0.25s cadence) -------------------------------------
local function weaponHasAmmo( ply, wep )
	if not IsValid( wep ) then return false end
	if wep.Clip1 and wep:Clip1() > 0 then return true end
	if wep.GetPrimaryAmmoType and ply.GetAmmoCount then
		local ammoType = wep:GetPrimaryAmmoType()
		if type( ammoType ) == "number" and ammoType >= 0 and ply:GetAmmoCount( ammoType ) > 0 then
			return true
		end
	end
	return false
end

-- The RPG is the anti-armour answer, not a general NPC weapon. Vehicles and
-- gunships get rockets; headcrabs, turrets, and antlions keep the primary.
local function rpgTarget( target )
	if not IsValid( target ) then return false end
	if CON.Vehicles.Live[ target ] then return true end
	return target.GetClass and target:GetClass() == "npc_combinegunship"
end

local function selectBestCombatWeapon( ply, target )
	if not ( ply.HasWeapon and ply.GetWeapon and ply.SelectWeapon ) then return end
	if rpgTarget( target ) and ply:HasWeapon( "contention_rpg" ) then
		local rpg = ply:GetWeapon( "contention_rpg" )
		if weaponHasAmmo( ply, rpg ) then
			if not ( ply.GetActiveWeapon and ply:GetActiveWeapon() == rpg ) then
				ply:SelectWeapon( "contention_rpg" )
			end
			return
		end
	end

	local classId = ply.conClass or "assault"
	local loadout = CON.OrderLoadout
		and CON.OrderLoadout( classId, ply:Team(), ply.conPrim, ply.conSupportGadget )
		or ( CON.GetLoadout and CON.GetLoadout( classId, ply:Team() ) )
	if loadout then
		for _, w in ipairs( loadout ) do
			if w ~= "contention_rpg" and ply:HasWeapon( w ) then
				local wep = ply:GetWeapon( w )
				-- Contention weapons carry the marker; stock engine weapons
				-- picked up from the map (for example a weapon_crossbow)
				-- do not.
				if wep and ( wep.ContentionGun or w == "weapon_crossbow" ) and weaponHasAmmo( ply, wep ) then
					if not ( ply.GetActiveWeapon and ply:GetActiveWeapon() == wep ) then
						ply:SelectWeapon( w )
					end
					return
				end
			end
		end
	end

	if ply:HasWeapon( "weapon_pistol" ) then
		local pistol = ply:GetWeapon( "weapon_pistol" )
		if weaponHasAmmo( ply, pistol ) then
			if not ( ply.GetActiveWeapon and ply:GetActiveWeapon() == pistol ) then
				ply:SelectWeapon( "weapon_pistol" )
			end
		end
	end
end

-- Doors ----------------------------------------------------------------------
-- Navigation treats a closed door as solid, so a route through one stalls
-- the bot at the threshold. The engine's +use path needs the bot's eye trace
-- to point at the door; combat aim often points elsewhere. Calling the
-- door's own Use(USE_ON) keeps locks, team filters and open/close sounds
-- engine-side while letting the bot open the door it is walking through.
local DOOR_CLASSES = {
	func_door = true,
	func_door_rotating = true,
	prop_door_rotating = true,
}

-- Never toggle blindly: an open door can still be hit by the forward trace,
-- and USE_TOGGLE would close it in the bot's face. State values come from the
-- engine: func_door uses m_toggle_state (1 = at the bottom/closed) and
-- prop_door_rotating uses m_eDoorState (0 = closed, 4 = ajar).
function CON.Bots.IsClosedDoor( door )
	if not IsValid( door ) or not door.GetClass or not DOOR_CLASSES[ door:GetClass() ] then return false end
	if not door.GetInternalVariable then return false end
	local class = door:GetClass()
	if class == "prop_door_rotating" then
		local doorState = door:GetInternalVariable( "m_eDoorState" )
		if doorState ~= nil then return doorState == 0 or doorState == 4 end
	end
	local toggle = door:GetInternalVariable( "m_toggle_state" )
	if toggle ~= nil then return toggle == 1 end
	return false
end

local function blockingDoor( ply, dir )
	if not dir or dir:LengthSqr() < 0.01 then return nil end
	local eye = ply:EyePos()
	local tr = util.TraceLine( {
		start = eye,
		endpos = eye + dir * 110,
		filter = ply,
		mask = MASK_SOLID,
	} )
	if not tr.Hit or not CON.Bots.IsClosedDoor( tr.Entity ) then return nil end
	return tr.Entity
end

local function tryOpenDoor( ply, state, dir )
	local now = CurTime()
	if now < ( state.nextDoorScan or 0 ) then return end
	state.nextDoorScan = now + 0.15

	local door = blockingDoor( ply, dir )
	state.blockingDoor = door
	if not IsValid( door ) then return end
	if state.doorUseDoor == door and now < ( state.doorUseAt or 0 ) then return end

	state.doorUseDoor, state.doorUseAt = door, now + 1
	door:Use( ply, ply, USE_ON, 0 )
end

function CON.Bots.UpdateBehavior( ply, state )
	if not ply:Alive() then
		state.target = nil
		state.fire = false
		state.goalEnt = nil
		state.climbHops = nil
		state.nextDoorScan, state.doorUseAt, state.doorUseDoor, state.blockingDoor = nil, nil, nil, nil
		state.stuckSince, state.stuckYaw, state.stuckAnchor, state.stuckGoal = nil, nil, nil, nil
		state.stuckCount = 0
		if CON.BotVehicles then CON.BotVehicles.Reset( ply, state ) end
		return
	end

	state.goalEnt = CON.Bots.GoalPoint( ply, state )
	-- Vehicle boarding and riding replace the walking route for this tick.
	if CON.BotVehicles and CON.BotVehicles.Update( ply, state ) then return end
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
				for _, t in ipairs( ents.FindByClass( "npc_turret_floor" ) ) do
					if t:GetNWInt( "con_owner", 0 ) == myTeam and t:GetPos():Distance( ply:GetPos() ) < 500 then nearbyT = true end
				end
				if not nearbyT then
					ply:SelectWeapon( "contention_turret_kit" )
					state.fireKit = true
					state.kitSwapAt = CurTime() + 1.2
				end
			elseif ply:HasWeapon( "contention_beacon_kit" ) and math.random( 3 ) == 1 then
				ply:SelectWeapon( "contention_beacon_kit" )
				state.fireKit = true
				state.kitSwapAt = CurTime() + 1.2
			end
		end
	end

	if state.kitSwapAt and CurTime() > state.kitSwapAt then
		state.fireKit = nil
		state.kitSwapAt = nil
		selectBestCombatWeapon( ply, state.target )
	elseif not state.fireKit and not state.kitSwapAt then
		selectBestCombatWeapon( ply, state.target )
	end
end

-- Per-command driving -------------------------------------------------------
function CON.Bots.Drive( ply, cmd )
	local state = CON.Bots.bots[ ply ]
	cmd:ClearButtons()
	cmd:ClearMovement()
	if CON.RoundStartMovementLocked and CON.RoundStartMovementLocked() then
		-- The countdown parks bots deliberately. Their zero speed is not a
		-- path failure, so the stuck handler must not abandon objectives or
		-- the bots open the round avoiding their capture points.
		if state then
			state.stuckSince, state.stuckYaw, state.stuckAnchor = nil, nil, nil
			state.stuckCount = 0
		end
		return
	end
	if not state or not ply:Alive() then return end

	-- Vehicle riding and boarding own the command while they are active.
	if CON.BotVehicles then
		if ply:InVehicle() then
			CON.BotVehicles.Drive( ply, cmd, state )
			return
		elseif state.vehicleApproach then
			if CON.BotVehicles.DriveApproach( ply, cmd, state ) then return end
		end
	end

	-- Arrival stand-down: standing on the final waypoint means the objective
	-- is reached. Stop all movement input. The old flow moved into the last
	-- waypoint forever. On a capture point center, that is exactly the "bots
	-- stand in its center jumping" report. The zero-speed stuck handler hops
	-- at a target that is underfoot.
	local pos = ply:GetPos()
	local arrived = false
	if state.path and state.pathAt >= #state.path and #state.path > 0 then
		arrived = pos:Distance( state.path[ #state.path ] ) < 48
	end

	local dtAim = 0.45

	-- aim target
	local eye = ply:EyePos()
	local dirAng = nil
	local wantFire = false
	local tPos = nil

	-- Remove dead or removed targets immediately. A corpse is a valid entity.
	-- Without this check, a bot keeps firing at a death spot until the
	-- behavior pass (0.25-second cadence) replaces the target.
	if state.target and not eligibleTarget( ply, state.target ) then state.target = nil end

	if IsValid( state.target ) then
		local tEnt = state.target
		tPos = targetPosition( tEnt )
		dirAng = ( tPos - eye ):Angle()
		-- point-blank tracking snaps straight on: the continuous lerp read to
		-- the tester like bots never aiming at someone in front of them
		if eye:Distance( tPos ) < 500 then
			state.aimAng = dirAng
		else
			state.aimAng = LerpAngle( dtAim, state.aimAng, dirAng )
		end
	else
		-- Arrival stand-down parks the bot on the final waypoint. The bot
		-- stops facing the path because the waypoint is underfoot. The last
		-- aim direction stays. Targets still take over through engagement
		-- above.
		if state.path and state.pathAt <= #state.path and not arrived then
			local wp = state.path[ state.pathAt ]
			dirAng = ( wp - eye ):Angle()
		else
			dirAng = state.aimAng
		end
		state.aimAng = LerpAngle( dtAim, state.aimAng, dirAng )
	end
	cmd:SetViewAngles( state.aimAng )
	-- Use both rotation channels. `CUserCmd` view angles alone do not rotate
	-- the model or eyes of a player bot on this engine build. Live-tester
	-- report: bots never turn around when engaging. A server-side
	-- `SetEyeAngles` on fake clients turns the body.
	ply:SetEyeAngles( state.aimAng )

	-- fire condition
	if IsValid( state.target ) and tPos then
		local dYaw = math.abs( math.AngleDifference( state.aimAng.yaw, dirAng.yaw ) )
		local dPitch = math.abs( math.AngleDifference( state.aimAng.pitch, dirAng.pitch ) )
		local wep = ply:GetActiveWeapon()
		local maxRange = 2400
		if IsValid( wep ) then
			-- snipers hold distance, shotguns close in
			local wepClass = wep:GetClass()
			if wepClass == "contention_sniper"
				or wepClass == "weapon_crossbow" then maxRange = 2600 end
		end
		if dYaw < 12 and dPitch < 10 and eye:Distance( tPos ) < maxRange and canSee( ply, state.target, tPos ) then
			wantFire = true
		end
	end
	state.fire = wantFire

	-- movement toward path
	local moveTarget = nil
	local jumpLeg = false
	-- The waypoint-advance body is identical for both arrival triggers
	-- (climb legs advance when nearly overhead, walk legs at 76 units). One
	-- closure keeps the two copies aligned.
	local function advanceWaypoint()
		state.pathAt = math.min( state.pathAt + 1, #state.path )
		moveTarget = state.path[ state.pathAt ]
		jumpLeg = ( state.pathJumps and state.pathJumps[ state.pathAt ] ) or false
	end
	if state.path and state.pathAt <= #state.path then
		moveTarget = state.path[ state.pathAt ]
		jumpLeg = ( state.pathJumps and state.pathJumps[ state.pathAt ] ) or false

		if jumpLeg then
			-- Climb legs are held until the bot is on top. Plain 3D proximity
			-- used to consume the marker from below. The wall between the bot
			-- and the marker reduced the 3D distance. The waypoint advanced,
			-- and the bot lost its jump pressure at the mount point (live
			-- report: bots struggle to climb over ledges). Advance only when
			-- the bot is nearly overhead of the marker.
			local dx, dy = moveTarget.x - pos.x, moveTarget.y - pos.y
			if dx * dx + dy * dy < 56 * 56 and pos.z > moveTarget.z - 20 then
				advanceWaypoint()
			end
		else
			if pos:Distance( moveTarget ) < 76 then
				advanceWaypoint()
			end
		end
	end
	if moveTarget and not arrived then
		-- A closed door on the walking line is opened before the bot grinds
		-- into it. The direction follows the route, not the combat aim, so an
		-- enemy across the room cannot make the bot stare away from a door.
		local doorDir = Vector( moveTarget.x - pos.x, moveTarget.y - pos.y, 0 )
		if doorDir:LengthSqr() < 0.01 then
			doorDir = Angle( 0, state.aimAng.yaw, 0 ):Forward()
		else
			doorDir:Normalize()
		end
		tryOpenDoor( ply, state, doorDir )

		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )

		-- Climb leg: jump into the base of the ledge to mount it. The trigger
		-- reads horizontal closeness, so the wall between the bot and the
		-- marker keeps pressure on. Graph rules guarantee that these legs are
		-- jumpable (rise <= 40 units over a short run, the same limit as the
		-- A* edge filter). A cooldown stops rapid repeated jumps.
		if jumpLeg and ply:OnGround() and CurTime() > ( state.jumpCd or 0 ) then
			local jdx, jdy = moveTarget.x - pos.x, moveTarget.y - pos.y
			local d2 = jdx * jdx + jdy * jdy
			if d2 < 130 * 130 then
				-- Hop when the ledge face is within reach (a short forward
				-- probe at knee height hits) or the marker is close. A hop
				-- from 120 units out lands short and only uses the cooldown
				-- while the approach rhythm continues to stall.
				local dh = math.sqrt( d2 ) + 0.0001
				local faceTr = util.TraceLine( {
					start = pos + Vector( 0, 0, 14 ),
					endpos = pos + Vector( 0, 0, 14 ) + Vector( jdx / dh * 64, jdy / dh * 64, 0 ),
					filter = ply,
					mask = MASK_SOLID_BRUSHONLY,
				} )
				if faceTr.Hit or d2 < 56 * 56 then
					cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_JUMP ) )
					state.jumpCd = CurTime() + 0.8

					-- A leg that uses hops without advancing is not climbable
					-- in practice (navigation data can miss built geometry).
					-- Ban the edge for this bot and replan.
					local hopKey = tostring( math.floor( moveTarget.x * 0.05 ) ) .. ":" .. tostring( math.floor( moveTarget.y * 0.05 ) )
					state.climbHops = state.climbHops or {}
					local hops = state.climbHops[ hopKey ] or 0
					state.climbHops[ hopKey ] = hops + 1
					if hops + 1 >= 3 then
						local ids = state.pathAreaIds or {}
						local prevId = ( state.pathAt > 1 ) and ids[ state.pathAt - 1 ] or state.pathStartId
						local nextId = ids[ state.pathAt ]
						if prevId and nextId then
							state.edgeBans = state.edgeBans or {}
							state.edgeBans[ tostring( prevId ) .. ">" .. tostring( nextId ) ] = CurTime() + 20
						end
						state.path = nil
						state.pathIdent = nil
						state.climbHops = nil
					end
				end
			end
		end

		-- Steer against walls instead of grinding into them. Direct steering
		-- has no path knowledge. On maps without a navigation mesh, this
		-- sliding keeps bots moving around corners toward the objective.
		-- During a mount attempt, the sliding is off. The bot must press
		-- straight into the ledge face. A tangential skim slides it off the
		-- climb.
		local fwd = Vector( moveTarget.x - pos.x, moveTarget.y - pos.y, 0 ):GetNormalized()
		local slideTr = util.TraceLine( {
			start = pos + Vector( 0, 0, 44 ),
			endpos = pos + Vector( 0, 0, 44 ) + fwd * 92,
			filter = ply,
			mask = MASK_SOLID_BRUSHONLY,
		} )
		local desired = fwd
		if slideTr.Hit and not jumpLeg then
			local tangent = slideTr.HitNormal:Cross( Vector( 0, 0, 1 ) )
			if tangent:LengthSqr() > 0.01 then
				tangent:Normalize()
				if tangent:Dot( fwd ) < 0 then tangent = -tangent end
				desired = ( fwd + tangent ):GetNormalized()
			end
		end
		-- User commands are relative to the rendered view, which may be
		-- pointing at an enemy instead of the movement waypoint.
		local view = Angle( 0, math.NormalizeAngle( state.aimAng.yaw ), 0 )
		local speed = ply:GetRunSpeed() or 400
		cmd:SetForwardMove( desired:Dot( view:Forward() ) * speed )
		cmd:SetSideMove( desired:Dot( view:Right() ) * speed )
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

	-- Stuck handling: move away on a random break bearing instead of hopping
	-- in place. Then replan the route. Then give up on the objective for a
	-- while if the route keeps failing (usual on maps without a navigation
	-- mesh).
	local vel = ply:GetVelocity()
	local hSpeed = Vector( vel.x, vel.y, 0 ):Length()
	if state.stuckGoal ~= state.goalEnt or arrived then
		state.stuckSince, state.stuckYaw, state.stuckAnchor = nil, nil, nil
		state.stuckCount = 0
		state.stuckGoal = state.goalEnt
	end
	if state.stuckAnchor then
		local dx, dy = pos.x - state.stuckAnchor.x, pos.y - state.stuckAnchor.y
		if dx * dx + dy * dy >= 48 * 48 then
			state.stuckSince, state.stuckYaw, state.stuckAnchor = nil, nil, nil
			state.stuckCount = 0
		end
	end
	if moveTarget and not arrived and hSpeed < 26 and ply:OnGround() then
		if not state.stuckSince then
			state.stuckSince = CurTime()
			state.stuckAnchor = Vector( pos.x, pos.y, pos.z )
		end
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
		-- the break bearing reaches the body through SetEyeAngles too
		-- (rotation-channel note above)
		ply:SetEyeAngles( state.aimAng )
		cmd:SetForwardMove( ply:GetRunSpeed() or 400 )
		cmd:SetSideMove( 0 )
		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )
		if stuckFor > 0.8 then
			-- Climb legs manage their own hop. For every other case, hop
			-- only when the obstruction ahead is low. An obstacle at chest
			-- height is a dead end. Repeated small hops against the wall do
			-- not move the bot around it.
			local doHop = false
			if jumpLeg then
				doHop = true
			else
				local sdx, sdy = moveTarget.x - pos.x, moveTarget.y - pos.y
				local sd = math.sqrt( sdx * sdx + sdy * sdy ) + 0.0001
				local chestTr = util.TraceLine( {
					start = pos + Vector( 0, 0, 52 ),
					endpos = pos + Vector( 0, 0, 52 ) + Vector( sdx / sd * 100, sdy / sd * 100, 0 ),
					filter = ply,
					mask = MASK_SOLID_BRUSHONLY,
				} )
				-- A waypoint that is essentially underfoot is not an
				-- obstruction. The face direction becomes a zero-length
				-- trace, which reports "clear" and made standing bots hop
				-- forever (capture point center jumpers). Never hop at such a
				-- waypoint.
				doHop = sd > 20 and not chestTr.Hit
			end
			if doHop then
				cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_JUMP ) )
			end
		end

		if CurTime() >= state.stuckUntil then
			-- Pick a new break bearing, but preserve the overall stall clock.
			state.stuckYaw = nil
		end

		if stuckFor > 6 then
			state.stuckSince = CurTime()
			state.stuckAnchor = Vector( pos.x, pos.y, pos.z )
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
	end
end

function GM:StartCommand( ply, cmd )
	if ply:IsBot() then
		local profileStarted = botProfileClock()
		CON.Bots.Drive( ply, cmd )
		recordBotProfile( "drive", profileStarted )
	end
	if CON.RoundStartMovementLocked and CON.RoundStartMovementLocked() then
		-- The ready-up hold is look-only for everyone: humans are parked by
		-- move type, bots by the command gate, and nobody fires during the
		-- countdown.
		cmd:ClearMovement()
		cmd:ClearButtons()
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
				local profileStarted = botProfileClock()
				CON.Bots.UpdateBehavior( bot, state )
				recordBotProfile( "behavior", profileStarted )
			end
		end
	end
	maybeDumpBotProfile()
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
