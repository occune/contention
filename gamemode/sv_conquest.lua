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
			local decayscale = cp:GetNWFloat( "con_decayscale", 1/28 )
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
			for _, other in ipairs( ents.FindByClass( "contention_veh_*" ) ) do
				if other ~= ent then
					local otherOwner = other.GetNWInt and other:GetNWInt( "con_owner", 0 ) or 0
					-- neutral vehicles are not prey for either side's air
					-- support (matches the turret relation loop below);
					-- the old binary read marked owner 0 as D_HT
					if otherOwner == 0 then
						ent:AddEntityRelationship( other, D_NT, 90 )
					elseif otherOwner == entry.team then
						ent:AddEntityRelationship( other, D_LI, 90 )
					else
						ent:AddEntityRelationship( other, D_HT, 90 )
					end
				end
			end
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
local SWARM_CRAB_TYPE = 0	-- HeadcrabType KV: 0 normal / 1 fast / 2 poison
local SWARM_LOYALTY = 45	-- seconds chained to the caller's side
local SWARM_FERAL_LIFE = 120	-- seconds the feral tail lasts, then the swarm disperses
local SWARM_MAX_ALIVE = 16	-- global cap of tracked crabs (flood guard)
local SHELL_IMPACT_DAMAGE = 100	-- detonation blast damage (engine DMG_BLAST)
local SHELL_IMPACT_RADIUS = 350	-- detonation blast radius
local SHELL_FLIGHT_TIME = 1.6	-- FlightTime KV (the parabola/diving clock)
local SHELL_FLIGHT_SPEED = 900	-- FlightSpeed KV: 1.6 * 900 = the 1440u dive column
local SHELL_LAUNCH_HEIGHT = 1400	-- launch point: height above the mark
local SHELL_LAUNCH_OFFSET = 600	-- launch point: horizontal offset out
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
	for _, other in ipairs( ents.FindByClass( "contention_veh_*" ) ) do
		if other ~= ent then
			local otherOwner = other.GetNWInt and other:GetNWInt( "con_owner", 0 ) or 0
			local relative
			if feral then
				-- the feral tail eats everything biological or wheeled
				relative = D_HT
			elseif otherOwner == 0 then
				-- neutral-vehicle exemption: the turret's earned lesson
				-- ("bots attack it (its neutral)") applies to crabs too
				relative = D_NU
			else
				relative = otherOwner == teamId and D_LI or D_HT
			end
			ent:AddEntityRelationship( other, relative, 90 )
		end
	end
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
					-- the 117 receipts said it plain: 5 crabs signed but
					-- ZERO became visible - the source parents each birth
					-- at the hull's headcrab attachment and the crawl-out
					-- leaves them pinned INSIDE the landed shell. If a
					-- birth is still parented, eject: unparent and snap
					-- to a ground ring right around the hull (the source
					-- sets SF_NPC_FALL_TO_GROUND at birth, so any
					-- overshoot settles itself)
					local parent = ent.GetParent and ent:GetParent() or nil
					if IsValid( parent ) then
						ent:SetParent( nil )
						local bearing = math.rad( math.random( 0, 359 ) )
						local spot = entry.at + Vector(
							math.cos( bearing ) * 90, math.sin( bearing ) * 90, 0 )
						local eject = util.TraceLine( {
							start = spot + Vector( 0, 0, 256 ),
							endpos = spot + Vector( 0, 0, -256 ),
							mask = MASK_SOLID_BRUSHONLY,
						} )
						ent:SetPos( eject.HitPos + Vector( 0, 0, 8 ) )
						print( "[Contention] crab ejected from the canister hull ("
							.. class .. ") - pinned-crawl receipt." )
					end
					ent:SetNWInt( "con_owner", entry.team )
					ent:SetNWEntity( "con_caller", entry.caller )
					CON.Swarm.active[ #CON.Swarm.active + 1 ] = { ent = ent,
						expires = CurTime() + SWARM_LOYALTY, feral = false, team = entry.team }
					SwarmRelations( ent, entry.team, false )
					entry.got = entry.got + 1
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

	-- THE LAUNCH ROUTES (118's engine warning decoded): without a
	-- launch point, FlightTime/FlightSpeed stay at the constructor's
	-- zeros and DidImpact() explodes the shell on its first think tick
	-- - the "spawns immediately" report. WITH a named launch point the
	-- shared class computes the true slanted parabola; but the engine's
	-- own receipt proved GMod may not register the name at all
	-- ("could not find an entity matching LaunchPositionName", then
	-- SUB_Remove mid-fire - the launch sound played, nothing flew).
	-- BOTH routes land the shell exactly on the mark:
	--   parabola via the named info_target (source's canon route), or
	--   a straight FlightSpeed*FlightTime dive: start = impact +
	--   delta*FT*FS, velocity = straight down along the entity's
	--   -forward (pitch -90), landing back on the mark verbatim.
	-- The name is VERIFIED via the same query class the engine runs
	-- (FindEntityByName) before LaunchPositionName is ever trusted;
	-- a verified-fail falls back to the KV flight with its own receipt
	-- - never a silent degradation.
	local bearing = math.rad( math.random( 0, 359 ) )
	local launchPos = targetPos + Vector(
		math.cos( bearing ) * SHELL_LAUNCH_OFFSET,
		math.sin( bearing ) * SHELL_LAUNCH_OFFSET, SHELL_LAUNCH_HEIGHT )

	local src = ents.Create( "info_target" )
	local launchName = nil
	if IsValid( src ) then
		launchName = "con_shellsrc_" .. src:EntIndex()
		src:SetPos( launchPos )
		src:SetKeyValue( "targetname", launchName )
		src:Spawn()
		if src.SetName ~= nil then
			-- GMod's direct name binding, if this build carries it
			src:SetName( launchName )
		end
		if #ents.FindByName( launchName, "info_target" ) == 0 then
			print( "[Contention] headcrab shell: targetname did not register ("
				.. launchName .. ") - KV flight route instead." )
			src:Remove()
			src, launchName = nil, nil
		end
	else
		print( "[Contention] headcrab shell: info_target ABSENT - KV flight route instead." )
	end

	shell:SetPos( targetPos )
	-- Source pitch is inverted: -90's forward is straight UP, so
	-- vecImpactDirection (-forward) is DOWN - the canister arrives
	-- DIVING, which is the shelling look
	shell:SetAngles( Angle( -90, math.random( 0, 359 ), 0 ) )
	-- spawnflags: SF_LAND_AT_INITIAL_POSITION only; both wait-for-input
	-- flags deliberately skipped so the canon flow (auto-open,
	-- auto-crabs) runs untouched
	shell:SetKeyValue( "spawnflags", "8192" )
	-- the FLIGHT CLOCKS, needed by both routes: with the launch point
	-- the shared class re-derives speed into a parabola; on the KV
	-- route they run the straight dive column
	shell:SetKeyValue( "FlightSpeed", tostring( SHELL_FLIGHT_SPEED ) )
	shell:SetKeyValue( "FlightTime", tostring( SHELL_FLIGHT_TIME ) )
	if launchName ~= nil then
		shell:SetKeyValue( "LaunchPositionName", launchName )
	end
	shell:SetKeyValue( "HeadcrabType", tostring( SWARM_CRAB_TYPE ) )
	shell:SetKeyValue( "HeadcrabCount", tostring( SWARM_HEADCRABS ) )
	shell:SetKeyValue( "Damage", tostring( SHELL_IMPACT_DAMAGE ) )
	shell:SetKeyValue( "DamageRadius", tostring( SHELL_IMPACT_RADIUS ) )
	shell:Spawn()

	-- our only bookkeeping on the engine entity: the team pointer for
	-- ownership bookkeeping and the cleanup class sweep's scoping
	shell:SetNWInt( "con_owner", team )
	shell:SetNWEntity( "con_caller", caller )
	shell:Fire( "FireCanister" )

	-- the launch point's name resolved inside FireCanister the same tick
	-- (the shared state was copied then) - transient scaffolding, gone
	if IsValid( src ) then src:Remove() end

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
		.. name .. " - expecting " .. SWARM_HEADCRABS .. " crabs, sign-on window "
		.. SHELL_SCAN_WINDOW .. "s." )
	return shell
end

-- lifecycle: the loyalty window ends in a feral flip, the feral tail in a
-- dispersal; flips apply relations IMMEDIATELY (the 4s timer exists only
-- to keep them fresh under team churn)
hook.Add( "Think", "contention_swarm_lifecycle", function()
	local now = CurTime()
	for i = #CON.Swarm.active, 1, -1 do
		local entry = CON.Swarm.active[ i ]
		if not IsValid( entry.ent ) then
			table.remove( CON.Swarm.active, i )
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
