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
                        CON.RelateNPCToPlayers( ent, entry.team )
                        -- Neutral vehicles are not targets for air support.
                        -- The old binary read marked owner 0 as D_HT. The
                        -- D_NT argument to the shared rule fixes this.
                        CON.RelateNPCToVehicles( ent, entry.team, D_NT )
                end
        end
end )
