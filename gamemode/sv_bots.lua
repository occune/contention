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

-- Squared distance on plain coordinates (works on any vector-like value).
local function dist2( a, b )
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return dx * dx + dy * dy + dz * dz
end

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
	local nearR2 = ( captureRadius * 1.4 ) * ( captureRadius * 1.4 )
	local cpPos = {}
	for i, cp in ipairs( points ) do
		if IsValid( cp ) then cpPos[ i ] = cp:GetPos() end
	end
	for _, entry in ipairs( CON.Bots.TeamSnapshot( myTeam ) ) do
		if entry.ply ~= ply then
			local mPos = entry.pos
			for i, cp in ipairs( points ) do
				if cpPos[ i ] and dist2( mPos, cpPos[ i ] ) < nearR2 then
					friendlyNear[ cp ] = ( friendlyNear[ cp ] or 0 ) + 1
				end
			end
		end
	end

	local classId = ply.conClass or "assault"

	-- Snipers spread over the objectives (build 248 report: the snipers of a
	-- team bunched up). Every other sniper bot already overwatching a point
	-- makes it less attractive to the next one.
	local snipersOn = nil
	if classId == "sniper" then
		snipersOn = {}
		for other, st in pairs( CON.Bots.bots ) do
			if other ~= ply and st.isSniper and IsValid( st.goalEnt ) and IsValid( other )
				and other.Team and other:Team() == myTeam then
				snipersOn[ st.goalEnt ] = ( snipersOn[ st.goalEnt ] or 0 ) + 1
			end
		end
	end

	for _, cp in ipairs( points ) do
		if IsValid( cp ) then
			local owner = cp:GetNWInt( "con_owner", 0 )
			local progress = cp:GetNWFloat( "con_progress", 0 )
			local score = cp:GetPos():Distance( pos ) + ( friendlyNear[ cp ] or 0 ) * 280
				+ ( snipersOn and ( snipersOn[ cp ] or 0 ) * 650 or 0 )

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

function CON.Bots.InvalidateNPCList() npcListAt = -math.huge end

