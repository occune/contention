-- Offline-play bots: NextBot players controlled via GM:StartCommand (CUserCmd).
-- Requires a listen server with >1 player slot (bots take player slots).

CON.Bots = {}
CON.Bots.desired = { [CON.TEAM_COMBINE] = 0, [CON.TEAM_RESISTANCE] = 0 }
CON.Bots.bots = {}            -- entity -> state
CON.Bots.RouteCache = {}      -- "start-area-id>goal-cell" -> shared route
local routeCacheCount = 0
CON.Bots.pendingTeam = nil
CON.Bots.pendingClass = "assault"
CON.Bots.pendingPrim = nil
CON.Bots.pendingGadget = nil

local botProfile = CreateConVar( "con_bot_profile", "0", FCVAR_ARCHIVE,
	"Log bot AI, command-driving and navmesh pathfinding timings", 0, 1 )
local botProfileInterval = CreateConVar( "con_bot_profile_interval", "10", FCVAR_ARCHIVE,
	"Bot profiler reporting window in seconds", 1, 60 )
local botCallouts = CreateConVar( "con_bot_callouts", "1", FCVAR_ARCHIVE,
	"Enable tactical team and squad chat callouts from bots", 0, 1 )
local teamCalloutCooldown = {}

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

-- Tactical team/squad callouts ------------------------------------------------
local function pointLabel( cp )
	if not IsValid( cp ) or not cp.GetNWString then return "the objective" end
	local name = cp:GetNWString( "con_name", "" )
	return name ~= "" and name or "the objective"
end

-- Name a world point by the objective it belongs to. The support weapons
-- report the position they actually used, so a callout cannot name one point
-- while the smoke, shell or crate lands somewhere else.
local function locationLabel( pos )
	if not pos then return "at our position" end
	local points = CON.GetCapturePoints and CON.GetCapturePoints() or {}
	local best, bestDist = nil, nil
	for _, cp in ipairs( points ) do
		if IsValid( cp ) and cp.GetPos then
			local dist = pos:Distance( cp:GetPos() )
			if not bestDist or dist < bestDist then best, bestDist = cp, dist end
		end
	end
	if not best then return "at our position" end
	local radius = ( CON.GetConfig and CON.GetConfig( "CaptureRadius", 300 ) or 300 ) * 1.5
	if bestDist <= radius then return "near " .. pointLabel( best ) end
	return string.format( "%dm from %s", math.floor( bestDist / 52 + 0.5 ), pointLabel( best ) )
end

function CON.Bots.Callout( ply, category, message, squadOnly, force )
	if not botCallouts:GetBool() then return false end
	if not IsValid( ply ) or not ply:Alive() or not CON.IsCombatTeam( ply:Team() ) then return false end
	if CON.Round and CON.Round.state == 2 then return false end

	local now = CurTime()
	local state = CON.Bots.bots[ ply ]
	if state then
		if not force and now < ( state.nextCallout or 0 ) then return false end
		state.calloutCats = state.calloutCats or {}
		if now < ( state.calloutCats[ category ] or 0 ) then return false end
	end

	local teamId = ply:Team()
	local teamKey = tostring( teamId ) .. ":" .. tostring( category )
	if now < ( teamCalloutCooldown[ teamKey ] or 0 ) then return false end

	local squadId = ply.GetNWInt and ply:GetNWInt( "con_squad", 0 ) or 0
	local squadName = ply.GetNWString and ply:GetNWString( "con_squad_name", "" ) or ""
	local useSquad = squadOnly and squadId > 0
	local prefix = useSquad and squadName ~= ""
		and ( "[" .. squadName .. "] " )
		or ( "[" .. CON.TeamName( teamId ) .. "] " )
	local speaker = ply.Nick and ply:Nick() or "Bot"
	local fullMsg = prefix .. speaker .. ": " .. message

	local delivered = false
	for _, recipient in ipairs( player.GetAll() ) do
		if IsValid( recipient ) and recipient:Team() == teamId then
			local rSquad = recipient.GetNWInt and recipient:GetNWInt( "con_squad", 0 ) or 0
			if not useSquad or rSquad == squadId then
				if CON.Chat then CON.Chat( recipient, fullMsg ) end
				delivered = true
			end
		end
	end

	if delivered then
		if state then
			state.nextCallout = now + 10
			state.calloutCats[ category ] = now + 20
		end
		teamCalloutCooldown[ teamKey ] = now + 7
	end
	return delivered
end

-- The support weapons call this only after the action exists in the world:
-- smoke has settled, the shell entity spawned, the crate was created. Bots
-- therefore never announce a call-in that was refused or never fired.
local SUPPORT_CALLOUTS = {
	gunship = { category = "airstrike", squadOnly = false,
		text = function( loc ) return "Gunship smoke down " .. loc .. " - air support inbound!" end },
	headcrab = { category = "pod", squadOnly = false,
		text = function( loc ) return "Headcrab shell inbound " .. loc .. "!" end },
	antlion = { category = "antlions", squadOnly = false,
		text = function( loc ) return "Bugbait thrown " .. loc .. " - antlions inbound!" end },
	ammo = { category = "ammo", squadOnly = true,
		text = function( loc ) return "Ammo crate deployed " .. loc .. "." end },
	turret = { category = "turret", squadOnly = true,
		text = function( loc ) return "Sentry turret deployed " .. loc .. "." end },
	beacon = { category = "beacon", squadOnly = true,
		text = function( loc ) return "Respawn beacon active " .. loc .. "." end },
}

function CON.Bots.SupportAction( ply, action, pos )
	if not IsValid( ply ) or not CON.Bots.bots[ ply ] then return false end
	local entry = SUPPORT_CALLOUTS[ action ]
	if not entry then return false end
	-- Support calls are event confirmations, not chatter: they do not wait
	-- behind the ordinary contact/heal callout cooldown.
	return CON.Bots.Callout( ply, entry.category, entry.text( locationLabel( pos ) ), entry.squadOnly, true )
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
		ply.conPrim = CON.Bots.pendingPrim
		ply.conSupportGadget = CON.Bots.pendingGadget
		CON.Bots.pendingPrim = nil
		CON.Bots.pendingGadget = nil
		return teamId
	end
	return nil
end

-- Creation ------------------------------------------------------------------
-- Travel lanes. Every bot on the same route used to walk the identical chain
-- of nav area centers, so a team moved as one single-file line. Each bot
-- keeps a lateral lane in [-1, 1] and offsets its waypoints sideways inside
-- each nav area by that fraction. The golden-ratio sequence keeps the lanes
-- of consecutively created bots far apart.
CON.Bots.laneSeq = CON.Bots.laneSeq or 0
function CON.Bots.NextLane()
	CON.Bots.laneSeq = CON.Bots.laneSeq + 1
	return ( ( CON.Bots.laneSeq * 0.6180339887 ) % 1 ) * 2 - 1
end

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
	local chosenClass = CLASS_ROTATION[ rotIndex ] or "assault"
	local chosenPrim = nil
	local chosenGadget = nil
	if chosenClass == "engineer" then
		chosenPrim = ( math.random( 2 ) == 1 ) and "contention_smg" or "contention_shotgun"
	elseif chosenClass == "support" and teamId == CON.TEAM_COMBINE then
		chosenGadget = ( math.random( 2 ) == 1 ) and "contention_gunship_smoke" or "contention_headcrab_shell"
	end

	CON.Bots.pendingTeam = teamId
	CON.Bots.pendingClass = chosenClass
	CON.Bots.pendingPrim = chosenPrim
	CON.Bots.pendingGadget = chosenGadget

	local bot = player.CreateNextBot( name )
	if not IsValid( bot ) then
		CON.Bots.pendingTeam = nil
		CON.Bots.pendingPrim = nil
		CON.Bots.pendingGadget = nil
		return nil
	end

	bot:SetNWString( "con_class", chosenClass )
	if chosenPrim then bot:SetNWString( "con_prim", chosenPrim ) end
	if chosenGadget then bot:SetNWString( "con_support_gadget", chosenGadget ) end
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
		nextSpecial = CurTime() + math.Rand( 3, 7 ),
		specialCooldown = 0,
		lastSpeed = 0,
		tacticalReady = true,
		tacticalRole = "maneuver",
		crouchUntil = 0,
		nextCrouchAt = 0,
		underFireUntil = 0,
		strafeDir = ( math.random( 2 ) == 1 ) and 1 or -1,
		nextStrafeFlip = CurTime() + math.Rand( 0.8, 1.5 ),
		flankSign = ( math.random( 2 ) == 1 ) and 1 or -1,
		lane = CON.Bots.NextLane(),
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
	local allowCreation = CON.GetConfig( "BotAllowed", true ) ~= false
	CON.Bots.syncGen = ( CON.Bots.syncGen or 0 ) + 1
	local gen = CON.Bots.syncGen

	for bot in pairs( CON.Bots.bots ) do
		if not IsValid( bot ) then CON.Bots.bots[ bot ] = nil end
	end
	local slack = math.max( game.MaxPlayers() - player.GetCount(), 0 )
	local staggerIndex = 0
	for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		local want = CON.Bots.desired[ teamId ] or 0
		local have = CON.Bots.CountTeamBots( teamId )
		if have < want and not allowCreation then
			print( string.format( "[Contention] Bot creation on %s refused: BotAllowed is false in sh_config.lua.",
				CON.TeamName( teamId ) ) )
		elseif have < want then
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

-- Team and fire-team tactics ------------------------------------------------
-- Squads are the maneuver unit. The team plan gives each bot-only squad a
-- capture point and a role; within an attacking squad, fire-team elements
-- alternate between support by fire and flanking/bounding movement. A brief
-- avoidance window after a capture stops bots parking on the point they took.
local TACTIC_REFRESH = 2
local TACTIC_BOUND_SECONDS = 8
local SECURED_AVOID_SECONDS = 3.5
local PATROL_ROTATE_SECONDS = 10
local teamTactics = {}

local function captureInfo( cp, centroid )
	local base = cp:GetPos()
	local approach = Vector( base.x - centroid.x, base.y - centroid.y, 0 )
	if approach:LengthSqr() < 1 then
		approach = Vector( 1, 0, 0 )
	else
		approach:Normalize()
	end
	return {
		point = cp,
		owner = cp.GetNWInt and cp:GetNWInt( "con_owner", 0 ) or 0,
		progress = cp.GetNWFloat and cp:GetNWFloat( "con_progress", 0 ) or 0,
		contested = cp.GetNWBool and cp:GetNWBool( "con_contested", false ) or false,
		capturing = cp.GetNWInt and cp:GetNWInt( "con_capturing", 0 ) or 0,
		distance = base:Distance( centroid ),
		approach = approach,
	}
end

local function teamCentroid( teamId )
	local x, y, z, count = 0, 0, 0, 0
	if player and player.GetAll then
		for _, ply in ipairs( player.GetAll() ) do
			if IsValid( ply ) and ply.Team and ply:Team() == teamId and ply.GetPos then
				local pos = ply:GetPos()
				x, y, z, count = x + pos.x, y + pos.y, z + pos.z, count + 1
			end
		end
	end
	if count == 0 then return Vector( 0, 0, 0 ) end
	return Vector( x / count, y / count, z / count )
