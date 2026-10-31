-- Conquest helpers: flag resets and the Combine gunship air support module.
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
