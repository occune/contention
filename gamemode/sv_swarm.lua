-- Headcrab swarm ---------------------------------------------------------------
-- Known issue 1. The design follows the user's policy choice. The called
-- canister drops on the marked position and releases real headcrab NPCs.
-- Hostility is hybrid: the headcrab swarm hunts the enemy side for a loyalty
-- window, then attacks everyone. The delivery uses Valve's own
-- `env_headcrabcanister` (source: `hl2/env_headcrabcanister.cpp`, public SDK).
-- That entity owns flight, impact damage, opening, and the crab release rate.
-- The project only sets the team. Engine-born crabs "do not really exist until
-- they're released" and arrive with no owner (the trap that the wiki documents
-- for `ai_relationship` users). A per-frame scan window therefore assigns each
-- crab to the caller's team on the frame that it is born. Resistance
-- zombification is a separate later task (the user's decision), not in this
-- module.
local SWARM_HEADCRABS = 5	-- canister payload: feeds the HeadcrabCount KV
-- HEADCRAB VARIANT ROLL (the user's request at build 122). Each deployment
-- rolls its own `HeadcrabType` keyvalue. The engine uses one type for each
-- canister (`s_pHeadcrabClass[m_nHeadcrabType]` is a whole-shell choice), so
-- per-crab mixing is not possible. The roll is per pod and is announced on the
-- fired line. The weights may change later from measurements (poison causes
-- high damage).
local SWARM_CRAB_NAMES = { "normal", "fast", "poison" }	-- receipt wording per type
local SWARM_CRAB_TYPES = { 0, 1, 2 }	-- HeadcrabType KV set: 0 normal / 1 fast / 2 poison
local SWARM_LOYALTY = 45	-- seconds chained to the caller's side
local SWARM_FERAL_LIFE = 120	-- seconds the feral tail lasts, then the swarm disperses
local SWARM_MAX_ALIVE = 16	-- global cap of tracked crabs (flood guard)
local SHELL_IMPACT_DAMAGE = 100	-- detonation blast damage (engine DMG_BLAST)
local SHELL_IMPACT_RADIUS = 350	-- detonation blast radius
local SHELL_FLIGHT_TIME = 1.6	-- FlightTime KV (the dive clock)
local SHELL_FLIGHT_SPEED = 900	-- FlightSpeed KV: 1.6 * 900 = the 1440u dive column
local SHELL_SCAN_RADIUS = 900	-- crab tag surface, distance out from the mark
local SHELL_SCAN_WINDOW = 40	-- seconds the sign-on window stays open

CON.Swarm = { active = {}, scans = {} }

function CON.Swarm.Cleanup()
	for _, entry in ipairs( CON.Swarm.active ) do
		if IsValid( entry.ent ) then entry.ent:Remove() end
	end
	-- Landed canisters are static vphysics scenery that never expires on its
	-- own. The class cleanup removes project shells only (`con_owner != 0`,
	-- the turret bookkeeping rule). An admin or map canister stays untouched.
	for _, c in ipairs( ents.FindByClass( "env_headcrabcanister" ) ) do
		if c.GetNWInt and c:GetNWInt( "con_owner", 0 ) ~= 0 then
			c:Remove()
		end
	end
	CON.Swarm.active = {}
	CON.Swarm.scans = {}
end

-- Per-crab variety (build 243 request): every crab that leaves the shell
-- rolls its own class, so one shell can carry a mix.
local SWARM_CRAB_ROLL = {
	{ class = "npc_headcrab", weight = 5 },
	{ class = "npc_headcrab_fast", weight = 3 },
	{ class = "npc_headcrab_black", weight = 2 },
}
local function RollCrabClass()
	local total = 0
	for _, e in ipairs( SWARM_CRAB_ROLL ) do total = total + e.weight end
	local pick = math.random() * total
	for _, e in ipairs( SWARM_CRAB_ROLL ) do
		pick = pick - e.weight
		if pick <= 0 then return e.class end
	end
	return SWARM_CRAB_ROLL[ 1 ].class
end
CON.Swarm.RollCrabClass = RollCrabClass

function CON.Swarm.Saturated()
	return CON.Swarm.CountAlive() + SWARM_HEADCRABS > SWARM_MAX_ALIVE
end

function CON.Swarm.CountAlive()
	for i = #CON.Swarm.active, 1, -1 do
		if not IsValid( CON.Swarm.active[ i ].ent ) then
			table.remove( CON.Swarm.active, i )
		end
	end
	return #CON.Swarm.active
end

-- Feral crabs attack the side that called the canister too. The owner field
-- still names the caller, so target selection needs this state separately.
function CON.Swarm.IsFeral( ent )
	for _, entry in ipairs( CON.Swarm.active ) do
		if entry.ent == ent then return entry.feral == true end
	end
	return false
end

-- The relation scan (loyal and hostile states) runs at spawn and at each
-- change, and also from the refresher timer. A change must not wait 4
-- seconds to become active, and the first relation must not wait either.
local function SwarmRelations( ent, teamId, feral )
	for _, ply in ipairs( player.GetAll() ) do
		if CON.IsCombatTeam( ply:Team() ) then
			local relative = feral and D_HT or ( ply:Team() == teamId and D_LI or D_HT )
			ent:AddEntityRelationship( ply, relative, 99 )
		end
	end
	if feral then
		-- In the hostile state, the headcrab swarm also attacks each vehicle.
		for _, other in ipairs( ents.FindByClass( "contention_veh_*" ) ) do
			if other ~= ent then
				ent:AddEntityRelationship( other, D_HT, 90 )
			end
		end
	else
		-- neutral-vehicle exemption: the turret's earned lesson
		-- ("bots attack it (its neutral)") applies to crabs too
		CON.RelateNPCToVehicles( ent, teamId, D_NU )
	end
	CON.Swarm.RelateToSupportNPCs( ent, teamId, feral )
end

-- Crabs and the other team-owned NPCs (build 247 request: "Combine turrets
-- attack headcrabs and vice versa"). A loyal crab and its own side's turrets
-- and antlions leave each other alone; the enemy side's turrets and antlions
-- fight it. A feral crab is everyone's enemy. Both directions are written so
-- the floor turret's stock Combine-vs-headcrab hatred cannot win.
function CON.Swarm.Disposition( crabTeam, feral, otherTeam )
	if feral or crabTeam ~= otherTeam then return D_HT end
	return D_LI
end

function CON.Swarm.RelateToSupportNPCs( crab, teamId, feral )
	if not ( IsValid( crab ) and crab.AddEntityRelationship ) then return end
	for _, t in ipairs( ents.FindByClass( "npc_turret_floor" ) ) do
		local owner = t.GetNWInt and t:GetNWInt( "con_owner", 0 ) or 0
		if owner ~= 0 then
			local disp = CON.Swarm.Disposition( teamId, feral, owner )
			crab:AddEntityRelationship( t, disp, 99 )
			t:AddEntityRelationship( crab, disp, 99 )
		end
	end
	for _, entry in ipairs( CON.AntlionSupport and CON.AntlionSupport.active or {} ) do
		local antlion = entry.ent
		if IsValid( antlion ) and antlion.AddEntityRelationship then
			local disp = CON.Swarm.Disposition( teamId, feral, entry.team )
			crab:AddEntityRelationship( antlion, disp, 99 )
			antlion:AddEntityRelationship( crab, disp, 99 )
		end
	end
end

-- The pinned-crawl replacement. Source anatomy (`npc_headcrab.cpp`): the
-- canister-born crab is parented during the crawl at the hull headcrab
-- attachment inside `CrawlFromCanister`. That function adds `FL_FLY` and
-- sends the crab into its canister schedule. Both `BeginClimbFromCanister`
-- and `JumpFromCanister` read `GetMoveParent()` without a guard. Any
-- unparenting during the crawl therefore gives the crab AI a null parent
-- pointer. That is the exact build 120 defect. One pinned-crawl line
-- lasted 23.84 seconds. Then a native crash occurred outside every Lua
-- frame, in the next engine crab think. The crawl also never completes on this installation
-- (build 117: five crabs were born and tagged, and none left the hull). This
-- SDK version keeps no handle to born crabs on the canister. The one safe
-- route is therefore to replace the birth: remove the pinned crab and create
-- a fresh native crab of the same class. Every crab behavior after that
-- belongs to the engine, and the spawn path is the crash-free path from
-- build 116.
--
-- THE WALK-OUT (the user's request at build 121: make the replacement look
-- like the canonical crawl). The replacement crab is parented at the hull
-- headcrab attachment (the engine birth perch) and plays the actual
-- canister-crawl sequence of the model. The animation is not the cause of
-- the crash; the canister schedule was. The replacement crab never runs that
-- schedule. The code therefore parks its AI (`NPC_STATE_SCRIPT`) and replays
-- the walk without the guarded dereferences. A one-time probe reads the
-- model sequences and prints them (no name survives the build without a
-- record). The lifecycle `Think` drives the cycle from Lua because build 117
-- proved that engine frame advancement stalls during the crawl on this
-- installation. It releases the crab to the ground ring when the cycle
-- completes, or when the stall guard fires. Every outcome then returns to
-- the old replacement behavior.
local SHELL_CRAWL_ATT = "headcrab"	-- the hull's crab attachment (the source's own)
local SHELL_CRAWL = {}	-- probe results keyed by the crab's model (variants differ)

-- Reads a crab model sequence list once and prints it in full. The canister
-- walk-outs are activity-bound sequences named around "Canister*" on the
-- stock models. If the shape or names disagree, this line is the record, and
-- the replacements play without the walk.
local function ProbeCrawlSequences( crab, model )
	local list = crab.GetSequenceList and crab:GetSequenceList() or nil
	local found, seen, sample = {}, 0, {}
	if istable( list ) then
		for _, nm in pairs( list ) do
			seen = seen + 1
			if isstring( nm ) then
				if nm:lower():find( "canis", 1, true ) then
					found[ #found + 1 ] = nm
				elseif #sample < 8 then
					sample[ #sample + 1 ] = nm
				end
			end
		end
	end
	print( "[Contention] crawl probe: " .. tostring( seen ) .. " sequences on "
		.. model .. " - "
		.. ( #found > 0
			and ( "matches: " .. table.concat( found, ", " ) )
			or ( "none match 'canis'; sample: "
				.. ( #sample > 0 and table.concat( sample, ", " ) or "unusable list" )
				.. ". Refunds play without the walk-out." ) ) )
	return found
end

-- THE CLIMB-OUT (build 243 request: "make headcrabs climb out of the shell,
-- right now they just spawn close to the shell"). The replacement crab starts
-- inside the landed shell at its hatch, climbs up to the lip, then hops in an
-- arc to its ground spot. Lua drives the position on a parked AI
-- (`MOVETYPE_NONE`, `NPC_STATE_SCRIPT`), so nothing depends on the engine
-- canister schedule that crashed in build 120. The canister crawl sequence
-- plays during the climb when the model has one, the run cycle otherwise.
local CLIMB_TIME = 0.9	-- inside the hull up to the lip
local HOP_TIME = 0.6	-- lip to the ground ring
local HOP_HEIGHT = 36

local function SwarmCrawlRelease( entry, now, dt )
	local crab = entry.ent
	if not IsValid( crab ) then return end
	local c = entry.crawl
	local t = now - c.started

	if crab.SetCycle and crab.GetCycle and c.dur and c.dur > 0 then
		crab:SetCycle( math.min( 1, crab:GetCycle() + dt / c.dur ) )
	end

	if t < CLIMB_TIME then
		crab:SetPos( LerpVector( t / CLIMB_TIME, c.inside, c.lip ) )
		return
	end
	if t < CLIMB_TIME + HOP_TIME then
		local f = ( t - CLIMB_TIME ) / HOP_TIME
		local p = LerpVector( f, c.lip, c.ground )
		p.z = p.z + math.sin( f * math.pi ) * HOP_HEIGHT
		crab:SetPos( p )
		return
	end

	crab:SetPos( c.ground )
	if MOVETYPE_STEP then crab:SetMoveType( MOVETYPE_STEP ) end
	crab:SetNPCState( NPC_STATE_IDLE )
	entry.crawl = nil
end

-- The shell a crab belongs to: the engine birth's parent when present,
-- otherwise the nearest project shell to the mark.
local function ShellFor( engineCrab, entry )
	local hull = engineCrab.GetParent and engineCrab:GetParent() or nil
	if IsValid( hull ) then return hull end
	local best, bestDist = nil, 300 * 300
	for _, c in ipairs( ents.FindByClass( "env_headcrabcanister" ) ) do
		if c.GetNWInt and c:GetNWInt( "con_owner", 0 ) ~= 0 then
			local d = c:GetPos():DistToSqr( entry.at )
			if d < bestDist then best, bestDist = c, d end
		end
	end
	return best
end

local function ReplacePinnedCrab( engineCrab, entry )
	local class = RollCrabClass()
	local yaw = math.random( 0, 359 )
	local hull = ShellFor( engineCrab, entry )
	local base = IsValid( hull ) and hull:GetPos() or entry.at
	local spot = base + Vector(
		math.cos( math.rad( yaw ) ) * 90, math.sin( math.rad( yaw ) ) * 90, 0 )
	local ground = util.TraceLine( {
		start = spot + Vector( 0, 0, 256 ),
		endpos = spot + Vector( 0, 0, -256 ),
		mask = MASK_SOLID_BRUSHONLY,
	} )
	local groundPos = ( ground.Hit and ground.HitPos or spot ) + Vector( 0, 0, 8 )

	local crab = ents.Create( class )
	if not IsValid( crab ) then
		print( "[Contention] canister crab (" .. class .. ") could not be created - the embryo is lost (shortage, not a crash)." )
		return nil
	end

	-- The hatch: the hull's own crab attachment (the engine birth perch).
	local hatch
	if IsValid( hull ) then
		local attId = hull.LookupAttachment and hull:LookupAttachment( SHELL_CRAWL_ATT ) or 0
		local att = attId and attId > 0 and hull:GetAttachment( attId ) or nil
		hatch = att and att.Pos or ( hull:WorldSpaceCenter() + Vector( 0, 0, 16 ) )
	else
		hatch = groundPos + Vector( 0, 0, 24 )
	end
	local inside = hatch - Vector( 0, 0, 18 )
	local lip = hatch + Vector( 0, 0, 14 )

	crab:SetPos( inside )
	crab:SetAngles( Angle( 0, yaw, 0 ) )
	crab:Spawn()
	crab:Activate()
	crab:SetMoveType( MOVETYPE_NONE )
	crab:SetNPCState( NPC_STATE_SCRIPT )

	-- A spawned crab has its model; the probe runs once per model.
	local model = crab.GetModel and crab:GetModel() or "unknown"
	if SHELL_CRAWL[ model ] == nil then
		SHELL_CRAWL[ model ] = ProbeCrawlSequences( crab, model )
	end
	local pool = SHELL_CRAWL[ model ]
	local seqId
	if istable( pool ) and #pool > 0 and crab.LookupSequence then
		seqId = crab:LookupSequence( pool[ math.random( #pool ) ] )
	end
	if ( not seqId or seqId <= 0 ) and crab.SelectWeightedSequence and ACT_RUN then
		seqId = crab:SelectWeightedSequence( ACT_RUN )
	end
	local dur = 1
	if seqId and seqId > 0 then
		crab:ResetSequence( seqId )
		dur = crab.SequenceDuration and crab:SequenceDuration( seqId ) or 1
	end

	engineCrab:Remove()
	return crab, { started = CurTime(), inside = inside, lip = lip, ground = groundPos, dur = dur }
end

-- The team assignment collector runs per frame while windows exist. The
-- source statement "do not really exist until they're released" is the exact
-- barrier that the relation scan could never pass. Each soil-surface crab is
-- assigned to the caller team on the frame that it is born. The window
-- closes at the payload quota, or expires quietly on a half-filled request.
hook.Add( "Think", "contention_swarm_signon", function()
	for i = #CON.Swarm.scans, 1, -1 do
		local entry = CON.Swarm.scans[ i ]
		if entry.got >= SWARM_HEADCRABS or CurTime() >= entry.deadline then
			if entry.got < SWARM_HEADCRABS then
				print( "[Contention] headcrab shell sign-on closed: "
					.. entry.got .. "/" .. SWARM_HEADCRABS .. " crabs tagged." )
			else
				print( "[Contention] headcrab shell payload signed on ("
					.. entry.got .. " crabs, loyalty " .. SWARM_LOYALTY .. "s)." )
			end
			table.remove( CON.Swarm.scans, i )
		else
			for _, ent in ipairs( ents.FindInSphere( entry.at, SHELL_SCAN_RADIUS ) ) do
				if entry.got >= SWARM_HEADCRABS then break end
				local class = ent:GetClass() or ""
				if ent:IsNPC() and class:find( "npc_headcrab", 1, true )
					and ent.GetNWInt and ent:GetNWInt( "con_owner", 0 ) == 0 then
					-- Engine births parent the crab mid-crawl at the hull
					-- headcrab attachment. On this installation, the
					-- crawl-out is a dead end (117: five crabs were tagged,
					-- and none left the hull). Unparenting during the crawl
					-- crashes the game natively (120:
					-- `BeginClimbFromCanister` and `JumpFromCanister`
					-- dereference `GetMoveParent()`). The birth is refunded
					-- instead. See the replacement note above
					-- `ReplacePinnedCrab`.
					-- Every birth is replaced: the replacement rolls its
					-- own class and climbs out of the shell.
					local tagged, crawlData = ReplacePinnedCrab( ent, entry )
					if tagged ~= nil then
						tagged:SetNWInt( "con_owner", entry.team )
						tagged:SetNWEntity( "con_caller", entry.caller )
						CON.Swarm.active[ #CON.Swarm.active + 1 ] = { ent = tagged,
							expires = CurTime() + SWARM_LOYALTY, feral = false, team = entry.team,
							crawl = crawlData }
						SwarmRelations( tagged, entry.team, false )
						entry.got = entry.got + 1
					end
				end
			end
		end
	end
end )

-- Stray crabs (build 247 report: "headcrabs start to attack the Combine
-- while not being able to receive any damage back"). A crab the sign-on
-- window missed - born after the window closed, or past the payload count -
-- kept the engine's stock hatred of every player while carrying no team, so
-- bots never counted it as a target. Every crab still sitting in or beside a
-- project shell is now adopted the same way as a signed-on birth, for as
-- long as the shell exists.
local STRAY_RADIUS = 300
local function AdoptStrayCrabs()
	local shells = {}
	for _, c in ipairs( ents.FindByClass( "env_headcrabcanister" ) ) do
		if c.GetNWInt and c:GetNWInt( "con_owner", 0 ) ~= 0 then shells[ #shells + 1 ] = c end
	end
	if #shells == 0 then return end
	for _, ent in ipairs( ents.FindByClass( "npc_headcrab*" ) ) do
		if IsValid( ent ) and ent:IsNPC() and ent:GetNWInt( "con_owner", 0 ) == 0 then
			local parent = ent.GetParent and ent:GetParent() or nil
			local home
			for _, c in ipairs( shells ) do
				if parent == c or c:GetPos():DistToSqr( ent:GetPos() ) < STRAY_RADIUS * STRAY_RADIUS then
					home = c
					break
				end
			end
			if home and not CON.Swarm.Saturated() then
				local team = home:GetNWInt( "con_owner", 0 )
				local entry = { at = home:GetPos(), team = team, caller = home:GetNWEntity( "con_caller" ) }
				local tagged, crawlData = ReplacePinnedCrab( ent, entry )
				if tagged ~= nil then
					tagged:SetNWInt( "con_owner", team )
					tagged:SetNWEntity( "con_caller", entry.caller )
					CON.Swarm.active[ #CON.Swarm.active + 1 ] = { ent = tagged,
						expires = CurTime() + SWARM_LOYALTY, feral = false, team = team,
						crawl = crawlData }
					SwarmRelations( tagged, team, false )
				end
			elseif home then
				-- No room under the swarm cap: the stray is removed rather
				-- than left as an untargetable hunter.
				ent:Remove()
			end
		end
	end
end
CON.Swarm.AdoptStrayCrabs = AdoptStrayCrabs

timer.Create( "contention_swarm_strays", 1, 0, AdoptStrayCrabs )

-- The call only spawns the shell. The entity does the rest: flight,
-- detonation, opening, and the slow crab release cadence. Per the source's
-- `ComputeWorldEntryPoint`, the entry point derives from the entity angles.
-- Pitch straight up means the canister enters the world right above the
-- mark.
function CON.Swarm.SpawnShell( caller, targetPos )
	if CON.Swarm.CountAlive() + SWARM_HEADCRABS > SWARM_MAX_ALIVE then
		CON.Chat( caller, "Shell swarm saturated - wait for the crabs to die off." )
		return nil
	end

	local shell = ents.Create( "env_headcrabcanister" )
	if not IsValid( shell ) then
		-- The opt-in route check: if the entity is absent on this
		-- installation, the feature does not operate. No scripted fallback
		-- survives (this build deleted that custom path). This line is the
		-- record of the route decision.
		print( "[Contention] headcrab shell: env_headcrabcanister ABSENT on this install - standing down (no scripted fallback)." )
		CON.Chat( caller, "This install has no Combine shell entity - shell stood down." )
		return nil
	end

	local team = IsValid( caller ) and caller:Team() or CON.TEAM_COMBINE

	-- The flight column. Two test runs recorded the failure of the named
	-- route. Builds 117 and 119 repeated the engine warning "could not find
	-- an entity matching LaunchPositionName", even when the GMod Lua-side
	-- name check passed. The Lua name registry and the engine
	-- `FindEntityByName` do not agree, so the named launch point is retired
	-- entirely. The KV flight is the other route in the source. With the
	-- `FlightSpeed` and `FlightTime` KVs, the shared class computes
	--   start = impact + delta * FT * FS   (1440u along -forward),
	-- `GetPositionAtTime` moves it straight down at `FlightSpeed` for
	-- `FlightTime`, and `Detonate` and `SetLanded` both stamp
	-- `m_vecImpactPosition`. The hull lands on the mark verbatim, then opens
	-- and releases crabs at the engine cadence.
	shell:SetPos( targetPos )
	-- Source pitch is inverted: -90's forward is straight UP, so
	-- -forward (the flight direction and the start offset axis) is
	-- DOWN - a pure vertical dive column over the mark
	shell:SetAngles( Angle( -90, math.random( 0, 359 ), 0 ) )
	-- spawnflags: SF_LAND_AT_INITIAL_POSITION only; both wait-for-input
	-- flags deliberately skipped so the canon flow (auto-open,
	-- auto-crabs) runs untouched
	shell:SetKeyValue( "spawnflags", "8192" )
	-- the variant roll: one TYPE per canister (engine canon), rolled per
	-- deployment - the fired line announces which one the engine carries
	local crabType = math.random( #SWARM_CRAB_TYPES )
	shell:SetKeyValue( "FlightSpeed", tostring( SHELL_FLIGHT_SPEED ) )
	shell:SetKeyValue( "FlightTime", tostring( SHELL_FLIGHT_TIME ) )
	shell:SetKeyValue( "HeadcrabType", tostring( SWARM_CRAB_TYPES[ crabType ] ) )
	shell:SetKeyValue( "HeadcrabCount", tostring( SWARM_HEADCRABS ) )
	shell:SetKeyValue( "Damage", tostring( SHELL_IMPACT_DAMAGE ) )
	shell:SetKeyValue( "DamageRadius", tostring( SHELL_IMPACT_RADIUS ) )
	shell:Spawn()

	-- The only bookkeeping on the engine entity: the team pointer for
	-- ownership and the scope of the cleanup class scan.
	shell:SetNWInt( "con_owner", team )
	shell:SetNWEntity( "con_caller", caller )
	shell:Fire( "FireCanister" )

	-- The sign-on window. Engine crabs surface 1-2 seconds apart at the
	-- source `SpawnHeadcrabThink` cadence. The per-frame collector tags each
	-- crab on the frame that it exists. Impact, opening, and the full
	-- payload fit inside the window.
	CON.Swarm.scans[ #CON.Swarm.scans + 1 ] = { at = Vector( targetPos ),
		got = 0, deadline = CurTime() + SHELL_SCAN_WINDOW, team = team,
		caller = caller }

	local name = IsValid( caller ) and caller:Nick() or "The Combine"
	CON.ChatAll( name .. " called a headcrab shell - stay out of its column!" )
	print( "[Contention] headcrab shell fired at ("
		.. math.floor( targetPos.x ) .. ", " .. math.floor( targetPos.y ) .. ") by "
		.. name .. " - expecting " .. SWARM_HEADCRABS .. " "
		.. SWARM_CRAB_NAMES[ crabType ] .. " crabs, sign-on window "
		.. SHELL_SCAN_WINDOW .. "s." )
	return shell
end

-- Lifecycle: the loyalty window ends with a change to the hostile state,
-- and the hostile state ends with dispersal. A change applies relations
-- immediately (the 4-second timer only keeps them current under team
-- changes). The walk-out tick also lives here. Each crab that is crawling
-- advances its cycle and is released to the ground ring when the cycle
-- completes (or when the stall guard fires).
hook.Add( "Think", "contention_swarm_lifecycle", function()
	local now = CurTime()
	local dt = FrameTime()
	for i = #CON.Swarm.active, 1, -1 do
		local entry = CON.Swarm.active[ i ]
		if not IsValid( entry.ent ) then
			table.remove( CON.Swarm.active, i )
		elseif entry.crawl then
			SwarmCrawlRelease( entry, now, dt )
		elseif now >= entry.expires then
			if not entry.feral then
				entry.feral = true
				entry.expires = now + SWARM_FERAL_LIFE
				SwarmRelations( entry.ent, entry.team, true )
				print( "[Contention] headcrab swarm gone feral - it hunts everyone now." )
			else
				entry.ent:Remove()
				table.remove( CON.Swarm.active, i )
			end
		end
	end
end )

timer.Create( "contention_swarm_relations", 4, 0, function()
	for _, entry in ipairs( CON.Swarm.active ) do
		local ent = entry.ent
		if IsValid( ent ) and ent.IsNPC and ent:IsNPC() then
			SwarmRelations( ent, entry.team, entry.feral )
		end
	end
end )
