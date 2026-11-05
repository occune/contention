-- Conquest helpers: flag resets, air support and the headcrab-shell swarm module.
-- (Ticket bleed / win logic lives in sv_gamemode.lua, capture logic in the entity.)

function CON.ResetFlags()
	for _, cp in ipairs( CON.GetCapturePoints() ) do
		cp:SetNWInt( "con_owner", 0 )
		cp:SetNWFloat( "con_progress", 0 )
		cp:SetNWBool( "con_contested", false )
		cp:SetNWInt( "con_capturing", 0 )
		cp.progressTeam = 0
	end
end

-- Capture loop ---------------------------------------------------------------
-- One fixed server timer drives every capture point. Progress state stays on
-- the entity (NW vars + progressTeam), just like the old per-entity Think.
local function processCapture( cp )
	if not IsValid( cp ) then return end

	local radius = cp:GetNWFloat( "con_radius", 300 )
	local pos = cp:GetPos()
	local counts = { [CON.TEAM_COMBINE] = 0, [CON.TEAM_RESISTANCE] = 0 }

	for _, ply in ipairs( player.GetAll() ) do
		-- parked editor bodies (Zeus sessions) do not count as presence
		if ply:Alive() and CON.IsCombatTeam( ply:Team() ) and not ply:GetNWBool( "con_editing", false ) then
			local ppos = ply:GetPos()
			if ply:InVehicle() and IsValid( ply:GetVehicle() ) then
				ppos = ply:GetVehicle():GetPos()
			end
			-- flat distance ignores height differences inside the zone
			local d = Vector( ppos.x - pos.x, ppos.y - pos.y, 0 ):Length()
			if d <= radius then
				counts[ ply:Team() ] = counts[ ply:Team() ] + 1
			end
		end
	end

	local a = counts[ CON.TEAM_COMBINE ]
	local b = counts[ CON.TEAM_RESISTANCE ]
	local owner = cp:GetNWInt( "con_owner", 0 )
	local progress = cp:GetNWFloat( "con_progress", 0 )

	if a > 0 and b > 0 then
		-- contested: nobody gains or loses
		cp:SetNWBool( "con_contested", true )
		return
	end
	cp:SetNWBool( "con_contested", false )

	local present = a > 0 and CON.TEAM_COMBINE or ( b > 0 and CON.TEAM_RESISTANCE or nil )

	if present then
		local speed = cp:GetNWFloat( "con_capturespeed", 1 / 14 )
		local count = math.min( ( a > 0 ) and a or b, CON.GetConfig( "CaptureMaxCappers", 3 ) )
		local rate = speed * ( 1 + ( count - 1 ) * 0.5 )

		if owner == present then
			-- already ours: any leftover enemy progress is fought back
			if progress > 0 then
				progress = CON.Clamp01( progress - rate * 0.2 )
				cp:SetNWFloat( "con_progress", progress )
			end
			return
		end

		if cp.progressTeam ~= present then
			cp.progressTeam = present
			progress = 0
		end

		progress = CON.Clamp01( progress + rate * 0.2 )
		cp:SetNWFloat( "con_progress", progress )
		cp:SetNWInt( "con_capturing", present )

		if progress >= 1 then
			cp:SetNWInt( "con_owner", present )
			progress = 0
			cp:SetNWFloat( "con_progress", 0 )
			CON.ChatAll( CON.TeamName( present ) .. " captured " .. cp:GetNWString( "con_name", "a point" ) .. "!" )
			local fx = EffectData()
			fx:SetOrigin( pos + Vector( 0, 0, 40 ) )
			util.Effect( "Explosion", fx )
		end
	else
		if progress > 0 then
			local decayscale = cp:GetNWFloat( "con_decayscale", 1 / 28 )
			progress = math.max( 0, progress - decayscale * 0.2 )
			cp:SetNWFloat( "con_progress", progress )
			if progress == 0 then
				cp.progressTeam = 0
				cp:SetNWInt( "con_capturing", 0 )
			end
		end
	end
end