-- Team snapshot (build 248 performance pass). Separation, line-of-fire
-- clearance, objective crowding, the medic search and the sniper spacing all
-- need "where are my living teammates". One pass over the player list is
-- shared for SNAPSHOT_TICKS server ticks instead of every bot walking
-- player.GetAll() and calling Alive/Team/GetPos on everyone several times a
-- think. Outside the engine (the offline tests) there is no tick counter and
-- the snapshot is rebuilt on every call, so a mocked move is never stale.
local SNAPSHOT_TICKS = 4
local teamSnapshot = { tick = nil, byTeam = {} }
function CON.Bots.TeamSnapshot( teamId )
	local tick = engine and engine.TickCount and engine.TickCount() or nil
	local cached = teamSnapshot.tick
	if not ( tick and cached and tick >= cached and tick - cached < SNAPSHOT_TICKS ) then
		local byTeam = {}
		for _, p in ipairs( player.GetAll() ) do
			if IsValid( p ) and p.Alive and p:Alive() and p.Team and p.GetPos then
				local t = p:Team()
				local list = byTeam[ t ]
				if not list then
					list = {}
					byTeam[ t ] = list
				end
				list[ #list + 1 ] = { ply = p, pos = p:GetPos() }
			end
		end
		teamSnapshot = { tick = tick, byTeam = byTeam }
	end
	return teamSnapshot.byTeam[ teamId ] or {}
end

-- Personal space (build 248 report: medics and teammates surrounded a
-- wounded friendly and blocked both his view and his movement). Each think a
-- bot sums two pushes and the drive blends them into its walk direction:
--  * separation: every living teammate closer than SEPARATION_RADIUS pushes
--    the bot away, harder the closer he is. Two bots on exactly the same spot
--    split by entity index so they do not mirror each other forever.
--  * line of fire: a teammate who is shooting (a bot with a target, or a human
--    looking that way) owns the lane between his eyes and his aim point. A
--    bot standing inside LINE_OF_FIRE_WIDTH of that lane steps sideways out
--    of it, so friendlies stop body-blocking each other's shots.
-- Medic and patient are exempt from each other's separation push: the
-- medic has to stand next to him, and the patient must not drift away.
local SEPARATION_RADIUS = 84
local LINE_OF_FIRE_WIDTH = 46
local LINE_OF_FIRE_RANGE = 900
local HUMAN_LINE_RANGE = 520
function CON.Bots.PersonalSpace( ply, state )
	if not ( ply.GetPos and ply.Team ) then return nil end
	local pos = ply:GetPos()
	local sx, sy = 0, 0
	local exempt = state and state.kitTarget
	local selfIndex = ply.EntIndex and ply:EntIndex() or 1
	for _, entry in ipairs( CON.Bots.TeamSnapshot( ply:Team() ) ) do
		local mate = entry.ply
		if mate ~= ply then
			local mp = entry.pos
			local dx, dy = pos.x - mp.x, pos.y - mp.y
			local d2 = dx * dx + dy * dy
			local sameFloor = math.abs( pos.z - mp.z ) < 72
			local mateState = CON.Bots.bots[ mate ]
			local healingMe = mateState and mateState.kitAction == "heal_beam" and mateState.kitTarget == ply
			if sameFloor and mate ~= exempt and not healingMe and d2 < SEPARATION_RADIUS * SEPARATION_RADIUS then
				local d = math.sqrt( d2 )
				if d < 1 then
					local a = ( selfIndex * 2.399963 ) % ( math.pi * 2 )
					dx, dy, d = math.cos( a ), math.sin( a ), 1
				end
				local w = 1 - d / SEPARATION_RADIUS
				sx, sy = sx + dx / d * w, sy + dy / d * w
			end
			if sameFloor and d2 < LINE_OF_FIRE_RANGE * LINE_OF_FIRE_RANGE then
				local aimX, aimY, reach = nil, nil, nil
				if mateState then
					if IsValid( mateState.target ) then
						local tp = targetPosition( mateState.target )
						aimX, aimY = tp.x - mp.x, tp.y - mp.y
						reach = math.sqrt( aimX * aimX + aimY * aimY )
					end
				elseif mate.IsBot and not mate:IsBot() and mate.EyeAngles
					and d2 < HUMAN_LINE_RANGE * HUMAN_LINE_RANGE then
					local fwd = mate:EyeAngles():Forward()
					aimX, aimY, reach = fwd.x, fwd.y, HUMAN_LINE_RANGE
					local flat = math.sqrt( aimX * aimX + aimY * aimY )
					if flat > 0.01 then aimX, aimY = aimX / flat * reach, aimY / flat * reach else reach = nil end
				end
				if reach and reach > 1 then
					local ux, uy = aimX / reach, aimY / reach
					local rx, ry = pos.x - mp.x, pos.y - mp.y
					local along = rx * ux + ry * uy
					if along > 24 and along < reach then
						local perp = rx * -uy + ry * ux
						if math.abs( perp ) < LINE_OF_FIRE_WIDTH then
							local sign = perp >= 0 and 1 or -1
							local w = 1.4 * ( 1 - math.abs( perp ) / LINE_OF_FIRE_WIDTH ) + 0.3
							sx, sy = sx + -uy * sign * w, sy + ux * sign * w
						end
					end
				end
			end
		end
	end
	local len2 = sx * sx + sy * sy
	if len2 < 0.0025 then return nil end
	local len = math.sqrt( len2 )
	local scale = math.min( len, 1.5 ) / len
	return Vector( sx * scale, sy * scale, 0 )
end

-- Target search (build 248): candidates are scored first with cheap math
-- and only the best MAX_SIGHT_TRACES of them are traced, nearest score first.
-- The old loop traced every candidate that beat the running best, which in
-- a 24-versus-24 firefight cost a dozen traces per bot per think. The current
-- target gets a small stickiness bonus so a bot does not flick between two
-- enemies at similar range every think.
local MAX_SIGHT_TRACES = 4
local TARGET_STICKINESS = 0.85
function CON.Bots.FindTarget( ply )
	local eye = ply:EyePos()
	local hasRpg = hasLoadedRPG( ply )
	local botState = CON.Bots.bots[ ply ]
	local current = botState and botState.target
	local candidates = {}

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

		if target == current then score = score * TARGET_STICKINESS end
		candidates[ #candidates + 1 ] = { target = target, score = score, pos = pos }
	end

	for _, target in ipairs( player.GetAll() ) do consider( target, 2200, 1 ) end
	for veh in pairs( CON.Vehicles.Live ) do consider( veh, 1400, 1 ) end
	for _, target in ipairs( CON.Bots.NPCList() ) do consider( target, 2200, 0.95 ) end
	if #candidates == 0 then return nil end
	if #candidates > 1 then
		table.sort( candidates, function( a, b ) return a.score < b.score end )
	end
	for i = 1, math.min( #candidates, MAX_SIGHT_TRACES ) do
		local c = candidates[ i ]
		if canSee( ply, c.target, c.pos ) then return c.target end
	end
	return nil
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

-- Ladder links are keyed by the source area's id (build 248). A nav area
-- reached through GetAdjacentAreas is not guaranteed to be the same Lua
-- object as the one GetAllNavAreas returned, so an object key could miss.
local function pushLink( dict, from, to )
	if from == nil or to == nil or from == to then return end
	local okId, fromId = pcall( from.GetID, from )
	if not okId or fromId == nil then return end
	local list = dict[ fromId ] or {}
	table.insert( list, to )
	dict[ fromId ] = list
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

-- Nav area cache (build 248 performance pass). The navmesh does not change
-- during a round, but every A* expansion used to call GetCenter (a new
-- Vector) and GetAdjacentAreas (a new table) on each area it touched, and
-- searched the same corridors again for every bot. Each area's id, center
-- and neighbour list are now read once and kept until the mesh reloads.
-- The search is keyed by area id rather than by the Lua area object, which
-- the engine is free to hand out fresh for the same area.
local navInfoCache = {}
function CON.Bots.ResetNavCache() navInfoCache = {} end

local function navInfo( area )
	if area == nil then return nil end
	local okId, id = pcall( area.GetID, area )
	if not okId or id == nil then return nil end
	local info = navInfoCache[ id ]
	if not info then
		local okC, center = pcall( area.GetCenter, area )
		if not okC or not center then return nil end
		info = { id = id, area = area, center = center }
		navInfoCache[ id ] = info
	end
	return info
end

local function navLinks( info )
	local links = info.links
	if links then return links end
	links = {}
	local okAdj, adjacent = pcall( info.area.GetAdjacentAreas, info.area )
	for _, nb in ipairs( okAdj and adjacent or {} ) do
		local nbInfo = navInfo( nb )
		if nbInfo then links[ #links + 1 ] = nbInfo end
	end
	info.links = links
	return links
end

hook.Add( "OnNavMeshLoad", "contention_bots_nav_ladders", function()
	CON.Bots.ResetNavCache()
	CON.Bots.BuildLadders()
end )

-- Danger map (build 248 pathfinding): where a teammate died recently, the
-- route planner adds DANGER_COST to that area (half to its neighbours) for
-- DANGER_SECONDS, fading out over that time. Bots then prefer a parallel
-- corridor over walking single file into the same killzone, but still take
-- the dangerous way when it is much shorter or the only one. The goal area
-- is never penalised. The route cache key carries a per-team epoch that
-- advances at most every DANGER_EPOCH_SECONDS, so shared routes are rebuilt
-- when the map of danger changes without discarding the cache on every kill.
local DANGER_COST = 900
local DANGER_SECONDS = 30
local DANGER_EPOCH_SECONDS = 5
CON.Bots.Danger = CON.Bots.Danger or {}
local dangerEpoch, dangerEpochAt, dangerDirty = {}, {}, {}

function CON.Bots.MarkDanger( teamId, pos )
	if not ( teamId and pos and navmesh and navmesh.GetNavArea ) then return end
	local okA, area = pcall( navmesh.GetNavArea, pos + Vector( 0, 0, 8 ), 120 )
	local info = okA and navInfo( area ) or nil
	if not info then return end
	local map = CON.Bots.Danger[ teamId ] or {}
	CON.Bots.Danger[ teamId ] = map
	local now = CurTime()
	local expires = now + DANGER_SECONDS
	local function mark( id, cost )
		local entry = map[ id ]
		if entry and entry.expires > now then
			entry.cost = math.min( entry.cost + cost, DANGER_COST * 2 )
			entry.expires = expires
		else
			map[ id ] = { cost = cost, expires = expires }
		end
	end
	mark( info.id, DANGER_COST )
	for _, nb in ipairs( navLinks( info ) ) do mark( nb.id, DANGER_COST * 0.5 ) end
	dangerDirty[ teamId ] = true
end

function CON.Bots.DangerEpoch( teamId )
	local now = CurTime()
	if dangerDirty[ teamId ] and now - ( dangerEpochAt[ teamId ] or -math.huge ) >= DANGER_EPOCH_SECONDS then
		dangerEpoch[ teamId ] = ( dangerEpoch[ teamId ] or 0 ) + 1
		dangerEpochAt[ teamId ] = now
		dangerDirty[ teamId ] = nil
		local map = CON.Bots.Danger[ teamId ]
		if map then
			for id, entry in pairs( map ) do
				if entry.expires <= now then map[ id ] = nil end
			end
		end
	end
	return dangerEpoch[ teamId ] or 0
end

hook.Add( "PlayerDeath", "contention_bot_danger", function( victim )
	if not ( IsValid( victim ) and victim.Team and victim.GetPos ) then return end
	local teamId = victim:Team()
	if not CON.IsCombatTeam( teamId ) then return end
	CON.Bots.MarkDanger( teamId, victim:GetPos() )
end )

hook.Add( "ContentionRoundStart", "contention_bot_danger_reset", function()
	CON.Bots.Danger = {}
	dangerEpoch, dangerEpochAt, dangerDirty = {}, {}, {}
end )

-- A search that expands more areas than this gives up and the bot walks
-- the direct fallback line for a moment. It bounds the worst frame on a
-- huge mesh with an unreachable goal.
local NAV_MAX_EXPANSIONS = 6000

function CON.Bots.NavPath( from, to, goalPos, bans, danger )
	local profileStarted = botProfileClock()
	local expanded = 0
	local function finish( route )
		recordBotNavProfile( profileStarted, expanded, route ~= nil )
		return route
	end

	if not from or not to or not goalPos then return finish( nil ) end
	if from == to then return finish( {} ) end
	if LADDER == nil then CON.Bots.BuildLadders() end
	local fromInfo, toInfo = navInfo( from ), navInfo( to )
	if not fromInfo or not toInfo then return finish( nil ) end
	if fromInfo.id == toInfo.id then return finish( {} ) end
	local toId = toInfo.id

	local open = { { info = fromInfo, f = 0 } }
	local openIdx = { [ fromInfo.id ] = 1 }
	local gScore = { [ fromInfo.id ] = 0 }
	local closed = {}
	local parent = {}
	local nowSearch = CurTime()

	local function siftUp( i )
		while i > 1 do
			local p = math.floor( i * 0.5 )
			if open[ i ].f >= open[ p ].f then break end
			open[ i ], open[ p ] = open[ p ], open[ i ]
			openIdx[ open[ i ].info.id ] = i
			openIdx[ open[ p ].info.id ] = p
			i = p
		end
	end

	local function popMin()
		local top = open[ 1 ]
		local n = #open
		openIdx[ top.info.id ] = nil
		if n == 1 then
			open[ 1 ] = nil
			return top
		end
		open[ 1 ] = open[ n ]
		open[ n ] = nil
		openIdx[ open[ 1 ].info.id ] = 1
		local i = 1
		n = n - 1
		while true do
			local l, r = i * 2, i * 2 + 1
			local best = i
			if l <= n and open[ l ].f < open[ best ].f then best = l end
			if r <= n and open[ r ].f < open[ best ].f then best = r end
			if best == i then break end
			open[ i ], open[ best ] = open[ best ], open[ i ]
			openIdx[ open[ i ].info.id ] = i
			openIdx[ open[ best ].info.id ] = best
			i = best
		end
		return top
	end

	while #open > 0 do
		local node = popMin()
		local cur = node.info
		local curId = cur.id
		expanded = expanded + 1
		if curId == toId then
			local out = {}
			local n = cur
			while n and n.id ~= fromInfo.id do
				out[ #out + 1 ] = n.area
				n = parent[ n.id ]
			end
			local rev = {}
			for i = #out, 1, -1 do rev[ #rev + 1 ] = out[ i ] end
			return finish( rev )
		end
		if expanded > NAV_MAX_EXPANSIONS then return finish( nil ) end
		closed[ curId ] = true

		local curG = gScore[ curId ] or 0
		local curPos = cur.center
		local function relax( nb, viaLadder )
			if nb == nil then return end
			local aId = nb.id
			if closed[ aId ] then return end
			if bans then
				local exp = bans[ curId .. ">" .. aId ]
				if exp and exp > nowSearch then return end
			end
			local aPos = nb.center
			local dx, dy = aPos.x - curPos.x, aPos.y - curPos.y
			if not viaLadder
				and ( aPos.z - curPos.z ) > 40
				and ( dx * dx + dy * dy ) < 14400 then
				return
			end
			local g = curG + curPos:Distance( aPos )
			if danger and aId ~= toId then
				local entry = danger[ aId ]
				if entry and entry.expires > nowSearch then
					g = g + entry.cost * math.min( 1, ( entry.expires - nowSearch ) / DANGER_SECONDS )
				end
			end
			local oldG = gScore[ aId ]
			if oldG == nil or g < oldG then
				gScore[ aId ] = g
				parent[ aId ] = cur
				local f = g + aPos:Distance( goalPos )
				local idx = openIdx[ aId ]
				if idx then
					open[ idx ].f = f
					siftUp( idx )
				else
					local newIdx = #open + 1
					open[ newIdx ] = { info = nb, f = f }
					openIdx[ aId ] = newIdx
					siftUp( newIdx )
				end
			end
		end

		for _, nb in ipairs( navLinks( cur ) ) do
			relax( nb )
		end
		if LADDER and not LADDER_FAILED then
			local upList = LADDER.up[ curId ]
			if upList then
				for _, nb in ipairs( upList ) do relax( navInfo( nb ), true ) end
			end
			local downList = LADDER.down[ curId ]
			if downList then
				for _, nb in ipairs( downList ) do relax( navInfo( nb ), true ) end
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
		-- Routes are shared per team: the danger map is team specific.
		local teamId = ply.Team and ply:Team() or 0
		local danger = CON.Bots.Danger[ teamId ]
		local cacheKey = startId .. ">" .. tostring( endId ) .. ">" .. goalIdent
			.. ">" .. tostring( teamId ) .. ":" .. CON.Bots.DangerEpoch( teamId )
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
			local route = CON.Bots.NavPath( startArea, endArea, goal, state.edgeBans, danger )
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
-- 800..1550 units back from the point, on its own side, with a clear line of
-- sight to the point, and fights from there.
--
-- Build 248 report: the snipers of a team all picked the same perch, since
-- they all searched the same candidate list from the same side of the same
-- point. Now:
--  * a candidate closer than PERCH_SPACING to a perch another sniper of the
--    team holds (or is walking to) is skipped, so snipers fan out along an
--    arc around the objective;
--  * the yaw sweep is mirrored for every other sniper, so two snipers start
--    searching on opposite sides of the approach line;
--  * when no candidate is spaced well enough, the one farthest from the
--    other perches wins rather than the first one in the list;
--  * a perch is kept for PERCH_TTL_MIN..PERCH_TTL_MAX seconds, and a sniper
--    hit on his perch "burns" it: he relocates a second later to a perch at
--    least PERCH_BURN_RADIUS away (shoot and scoot), so the enemy cannot
--    keep a rifle pinned on one window;
--  * a failed search retries after PERCH_RETRY seconds instead of the whole
--    perch lifetime.
local PERCH_DISTANCES = { 1250, 1000, 1550, 800 }
local PERCH_YAWS = { 0, 30, -30, 60, -60, 90, -90 }
local PERCH_TTL_MIN, PERCH_TTL_MAX = 28, 42
local PERCH_RETRY = 6
local PERCH_SPACING = 700
local PERCH_BURN_RADIUS = 500
CON.Bots.PERCH_SPACING = PERCH_SPACING

-- Perches held by the other snipers of the bot's team.
function CON.Bots.TeamPerches( ply )
	local list = {}
	local teamId = ply:Team()
	for other, st in pairs( CON.Bots.bots ) do
		if other ~= ply and st.perchPos and IsValid( other ) and other.Team and other:Team() == teamId
			and ( not other.Alive or other:Alive() ) then
			list[ #list + 1 ] = st.perchPos
		end
	end
	return list
end

function CON.Bots.SniperPerch( ply, state, cp )
	if not ( IsValid( cp ) and navmesh and navmesh.GetNearestNavArea ) then return nil end
	local now = CurTime()
	if state.perchPoint == cp and now < ( state.perchUntil or 0 ) and now >= ( state.perchAt or 0 ) then
		return state.perchPos
	end
	local burned = state.perchBurned or state.perchPos
	state.perchBurned = nil
	state.perchPoint, state.perchAt = cp, now
	state.perchUntil = now + math.Rand( PERCH_TTL_MIN, PERCH_TTL_MAX )
	state.perchPos = nil

	local others = CON.Bots.TeamPerches( ply )
	local base = cp:GetPos()
	local from = ply:GetPos()
	local ax, ay = from.x - base.x, from.y - base.y
	if ax * ax + ay * ay < 1 then ax, ay = 1, 0 end
	local baseYaw = math.deg( math.atan2( ay, ax ) )
	local mirror = ( ( ply.EntIndex and ply:EntIndex() or 1 ) % 2 == 0 ) and -1 or 1
	local eyeTarget = base + Vector( 0, 0, 48 )
	local spacing2 = PERCH_SPACING * PERCH_SPACING
	local burn2 = PERCH_BURN_RADIUS * PERCH_BURN_RADIUS
	local fallback, fallbackGap = nil, -1

	for _, dist in ipairs( PERCH_DISTANCES ) do
		for _, yawOff in ipairs( PERCH_YAWS ) do
			local yaw = math.rad( baseYaw + yawOff * mirror )
			local cand = base + Vector( math.cos( yaw ) * dist, math.sin( yaw ) * dist, 0 )
			local ok, area = pcall( navmesh.GetNearestNavArea, cand, false, 400 )
			if ok and area then
				local okC, spot = pcall( area.GetClosestPointOnArea, area, cand )
				if not okC or not spot then spot = area:GetCenter() end
				if not ( burned and dist2( spot, burned ) < burn2 ) then
					local gap = math.huge
					for _, other in ipairs( others ) do
						gap = math.min( gap, dist2( spot, other ) )
					end
					-- Only trace a candidate that could still win.
					if gap >= spacing2 or gap > fallbackGap then
						local tr = util.TraceLine( {
							start = spot + Vector( 0, 0, 64 ),
							endpos = eyeTarget,
							mask = MASK_SOLID_BRUSHONLY,
						} )
						if not tr.Hit then
							if gap >= spacing2 then
								state.perchPos = spot
								return spot
							end
							fallback, fallbackGap = spot, gap
						end
					end
				end
			end
		end
	end
	if fallback then
		state.perchPos = fallback
		return fallback
	end
	state.perchUntil = now + PERCH_RETRY
	return nil
end

-- A sniper hit while on (or near) his perch moves to another one shortly.
function CON.Bots.BurnPerch( ply, state )
	if not ( state and state.isSniper and state.perchPos and ply.GetPos ) then return false end
	if dist2( ply:GetPos(), state.perchPos ) > 220 * 220 then return false end
	local now = CurTime()
	state.perchBurned = state.perchPos
	state.perchUntil = math.min( state.perchUntil or now, now + 1 )
	return true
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
	state.kitHpStart = nil
	state.kitSlotRadius = nil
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

-- Medic coordination (build 248 report: several medics converged on one
-- wounded teammate, surrounded him and blocked his view and his movement).
--  * Claims: a medic that starts a heal claims the patient. Other bots skip
--    a claimed patient while the claiming medic is still beaming him, so one
--    wounded soldier draws one medic. A claim dies with the medic's beam.
--  * Crowding: a patient who already has two or more teammates within
--    HEAL_CROWD_RADIUS is skipped unless he is close to death, so a medic
--    never adds himself to a huddle.
--  * Choice: the patient score mixes missing health with distance, so a
--    medic picks the badly hurt soldier next to him before a slightly hurt
--    one across the point.
--  * Failed heals: a beam that ended without raising the patient's health
--    (blocked trace, patient walked off) puts that patient on a short
--    per-medic cooldown instead of retrying him every think.
local HEAL_CLAIM_SECONDS = 7
local HEAL_CROWD_RADIUS = 64
local HEAL_SKIP_SECONDS = 6
CON.Bots.healClaims = CON.Bots.healClaims or {}

function CON.Bots.HealClaimedByOther( patient, ply )
	local claim = CON.Bots.healClaims[ patient ]
	if not claim or claim.medic == ply then return false end
	local medic = claim.medic
	local medicState = IsValid( medic ) and CON.Bots.bots[ medic ] or nil
	if CurTime() >= claim.expires or not medicState
		or ( medic.Alive and not medic:Alive() )
		or medicState.kitAction ~= "heal_beam" or medicState.kitTarget ~= patient then
		CON.Bots.healClaims[ patient ] = nil
		return false
	end
	return true
end

function CON.Bots.ClaimHeal( patient, ply )
	if not IsValid( patient ) or patient == ply then return end
	CON.Bots.healClaims[ patient ] = { medic = ply, expires = CurTime() + HEAL_CLAIM_SECONDS }
end

local function healthFraction( ent )
	local maxHp = ent.GetMaxHealth and ent:GetMaxHealth() or 100
	return ( ent.Health and ent:Health() or maxHp ) / math.max( maxHp or 100, 1 )
end

local function findWoundedTeammate( ply, range, state )
	local mates = CON.Bots.TeamSnapshot( ply:Team() )
	local best, bestScore, bestFrac = nil, math.huge, 1
	local pos = ply:GetPos()
	local now = CurTime()
	local skip = state and state.healSkip
	local crowdR2 = HEAL_CROWD_RADIUS * HEAL_CROWD_RADIUS
	for _, entry in ipairs( mates ) do
		local mate = entry.ply
		if mate ~= ply and not ( mate.InVehicle and mate:InVehicle() )
			and not ( skip and ( skip[ mate ] or 0 ) > now ) then
			local dist = pos:Distance( entry.pos )
			if dist <= range then
				local frac = healthFraction( mate )
				if frac < 0.82 and not CON.Bots.HealClaimedByOther( mate, ply ) then
					local crowd = 0
					for _, other in ipairs( mates ) do
						if other.ply ~= mate and other.ply ~= ply and dist2( other.pos, entry.pos ) < crowdR2 then
							crowd = crowd + 1
						end
					end
					if crowd < 2 or frac < 0.3 then
						local score = frac + ( dist / math.max( range, 1 ) ) * 0.3
						if score < bestScore then
							best, bestScore, bestFrac = mate, score, frac
						end
					end
				end
			end
		end
	end
	return best, bestFrac
end

-- Where a medic stands to heal (build 248). Not between the patient and
-- the enemy, and not on top of him: beside him, at the kit's reach, on the
-- side the medic comes from, a little behind his shoulder. The patient's
-- facing is his bot target when he has one, else his eye direction. A side
-- slot inside a wall falls back to the other side, then behind him.
local HEAL_STANDOFF = { weapon_medkit = 38, contention_medkit = 110 }
CON.Bots.HEAL_SLOT_RADIUS = 22
function CON.Bots.HealSlot( ply, patient, medWep )
	local base = patient:GetPos()
	local standoff = HEAL_STANDOFF[ medWep ] or 60
	local fx, fy
	local patientState = CON.Bots.bots[ patient ]
	if patientState and IsValid( patientState.target ) then
		local tp = targetPosition( patientState.target )
		fx, fy = tp.x - base.x, tp.y - base.y
	elseif patient.EyeAngles then
		local fwd = patient:EyeAngles():Forward()
		fx, fy = fwd.x, fwd.y
	end
	local from = ply:GetPos()
	if not fx or fx * fx + fy * fy < 0.01 then
		-- Unknown facing: treat the medic's approach line as "behind".
		fx, fy = base.x - from.x, base.y - from.y
		if fx * fx + fy * fy < 0.01 then return base end
	end
	local flen = math.sqrt( fx * fx + fy * fy )
	fx, fy = fx / flen, fy / flen
	local sx, sy = -fy, fx
	if sx * ( from.x - base.x ) + sy * ( from.y - base.y ) < 0 then sx, sy = -sx, -sy end
	local function slot( side, back )
		return Vector( base.x + sx * side * standoff - fx * standoff * back,
			base.y + sy * side * standoff - fy * standoff * back, base.z )
	end
	local function clear( spot )
		if not ( util and util.TraceLine and MASK_SOLID_BRUSHONLY ) then return true end
		local tr = util.TraceLine( {
			start = base + Vector( 0, 0, 36 ),
			endpos = spot + Vector( 0, 0, 36 ),
			mask = MASK_SOLID_BRUSHONLY,
		} )
		return not tr.Hit
	end
	for _, choice in ipairs( { { 0.95, 0.3 }, { -0.95, 0.3 }, { 0, 1 } } ) do
		local spot = slot( choice[ 1 ], choice[ 2 ] )
		if clear( spot ) then return spot end
	end
	return base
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
			if state.kitAction == "heal_beam" and beamTarget ~= ply then
				CON.Bots.ClaimHeal( beamTarget, ply )
				state.kitMoveTarget = CON.Bots.HealSlot( ply, beamTarget, state.kitWeapon )
			else
				state.kitMoveTarget = beamTarget:GetPos()
			end
			state.kitAimPos = beamTarget.WorldSpaceCenter and beamTarget:WorldSpaceCenter() or ( beamTarget:GetPos() + Vector( 0, 0, 36 ) )
			return
		end
		-- A heal that never raised the patient's health puts him on a short
		-- cooldown for this medic.
		if state.kitAction == "heal_beam" and IsValid( beamTarget ) and beamTarget ~= ply
			and state.kitHpStart and beamTarget.Health and beamTarget:Health() <= state.kitHpStart then
			state.healSkip = state.healSkip or {}
			state.healSkip[ beamTarget ] = now + HEAL_SKIP_SECONDS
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
		local patient, patientFrac = findWoundedTeammate( ply, 420, state )
		local charged = medkitCharged( ply, medWep, patient )
		-- A medic in a firefight keeps shooting unless the patient is in
		-- real trouble.
		local busy = IsValid( target ) and patientFrac > 0.4
		if IsValid( patient ) and charged and not busy then
			if startKitUse( ply, state, medWep, "heal_beam", 6.0, {
				target = patient,
				moveTarget = CON.Bots.HealSlot( ply, patient, medWep ),
				reach = HEAL_REACH[ medWep ],
				aimPos = patient.WorldSpaceCenter and patient:WorldSpaceCenter() or ( patient:GetPos() + Vector( 0, 0, 40 ) ),
			} ) then
				CON.Bots.ClaimHeal( patient, ply )
				state.kitHpStart = patient.Health and patient:Health() or nil
				state.kitSlotRadius = CON.Bots.HEAL_SLOT_RADIUS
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

-- Combat senses (build 248 liveliness) --------------------------------------
-- Reaction time: a bot that sees an enemy after more than a second without
-- one waits REACTION_* seconds before the first shot, the way a player needs
-- a moment to aim; switching between two visible enemies has no delay.
-- Aim error: the drive aims at a point up to aimSpread units off the
-- target's center, re-rolled every 0.35-0.75 s. Snipers are steadier,
-- bots under fire shakier, crouched bots steadier.
local REACTION_MIN, REACTION_MAX = 0.15, 0.35
local SNIPER_REACTION_MIN, SNIPER_REACTION_MAX = 0.35, 0.6
function CON.Bots.UpdateCombatSense( ply, state, prevTarget, now )
	if IsValid( state.target ) then
		if not IsValid( prevTarget ) and now - ( state.lastSeenAt or -math.huge ) > 1 then
			state.reactUntil = now + ( state.isSniper
				and math.Rand( SNIPER_REACTION_MIN, SNIPER_REACTION_MAX )
				or math.Rand( REACTION_MIN, REACTION_MAX ) )
		end
		state.lastSeenAt = now
	end
	if now >= ( state.nextAimErrAt or 0 ) then
		state.nextAimErrAt = now + math.Rand( 0.35, 0.75 )
		state.aimErrX = math.Rand( -1, 1 )
		state.aimErrY = math.Rand( -1, 1 )
	end
	local spread = state.isSniper and 5 or 13
	if now < ( state.underFireUntil or 0 ) then spread = spread * 1.5 end
	if ply.Crouching and ply:Crouching() then spread = spread * 0.7 end
	state.aimSpread = spread
end

-- Where to look without a target (build 248 liveliness):
--  * toward the last known threat while it is fresh (an enemy that ducked
--    out of sight, a shooter that hit the bot or a nearby teammate);
--  * holding at the end of a route, scan: defenders and patrols look out
--    from the objective, attackers and snipers look toward it, and the
--    heading changes every 1.6-3.4 s;
--  * walking, glance to one side now and then. Movement is converted into
--    the view frame by the drive, so a glance does not bend the walk.
function CON.Bots.UpdateLook( ply, state, now )
	state.lookPos = nil
	if IsValid( state.target ) then return end
	local pos = ply:GetPos()
	local eye = ply.EyePos and ply:EyePos() or pos
	if state.lastThreatPos and now < ( state.lastThreatUntil or 0 ) then
		state.lookPos = state.lastThreatPos
		return
	end
	local path = state.path
	local holding = path and #path > 0 and ( state.pathAt or 1 ) >= #path
		and dist2( pos, path[ #path ] ) < 110 * 110
	if holding then
		if now >= ( state.nextScanAt or 0 ) or not state.scanYaw then
			state.nextScanAt = now + math.Rand( 1.6, 3.4 )
			local cp = state.goalEnt
			local baseYaw, spread = ( state.aimAng and state.aimAng.yaw ) or 0, 90
			if IsValid( cp ) then
				local c = cp:GetPos()
				local outward = not state.isSniper
					and ( state.tacticalRole == "defend" or state.tacticalRole == "patrol" )
				local dx, dy = c.x - pos.x, c.y - pos.y
				if outward then dx, dy = -dx, -dy end
				if dx * dx + dy * dy > 900 then
					baseYaw = math.deg( math.atan2( dy, dx ) )
					spread = state.isSniper and 25 or 70
				end
			end
			state.scanYaw = baseYaw + math.Rand( -spread, spread )
		end
		local r = math.rad( state.scanYaw )
		state.lookPos = Vector( eye.x + math.cos( r ) * 600, eye.y + math.sin( r ) * 600, eye.z - 8 )
		return
	end
	state.scanYaw = nil
	if now >= ( state.nextGlanceAt or 0 ) then
		state.nextGlanceAt = now + math.Rand( 3.5, 7 )
		state.glanceYaw = ( math.random( 2 ) == 1 and 1 or -1 ) * math.Rand( 35, 75 )
		state.glanceUntil = now + math.Rand( 0.5, 0.9 )
	end
end

-- Grenade evasion (build 248 tactics): a live frag within
-- GRENADE_EVADE_RADIUS sends the bot sprinting directly away for a moment.
-- The shared NPC list already contains npc_grenade_frag, so this costs no
-- extra entity search.
local GRENADE_EVADE_RADIUS = 320
function CON.Bots.UpdateGrenadeEvasion( ply, state, now )
	local pos = ply:GetPos()
	local ex, ey, found = 0, 0, false
	local r2 = GRENADE_EVADE_RADIUS * GRENADE_EVADE_RADIUS
	for _, ent in ipairs( CON.Bots.NPCList() ) do
		if IsValid( ent ) and ent.GetClass and ent:GetClass() == "npc_grenade_frag" then
			local gp = ent:GetPos()
			local dx, dy = pos.x - gp.x, pos.y - gp.y
			local d2 = dx * dx + dy * dy
			if d2 < r2 and math.abs( gp.z - pos.z ) < 140 then
				local d = math.sqrt( d2 )
				if d < 1 then dx, dy, d = 1, 0, 1 end
				local w = 1.2 - d / GRENADE_EVADE_RADIUS
				ex, ey, found = ex + dx / d * w, ey + dy / d * w, true
			end
		end
	end
	if not found then return false end
	local len = math.sqrt( ex * ex + ey * ey )
	if len < 0.01 then ex, ey, len = 1, 0, 1 end
	state.evadeVec = Vector( ex / len, ey / len, 0 )
	state.evadeUntil = now + 0.9
	return true
end

-- Falling back to a medic (build 248 tactics): a bot below 40% health with
-- no enemy in sight and no medical kit of its own walks to the nearest
-- teammate carrying one (within SEEK_MEDIC_RANGE) and waits beside him; the
-- medic's own search then picks him up. It gives up when healed to 75%,
-- when an enemy appears, when the medic dies, or after 15 seconds.
local SEEK_MEDIC_RANGE = 1400
local function carriesMedkit( ent )
	return ent.HasWeapon and ( ent:HasWeapon( "weapon_medkit" ) or ent:HasWeapon( "contention_medkit" ) )
end
function CON.Bots.UpdateMedicSeek( ply, state, now )
	local frac = healthFraction( ply )
	local seek = state.seekMedic
	if seek then
		if not IsValid( seek ) or ( seek.Alive and not seek:Alive() ) or frac >= 0.75
			or IsValid( state.target ) or now >= ( state.seekMedicUntil or 0 ) then
			state.seekMedic = nil
		end
		return state.seekMedic
	end
	if frac >= 0.4 or IsValid( state.target ) or carriesMedkit( ply )
		or now < ( state.nextMedicSeekAt or 0 ) then
		return nil
	end
	state.nextMedicSeekAt = now + 3
	local pos = ply:GetPos()
	local best, bestD2 = nil, SEEK_MEDIC_RANGE * SEEK_MEDIC_RANGE
	for _, entry in ipairs( CON.Bots.TeamSnapshot( ply:Team() ) ) do
		local mate = entry.ply
		if mate ~= ply and carriesMedkit( mate ) and not ( mate.InVehicle and mate:InVehicle() ) then
			local d2 = dist2( pos, entry.pos )
			if d2 < bestD2 then best, bestD2 = mate, d2 end
		end
	end
	if best then
		state.seekMedic = best
		state.seekMedicUntil = now + 15
		if CON.VoiceEvent then CON.VoiceEvent( ply, "needmedic" ) end
	end
	return state.seekMedic
end

-- Route toward the medic through a stand-in goal that only moves when the
-- medic has moved SEEK_GOAL_SLACK units, so the A* route is not rebuilt on
-- every think while he walks around.
local SEEK_GOAL_SLACK = 160
local SEEK_WAIT_RADIUS = 150
local function routeToMedic( ply, state, medic )
	local mp = medic:GetPos()
	if dist2( ply:GetPos(), mp ) < SEEK_WAIT_RADIUS * SEEK_WAIT_RADIUS then
		state.path, state.pathIdent = nil, nil
		return
	end
	local proxy = state.seekProxy
	if not proxy then
		proxy = {
			IsValid = function() return true end,
			GetPos = function( self ) return self.pos end,
			GetNWInt = function( _, _, default ) return default end,
			GetNWFloat = function( _, _, default ) return default end,
		}
		state.seekProxy = proxy
	end
	if not proxy.pos or dist2( proxy.pos, mp ) > SEEK_GOAL_SLACK * SEEK_GOAL_SLACK then
		proxy.pos = mp
	end
	CON.Bots.UpdatePath( ply, state, proxy )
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
		state.seekMedic, state.lookPos, state.personalSpace = nil, nil, nil
		state.evadeVec, state.evadeUntil, state.reactUntil = nil, nil, nil
		state.healSkip, state.scanYaw = nil, nil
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
	local now = CurTime()
	local medic = CON.Bots.UpdateMedicSeek( ply, state, now )
	if IsValid( medic ) then
		routeToMedic( ply, state, medic )
	else
		CON.Bots.UpdatePath( ply, state )
	end

	local prevTarget = state.target
	state.target = CON.Bots.FindTarget( ply )
	CON.Bots.UpdateCombatSense( ply, state, prevTarget, now )
	CON.Bots.UpdateGrenadeEvasion( ply, state, now )
	state.personalSpace = CON.Bots.PersonalSpace( ply, state )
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
	CON.Bots.UpdateLook( ply, state, now )
end

-- Damage reaction & ambush awareness ----------------------------------------
local THREAT_SHARE_RADIUS = 800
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
		-- Threat sharing (build 248): bot teammates nearby with nothing to
		-- shoot turn toward the shooter too, the way a squad reacts to one
		-- member taking fire.
		local now = CurTime()
		if now >= ( state.nextThreatShare or 0 ) then
			state.nextThreatShare = now + 0.75
			local vpos = victim:GetPos()
			local teamId = victim:Team()
			for other, otherState in pairs( CON.Bots.bots ) do
				if other ~= victim and IsValid( other ) and other:Team() == teamId and other:Alive()
					and not IsValid( otherState.target )
					and dist2( other:GetPos(), vpos ) < THREAT_SHARE_RADIUS * THREAT_SHARE_RADIUS then
					otherState.lastThreatPos = tPos
					otherState.lastThreatUntil = math.max( otherState.lastThreatUntil or 0, now + 3 )
				end
			end
		end
		-- A sniper hit on his perch relocates.
		CON.Bots.BurnPerch( victim, state )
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
		-- Aim error (build 248 liveliness): a small offset of about
		-- aimSpread units around the target, re-rolled by the behavior think.
		-- It is a distance in the world, not an angle, so close shots wobble
		-- visibly and long shots still land near the chest.
		if state.aimErrX then
			local d = math.max( eye:Distance( tPos ), 64 )
			local spread = state.aimSpread or 12
			dirAng = Angle( dirAng.pitch + math.deg( math.atan( state.aimErrY * spread * 0.6 / d ) ),
				dirAng.yaw + math.deg( math.atan( state.aimErrX * spread / d ) ), 0 )
		end
		if eye:Distance( tPos ) < 500 then
			state.aimAng = dirAng
		else
			state.aimAng = LerpAngle( dtAim, state.aimAng, dirAng )
		end
	else
		-- No target: look where the behavior think says (the last threat,
		-- or a scan of the approaches when holding), else along the route
		-- with an occasional glance to the side. Turns are slower than
		-- combat snaps.
		local lookRate = dtAim
		if state.lookPos then
			dirAng = ( state.lookPos - eye ):Angle()
			lookRate = 0.2
		elseif state.path and state.pathAt <= #state.path and not arrived then
			local wp = state.path[ state.pathAt ]
			dirAng = ( wp - eye ):Angle()
			if state.glanceYaw and CurTime() < ( state.glanceUntil or 0 ) then
				dirAng = Angle( 0, dirAng.yaw + state.glanceYaw, 0 )
				lookRate = 0.2
			end
		else
			dirAng = state.aimAng
		end
		state.aimAng = LerpAngle( lookRate, state.aimAng, dirAng )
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
		-- Reaction time: a fresh contact is not shot at before reactUntil.
		local reacted = CurTime() >= ( state.reactUntil or 0 )
		if reacted and dYaw < yawCone and dPitch < pitchCone and distToTarget < maxRange and CON.Bots.CachedSee( ply, state, state.target, tPos ) then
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
		if pos:Distance( state.kitMoveTarget ) > ( state.kitSlotRadius or state.kitReach or 145 ) then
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

		-- Corner cutting (build 248 movement): every SMOOTH_INTERVAL the bot
		-- checks whether it can walk straight to the waypoint after the
		-- current one: same floor, no wall at chest height, ground under the
		-- midpoint. If so it skips the current waypoint. Routes through wide
		-- areas stop zig-zagging between area centers.
		local nowSmooth = CurTime()
		local nextIdx = state.pathAt + 1
		local nextPoint = state.path[ nextIdx ]
		if nextPoint and not jumpLeg and nowSmooth >= ( state.nextSmoothAt or 0 )
			and not ( state.pathJumps and state.pathJumps[ nextIdx ] )
			and util and util.TraceLine and MASK_SOLID_BRUSHONLY then
			state.nextSmoothAt = nowSmooth + 0.3
			local dzA, dzB = math.abs( moveTarget.z - pos.z ), math.abs( nextPoint.z - pos.z )
			local fx, fy = nextPoint.x - pos.x, nextPoint.y - pos.y
			if dzA < 20 and dzB < 20 and fx * fx + fy * fy < 640 * 640 then
				local mask = MASK_PLAYERSOLID_BRUSHONLY or MASK_SOLID_BRUSHONLY
				local wall = util.TraceLine( {
					start = pos + Vector( 0, 0, 36 ),
					endpos = nextPoint + Vector( 0, 0, 36 ),
					filter = ply,
					mask = mask,
				} )
				if not wall.Hit then
					local mid = Vector( ( pos.x + nextPoint.x ) * 0.5, ( pos.y + nextPoint.y ) * 0.5,
						( pos.z + nextPoint.z ) * 0.5 )
					local floor = util.TraceLine( {
						start = mid + Vector( 0, 0, 24 ),
						endpos = mid - Vector( 0, 0, 56 ),
						filter = ply,
						mask = mask,
					} )
					if floor.Hit then advanceWaypoint() end
				end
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
	-- A sniper waiting on his perch stays low between shots.
	if state.isSniper and arrived and state.perchPos and not state.fireKit and not IsValid( state.target )
		and dist2( pos, state.perchPos ) < 90 * 90 then
		wantCrouch = true
	end

	-- Grenade evasion overrides everything else for its short window. The
	-- personal space push (separation and line of fire) is blended into any
	-- walk, and on its own it nudges a standing bot out of a huddle.
	local nowMove = CurTime()
	local evade = ( state.evadeVec and nowMove < ( state.evadeUntil or 0 ) ) and state.evadeVec or nil
	local space = state.personalSpace
	if state.fireKit and state.kitAction ~= "heal_beam" and state.kitAction ~= "weld_beam" then space = nil end
	local walking = moveTarget and not arrived
	-- A standing bot only moves for a real push (a teammate closer than about
	-- 55 units, or a firing lane), so neighbours on a defensive ring do not
	-- jitter in and out of their slots.
	if space and not walking and not combatVector and space:Length() < 0.3 then space = nil end
	if evade then
		local view = Angle( 0, math.NormalizeAngle( state.aimAng.yaw ), 0 )
		local speed = ply:GetRunSpeed() or 400
		cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )
		cmd:SetForwardMove( evade:Dot( view:Forward() ) * speed )
		cmd:SetSideMove( evade:Dot( view:Right() ) * speed )
	elseif walking or combatVector or space then
		local desired = combatVector
		local idleNudge = not walking and not combatVector
		if moveTarget and not arrived then
			local doorDir = Vector( moveTarget.x - pos.x, moveTarget.y - pos.y, 0 )
			if doorDir:LengthSqr() < 0.01 then
				doorDir = Angle( 0, state.aimAng.yaw, 0 ):Forward()
			else
				doorDir:Normalize()
			end
			tryOpenDoor( ply, state, doorDir )

			-- Sprint only when not shooting: a running bot strafes and aims
			-- like a player instead of sprinting through a firefight.
			if not wantFire then
				cmd:SetButtons( bit.bor( cmd:GetButtons(), IN_SPEED ) )
			end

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

		if space then
			if desired then
				desired = ( desired + space * 0.9 ):GetNormalized()
			else
				desired = space:GetNormalized()
			end
		end

		local view = Angle( 0, math.NormalizeAngle( state.aimAng.yaw ), 0 )
		local speed = ply:GetRunSpeed() or 400
		if idleNudge then speed = speed * 0.45 end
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
				-- Adaptive think rate (build 248 performance): a bot with no
				-- target, no fresh threat, no gadget in hand and no grenade to
				-- dodge thinks every 0.33 s instead of every 0.25 s. Damage
				-- still pulls the next think forward at once.
				local calm = not IsValid( state.target ) and now >= ( state.lastThreatUntil or 0 )
					and not state.fireKit and now >= ( state.evadeUntil or 0 )
				state.nextThink = now + ( calm and 0.33 or 0.25 )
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