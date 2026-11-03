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
-- Quirk 1, receipt-driven design (user policy pick): a shell drops on the
-- marked spot and bursts into REAL headcrab NPCs. Hybrid hostility: the
-- swarm hunts the enemy side for a loyalty window, then goes FERAL on
-- everyone. The delivery is scripted presentation (the arc is not canon
-- gunplay - no quirk 8 territory); the crabs themselves are the engine's
-- own and ride the same doctrine as the turret kit and the gunship:
-- real NPC, con_owner bookkeeping, relation refreshers. Resistance
-- zombification is a SEPARATE later slice (the user's call), not here.
local SWARM_BURST = 5		-- crabs per shell
local SWARM_MIX = { "npc_headcrab_fast", "npc_headcrab_fast", "npc_headcrab_fast", "npc_headcrab", "npc_headcrab_poison" }
local SWARM_LOYALTY = 45	-- seconds chained to the caller's side
local SWARM_FERAL_LIFE = 120	-- seconds the feral tail lasts, then the swarm disperses
local SWARM_MAX_ALIVE = 16	-- global cap of tracked crabs (flood guard)
local SHELL_DROP_HEIGHT = 1400	-- spawn altitude above the mark
local SHELL_FALL_SPEED = 1600	-- scripted descent speed, u/s (deterministic, no bounce)

local SHELL_MODELS = {
	"models/props_combine/headcrabcannister01.mdl",		-- the real thing
	"models/Combine_Helicopter/helicopter_bomb01.mdl",	-- always-shipped fallback
}
local SHELL_MODEL = nil	-- memoized one-time probe result

CON.Swarm = { active = {}, falling = {} }

function CON.Swarm.Cleanup()
	for _, entry in ipairs( CON.Swarm.active ) do
		if IsValid( entry.ent ) then entry.ent:Remove() end
	end
	for _, entry in ipairs( CON.Swarm.falling ) do
		if IsValid( entry.prop ) then entry.prop:Remove() end
	end
	CON.Swarm.active = {}
	CON.Swarm.falling = {}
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

function CON.Swarm.Burst( entry )
	local at = entry.pos + Vector( 0, 0, 10 )

	-- impact reads: the shell's detonation, felt in the stamp zone
	util.ScreenShake( at, 4, 60, 1.2, 900 )
	sound.Play( "environment/explosions/explode_4.wav", at, 100, 76, 1 )

	for i = 1, SWARM_BURST do
		local ptype = SWARM_MIX[ i ]
		local crab = ents.Create( ptype )
		if not IsValid( crab ) then continue end

		-- a jittered ring around the impact point
		local a = math.rad( ( i - 1 ) * ( 360 / SWARM_BURST ) + math.random( -20, 20 ) )
		crab:SetPos( at + Vector( math.cos( a ) * 60, math.sin( a ) * 60, 24 ) )

		crab:SetNWInt( "con_owner", entry.team )
		crab:SetNWEntity( "con_caller", entry.caller )
		crab:Spawn()
		crab:Activate()

		CON.Swarm.active[ #CON.Swarm.active + 1 ] = { ent = crab,
			expires = CurTime() + SWARM_LOYALTY, feral = false, team = entry.team }
		SwarmRelations( crab, entry.team, false )
	end

	local name = IsValid( entry.caller ) and entry.caller:Nick() or "The Combine"
	CON.ChatAll( name .. " called a headcrab shell - the swarm hunts for " .. SWARM_LOYALTY .. " seconds!" )
	print( "[Contention] headcrab shell burst: " .. SWARM_BURST .. " crabs, loyalty " .. SWARM_LOYALTY .. "s." )
end

function CON.Swarm.SpawnShell( caller, targetPos )
	if CON.Swarm.CountAlive() + SWARM_BURST > SWARM_MAX_ALIVE then
		CON.Chat( caller, "Shell swarm saturated - wait for the crabs to die off." )
		return nil
	end

	-- one-time model probe (receipt-style): the real canister first, the
	-- always-shipped heli bomb behind it; an invisible shell beats a
	-- silent error chain
	if SHELL_MODEL == nil then
		for _, m in ipairs( SHELL_MODELS ) do
			if file.Exists( m, "GAME" ) then
				SHELL_MODEL = m
				break
			end
		end
		SHELL_MODEL = SHELL_MODEL or "error"
		print( "[Contention] headcrab shell model: "
			.. ( SHELL_MODEL ~= "error" and SHELL_MODEL or "NO candidate found - shell falls invisible" ) )
	end

	local shell = ents.Create( "prop_dynamic_override" )
	if not IsValid( shell ) then return nil end

	local team = IsValid( caller ) and caller:Team() or CON.TEAM_COMBINE
	local entry = { prop = shell, pos = Vector( targetPos ),
		land = targetPos.z + 40, team = team, caller = caller }

	shell:SetPos( targetPos + Vector( 0, 0, SHELL_DROP_HEIGHT ) )
	shell:SetAngles( Angle( 0, math.random( 0, 359 ), 0 ) )
	if SHELL_MODEL ~= "error" then shell:SetModel( SHELL_MODEL ) end
	shell:Spawn()
	shell:SetSolid( SOLID_NONE )
	shell:DrawShadow( true )

	CON.Swarm.falling[ #CON.Swarm.falling + 1 ] = entry
	return shell
end

-- shell descent: one Think hop for the whole module, iterates nothing
-- when no shell is falling
hook.Add( "Think", "contention_shell_drift", function()
	local dt = FrameTime()
	for i = #CON.Swarm.falling, 1, -1 do
		local entry = CON.Swarm.falling[ i ]
		local prop = entry.prop
		if not IsValid( prop ) then
			-- shell died mid-air (admin cleanup, entity limit) - the crabs
			-- are the feature, not the hoop: burst at the mark anyway
			table.remove( CON.Swarm.falling, i )
			CON.Swarm.Burst( entry )
		else
			local pos = prop:GetPos()
			pos.z = pos.z - SHELL_FALL_SPEED * dt
			prop:SetPos( pos )
			if pos.z <= entry.land then
				table.remove( CON.Swarm.falling, i )
				prop:Remove()
				CON.Swarm.Burst( entry )
			end
		end
	end
end )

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