timer.Create( "contention_capture", 0.2, 0, function()
	-- idle outside an active round: warmup must not pre-capture points on
	-- the long WAITING FOR PLAYERS hold
	if CON.Round.state ~= 1 then return end
	for _, cp in ipairs( CON.GetCapturePoints() ) do
		processCapture( cp )
	end
end )

-- Capture HUD snapshot -------------------------------------------------------
-- Quirk 13, take three. 06310f7 pinned the points into every player's PVS
-- through Entity:AddOriginToPVS and this build does NOT ship that method
-- (verbatim: sv_conquest.lua:123: attempt to call method 'AddOriginToPVS'
-- (a nil value), one per frame through the SetupPlayerVisibility pass).
-- So the strip and diamonds run off a server-owned snapshot instead:
-- capture point markers are invisible solid-none "point" entities whose
-- client presence is PVS-driven, which is what silently zeroed the
-- mid-round HUD enumeration ("Capture point UI is completely absent...").
-- Snapshot carries what the HUD needs (position, flag letter, owner,
-- contested, capturing team, quantized progress) plus a 2s heartbeat for
-- cold joiners. The burn bar and tick sound still read the entity LIVE -
-- they only matter while INSIDE a zone, where the marker is necessarily
-- networked - while the remote indicators (strip fill, diamond mini-bar)
-- ride this snapshot. Zone spheres in
-- cl_flags remain entity-based (pre-existing PVS behavior for WORLD
-- visuals, unchanged by this).
util.AddNetworkString( "con_caphud" )