end

local function squadsForTeam( teamId )
	local squads, list = {}, {}
	for bot in pairs( CON.Bots.bots ) do
		if IsValid( bot ) and bot.Team and bot:Team() == teamId and bot.GetNWInt then
			local index = bot:GetNWInt( "con_squad", 0 )
			if index > 0 then
				if not squads[ index ] then
					squads[ index ] = { index = index, hasHuman = false }
					list[ #list + 1 ] = squads[ index ]
				end
			end
		end
	end
	if player and player.GetAll then
		for _, ply in ipairs( player.GetAll() ) do
			if IsValid( ply ) and ply.Team and ply:Team() == teamId
				and ply.IsBot and not ply:IsBot() and ply.GetNWInt then
				local squad = squads[ ply:GetNWInt( "con_squad", 0 ) ]
				if squad then squad.hasHuman = true end
			end
		end
	end
	table.sort( list, function( a, b ) return a.index < b.index end )
	local botOnly = {}
	for _, squad in ipairs( list ) do
		if not squad.hasHuman then botOnly[ #botOnly + 1 ] = squad end
	end
	return botOnly
end

local function targetScore( info, teamId )
	if info.owner ~= teamId then
		local score = 5000 - info.distance * 0.15
		if info.progress > 0 and info.capturing == teamId then score = score + 3000 end
		if info.contested then score = score + 1200 end
		if info.owner == 0 then score = score + 250 end
		return score
	end
	local score = 3500 - info.distance * 0.1
	if info.progress > 0.5 then
		score = score + 2000
	elseif info.progress > 0 then
		score = score + 800
	end
	if info.contested then score = score + 1200 end
	return score
end

local function pickTarget( targets, counts )
	local best, bestScore = nil, -math.huge
	for _, target in ipairs( targets ) do
		local count = counts[ target ] or 0
		if count < ( target.max or math.huge ) then
			local ratio = count / ( target.weight or 1 )
			local score = ( target.score or 0 ) - ratio * 5000
			if score > bestScore then
				best, bestScore = target, score
			end
		end
	end
	return best
end

function CON.Bots.RefreshTeamTactics( teamId, now )
	now = now or CurTime()
	local points = CON.GetCapturePoints and CON.GetCapturePoints() or {}
	local squads = squadsForTeam( teamId )
	local old = teamTactics[ teamId ]
	local plan = {
		team = teamId,
		updated = now,
		nextUpdate = now + TACTIC_REFRESH,
		squads = {},
	}
	teamTactics[ teamId ] = plan
	if #points == 0 or #squads == 0 then return plan end

	local centroid = teamCentroid( teamId )
	local attacks, defends = {}, {}
	for _, cp in ipairs( points ) do
		if IsValid( cp ) then
			local info = captureInfo( cp, centroid )
			local target = { info = info, score = targetScore( info, teamId ), weight = 1 }
			if info.owner ~= teamId then
				target.role = "attack"
				attacks[ #attacks + 1 ] = target
			elseif info.contested or ( info.progress > 0 and info.capturing ~= teamId ) then
				target.role = "defend"
				target.max = 1
				target.weight = 2
				defends[ #defends + 1 ] = target
			end
		end
	end
	table.sort( attacks, function( a, b ) return a.score > b.score end )
	table.sort( defends, function( a, b ) return a.score > b.score end )
	if #attacks > 0 then
		attacks[ 1 ].weight = 3
		local perPoint = math.max( 2, math.ceil( #squads / #attacks ) )
		for _, target in ipairs( attacks ) do target.max = perPoint end
	end

	local targets = {}
	for _, target in ipairs( defends ) do targets[ #targets + 1 ] = target end
	for _, target in ipairs( attacks ) do targets[ #targets + 1 ] = target end

	-- When every point is ours, garrison only part of the team and keep the
	-- rest moving between owned points. This is the consolidation/exploitation
	-- split: hold the ground that matters, patrol the rest.
	if #attacks == 0 and #defends == 0 and #points > 0 then
		local defenders = math.min( #points, math.max( 0, math.floor( #squads / 2 ) ) )
		for i = 1, defenders do
			local idx = math.floor( ( i - 1 ) * #points / defenders ) + 1
			local info = captureInfo( points[ idx ], centroid )
			targets[ #targets + 1 ] = {
				info = info, role = "defend", score = 0, weight = 1, max = 1,
			}
		end
	end

	local counts = {}
	for _, squad in ipairs( squads ) do
		local target = pickTarget( targets, counts )
		local member = {
			point = nil,
			role = "patrol",
			started = now,
			flankSign = ( squad.index % 2 == 0 ) and 1 or -1,
			approach = Vector( 1, 0, 0 ),
		}
		if target then
			counts[ target ] = ( counts[ target ] or 0 ) + 1
			member.point = target.info.point
			member.role = target.role
			member.approach = target.info.approach
		else
			local idx = ( ( squad.index - 1 + math.floor( now / PATROL_ROTATE_SECONDS ) ) % #points ) + 1
			local info = captureInfo( points[ idx ], centroid )
			member.point = info.point
			member.approach = info.approach
		end
		local previous = old and old.squads and old.squads[ squad.index ]
		if previous and previous.point == member.point and previous.role == member.role then
			member.started = previous.started
			member.flankSign = previous.flankSign
		end
		plan.squads[ squad.index ] = member
	end
	return plan
end

function CON.Bots.GetTeamTactics( teamId, now )
	now = now or CurTime()
	local plan = teamTactics[ teamId ]
	if not plan or now >= ( plan.nextUpdate or 0 ) then
		plan = CON.Bots.RefreshTeamTactics( teamId, now )
	end
	return plan
end

function CON.Bots.GetSquadTactics( ply, now )
	if not ( IsValid( ply ) and CON.Squads and CON.Squads.GetRoster and ply.Team and ply.GetNWInt ) then
		return nil
	end
	local squad, index = CON.Squads.GetRoster( ply )
	if not squad or not index or index <= 0 then return nil end
	for _, member in ipairs( squad.members or {} ) do
		if IsValid( member ) and member.IsBot and not member:IsBot() then return nil end
	end
	local plan = CON.Bots.GetTeamTactics( ply:Team(), now )
	return plan and plan.squads and plan.squads[ index ] or nil
end

function CON.Bots.GetTacticalRole( ply, state, plan )
	if not plan then return "assault" end
	if plan.role ~= "attack" then return plan.role end
	local squad = CON.Squads and CON.Squads.GetRoster and CON.Squads.GetRoster( ply ) or nil
	local rank, count = 0, 0
	for _, member in ipairs( squad and squad.members or {} ) do
		if IsValid( member ) and member.Team and member:Team() == ply:Team() then
			count = count + 1
			if member == ply then rank = count end
		end
	end
	if count < 2 then return "maneuver" end
	local phase = 0
	local cp = plan.point
	if not ( cp and cp.GetNWFloat and cp.GetNWInt
		and cp:GetNWFloat( "con_progress", 0 ) > 0
		and cp:GetNWInt( "con_capturing", 0 ) == ply:Team() ) then
		phase = math.floor( ( CurTime() - ( plan.started or CurTime() ) ) / TACTIC_BOUND_SECONDS ) % 2
	end
	return ( ( rank + phase ) % 2 == 0 ) and "support" or "maneuver"
end

local function clearTacticalSlot( ply, base, candidate )
	if not ( util and util.TraceLine and MASK_SOLID_BRUSHONLY ) then return true end
	local tr = util.TraceLine( {
		start = base + Vector( 0, 0, 32 ),
		endpos = candidate + Vector( 0, 0, 32 ),
		filter = ply,
		mask = MASK_SOLID_BRUSHONLY,
	} )
	return not tr.Hit
end

function CON.Bots.TacticalSlot( ply, cp, role, plan )
	local base = cp:GetPos()
	local radius = cp.GetNWFloat and cp:GetNWFloat( "con_radius", 300 ) or 300
	local approach = plan and plan.approach or Vector( 1, 0, 0 )
	local side = Vector( -approach.y, approach.x, 0 )
	local index = ply.EntIndex and ply:EntIndex() or 1
	local sign = plan and plan.flankSign or 1
	if role == "support" then
		local standoff = math.Clamp( radius * 1.6, 360, 850 )
		local spread = ( ( index % 3 ) - 1 ) * 90 + sign * 120
		local candidate = base - approach * standoff + side * spread
		if clearTacticalSlot( ply, base, candidate ) then return candidate end
		candidate = base - approach * standoff - side * spread
		if clearTacticalSlot( ply, base, candidate ) then return candidate end
		candidate = base - approach * standoff
		if clearTacticalSlot( ply, base, candidate ) then return candidate end
		return base
	elseif role == "maneuver" then
		local flank = math.Clamp( radius * 1.1, 220, 560 )
		local push = math.Clamp( radius * 0.55, 100, 300 )
		local candidate = base - approach * push + side * sign * flank
		if not clearTacticalSlot( ply, base, candidate ) then
			candidate = base - approach * push - side * sign * flank
			if not clearTacticalSlot( ply, base, candidate ) then return base end
		end
		if ply.GetPos and ply:GetPos():Distance( candidate ) < math.max( 120, radius * 0.5 ) then
			return base
		end
		return candidate
	end
	return base
end

function CON.Bots.ShouldCrouch( state, now, distance, arrived )
	if not state or not arrived then return false end
	local role = state.tacticalRole
	if role ~= "support" and role ~= "defend" then return false end
	if ( distance or 0 ) < 550 then return false end
	if now >= ( state.underFireUntil or 0 ) then return false end
	if now >= ( state.nextCrouchAt or 0 ) then
		state.crouchUntil = now + math.Rand( 1.4, 2.2 )
		state.nextCrouchAt = now + math.Rand( 4.5, 7 )
	end
	return now < ( state.crouchUntil or 0 )
end

function CON.Bots.UpdateSquadTactics( ply, state )
	if not ( CON.Squads and CON.Squads.GetRoster and state and state.squadTactics ) then return end
	if not ( ply.GetNWBool and ply:GetNWBool( "con_squad_leader", false ) ) then return end
	local now = CurTime()
	if now < ( state.nextOrderThink or 0 ) then return end
	state.nextOrderThink = now + math.Rand( 2, 4 )
	local squad = CON.Squads.GetRoster( ply )
	if not squad then return end
	for _, member in ipairs( squad.members or {} ) do
		if IsValid( member ) and member.IsBot and not member:IsBot() then return end
	end
	local plan = state.squadTactics
	if not IsValid( plan.point ) then return end
	if state.lastTacticPoint == plan.point and state.lastTacticRole == plan.role then return end
	state.lastTacticPoint, state.lastTacticRole = plan.point, plan.role
	if plan.role == "attack" and CON.VoiceEvent then CON.VoiceEvent( ply, "advance" ) end
	local verb = plan.role == "defend" and "Hold"
		or ( plan.role == "patrol" and "Patrol" or "Push" )
	CON.Bots.Callout( ply, "order", verb .. " " .. pointLabel( plan.point ) .. "!", true )
end

function CON.Bots.UpdateTacticalGoal( ply, state )
	local now = CurTime()
	local cp = state.goalEnt
	if not IsValid( cp ) then
		state.lastGoalPoint, state.lastGoalOwner = nil, nil
		return
	end
	local owner = cp.GetNWInt and cp:GetNWInt( "con_owner", 0 ) or 0
	if state.lastGoalPoint == cp and ( state.lastGoalOwner or 0 ) ~= owner and owner == ply:Team() then
		state.avoidGoal = cp
		state.avoidUntil = math.max( state.avoidUntil or 0, now + SECURED_AVOID_SECONDS )
		CON.Bots.Callout( ply, "capture", "Objective secured, pushing the next one!", true )
	end
	state.lastGoalPoint, state.lastGoalOwner = cp, owner
end

hook.Add( "ContentionRoundStart", "contention_bot_tactics_reset", function()
	teamTactics = {}
end )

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

	local plan = state and state.squadTactics
	if not plan and CON.Bots.GetSquadTactics then
		plan = CON.Bots.GetSquadTactics( ply )
	end
	if plan and IsValid( plan.point ) then
		local cp = plan.point
		local owner = cp:GetNWInt( "con_owner", 0 )
		local progress = cp:GetNWFloat( "con_progress", 0 )
		local usable = cp ~= avoid or CurTime() >= avoidUntil
		if usable and ( plan.role == "patrol"
			or ( plan.role == "defend" and owner == myTeam )
			or ( plan.role == "attack" and ( owner ~= myTeam or progress > 0 ) ) ) then
			return cp
		end
	end

	local order = CON.Squads and CON.Squads.GetOrder and CON.Squads.GetOrder( ply ) or nil
	if order and not plan and IsValid( order.point ) then
		if order.point ~= avoid or CurTime() >= avoidUntil then
			return order.point
		end
	end

	local points = CON.GetCapturePoints and CON.GetCapturePoints() or {}
	local friendlyNear = {}
	local captureRadius = CON.GetConfig and CON.GetConfig( "CaptureRadius", 300 ) or 300
	if player and player.GetAll then
		for _, mate in ipairs( player.GetAll() ) do
			if IsValid( mate ) and mate ~= ply and mate.Alive and mate:Alive() and mate:Team() == myTeam then
				local mPos = mate:GetPos()
				for _, cp in ipairs( points ) do
					if IsValid( cp ) and mPos:Distance( cp:GetPos() ) < captureRadius * 1.4 then
						friendlyNear[ cp ] = ( friendlyNear[ cp ] or 0 ) + 1
					end
				end
			end
		end
	end

	local classId = ply.conClass or "assault"

	for _, cp in ipairs( points ) do
		if IsValid( cp ) then
			local owner = cp:GetNWInt( "con_owner", 0 )
			local progress = cp:GetNWFloat( "con_progress", 0 )
			local score = cp:GetPos():Distance( pos ) + ( friendlyNear[ cp ] or 0 ) * 280

			local hold = owner == myTeam and progress <= 0
			if owner == myTeam and progress > 0 then
				score = score * 0.45 -- our point is being flipped: backup
			elseif owner ~= myTeam and progress > 0 then
				score = score * 0.65 -- a capture bar is running: finish it
			elseif hold and classId == "sniper" then
				score = score * 0.80 -- snipers favor holding overwatch on owned flags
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
	if target.IsNPC and target:IsNPC() then
		-- A knocked-over turret is harmless; do not waste fire on it.
		if CON.TurretTipped and target.GetClass and target:GetClass() == "npc_turret_floor"
			and CON.TurretTipped( target ) then return false end
		local owner = target.GetNWInt and target:GetNWInt( "con_owner", 0 ) or 0
		if CON.IsCombatTeam( owner ) and owner ~= ply:Team() then return true end
		if isFeralSwarmNPC( target ) then return true end
		-- An unowned NPC that hates this bot (a stray headcrab, a hostile
		-- map NPC) is fought back instead of ignored.
		if owner == 0 and target.Disposition and D_HT then
			local ok, disp = pcall( target.Disposition, target, ply )
			return ok and disp == D_HT
		end
		return false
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

local function hasLoadedRPG( ply )
	if not ( ply.HasWeapon and ply.GetWeapon and ply:HasWeapon( "contention_rpg" ) ) then return false end
	return weaponHasAmmo( ply, ply:GetWeapon( "contention_rpg" ) )
end

-- Performance (build 247, 48-bot listen server): the NPC scan was an
-- `ents.FindByClass( "npc_*" )` walk over every entity for every bot four
-- times a second. The list is now built once and shared for NPC_LIST_TTL
-- seconds; entities that died since are skipped by eligibleTarget.
local NPC_LIST_TTL = 0.3
local npcList, npcListAt, npcListSource = {}, -math.huge, nil
function CON.Bots.NPCList()
	local now = CurTime()
	local source = ents and ents.FindByClass
	if source ~= npcListSource or now < npcListAt or now - npcListAt >= NPC_LIST_TTL then
		npcListAt, npcListSource = now, source
		npcList = source and source( "npc_*" ) or {}
	end
	return npcList
end

-- Squared distance on plain coordinates (works on any vector-like value).
local function dist2( a, b )
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return dx * dx + dy * dy + dz * dz
end
function CON.Bots.InvalidateNPCList() npcListAt = -math.huge end

function CON.Bots.FindTarget( ply )
	local eye = ply:EyePos()
	local best, bestScore = nil, math.huge
	local hasRpg = hasLoadedRPG( ply )

	local function consider( target, limit, weight )
		if not IsValid( target ) or target == ply then return end
		local rough = target.GetPos and target:GetPos()
		if rough and dist2( rough, eye ) > ( limit + 200 ) * ( limit + 200 ) then return end
		if not eligibleTarget( ply, target ) then return end
		local pos = targetPosition( target )
		local distance = eye:Distance( pos )
		if distance >= limit then return end

		local score = distance * ( weight or 1 )
		if target:IsPlayer() then
			score = score * 0.78
			if target.Health and target.GetMaxHealth then
				local maxHp = target:GetMaxHealth() or 100
				if maxHp > 0 and ( target:Health() or maxHp ) < maxHp * 0.45 then
					score = score * 0.75 -- finish wounded targets
				end
			end
			if target.EyeAngles then
				local toBot = ( eye - pos ):GetNormalized()
				local fwd = target:EyeAngles():Forward()
				if fwd.Dot and fwd:Dot( toBot ) > 0.85 then
					score = score * 0.80 -- prioritize enemies aiming at us
				end
			end
		elseif CON.Vehicles.Live[ target ] then
			score = score * ( hasRpg and 0.62 or 1.05 )
		elseif target.GetClass and target:GetClass() == "npc_combinegunship" then
			score = score * ( hasRpg and 0.68 or 1.10 )
		elseif target.GetClass and target:GetClass() == "npc_turret_floor" then
			score = score * 0.85
		end

		if score < bestScore and canSee( ply, target, pos ) then
			best, bestScore = target, score
		end
	end

	for _, target in ipairs( player.GetAll() ) do consider( target, 2200, 1 ) end
	for veh in pairs( CON.Vehicles.Live ) do consider( veh, 1400, 1 ) end
	for _, target in ipairs( CON.Bots.NPCList() ) do consider( target, 2200, 0.95 ) end
	return best
end

-- Navmesh pathing ------------------------------------------------------------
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

function CON.Bots.BuildLadders()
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

hook.Add( "OnNavMeshLoad", "contention_bots_nav_ladders", function()
	CON.Bots.BuildLadders()
end )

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

-- Tactical flanking offset when approaching hostile/contested capture points.
local function resolveFlankGoal( ply, state, cp )
	local base = cp:GetPos()
	if not state or not state.tacticalReady then return base end
	if cp:GetNWInt( "con_owner", 0 ) == ply:Team() and cp:GetNWFloat( "con_progress", 0 ) <= 0 then
		return base
	end
	local pos = ply:GetPos()
	local toGoal = Vector( base.x - pos.x, base.y - pos.y, 0 )
	local dist = toGoal:Length()
	if dist < 420 or dist > 1350 then return base end

	local side = Vector( -toGoal.y / dist, toGoal.x / dist, 0 ) * ( state.flankSign or 1 )
	local cand = base - ( toGoal * ( 260 / dist ) ) + side * 220
	if util and util.TraceLine and MASK_SOLID_BRUSHONLY then
		local tr = util.TraceLine( {
			start = base + Vector( 0, 0, 32 ),
			endpos = cand + Vector( 0, 0, 32 ),
			filter = ply,
			mask = MASK_SOLID_BRUSHONLY,
		} )
		if tr.Hit then return base end
	end
	return cand
end

-- Largest lateral offset from an area center, and the share of the area's
-- half width a lane may use. The remaining width keeps the walk line clear
-- of the area's edges, so doorways and narrow corridors stay centered.
local LANE_MAX_OFFSET = 140
local LANE_AREA_SHARE = 0.6
local LANE_MIN_OFFSET = 16

-- Shift the intermediate waypoints of a nav route sideways along the bot's
-- lane. `pts` holds area centers (the route cache keeps those), `ids` the
-- matching area ids. Climbs, drops and ladder links keep their centers, and
-- so does the final goal point.
function CON.Bots.SpreadPath( state, pts, ids, jumps )
	local lane = state and state.lane
	if not lane or lane == 0 or not pts or #pts < 3 then return pts end
	if not ( navmesh and navmesh.GetNavAreaByID ) then return pts end
	local out = {}
	for i, point in ipairs( pts ) do out[ i ] = point end
	for i = 1, #pts - 1 do
		local cur = pts[ i ]
		local prev = pts[ i - 1 ]
		local nextPoint = pts[ i + 1 ]
		local level = math.abs( nextPoint.z - cur.z ) <= 24 and ( not prev or math.abs( cur.z - prev.z ) <= 24 )
		local plain = not ( jumps and ( jumps[ i ] or jumps[ i + 1 ] ) )
		local id = ids and ids[ i ]
		if level and plain and id then
			local okArea, area = pcall( navmesh.GetNavAreaByID, id )
			if okArea and area then
				local from = prev or cur
				local dir = Vector( nextPoint.x - from.x, nextPoint.y - from.y, 0 )
				local len = dir:Length()
				if len > 1 then
					local sideX, sideY = -dir.y / len, dir.x / len
					local okSize, sizeX, sizeY = pcall( function() return area:GetSizeX(), area:GetSizeY() end )
					if okSize and sizeX and sizeY then
						local reachX = math.abs( sideX ) > 0.001 and ( sizeX * 0.5 / math.abs( sideX ) ) or math.huge
						local reachY = math.abs( sideY ) > 0.001 and ( sizeY * 0.5 / math.abs( sideY ) ) or math.huge
						local offset = math.min( math.min( reachX, reachY ) * LANE_AREA_SHARE, LANE_MAX_OFFSET ) * lane
						if math.abs( offset ) >= LANE_MIN_OFFSET then
							local shifted = Vector( cur.x + sideX * offset, cur.y + sideY * offset, cur.z )
							if area.GetZ then
								local okZ, z = pcall( area.GetZ, area, shifted )
								if okZ and type( z ) == "number" then shifted.z = z end
							end
							out[ i ] = shifted
						end
					end
				end
			end
		end
	end
	return out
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
	local plan = state.squadTactics
	local role = state.tacticalRole
	local owned = cp:GetNWInt( "con_owner", 0 ) == ply:Team() and cp:GetNWFloat( "con_progress", 0 ) <= 0
	local perch = ( not targetOverride and state.isSniper ) and CON.Bots.SniperPerch( ply, state, cp ) or nil
	if perch then
		goal = perch
	elseif not targetOverride and plan and plan.point == cp and plan.role == "attack" and not owned
		and ( role == "support" or role == "maneuver" ) then
		goal = CON.Bots.TacticalSlot( ply, cp, role, plan )
	elseif not targetOverride and ( owned or ( plan and plan.point == cp and plan.role ~= "attack" ) ) then
		if state.ringGoal ~= cp or not state.ringPos or not state.ringBase
			or cp:GetPos():Distance( state.ringBase ) > 50 then
			state.ringGoal = cp
			state.ringBase = cp:GetPos()
			state.ringPos = CON.Bots.RingSlot( cp, ply:EntIndex() )
		end
		goal = state.ringPos
	elseif not targetOverride then
		goal = resolveFlankGoal( ply, state, cp )
	end

	local goalIdent = string.format( "%.4f:%.4f:%.4f", goal.x, goal.y, goal.z )
	local now = CurTime()
	local goalChanged = state.pathGoal ~= cp or state.pathIdent ~= goalIdent

	if state.edgeBans then
		local anyLive = false
		for k, exp in pairs( state.edgeBans ) do
			if exp < now then state.edgeBans[ k ] = nil else anyLive = true end
		end
		if not anyLive then state.edgeBans = nil end
	end

	local startArea, startId = validNavArea( navmesh.GetNavArea( ply:GetPos() + Vector( 0, 0, 2 ), 120 ) )
	if not startArea then
		startArea, startId = validNavArea( navmesh.GetNearestNavArea( ply:GetPos() + Vector( 0, 0, 2 ), true ) )
	end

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

	if goalChanged then state.climbHops = nil end
	if not goalChanged and now < ( state.nextRouteAttempt or 0 ) then return end
	state.nextRouteAttempt = now + 1.5
	state.pathAt = 1

	if startId then
		local bans = state.edgeBans
		local endArea, endId = validNavArea( navmesh.GetNearestNavArea( goal + Vector( 0, 0, 24 ) ) )
		if not endArea then
			endArea, endId = validNavArea( navmesh.GetNearestNavArea( goal, true ) )
		end
		local cacheKey = startId .. ">" .. tostring( endId ) .. ">" .. goalIdent
		local cached = endId and ( not bans ) and CON.Bots.RouteCache[ cacheKey ] or nil
		if cached then
			if botProfileClock() then botProfileStats.cacheHits = botProfileStats.cacheHits + 1 end
			state.path, state.pathAreaIds, state.pathJumps = {}, {}, {}
			for i, point in ipairs( cached.pts ) do state.path[ i ] = point end
			for i, id in ipairs( cached.ids ) do state.pathAreaIds[ i ] = id end
			for i, jump in ipairs( cached.jumps ) do state.pathJumps[ i ] = jump end
			state.path = CON.Bots.SpreadPath( state, state.path, state.pathAreaIds, state.pathJumps )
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

					state.path = CON.Bots.SpreadPath( state, pts, ids, jumps )
					state.pathAreaIds = ids
					state.pathJumps = jumps
					state.pathIdent, state.pathGoal, state.pathStartId = goalIdent, cp, startId
					state.pathFallback = false
					state.pathAt = 1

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

	if botProfileClock() then botProfileStats.directFallbacks = botProfileStats.directFallbacks + 1 end
	state.path = { goal }
	state.pathAreaIds = {}
	state.pathJumps = {}
	state.pathIdent, state.pathGoal, state.pathStartId = goalIdent, cp, startId
	state.pathFallback = true
	state.pathAt = 1
end

-- Sniper overwatch (build 247 report: sniper bots took the danger head on).
-- A sniper does not walk onto the objective. It picks a perch on the navmesh
-- PERCH_MIN..PERCH_MAX units back from the point, on its own side, with a
-- clear line of sight to the point, and fights from there. The perch is kept
-- until the objective changes or PERCH_TTL runs out.
local PERCH_DISTANCES = { 1250, 1000, 1550 }
local PERCH_YAWS = { 0, 28, -28, 55, -55 }
local PERCH_TTL = 40

function CON.Bots.SniperPerch( ply, state, cp )
	if not ( IsValid( cp ) and navmesh and navmesh.GetNearestNavArea ) then return nil end
	local now = CurTime()
	if state.perchPoint == cp and now < ( state.perchUntil or 0 ) and now >= ( state.perchAt or 0 ) then
		return state.perchPos
	end
	state.perchPoint, state.perchAt, state.perchUntil = cp, now, now + PERCH_TTL
	state.perchPos = nil

	local base = cp:GetPos()
	local from = ply:GetPos()
	local away = Vector( from.x - base.x, from.y - base.y, 0 )
	if away:LengthSqr() < 1 then away = Vector( 1, 0, 0 ) end
	away:Normalize()
	local baseYaw = math.deg( math.atan2( away.y, away.x ) )
	local eyeTarget = base + Vector( 0, 0, 48 )
	for _, dist in ipairs( PERCH_DISTANCES ) do
		for _, yawOff in ipairs( PERCH_YAWS ) do
			local yaw = math.rad( baseYaw + yawOff )
			local cand = base + Vector( math.cos( yaw ) * dist, math.sin( yaw ) * dist, 0 )
			local ok, area = pcall( navmesh.GetNearestNavArea, cand, false, 400 )
			if ok and area then
				local okC, spot = pcall( area.GetClosestPointOnArea, area, cand )
				if not okC or not spot then spot = area:GetCenter() end
				local tr = util.TraceLine( {
					start = spot + Vector( 0, 0, 64 ),
					endpos = eyeTarget,
					mask = MASK_SOLID_BRUSHONLY,
				} )
				if not tr.Hit then
					state.perchPos = spot
					return spot
				end
			end
		end
	end
	return nil
end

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
local function rpgTarget( target, ply )
	if not IsValid( target ) then return false end
	if CON.Vehicles.Live[ target ] then return true end
	if target.GetClass and target:GetClass() == "npc_combinegunship" then return true end
	-- Fire RPG at clustered enemies if safe from self-splash.
	if IsValid( ply ) and target:IsPlayer() and player and player.GetAll then
		local tPos = targetPosition( target )
		if ply:GetPos():Distance( tPos ) > 340 then
			local cluster = 0
			for _, other in ipairs( player.GetAll() ) do
				if IsValid( other ) and other ~= target and other:Alive()
					and CON.IsCombatTeam( other:Team() ) and other:Team() ~= ply:Team()
					and other:GetPos():Distance( tPos ) < 220 then
					cluster = cluster + 1
				end
			end
			if cluster >= 1 then return true end
		end
	end
	return false
end

local function selectBestCombatWeapon( ply, target )
	if not ( ply.HasWeapon and ply.GetWeapon and ply.SelectWeapon ) then return end
	if rpgTarget( target, ply ) and ply:HasWeapon( "contention_rpg" ) then
		local rpg = ply:GetWeapon( "contention_rpg" )
		if weaponHasAmmo( ply, rpg ) then
			if not ( ply.GetActiveWeapon and ply:GetActiveWeapon() == rpg ) then
				ply:SelectWeapon( "contention_rpg" )
			end
			return
		end
	end

	local classId = ( CON.GetEffectiveClassId and CON.GetEffectiveClassId( ply ) ) or ply.conClass or "assault"
	local loadout = CON.OrderLoadout
		and CON.OrderLoadout( classId, ply:Team(), ply.conPrim, ply.conSupportGadget )
		or ( CON.GetLoadout and CON.GetLoadout( classId, ply:Team() ) )
	if loadout then
		for _, w in ipairs( loadout ) do
			if w ~= "contention_rpg" and ply:HasWeapon( w ) then
				local wep = ply:GetWeapon( w )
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

-- Elite class Battle Points queuing ----------------------------------------
function CON.Bots.TryQueueElite( ply )
	if not ( CON.AreEliteClassesEnabled and CON.AreEliteClassesEnabled() ) then return false end
	if not CON.GetEliteClassesForTeam then return false end
	if ply.conElite or ply.conEliteActive then return false end
	local points = ply.GetNWInt and ply:GetNWInt( "con_battle_points", 0 ) or 0
	if points <= 0 then return false end

	local bestClass = nil
	for _, elite in ipairs( CON.GetEliteClassesForTeam( ply:Team() ) ) do
		if points >= elite.cost and ( not bestClass or elite.cost > bestClass.cost ) then
			bestClass = elite
		end
	end
	if bestClass then
		ply.conElite = bestClass.id
		if ply.SetNWString then ply:SetNWString( "con_elite_choice", bestClass.id ) end
		return true
	end
	return false
end

-- Gadget selection & execution ----------------------------------------------
local function clearKitState( state )
	state.fireKit = nil
	state.kitSwapAt = nil
	state.kitAction = nil
	state.kitWeapon = nil
	state.kitTarget = nil
	state.kitAimPos = nil
	state.kitMoveTarget = nil
	state.kitUseSecondary = nil
	state.kitConsumable = nil
	state.kitThrowSpeed = nil
	state.kitReach = nil
	state.kitPulse = nil
	state.kitHoldStart = nil
	state.kitAmmoStart = nil
end

CON.Bots.FRAG_HOLD = 0.9

-- Gravity as the projectile will actually feel it. Tests and early boot may
-- not have the engine convar, so fall back to Source's stock value.
local function worldGravity()
	if GetConVar then
		local cv = GetConVar( "sv_gravity" )
		if cv and cv.GetFloat then
			local value = cv:GetFloat()
			if value and value > 0 then return value end
		end
	end
	return 600
end

-- Launch pitch that drops a projectile of `speed` on `target` using the low
-- arc. Source pitch is positive downward, so the result is negated. Returns
-- nil when the target is beyond the projectile's range.
function CON.Bots.BallisticPitch( eye, target, speed, gravity )
	if not eye or not target then return nil end
	speed = speed or 900
	gravity = gravity or worldGravity()
	if speed <= 0 or gravity <= 0 then return nil end

	local dx, dy = target.x - eye.x, target.y - eye.y
	local dist = math.sqrt( dx * dx + dy * dy )
	if dist < 1 then return nil end

	local height = target.z - eye.z
	local a = gravity * dist * dist / ( 2 * speed * speed )
	local disc = dist * dist - 4 * a * ( height + a )
	if disc < 0 then return nil end
	local tanPitch = ( dist - math.sqrt( disc ) ) / ( 2 * a )
	if tanPitch ~= tanPitch then return nil end
	return math.max( -89, math.min( 89, -math.deg( math.atan( tanPitch ) ) ) )
end

local function startKitUse( ply, state, wepClass, action, duration, opts )
	if not ( ply.HasWeapon and ply:HasWeapon( wepClass ) ) then return false end
	if ply.SelectWeapon then ply:SelectWeapon( wepClass ) end
	opts = opts or {}
	state.fireKit = true
	state.kitAction = action
	state.kitWeapon = wepClass
	state.kitTarget = opts.target
	state.kitAimPos = opts.aimPos
	state.kitMoveTarget = opts.moveTarget
	state.kitUseSecondary = opts.useSecondary or false
	state.kitConsumable = opts.consumable or false
	state.kitThrowSpeed = opts.throwSpeed
	state.kitReach = opts.reach
	state.kitPulse = nil
	state.kitHoldStart = nil
	state.kitAmmoStart = ( wepClass == "weapon_frag" and ply.GetAmmoCount ) and ply:GetAmmoCount( "Grenade" ) or nil
	state.kitSwapAt = CurTime() + duration
	return true
end

local function closeEnemyThreat( ply, target, range )
	if not IsValid( target ) then return false end
	return ply:GetPos():Distance( targetPosition( target ) ) < range
end

local function findWoundedTeammate( ply, range )
	if not ( player and player.GetAll ) then return nil end
	local best, bestFrac = nil, 0.82
	local pos = ply:GetPos()
	for _, mate in ipairs( player.GetAll() ) do
		if IsValid( mate ) and mate ~= ply and mate:Alive() and mate:Team() == ply:Team()
			and not ( mate.InVehicle and mate:InVehicle() ) then
			local dist = pos:Distance( mate:GetPos() )
			if dist <= range then
				local maxHp = mate.GetMaxHealth and mate:GetMaxHealth() or 100
				local frac = ( mate.Health and mate:Health() or maxHp ) / math.max( maxHp, 1 )
				if frac < bestFrac then
					best, bestFrac = mate, frac
				end
			end
		end
	end
	return best
end

local function findDamagedWeldTarget( ply, range )
	local pos = ply:GetPos()
	local myTeam = ply:Team()
	local best, bestFrac = nil, 0.90

	for veh in pairs( CON.Vehicles.Live ) do
		if IsValid( veh ) then
			local owner = veh.GetNWInt and veh:GetNWInt( "con_owner", 0 ) or 0
			if owner == myTeam or owner == 0 then
				local hull = IsValid( veh.engine ) and veh.engine or veh
				local dist = pos:Distance( hull:GetPos() )
				if dist <= range then
					local hp = veh.GetNWFloat and veh:GetNWFloat( "con_vhp", 1 ) or 1
					local maxHp = veh.GetNWFloat and veh:GetNWFloat( "con_vhpmax", 1 ) or 1
					local frac = hp / math.max( maxHp, 1 )
					if frac < bestFrac then
						best, bestFrac = hull, frac
					end
				end
			end
		end
	end

	if ents and ents.FindByClass then
		for _, turret in ipairs( ents.FindByClass( "npc_turret_floor" ) ) do
			if IsValid( turret ) and turret.GetNWInt and turret:GetNWInt( "con_owner", 0 ) == myTeam then
				local dist = pos:Distance( turret:GetPos() )
				if dist <= range then
					local maxHp = turret.GetMaxHealth and turret:GetMaxHealth() or 350
					local frac = ( turret.Health and turret:Health() or maxHp ) / math.max( maxHp, 1 )
					if frac < bestFrac then
						best, bestFrac = turret, frac
					end
				end
			end
		end
	end

	return best
end

local function friendlyNearPosition( ply, pos, radius )
	if not ( player and player.GetAll ) then return false end
	for _, mate in ipairs( player.GetAll() ) do
		if IsValid( mate ) and mate ~= ply and mate:Alive() and mate:Team() == ply:Team() then
			if mate:GetPos():Distance( pos ) < radius then return true end
		end
	end
	return false
end

-- Distance at which a bot stops walking toward its patient. The sandbox
-- medical kit traces only HealRange (64) units from the eyes, so the old
-- 145 unit stop left every heal out of reach and the bot stood there
-- holding the trigger. The Contention kit reaches 220 units.
local HEAL_REACH = {
	weapon_medkit = 40,
	contention_medkit = 140,
}

-- The sandbox medical kit refuses a heal (and only plays its deny sound)
-- when its charge is below the amount the patient needs, up to 20 points.
-- Only start a heal the kit can perform; the charge regenerates over time.
local function medkitCharged( ply, medWep, patient )
	if medWep ~= "weapon_medkit" then return true end
	local wep = ply.GetWeapon and ply:GetWeapon( medWep )
	if not ( IsValid( wep ) and wep.Clip1 ) then return true end
	local need = 20
	if IsValid( patient ) and patient.Health and patient.GetMaxHealth then
		need = math.min( need, math.max( patient:GetMaxHealth() - patient:Health(), 1 ) )
	end
	return wep:Clip1() >= need
end

-- Gadget spacing (build 243 report: five beacons on one point, two ammo
-- packs at the spawn). Team-wide caps and minimum spacing keep bots from
-- stacking the same deployable.
local BOT_GADGET_RULES = {
	contention_respawn_beacon = { teamCap = 2, spacing = 1600 },
	contention_ammo_crate = { teamCap = 3, spacing = 1200 },
}
local BOT_BASE_KEEPOUT = 1200 -- no ammo pack this close to the team's base spawn

function CON.Bots.GadgetRoom( teamId, class, pos )
	local rule = BOT_GADGET_RULES[ class ]
	if not rule or not ( ents and ents.FindByClass ) then return true end
	local count = 0
	for _, e in ipairs( ents.FindByClass( class ) ) do
		if IsValid( e ) and e.GetNWInt and e:GetNWInt( "con_owner", 0 ) == teamId then
			count = count + 1
			if count >= rule.teamCap then return false end
			if pos and e:GetPos():Distance( pos ) < rule.spacing then return false end
		end
	end
	return true
end

function CON.Bots.NearTeamBase( teamId, pos, radius )
	for _, sp in ipairs( CON.Register and CON.Register.spawn or {} ) do
		if IsValid( sp ) and sp:GetNWInt( "con_team", 0 ) == teamId
			and sp:GetPos():Distance( pos ) < radius then
			return true
		end
	end
	return false
end

-- Another living enemy within 260 units of the target position.
local function enemyClusterAt( ply, target, tPos )
	for _, other in ipairs( player.GetAll() ) do
		if IsValid( other ) and other ~= target and other:Alive() and CON.IsCombatTeam( other:Team() )
			and other:Team() ~= ply:Team() and dist2( other:GetPos(), tPos ) < 260 * 260 then
			return true
		end
	end
	return false
end

-- Support strike sites (build 247 report: bots called headcrab shells on
-- freshly captured friendly points and on their own base while nobody was
-- attacking them). A strike site needs a living enemy close by; without one
-- it must not be the team's base, a point the team holds, or a spot where
-- teammates stand. With an enemy present, teammates in the blast are still
-- refused. The same rule checks the aimed point before the throw and the
-- real landing point afterwards, so a throw that hits a ceiling and drops at
-- the bot's feet is cancelled too.
local STRIKE_ENEMY_RADIUS = 900
local STRIKE_BASE_RADIUS = 1500
local STRIKE_FRIENDLY_RADIUS = 450
local STRIKE_DANGER_CLOSE = 300

local function enemyNearPosition( teamId, pos, radius )
	local r2 = radius * radius
	for _, other in ipairs( player.GetAll() ) do
		if IsValid( other ) and other:Alive() and CON.IsCombatTeam( other:Team() )
			and other:Team() ~= teamId and dist2( other:GetPos(), pos ) < r2 then
			return true
		end
	end
	for veh in pairs( CON.Vehicles.Live ) do
		if IsValid( veh ) then
			local owner = veh:GetNWInt( "con_owner", 0 )
			if CON.IsCombatTeam( owner ) and owner ~= teamId and dist2( veh:GetPos(), pos ) < r2 then
				return true
			end
		end
	end
	return false
end

function CON.Bots.StrikeSiteValid( ply, pos )
	if not ( IsValid( ply ) and pos ) then return false end
	local myTeam = ply:Team()
	if enemyNearPosition( myTeam, pos, STRIKE_ENEMY_RADIUS ) then
		return not friendlyNearPosition( ply, pos, STRIKE_DANGER_CLOSE )
	end
	if CON.Bots.NearTeamBase( myTeam, pos, STRIKE_BASE_RADIUS ) then return false end
	if friendlyNearPosition( ply, pos, STRIKE_FRIENDLY_RADIUS ) then return false end
	local radius = CON.GetConfig( "CaptureRadius", 300 ) * 1.5
	for _, cp in ipairs( CON.GetCapturePoints and CON.GetCapturePoints() or {} ) do
		if IsValid( cp ) and cp:GetNWInt( "con_owner", 0 ) == myTeam
			and dist2( cp:GetPos(), pos ) < radius * radius then
			return false
		end
	end
	return true
end

-- Where a bot would call support: a visible enemy player or enemy vehicle,
-- or an enemy-held capture point (never a neutral one, and never one the
-- bot's own team is taking, which would be friendly by the time the call
-- lands).
function CON.Bots.SupportStrikePos( ply, target, cp )
	local myTeam = ply:Team()
	local pos
	if IsValid( target ) and ( target:IsPlayer() or CON.Vehicles.Live[ target ] ) then
		pos = targetPosition( target )
	elseif IsValid( cp ) then
		local owner = cp:GetNWInt( "con_owner", 0 )
		local takingIt = cp:GetNWInt( "con_capturing", 0 ) == myTeam and cp:GetNWFloat( "con_progress", 0 ) > 0
		if CON.IsCombatTeam( owner ) and owner ~= myTeam and not takingIt then pos = cp:GetPos() end
	end
	if pos and CON.Bots.StrikeSiteValid( ply, pos ) then return pos end
	return nil
end

local function lowOnReserveAmmo( ply )
	if not ( ply.GetWeapons and ply.GetAmmoCount ) then return false end
	for _, wep in ipairs( ply:GetWeapons() ) do
		if IsValid( wep ) and wep.ContentionGun and wep.GetPrimaryAmmoType then
			local at = wep:GetPrimaryAmmoType()
			if type( at ) == "number" and at >= 0 and ply:GetAmmoCount( at ) < 45 then
				return true
			end
		end
	end
	return false
end

function CON.Bots.UpdateGadgets( ply, state )
	local now = CurTime()
	local myTeam = ply:Team()
	local pos = ply:GetPos()
	local cp = state.goalEnt
	local target = state.target
	local closeThreat = closeEnemyThreat( ply, target, 250 )

	-- Consumable kits strip themselves only after the server accepted the
	-- action. Stop holding the button as soon as that happens; the weapon
	-- reports the real world position for the callout.
	if state.fireKit and state.kitConsumable and state.kitWeapon
		and not ( ply.HasWeapon and ply:HasWeapon( state.kitWeapon ) ) then
		clearKitState( state )
		selectBestCombatWeapon( ply, target )
		return
	end

	-- A frag is spent once its grenade count drops; switch back shortly
	-- after so the throw animation finishes.
	if state.fireKit and state.kitWeapon == "weapon_frag" and state.kitAmmoStart
		and ply.GetAmmoCount and ply:GetAmmoCount( "Grenade" ) < state.kitAmmoStart then
		state.kitAmmoStart = nil
		state.kitSwapAt = math.min( state.kitSwapAt or now, now + 0.6 )
	end

	-- Maintain active beam gadgets (medkit / welder) until target is restored or threat closes in.
	if state.kitAction == "heal_beam" or state.kitAction == "weld_beam" then
		local beamTarget = state.kitTarget
		local expired = state.kitSwapAt and now > state.kitSwapAt
		local validBeam = IsValid( beamTarget ) and not expired and not closeThreat
			and ply:HasWeapon( state.kitWeapon )
		if validBeam then
			if state.kitAction == "heal_beam" then
				local alive = ( not beamTarget.Alive ) or beamTarget:Alive()
				local maxHp = beamTarget.GetMaxHealth and beamTarget:GetMaxHealth() or 100
				local curHp = beamTarget.Health and beamTarget:Health() or maxHp
				validBeam = alive and curHp < maxHp and pos:Distance( beamTarget:GetPos() ) <= 340
			else
				local hullStub = beamTarget.GetNWEntity and beamTarget:GetNWEntity( "con_vehicle" ) or nil
				local checkEnt = ( IsValid( hullStub ) and CON.Vehicles.Live[ hullStub ] ) and hullStub or beamTarget
				if CON.Vehicles.Live[ checkEnt ] then
					local hp = checkEnt:GetNWFloat( "con_vhp", 1 )
					local maxHp = checkEnt:GetNWFloat( "con_vhpmax", 1 )
					validBeam = hp < maxHp and pos:Distance( beamTarget:GetPos() ) <= 340
				else
					local maxHp = beamTarget.GetMaxHealth and beamTarget:GetMaxHealth() or 350
					local curHp = beamTarget.Health and beamTarget:Health() or maxHp
					validBeam = curHp < maxHp and pos:Distance( beamTarget:GetPos() ) <= 340
				end
			end
		end
		if validBeam then
			if ply.SelectWeapon then ply:SelectWeapon( state.kitWeapon ) end
			state.kitMoveTarget = beamTarget:GetPos()
			state.kitAimPos = beamTarget.WorldSpaceCenter and beamTarget:WorldSpaceCenter() or ( beamTarget:GetPos() + Vector( 0, 0, 36 ) )
			return
		end
		clearKitState( state )
		selectBestCombatWeapon( ply, target )
		return
	end

	if state.kitSwapAt and now > state.kitSwapAt then
		clearKitState( state )
		selectBestCombatWeapon( ply, target )
		return
	end
	if state.fireKit or state.kitSwapAt then return end

	-- Continuous reactive checks (medic, welder, stimulant, low-ammo callout)
	if not closeThreat and ( ply:HasWeapon( "weapon_medkit" ) or ply:HasWeapon( "contention_medkit" ) ) then
		local medWep = ply:HasWeapon( "weapon_medkit" ) and "weapon_medkit" or "contention_medkit"
		local patient = findWoundedTeammate( ply, 300 )
		local charged = medkitCharged( ply, medWep, patient )
		if IsValid( patient ) and charged then
			if startKitUse( ply, state, medWep, "heal_beam", 6.0, {
				target = patient,
				moveTarget = patient:GetPos(),
				reach = HEAL_REACH[ medWep ],
				aimPos = patient.WorldSpaceCenter and patient:WorldSpaceCenter() or ( patient:GetPos() + Vector( 0, 0, 40 ) ),
			} ) then
				if CON.VoiceEvent then CON.VoiceEvent( ply, "heal" ) end
				CON.Bots.Callout( ply, "heal", "Healing " .. ( patient.Nick and patient:Nick() or "teammate" ) .. "!", true )
				return
			end
		elseif not IsValid( patient ) and medWep == "weapon_medkit" and medkitCharged( ply, medWep, ply )
			and ( ply:Health() or 100 ) <= ( ply:GetMaxHealth() or 100 ) * 0.55 and not IsValid( target ) then
			if startKitUse( ply, state, medWep, "heal_beam", 3.5, {
				target = ply,
				aimPos = pos + Vector( 0, 0, 36 ),
				useSecondary = ( medWep == "weapon_medkit" ),
			} ) then
				return
			end
		end
	end

	if not closeThreat and ply:HasWeapon( "contention_welder" ) then
		local weldTarget = findDamagedWeldTarget( ply, 300 )
		if IsValid( weldTarget ) then
			if startKitUse( ply, state, "contention_welder", "weld_beam", 5.0, {
				target = weldTarget,
				moveTarget = weldTarget:GetPos(),
				aimPos = weldTarget.WorldSpaceCenter and weldTarget:WorldSpaceCenter() or ( weldTarget:GetPos() + Vector( 0, 0, 32 ) ),
			} ) then
				CON.Bots.Callout( ply, "repair", "Welding friendly hardware!", true )
				return
			end
		end
	end

	-- Periodic tactical gadget deployment
	if now < state.nextSpecial then
		selectBestCombatWeapon( ply, target )
		return
	end
	state.nextSpecial = now + math.Rand( 6, 12 )

	local maxHp = ply.GetMaxHealth and ply:GetMaxHealth() or 100
	local hpFrac = ( ply.Health and ply:Health() or maxHp ) / math.max( maxHp, 1 )
	local capRadius = CON.GetConfig( "CaptureRadius", 300 )
	local nearGoal = IsValid( cp ) and cp:GetPos():Distance( pos ) < capRadius * 1.3

	-- 1. Assault Stimulant: burst speed & reload boost when pushing, fighting, or low HP
	if ply:HasWeapon( "contention_stim" ) and not ply:GetNWBool( "con_stim", false )
		and now >= ( ply.stimReadyAt or 0 ) then
		local pushing = IsValid( cp ) and cp:GetNWInt( "con_owner", 0 ) ~= myTeam and cp:GetPos():Distance( pos ) < 1400
		if hpFrac < 0.50 or IsValid( target ) or pushing then
			if startKitUse( ply, state, "contention_stim", "stim", 0.9 ) then
				return
			end
		end
	end

	-- 2. Support Faction Call-ins: Gunship Smoke, Headcrab Shell, Antlion Bugbait.
	-- The weapon announces the action from the position it really used.
	-- The summon gadgets stay locked for the first minutes of the round, and
	-- the strike site must make sense (CON.Bots.SupportStrikePos).
	local summonOpen = not CON.SummonLockRemaining or CON.SummonLockRemaining() <= 0
	local strikePos = summonOpen and CON.Bots.SupportStrikePos( ply, target, cp ) or nil
	if strikePos then
		local strikeDist = pos:Distance( strikePos )

		-- The throw speed is 900 and source gravity is 600, so a flat throw
		-- reaches about 1350 units. Keep the call inside that range and let
		-- the shell cover the longer shots.
		local airFree = not ( CON.AirSupport and CON.AirSupport.BotCanCall )
			or CON.AirSupport.BotCanCall( myTeam )
		if airFree and ply:HasWeapon( "contention_gunship_smoke" ) and strikeDist >= 300 and strikeDist <= 1200
			and ( not CON.OpenSkyAbove or CON.OpenSkyAbove( strikePos, CON.SKY_CLEAR_GUNSHIP ) ) then
			local smokePitch = CON.Bots.BallisticPitch( ply:EyePos(), strikePos, 900 )
			if smokePitch and startKitUse( ply, state, "contention_gunship_smoke", "throw_arc", 2.0, {
				aimPos = strikePos, consumable = true, throwSpeed = 900,
			} ) then
				return
			end
		end

		-- The headcrab shell is a thrown smoke marker too (build 243).
		local swarmFree = not ( CON.Swarm and CON.Swarm.Saturated ) or not CON.Swarm.Saturated()
		if swarmFree and ply:HasWeapon( "contention_headcrab_shell" ) and strikeDist >= 350 and strikeDist <= 1200
			and ( not CON.OpenSkyAbove or CON.OpenSkyAbove( strikePos, CON.SKY_CLEAR_SHELL ) ) then
			local shellPitch = CON.Bots.BallisticPitch( ply:EyePos(), strikePos, 900 )
			if shellPitch and startKitUse( ply, state, "contention_headcrab_shell", "throw_arc", 2.0, {
				aimPos = strikePos, consumable = true, throwSpeed = 900,
			} ) then
				return
			end
		end

		if ply:HasWeapon( "contention_antlion_pheromone" ) and strikeDist >= 260 and strikeDist <= 1200 then
			local baitPitch = CON.Bots.BallisticPitch( ply:EyePos(), strikePos, 900 )
			if baitPitch and startKitUse( ply, state, "contention_antlion_pheromone", "throw_arc", 2.0, {
				aimPos = strikePos, consumable = true, throwSpeed = 900,
			} ) then
				return
			end
		end
	end

	-- 3. Support Ammunition Crate at the objective, never at the bot's own
	-- spawn. The weapon reports the crate position for the callout.
	local spawnPos = ply.conSpawnPos
	local atSpawn = ( spawnPos and pos:Distance( spawnPos ) < 600 )
		or CON.Bots.NearTeamBase( myTeam, pos, BOT_BASE_KEEPOUT )
	if ply:HasWeapon( "contention_ammo_kit" ) and not closeThreat and not atSpawn
		and CON.Bots.GadgetRoom( myTeam, "contention_ammo_crate", pos )
		and ( nearGoal or ( friendlyNearPosition( ply, pos, 450 ) and lowOnReserveAmmo( ply ) ) ) then
		if startKitUse( ply, state, "contention_ammo_kit", "place_ground", 2.0, {
			aimPos = pos, consumable = true,
		} ) then
			return
		end
	end

	-- 4. Engineer Turret Kit near capture points
	if nearGoal and not closeThreat and ply:HasWeapon( "contention_turret_kit" )
		and ply:GetNWInt( "con_turrets", 0 ) < CON.GetConfig( "MaxTurretsPerPlayer", 2 ) then
		local nearbyT = false
		if ents and ents.FindByClass then
			for _, t in ipairs( ents.FindByClass( "npc_turret_floor" ) ) do
				if t:GetNWInt( "con_owner", 0 ) == myTeam and t:GetPos():Distance( pos ) < 500 then
					nearbyT = true
				end
			end
		end
		if not nearbyT then
			local facePos = IsValid( target ) and targetPosition( target ) or nil
			if startKitUse( ply, state, "contention_turret_kit", "place_ground", 2.0, {
				aimPos = facePos, consumable = true,
			} ) then
				return
			end
		end
	end

	-- 5. Sniper Respawn Beacon near objectives or flanks
	-- Beacons go forward of the objective's approach, not on top of it, and
	-- only where no teammate beacon already covers the area.
	local cpDist = IsValid( cp ) and cp:GetPos():Distance( pos ) or nil
	if cpDist and cpDist > 350 and cpDist < 1100 and not closeThreat
		and ply:HasWeapon( "contention_beacon_kit" ) and math.random( 2 ) == 1
		and not CON.Bots.NearTeamBase( myTeam, pos, BOT_BASE_KEEPOUT )
		and CON.Bots.GadgetRoom( myTeam, "contention_respawn_beacon", pos ) then
		if startKitUse( ply, state, "contention_beacon_kit", "place_ground", 2.0, {
			consumable = true,
		} ) then
			return
		end
	end

	-- 6. Frag Grenade against enemies, cover threats, or contested objectives
	if ply:HasWeapon( "weapon_frag" ) and ply.GetAmmoCount and ply:GetAmmoCount( "Grenade" ) > 0 then
		local nadeTarget = nil
		if IsValid( target ) then
			nadeTarget = targetPosition( target )
		elseif state.lastThreatPos and now < ( state.lastThreatUntil or 0 ) then
			nadeTarget = state.lastThreatPos
		elseif IsValid( cp ) and cp:GetNWInt( "con_owner", 0 ) ~= myTeam and cp:GetNWFloat( "con_progress", 0 ) > 0 then
			nadeTarget = cp:GetPos()
		end
		-- Frags are for enemies behind cover and for groups (build 247
		-- report: bots swapped to a frag at point-blank range instead of
		-- shooting). A visible enemy inside FRAG_GUN_RANGE is answered with
		-- the gun; a visible one farther out only draws a frag when another
		-- enemy stands next to it.
		if nadeTarget and IsValid( target ) and canSee( ply, target, nadeTarget ) then
			local seenDist = pos:Distance( nadeTarget )
			if seenDist < 700 or not enemyClusterAt( ply, target, nadeTarget ) then nadeTarget = nil end
		end
		if nadeTarget then
			local nadeDist = pos:Distance( nadeTarget )
			if nadeDist >= 450 and nadeDist <= 1100 and not friendlyNearPosition( ply, nadeTarget, 240 ) then
				-- HL2's frag throws at about 1200 u/s; aim a little short of
				-- that for its drag. The drive releases the pin (see Drive).
				if startKitUse( ply, state, "weapon_frag", "throw_arc", 3.0, { aimPos = nadeTarget, throwSpeed = 1000 } ) then
					return
				end
			end
		end
	end

	selectBestCombatWeapon( ply, target )
end

-- Doors ----------------------------------------------------------------------
local DOOR_CLASSES = {
	func_door = true,
	func_door_rotating = true,
	prop_door_rotating = true,
}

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
		state.lastThreatPos = nil
		state.lastThreatEnt = nil
		state.squadTactics = nil
		state.tacticalRole = nil
		state.lastGoalPoint, state.lastGoalOwner = nil, nil
		state.lastTacticPoint, state.lastTacticRole = nil, nil
		state.crouchUntil, state.nextCrouchAt, state.underFireUntil = 0, 0, 0
		clearKitState( state )
		state.nextDoorScan, state.doorUseAt, state.doorUseDoor, state.blockingDoor = nil, nil, nil, nil
		state.stuckSince, state.stuckYaw, state.stuckAnchor, state.stuckGoal = nil, nil, nil, nil
		state.stuckCount = 0
		CON.Bots.TryQueueElite( ply )
		if CON.BotVehicles then CON.BotVehicles.Reset( ply, state ) end
		return
	end

	state.tacticalReady = true
	local classNow = ( CON.GetEffectiveClassId and CON.GetEffectiveClassId( ply ) ) or ply.conClass or "assault"
	state.isSniper = classNow == "sniper"
	CON.Bots.TryQueueElite( ply )
	state.squadTactics = CON.Bots.GetSquadTactics( ply )
	CON.Bots.UpdateSquadTactics( ply, state )
	state.goalEnt = CON.Bots.GoalPoint( ply, state )
	local role = CON.Bots.GetTacticalRole( ply, state, state.squadTactics )
	if not state.squadTactics and IsValid( state.goalEnt ) then
		local owner = state.goalEnt:GetNWInt( "con_owner", 0 )
		if owner == ply:Team() and state.goalEnt:GetNWFloat( "con_progress", 0 ) <= 0 then
			role = "defend"
		end
	end
	if role ~= state.tacticalRole then
		state.crouchUntil, state.nextCrouchAt = 0, 0
	end
	state.tacticalRole = role
	CON.Bots.UpdateTacticalGoal( ply, state )
	if CON.BotVehicles and CON.BotVehicles.Update( ply, state ) then return end
	CON.Bots.UpdatePath( ply, state )

	local prevTarget = state.target
	state.target = CON.Bots.FindTarget( ply )
	if IsValid( state.target ) and state.target ~= prevTarget then
		state.lastThreatPos = targetPosition( state.target )
		state.lastThreatUntil = CurTime() + 4
		if CON.VoiceEvent then CON.VoiceEvent( ply, "enemy" ) end
		if state.target:IsPlayer() and IsValid( state.goalEnt )
			and state.goalEnt:GetPos():Distance( ply:GetPos() ) < 700 then
			CON.Bots.Callout( ply, "contact", "Contact near " .. pointLabel( state.goalEnt ) .. "!", true )
		end
	elseif not IsValid( state.target ) and lowOnReserveAmmo( ply ) and friendlyNearPosition( ply, ply:GetPos(), 600 ) then
		if CON.VoiceEvent then CON.VoiceEvent( ply, "needammo" ) end
	end

	CON.Bots.UpdateGadgets( ply, state )
end

-- Damage reaction & ambush awareness ----------------------------------------
hook.Add( "PostEntityTakeDamage", "contention_bot_damage_react", function( victim, dmg, took )
	if not took or not IsValid( victim ) or not victim:IsPlayer() then return end
	local state = CON.Bots.bots[ victim ]
	if not state or not victim:Alive() then return end

	local attacker = dmg and dmg.GetAttacker and dmg:GetAttacker() or nil
	if IsValid( attacker ) and attacker ~= victim and eligibleTarget( victim, attacker ) then
		state.underFireUntil = CurTime() + 2.5
		local tPos = targetPosition( attacker )
		state.lastThreatPos = tPos
		state.lastThreatEnt = attacker
		state.lastThreatUntil = CurTime() + 4.5
		state.nextThink = math.min( state.nextThink or 0, CurTime() + 0.05 )
		if not IsValid( state.target ) and victim.EyePos and victim.SetEyeAngles then
			local ang = ( tPos - victim:EyePos() ):Angle()
			state.aimAng = ang
			victim:SetEyeAngles( ang )
		end
	end

	local maxHp = victim.GetMaxHealth and victim:GetMaxHealth() or 100
	if ( victim:Health() or maxHp ) <= maxHp * 0.35 then
		if friendlyNearPosition( victim, victim:GetPos(), 700 ) and CON.VoiceEvent then
			CON.VoiceEvent( victim, "needmedic" )
		end
		if IsValid( state.goalEnt ) then
			CON.Bots.Callout( victim, "under_fire", "Taking heavy fire near " .. pointLabel( state.goalEnt ) .. ", falling back!", true )
		end
	end
end )

-- Scripted weapons (SWEPs) with a non-automatic attack need a fresh press per
-- shot: the medical kit, the ammunition pack, the beacon and turret kits.
-- Engine weapons such as the frag grenade read the held button, and the
-- grenade throws on release, so those keep the button held.
function CON.Bots.KitNeedsTap( wep, secondary )
	if not IsValid( wep ) then return false end
	if not ( wep.IsScripted and wep:IsScripted() ) then return false end
	local attack = secondary and wep.Secondary or wep.Primary
	return not ( type( attack ) == "table" and attack.Automatic )
end

-- Line-of-sight results reused for a few commands (build 247 performance
-- pass): the fire check traced every command for every bot with a target.
local SEE_TTL = 0.1
function CON.Bots.CachedSee( ply, state, target, tPos )
	local now = CurTime()
	if state.seeTarget == target and now < ( state.seeUntil or 0 ) and now >= ( state.seeAt or 0 ) then
		return state.seeResult
	end
	state.seeTarget, state.seeAt, state.seeUntil = target, now, now + SEE_TTL
	state.seeResult = canSee( ply, target, tPos )
	return state.seeResult
end

-- Vehicles the bot walks into (build 247 report: bots got stuck on freshly
-- spawned vehicles while walking their route). The brush-only slide trace
-- does not see vehicles, so a hull ahead bends the walk direction around it.
local VEHICLE_AVOID_PAD = 70
function CON.Bots.VehicleAvoidance( pos, fwd )
	local steer
	for veh in pairs( CON.Vehicles.Live ) do
		if IsValid( veh ) then
			local center = veh.WorldSpaceCenter and veh:WorldSpaceCenter() or veh:GetPos()
			local radius = ( veh.BoundingRadius and veh:BoundingRadius() or 150 ) * 0.75 + VEHICLE_AVOID_PAD
			local dx, dy = center.x - pos.x, center.y - pos.y
			local d2 = dx * dx + dy * dy
			if d2 < radius * radius and math.abs( center.z - pos.z ) < 160 then
				local d = math.sqrt( d2 ) + 0.0001
				local toVeh = Vector( dx / d, dy / d, 0 )
				if toVeh:Dot( fwd ) > 0.1 then
					local tangent = Vector( -toVeh.y, toVeh.x, 0 )
					if tangent:Dot( fwd ) < 0 then tangent = -tangent end
					local push = tangent * 1.3 - toVeh * 0.6
					steer = steer and ( steer + push ) or push
				end
			end
		end
	end
	return steer
end

-- Per-command driving -------------------------------------------------------
function CON.Bots.Drive( ply, cmd )
	local state = CON.Bots.bots[ ply ]
	cmd:ClearButtons()
	cmd:ClearMovement()
	if CON.RoundStartMovementLocked and CON.RoundStartMovementLocked() then
		if state then
			state.stuckSince, state.stuckYaw, state.stuckAnchor = nil, nil, nil
			state.stuckCount = 0
		end
		return
	end
	if not state or not ply:Alive() then return end

	if CON.BotVehicles then
		if ply:InVehicle() then
			CON.BotVehicles.Drive( ply, cmd, state )
			return
		elseif state.vehicleApproach then
			if CON.BotVehicles.DriveApproach( ply, cmd, state ) then return end
		end
	end

	local pos = ply:GetPos()
	local arrived = false
	if state.path and state.pathAt >= #state.path and #state.path > 0 then
		arrived = pos:Distance( state.path[ #state.path ] ) < 48
	end

	local dtAim = 0.45
	local eye = ply:EyePos()
	local dirAng = nil
	local wantFire = false
	local wantCrouch = false
	local tPos = nil

	if state.target and not eligibleTarget( ply, state.target ) then state.target = nil end

	-- Gadget aiming overrides normal target/path look while executing a kit action.
	if state.fireKit and state.kitAction then
		if state.kitAction == "place_ground" then
			local faceYaw = state.aimAng and state.aimAng.yaw or 0
			if state.kitAimPos then
				faceYaw = ( state.kitAimPos - eye ):Angle().yaw
			end
			dirAng = Angle( 48, faceYaw, 0 )
			state.aimAng = dirAng
		elseif state.kitAction == "throw_arc" and state.kitAimPos then
			local baseAng = ( state.kitAimPos - eye ):Angle()
			local arcPitch = state.kitThrowSpeed
				and CON.Bots.BallisticPitch( eye, state.kitAimPos, state.kitThrowSpeed )
			if not arcPitch then
				local dist = eye:Distance( state.kitAimPos )
				arcPitch = -math.min( math.max( dist / 65, 6 ), 24 )
			end
			dirAng = Angle( arcPitch, baseAng.yaw, 0 )
			state.aimAng = dirAng
		elseif state.kitAimPos then
			dirAng = ( state.kitAimPos - eye ):Angle()
			state.aimAng = dirAng
		end
	elseif IsValid( state.target ) then
		local tEnt = state.target
		tPos = targetPosition( tEnt )
		dirAng = ( tPos - eye ):Angle()
		if eye:Distance( tPos ) < 500 then
			state.aimAng = dirAng
		else
			state.aimAng = LerpAngle( dtAim, state.aimAng, dirAng )
		end
	else
		if state.path and state.pathAt <= #state.path and not arrived then
			local wp = state.path[ state.pathAt ]
			dirAng = ( wp - eye ):Angle()
		else
			dirAng = state.aimAng
		end
		state.aimAng = LerpAngle( dtAim, state.aimAng, dirAng )
	end
	cmd:SetViewAngles( state.aimAng )
	ply:SetEyeAngles( state.aimAng )

	-- fire condition
	if not state.fireKit and IsValid( state.target ) and tPos then
		local dYaw = math.abs( math.AngleDifference( state.aimAng.yaw, dirAng.yaw ) )
		local dPitch = math.abs( math.AngleDifference( state.aimAng.pitch, dirAng.pitch ) )
		local wep = ply:GetActiveWeapon()
		local maxRange = 2400
		local distToTarget = eye:Distance( tPos )
		if IsValid( wep ) then
			local wepClass = wep:GetClass()
			if wepClass == "contention_sniper"
				or wepClass == "weapon_crossbow" then maxRange = 2600 end
		end
		-- Snipers wait for a settled aim; everyone else fires inside the
		-- looser cone.
		local yawCone, pitchCone = 12, 10
		if state.isSniper then yawCone, pitchCone = 4, 4 end
		if dYaw < yawCone and dPitch < pitchCone and distToTarget < maxRange and CON.Bots.CachedSee( ply, state, state.target, tPos ) then
			wantFire = true
			if state.tacticalReady then
				wantCrouch = CON.Bots.ShouldCrouch( state, CurTime(), distToTarget, arrived )
			end
		end
	end
	state.fire = wantFire

	-- movement toward path (or toward heal/weld target when active)
	local moveTarget = nil
	local jumpLeg = false
	local function advanceWaypoint()
		state.pathAt = math.min( state.pathAt + 1, #state.path )
		moveTarget = state.path[ state.pathAt ]
		jumpLeg = ( state.pathJumps and state.pathJumps[ state.pathAt ] ) or false
	end
	if state.kitMoveTarget and ( state.kitAction == "heal_beam" or state.kitAction == "weld_beam" ) then
		if pos:Distance( state.kitMoveTarget ) > ( state.kitReach or 145 ) then
			moveTarget = state.kitMoveTarget
			arrived = false
		else
			arrived = true
		end
	elseif state.path and state.pathAt <= #state.path then
		moveTarget = state.path[ state.pathAt ]
		jumpLeg = ( state.pathJumps and state.pathJumps[ state.pathAt ] ) or false

		if jumpLeg then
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

	-- Planting and throwing need a stable launch point. Beam gadgets still
	-- approach their patient or repair target.
	if state.fireKit and state.kitAction ~= "heal_beam" and state.kitAction ~= "weld_beam" then
		moveTarget = nil
		jumpLeg = false
	end

	-- Combat tactical movement (strafing, range spacing, low-HP retreat)
	local combatVector = nil
	state.sniperHold = nil
	if state.tacticalReady and IsValid( state.target ) and tPos and not state.fireKit then
		local now = CurTime()
		if now >= ( state.nextStrafeFlip or 0 ) then
			state.strafeDir = -( state.strafeDir or 1 )
			state.nextStrafeFlip = now + math.Rand( 0.8, 1.4 )
		end
		local toEnemy = Vector( tPos.x - pos.x, tPos.y - pos.y, 0 )
		local enemyDist = toEnemy:Length()
		if enemyDist > 1 then
			local toEnemyNorm = toEnemy * ( 1 / enemyDist )
			local sideVec = Vector( -toEnemyNorm.y, toEnemyNorm.x, 0 ) * ( state.strafeDir or 1 )
			if util and util.TraceLine and MASK_SOLID_BRUSHONLY and now >= ( state.nextStrafeTrace or 0 ) then
				state.nextStrafeTrace = now + 0.2
				local strafeTr = util.TraceLine( {
					start = pos + Vector( 0, 0, 36 ),
					endpos = pos + Vector( 0, 0, 36 ) + sideVec * 64,
					filter = ply,
					mask = MASK_SOLID_BRUSHONLY,
				} )
				if strafeTr.Hit then
					state.strafeDir = -( state.strafeDir or 1 )
					sideVec = -sideVec
				end
			end

			local maxHp = ply.GetMaxHealth and ply:GetMaxHealth() or 100
			local lowHp = ( ply.Health and ply:Health() or maxHp ) <= maxHp * 0.35
			local wep = ply:GetActiveWeapon()
			local wepClass = IsValid( wep ) and wep.GetClass and wep:GetClass() or ""

			local sniperGun = wepClass == "contention_sniper" or wepClass == "weapon_crossbow"
			if lowHp and enemyDist < 950 then
				combatVector = ( -toEnemyNorm + sideVec * 0.65 ):GetNormalized()
			elseif sniperGun and enemyDist < 700 then
				combatVector = ( -toEnemyNorm + sideVec * 0.75 ):GetNormalized()
			elseif state.isSniper and sniperGun then
				-- Overwatch: stop, settle, shoot. No strafing at range.
				state.sniperHold = true
			elseif wepClass == "contention_shotgun" and enemyDist > 320 then
				combatVector = ( toEnemyNorm + sideVec * 0.45 ):GetNormalized()
			elseif arrived then
				combatVector = sideVec
			end
		end
	end

	-- A sniper engaging at range holds its ground and crouches instead of
	-- walking on toward the objective.
	if state.sniperHold and not combatVector then
		moveTarget = nil
		if IN_DUCK and ply:OnGround() and wantFire then wantCrouch = true end
	end

	if ( moveTarget and not arrived ) or combatVector then
		local desired = combatVector
		if moveTarget and not arrived then
			local doorDir = Vector( moveTarget.x - pos.x, moveTarget.y - pos.y, 0 )
			if doorDir:LengthSqr() < 0.01 then
				doorDir = Angle( 0, state.aimAng.yaw, 0 ):Forward()
			else
				doorDir:Normalize()
			end
			tryOpenDoor( ply, state, doorDir )

			cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )

			if jumpLeg and ply:OnGround() and CurTime() > ( state.jumpCd or 0 ) then
				local jdx, jdy = moveTarget.x - pos.x, moveTarget.y - pos.y
				local d2 = jdx * jdx + jdy * jdy
				if d2 < 130 * 130 then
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

			local fwd = Vector( moveTarget.x - pos.x, moveTarget.y - pos.y, 0 ):GetNormalized()
			-- The wall-slide probe is reused for one following command
			-- inside a tenth of a second (performance pass: half the
			-- per-command traces); the walk direction barely changes.
			local nowSlide = CurTime()
			local slideHit, slideNormal = state.slideHit, state.slideNormal
			state.slideReuse = ( state.slideReuse or 0 ) + 1
			if state.slideReuse > 1 or nowSlide >= ( state.nextSlideTrace or 0 )
				or nowSlide < ( state.slideTraceAt or 0 ) then
				state.slideReuse = 0
				state.slideTraceAt, state.nextSlideTrace = nowSlide, nowSlide + 0.1
				local slideTr = util.TraceLine( {
					start = pos + Vector( 0, 0, 44 ),
					endpos = pos + Vector( 0, 0, 44 ) + fwd * 92,
					filter = ply,
					mask = MASK_SOLID_BRUSHONLY,
				} )
				slideHit, slideNormal = slideTr.Hit, slideTr.HitNormal
				state.slideHit, state.slideNormal = slideHit, slideNormal
			end
			local pathDesired = fwd
			if slideHit and slideNormal and not jumpLeg then
				local tangent = slideNormal:Cross( Vector( 0, 0, 1 ) )
				if tangent:LengthSqr() > 0.01 then
					tangent:Normalize()
					if tangent:Dot( fwd ) < 0 then tangent = -tangent end
					pathDesired = ( fwd + tangent ):GetNormalized()
				end
			end
			local around = CON.Bots.VehicleAvoidance( pos, fwd )
			if around then
				pathDesired = ( pathDesired + around ):GetNormalized()
			end
			if desired then
				desired = ( pathDesired * 0.7 + desired * 0.65 ):GetNormalized()
			else
				desired = pathDesired
			end
		end

		local view = Angle( 0, math.NormalizeAngle( state.aimAng.yaw ), 0 )
		local speed = ply:GetRunSpeed() or 400
		cmd:SetForwardMove( desired:Dot( view:Forward() ) * speed )
		cmd:SetSideMove( desired:Dot( view:Right() ) * speed )
	end

	if wantCrouch and IN_DUCK and ply:OnGround() then
		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_DUCK ) )
	end

	-- weapon handling: reload / kit fire / main fire
	local wep = ply:GetActiveWeapon()
	if IsValid( wep ) then
		if state.fireKit then
			local kitBtn = ( state.kitUseSecondary and IN_ATTACK2 ) and IN_ATTACK2 or IN_ATTACK
			-- A semi-automatic scripted weapon fires once per press. A held
			-- button pressed before the switch or the deploy delay ended
			-- never fires, so tap it instead: down one command, up the next.
			local press = true
			if CON.Bots.KitNeedsTap( wep, state.kitUseSecondary ) then
				state.kitPulse = not state.kitPulse
				press = state.kitPulse
			elseif state.kitWeapon == "weapon_frag" then
				-- HL2's frag pulls the pin while the button is held and only
				-- throws on release (build 243 report: bots held it until
				-- the kit timed out and switched away with the pin pulled).
				-- Hold for a moment once the frag is out, then let go.
				if wep:GetClass() ~= "weapon_frag" then
					press = false
				else
					state.kitHoldStart = state.kitHoldStart or CurTime()
					press = CurTime() - state.kitHoldStart < CON.Bots.FRAG_HOLD
				end
			end
			if press then cmd:SetButtons( bit.bor( cmd:GetButtons(), kitBtn ) ) end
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

	-- Stuck handling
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

		if not state.stuckYaw then
			state.stuckYaw = state.aimAng.yaw + math.Rand( -150, 150 )
			state.stuckUntil = CurTime() + 1.1
		end

		local breakAng = Angle( 0, state.stuckYaw, 0 )
		state.aimAng = LerpAngle( 0.4, state.aimAng, breakAng )
		cmd:SetViewAngles( state.aimAng )
		ply:SetEyeAngles( state.aimAng )
		cmd:SetForwardMove( ply:GetRunSpeed() or 400 )
		cmd:SetSideMove( 0 )
		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )
		if stuckFor > 0.8 then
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
				doHop = sd > 20 and not chestTr.Hit
			end
			if doHop then
				cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_JUMP ) )
			end
		end

		if CurTime() >= state.stuckUntil then
			state.stuckYaw = nil
		end

		if stuckFor > 6 then
			state.stuckSince = CurTime()
			state.stuckAnchor = Vector( pos.x, pos.y, pos.z )
			state.stuckCount = state.stuckCount + 1

			state.path = nil
			state.pathIdent = nil

			if state.stuckCount >= 3 then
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