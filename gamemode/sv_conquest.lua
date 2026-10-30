-- Conquest helpers: flag resets and the Combine gunship air support module.
-- (Ticket bleed / win logic lives in sv_gamemode.lua, capture logic in the entity.)

function CON.ResetFlags()
	for _, cp in ipairs( CON.GetCapturePoints() ) do
		cp:SetNWInt( "con_owner", 0 )
		cp:SetNWFloat( "con_progress", 0 )
		cp:SetNWBool( "con_contested", false )
	end
end

-- Air support ---------------------------------------------------------------
CON.AirSupport = { active = {} }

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
					if other.GetNWInt and other:GetNWInt( "con_owner", 0 ) == entry.team then
						ent:AddEntityRelationship( other, D_LI, 90 )
					else
						ent:AddEntityRelationship( other, D_HT, 90 )
					end
				end
			end
		end
	end
end )