local capSnap = { cfg = "", last = 0 }
timer.Create( "contention_caphud_sync", 0.5, 0, function()
	-- one validated pass: the write list is built once, so a mid-tick
	-- removal can not desync the net stream against its own count
	local rows = {}
	for _, cp in ipairs( CON.GetCapturePoints() ) do
		if IsValid( cp ) then
			local name = string.upper( cp:GetNWString( "con_name", "Point ?" ) )
			local ch = string.match( name, "([%a%d])%s*$" )
			local pos = cp:GetPos()
			table.insert( rows, {
				x = math.Round( pos.x ), y = math.Round( pos.y ), z = math.Round( pos.z ),
				owner = cp:GetNWInt( "con_owner", 0 ),
				contested = cp:GetNWBool( "con_contested", false ),
				byte = ch and string.byte( ch ) or 0,
				capture = cp:GetNWInt( "con_capturing", 0 ),
				progress = math.floor( math.Clamp( cp:GetNWFloat( "con_progress", 0 ), 0, 1 ) * 255 + 0.5 ),
			} )
		end
	end

	local parts = {}
	for _, r in ipairs( rows ) do
		table.insert( parts, r.byte .. "|" .. r.owner .. "|" .. ( r.contested and 1 or 0 )
			.. "|" .. r.capture .. "|" .. r.progress
			.. "|" .. r.x .. "," .. r.y .. "," .. r.z )
	end
	local cfg = table.concat( parts, "/" )
	local now = CurTime()
	if cfg ~= capSnap.cfg or now - capSnap.last > 2 then
		capSnap.cfg = cfg
		capSnap.last = now
		net.Start( "con_caphud" )
		net.WriteUInt( #rows, 8 )
		for _, r in ipairs( rows ) do
			net.WriteVector( Vector( r.x, r.y, r.z ) )
			net.WriteUInt( r.owner, 5 )
			net.WriteUInt( r.byte, 8 )
			net.WriteBool( r.contested )
			net.WriteUInt( r.capture, 8 )
			net.WriteUInt( r.progress, 8 )
		end
		net.Broadcast()
	end
end )

-- Air support ---------------------------------------------------------------
CON.AirSupport = { active = {} }

-- Fresh round: every gunship dies with the round (live report:
-- con_restart left the last air strike orbiting into the next one).
function CON.AirSupport.Cleanup()
	for _, entry in ipairs( CON.AirSupport.active ) do
		if IsValid( entry.ent ) then entry.ent:Remove() end
	end
	CON.AirSupport.active = {}
end

function CON.AirSupport.SpawnGunship( caller, targetPos )
	local cfg = CON.GetConfig( "GunshipDuration", 90 )
	local pos = targetPos + Vector( 0, 0, 900 )
	pos.z = math.max( pos.z, targetPos.z + 900 )

	local gunship = ents.Create( "npc_combinegunship" )
	if not IsValid( gunship ) then return nil end

	gunship:SetPos( pos )
	gunship:SetAngles( Angle( 5, math.random( 0, 359 ), 0 ) )
	gunship:Spawn()
	gunship:Activate()

	if IsValid( caller ) then
		gunship:SetNWEntity( "con_caller", caller )
		gunship:SetNWInt( "con_owner", caller:Team() )
	end

	table.insert( CON.AirSupport.active, { ent = gunship, expires = CurTime() + cfg, team = IsValid( caller ) and caller:Team() or CON.TEAM_COMBINE } )

	if IsValid( caller ) then
		CON.Chat( caller, "Air support inbound! Friendly gunship on station for " .. cfg .. " seconds." )
	end
	CON.ChatAll( "The Combine have called in air support!" )

	return gunship
end

hook.Add( "Think", "contention_airsupport", function()
	local now = CurTime()
	for i = #CON.AirSupport.active, 1, -1 do
		local entry = CON.AirSupport.active[ i ]
		local ent = entry.ent
		if not IsValid( ent ) then
			table.remove( CON.AirSupport.active, i )
		else
			if now >= entry.expires then
				local fx = EffectData()
				fx:SetOrigin( ent:GetPos() )
				fx:SetStart( ent:GetPos() + Vector( 0, 0, 100 ) )
				util.Effect( "Explosion", fx )
				ent:Remove()
				table.remove( CON.AirSupport.active, i )
			end
		end
	end
end )

timer.Create( "contention_airsupport_relations", 4, 0, function()
	for _, entry in ipairs( CON.AirSupport.active ) do
		local ent = entry.ent
		if IsValid( ent ) and ent.IsNPC and ent:IsNPC() then
			for _, ply in ipairs( player.GetAll() ) do
				if CON.IsCombatTeam( ply:Team() ) then
					if ply:Team() == entry.team then
						ent:AddEntityRelationship( ply, D_LI, 99 )
					else
						ent:AddEntityRelationship( ply, D_HT, 99 )
					end
				end
			end
			-- neutral vehicles are not prey for air support: the old binary
			-- read marked owner 0 as D_HT; the sweep's D_NT carries the fix
			CON.RelateNPCToVehicles( ent, entry.team, D_NT )
		end
	end
end )

-- Headcrab shell swarm ------------------------------------------------------
-- Quirk 1, receipt-driven design (user policy pick): the called canister
-- drops on the marked spot and spills REAL headcrab NPCs. Hybrid
-- hostility: the swarm hunts the enemy side for a loyalty window, then
-- goes FERAL on everyone. The DELIVERY is nothing of ours - the user
-- opted us into Valve's own env_headcrabcanister (source receipt:
-- hl2/env_headcrabcanister.cpp, public SDK), which owns flight, impact
-- damage, opening and the crab release cadence. Ours is only the team
-- sign-on: engine-born crabs "do not really exist until they're
-- released" and arrive ownerless (the trap the wiki documents for
-- ai_relationship users), so a per-frame scan window signs each crab
-- onto the caller's team the frame it is born. Resistance
-- zombification is a SEPARATE later slice (the user's call), not here.
local SWARM_HEADCRABS = 5	-- canister payload: feeds the HeadcrabCount KV
-- the HEADCRAB VARIANT ROLL (the user's ask at 122): each deployment
-- rolls its own HeadcrabType KV - the engine canon is ONE type per
-- canister (s_pHeadcrabClass[m_nHeadcrabType] is a whole-shell choice),
-- so per-crab mixing is impossible; the roll is per pod, announced on
-- the fired line. Weights may be receipt-tuned later (poison hits hard)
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
	-- Landed canisters are static vphysics scenery that never expires on
	-- their own - the class sweep polices OUR shells only (con_owner != 0,
	-- the turret-bookkeeping rule): an admin's or map's canisters live
	-- on untouched
	for _, c in ipairs( ents.FindByClass( "env_headcrabcanister" ) ) do
		if c.GetNWInt and c:GetNWInt( "con_owner", 0 ) ~= 0 then
			c:Remove()
		end
	end
	CON.Swarm.active = {}
	CON.Swarm.scans = {}
end

function CON.Swarm.CountAlive()
	for i = #CON.Swarm.active, 1, -1 do
		if not IsValid( CON.Swarm.active[ i ].ent ) then
			table.remove( CON.Swarm.active, i )
		end
	end
	return #CON.Swarm.active
end

-- the relations sweep (loyal AND feral states), called at spawn / flip as
-- well as by the refresher timer - a flip must not wait 4s to become real,
-- and neither may the first impression
local function SwarmRelations( ent, teamId, feral )
	for _, ply in ipairs( player.GetAll() ) do
		if CON.IsCombatTeam( ply:Team() ) then
			local relative = feral and D_HT or ( ply:Team() == teamId and D_LI or D_HT )
			ent:AddEntityRelationship( ply, relative, 99 )
		end
	end
	if feral then
		-- the feral tail eats everything biological or wheeled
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
end

-- the pinned-crawl REPLACEMENT. Source anatomy (npc_headcrab.cpp): the
-- canister-born crab is parented mid-crawl at the hull's headcrab
-- attachment inside "CrawlFromCanister", which adds FL_FLY and routes the
-- crab into its canister schedule - and both BeginClimbFromCanister and
-- JumpFromCanister read GetMoveParent() unguarded, so ANY unparenting
-- during the crawl hands the crab's own AI a NULL parent pointer. That is
-- build 120's exact fingerprint: one pinned-crawl line (23.84s) then a
-- native crash outside every Lua frame - the engine crab's next think.
-- The crawl also never completes on this install (build 117: five crabs
-- born and tagged, zero ever left the hull). This SDK version keeps no
-- handles to born crabs on the canister, so the one intact route is to
-- REFUND the birth: remove the pinned crab and raise a fresh native crab
-- of the same class - every crab behavior after that is the engine's,
-- as usual, and the spawn path is the crash-free one from build 116.
--
-- THE WALK-OUT (the user's ask at 121: make the refund LOOK like the
-- canon crawl): the replacement crab is parented at the hull's own
-- headcrab attachment (the engine birth's exact perch) and plays the
-- model's ACTUAL canister-crawl sequence - the animation itself is NOT
-- the crasher, the canister SCHEDULE was; our crab never runs that
-- schedule, so parking its AI (NPC_STATE_SCRIPT) and replaying the walk
-- never touches the guarded derefs. One-time probe reads the model's
-- sequences and prints them (no name survives the build without a
-- receipt); the lifecycle Think drives the cycle from Lua because 117
-- proved engine frame-advance stalls mid-crawl on this install, and
-- releases the crab to the ground ring on cycle completion - or by the
-- stall guard, which lands every outcome in the OLD refund behavior.
local SHELL_CRAWL_SLACK = 2.0	-- stall guard: sequence window + this many seconds
local SHELL_CRAWL_ATT = "headcrab"	-- the hull's crab attachment (the source's own)
local SHELL_CRAWL = {}	-- probe results keyed by the crab's model (variants differ)

-- reads a crab model's sequence list once and prints it whole: the
-- canister walk-outs are activity-bound sequences named around
-- "Canister*" on the stock models; if the shape or names disagree,
-- THIS line is the receipt and the refunds just play without the walk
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

-- a refund crab's walk-out: released to the ground ring the moment the
-- crawl sequence's cycle completes - or by the stall guard when it never
-- advances - so a crab can never wedge inside the hull forever
local function SwarmCrawlRelease( entry, now, dt )
	local crab = entry.ent
	if not IsValid( crab ) then return end

	-- drive the cycle ourselves: without a schedule the engine may never
	-- advance the pose (the 117 stall), so the walk is OUR clock
	local cycle = crab.GetCycle and crab:GetCycle() or 0
	if crab.SetCycle and entry.crawl.dur then
		crab:SetCycle( math.min( 1, cycle + dt / entry.crawl.dur ) )
	end
	if cycle < 0.95 and now < entry.crawl.deadline then return end

	local stalled = cycle < 0.95
	crab:SetNPCState( NPC_STATE_IDLE )
	crab:SetParent( nil )
	crab:SetPos( entry.crawl.ground + Vector( 0, 0, 8 ) )
	if entry.crawl.yaw then
		crab:SetAngles( Angle( 0, entry.crawl.yaw, 0 ) )
	end
	entry.crawl = nil
	print( stalled
		and ( "[Contention] crawl-out stalled (" .. crab:GetClass()
			.. ") - stall guard released the crab to the ground ring." )
		or ( "[Contention] crab released from the hull after the crawl-out ("
			.. crab:GetClass() .. ")." ) )
end

local function ReplacePinnedCrab( engineCrab, entry )
	local class = engineCrab:GetClass() or "npc_headcrab"
	local yaw = math.random( 0, 359 )
	local spot = entry.at + Vector(
		math.cos( math.rad( yaw ) ) * 90, math.sin( math.rad( yaw ) ) * 90, 0 )
	local ground = util.TraceLine( {
		start = spot + Vector( 0, 0, 256 ),
		endpos = spot + Vector( 0, 0, -256 ),
		mask = MASK_SOLID_BRUSHONLY,
	} )

	-- the engine birth's parent IS the landed canister hull
	local hull = engineCrab.GetParent and engineCrab:GetParent() or nil

	local crab = ents.Create( class )
	if not IsValid( crab ) then
		print( "[Contention] canister crab (" .. class .. ") could not be refunded - the embryo is lost (shortage, not a crash)." )
		return nil
	end

	-- the safe default FIRST: born at the ring, fully spawned. The probe
	-- must run on a SPAWNED crab - a fresh create has no model, GetModel()
	-- returns nil and GMod's tostring throws on nil ("value expected",
	-- the 122 console receipt) - and the re-parent to the hatch below
	-- happens on this same server frame, so no position pop is seen
	crab:SetPos( ground.HitPos + Vector( 0, 0, 8 ) )
	crab:Spawn()
	crab:Activate()

	-- the walk-out: re-parent to the hatch, park the AI, play the real
	-- canister crawl; the probe is keyed by MODEL because the variant roll
	-- sends normal/fast/poison crabs (different models) through here
	if IsValid( hull ) then
		local attId = hull.LookupAttachment
			and hull:LookupAttachment( SHELL_CRAWL_ATT ) or 0
		if attId and attId > 0 then
			local model = crab.GetModel and crab:GetModel() or "unknown"
			if SHELL_CRAWL[ model ] == nil then
				SHELL_CRAWL[ model ] = ProbeCrawlSequences( crab, model )
			end
			local pool = SHELL_CRAWL[ model ]
			if istable( pool ) and #pool > 0 then
				local seq = pool[ math.random( #pool ) ]
				local seqId = crab.LookupSequence
					and crab:LookupSequence( seq ) or 0
				if seqId and seqId > 0 then
					crab:SetParent( hull, attId )
					crab:SetLocalOrigin( vector_origin )
					crab:SetLocalAngles( angle_zero )
					crab:SetNPCState( NPC_STATE_SCRIPT )
					crab:ResetSequence( seqId )
					local dur = crab.SequenceDuration
						and crab:SequenceDuration( seqId ) or 2.0
					entry.crawl = { ground = ground.HitPos, yaw = yaw, dur = dur,
						deadline = CurTime() + dur + SHELL_CRAWL_SLACK }
					print( "[Contention] canister crab crawl-out playing ("
						.. class .. "; sequence " .. seq .. ")." )
				end
			end
		end
	end

	engineCrab:Remove()
	print( "[Contention] canister crab replaced at the hull (" .. class
		.. ") - pinned-crawl receipt." )
	return crab
end

-- the SIGN-ON collector: per-frame while windows exist. The source's
-- "do not really exist until they're released" is the exact wall our
-- relations sweep could never climb - so each soil-surface crab is signed
-- onto the caller's team the frame it is born, and the window closes on
-- the payload quota (or quietly expires on a half-fulfilled receipt)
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
					-- engine births parent mid-crawl at the hull's headcrab
					-- attachment; on this install the crawl-out is a dead
					-- leg (117: five tagged, none ever left the hull) and
					-- unparenting during it crashes the game natively
					-- (120: BeginClimbFromCanister/JumpFromCanister deref
					-- GetMoveParent()). The birth is refunded instead -
					-- see the replacement note above ReplacePinnedCrab.
					local parent = ent.GetParent and ent:GetParent() or nil
					local tagged = ent
					if IsValid( parent ) then
						tagged = ReplacePinnedCrab( ent, entry )
					end
					if tagged ~= nil then
						tagged:SetNWInt( "con_owner", entry.team )
						tagged:SetNWEntity( "con_caller", entry.caller )
						CON.Swarm.active[ #CON.Swarm.active + 1 ] = { ent = tagged,
							expires = CurTime() + SWARM_LOYALTY, feral = false, team = entry.team }
						SwarmRelations( tagged, entry.team, false )
						entry.got = entry.got + 1
					end
				end
			end
		end
	end
end )

-- the call: the entity does THE REST (flight, detonation, opening, the
-- slow crab release cadence); per the source's ComputeWorldEntryPoint the
-- ENTRY POINT derives from the entity's own angles - pitch straight up
-- means the canister enters the world right above the mark
function CON.Swarm.SpawnShell( caller, targetPos )
	if CON.Swarm.CountAlive() + SWARM_HEADCRABS > SWARM_MAX_ALIVE then
		CON.Chat( caller, "Shell swarm saturated - wait for the crabs to die off." )
		return nil
	end

	local shell = ents.Create( "env_headcrabcanister" )
	if not IsValid( shell ) then
		-- the opt-in's route gate: absent on this install means the
		-- feature STANDS DOWN - no scripted fallback survives (that
		-- bespoke path is what this build deleted), and the paste of this
		-- line is the route-decision receipt
		print( "[Contention] headcrab shell: env_headcrabcanister ABSENT on this install - standing down (no scripted fallback)." )
		CON.Chat( caller, "This install has no Combine shell entity - shell stood down." )
		return nil
	end

	local team = IsValid( caller ) and caller:Team() or CON.TEAM_COMBINE

	-- THE FLIGHT COLUMN (two boots of receipts against the named route:
	-- 117/119's engine warning "could not find an entity matching
	-- LaunchPositionName" repeats even when GMod's Lua-side name check
	-- passes - the Lua name registry and the engine's FindEntityByName
	-- do not agree, so the named launch point is retired entirely).
	-- The KV flight is the source's OTHER route: with FlightSpeed /
	-- FlightTime KVs the shared class computes
	--   start = impact + delta * FT * FS   (1440u along -forward),
	-- GetPositionAtTime moves it straight DOWN at FlightSpeed for
	-- FlightTime, and Detonate/SetLanded both stamp
	-- m_vecImpactPosition - the hull lands on the mark verbatim, then
	-- opens and rains crabs on the engine's own cadence.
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

	-- our only bookkeeping on the engine entity: the team pointer for
	-- ownership bookkeeping and the cleanup class sweep's scoping
	shell:SetNWInt( "con_owner", team )
	shell:SetNWEntity( "con_caller", caller )
	shell:Fire( "FireCanister" )

	-- the sign-on window: engine crabs surface 1-2s apart (the source's
	-- SpawnHeadcrabThink cadence), so the per-frame collector tags each
	-- the frame it exists; impact + opening + full payload fit inside it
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

-- lifecycle: the loyalty window ends in a feral flip, the feral tail in a
-- dispersal; flips apply relations IMMEDIATELY (the 4s timer exists only
-- to keep them fresh under team churn). The walk-out tick also lives here:
-- each currently-crawling crab gets its cycle advanced and is released to
-- the ground ring when it completes (or the stall guard fires)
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
