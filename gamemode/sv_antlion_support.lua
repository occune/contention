-- Antlion support ------------------------------------------------------------
-- Resistance support item. Bugbait releases a small group of real
-- antlion NPCs at the aimed point. The group is friendly to the caller's team
-- and hostile to the enemy team. The group expires after a fixed lifetime, or
-- at the end of the round. The module tracks only the antlions that it
-- created. Map antlions are never removed.
local ANTLION_COUNT = 3
local ANTLION_LIFETIME = 90
local ANTLION_MAX_ALIVE = 12
local ANTLION_SPAWN_RADIUS = 140
local ANTLION_GROUND_OFFSET = 8

CON.AntlionSupport = { active = {} }

function CON.AntlionSupport.Cleanup()
        for _, entry in ipairs( CON.AntlionSupport.active ) do
                if IsValid( entry.ent ) then entry.ent:Remove() end
        end
        CON.AntlionSupport.active = {}
end

local function CountAlive()
        for i = #CON.AntlionSupport.active, 1, -1 do
                if not IsValid( CON.AntlionSupport.active[ i ].ent ) then
                        table.remove( CON.AntlionSupport.active, i )
                end
        end
        return #CON.AntlionSupport.active
end

local function ApplyRelations( ent, teamId )
        CON.RelateNPCToPlayers( ent, teamId )
        -- Neutral vehicles stay neutral. Owned vehicles follow their owner team.
        CON.RelateNPCToVehicles( ent, teamId, D_NT )
end

local function FindGround( targetPos, angle )
        local offset = Vector(
                math.cos( math.rad( angle ) ) * ANTLION_SPAWN_RADIUS,
                math.sin( math.rad( angle ) ) * ANTLION_SPAWN_RADIUS,
                0
        )
        local trace = util.TraceLine( {
                start = targetPos + offset + Vector( 0, 0, 256 ),
                endpos = targetPos + offset + Vector( 0, 0, -256 ),
                mask = MASK_SOLID_BRUSHONLY,
        } )
        if trace.Hit then return trace.HitPos, true end
        return targetPos, false
end

function CON.AntlionSupport.Summon( caller, targetPos )
        if CountAlive() + ANTLION_COUNT > ANTLION_MAX_ALIVE then
                CON.Chat( caller, "The antlion group is at its limit. Wait for the antlions to die." )
                return nil
        end

        local teamId = IsValid( caller ) and caller:Team() or CON.TEAM_RESISTANCE
        local created = {}

        for i = 1, ANTLION_COUNT do
                local angle = ( i - 1 ) * ( 360 / ANTLION_COUNT ) + math.random( -18, 18 )
                local position, groundFound = FindGround( targetPos, angle )
                local antlion = ents.Create( "npc_antlion" )
                if IsValid( antlion ) then
                        antlion:SetPos( position + Vector( 0, 0, ANTLION_GROUND_OFFSET ) )
                        antlion:SetAngles( Angle( 0, math.random( 0, 359 ), 0 ) )
                        -- Native Source antlion burrow animation and dirt effects.
                        if groundFound then antlion:SetKeyValue( "startburrowed", "1" ) end
                        antlion:Spawn()
                        antlion:Activate()
                        antlion:SetNWInt( "con_owner", teamId )
                        antlion:SetNWEntity( "con_caller", caller )
                        ApplyRelations( antlion, teamId )
                        if groundFound then antlion:Fire( "Unburrow", "", ( i - 1 ) * 0.2 ) end
                        CON.AntlionSupport.active[ #CON.AntlionSupport.active + 1 ] = {
                                ent = antlion,
                                expires = CurTime() + ANTLION_LIFETIME,
                                team = teamId,
                        }
                        created[ #created + 1 ] = antlion
                end
        end

        if #created == 0 then
                print( "[Contention] bugbait: no npc_antlion could be created - check the Half-Life 2 mount." )
                CON.Chat( caller, "The bugbait found no antlion path. Try open ground." )
                return nil
        end

        -- Refresh both directions immediately, including turrets placed earlier.
        if CON.TurretRelations then CON.TurretRelations() end
        CON.Chat( caller, "Bugbait landed. " .. #created .. " antlions answer the call." )
        return created
end

hook.Add( "Think", "contention_antlion_lifecycle", function()
        local now = CurTime()
        for i = #CON.AntlionSupport.active, 1, -1 do
                local entry = CON.AntlionSupport.active[ i ]
                if not IsValid( entry.ent ) or now >= entry.expires then
                        if IsValid( entry.ent ) then entry.ent:Remove() end
                        table.remove( CON.AntlionSupport.active, i )
                end
        end
end )

timer.Create( "contention_antlion_relations", 4, 0, function()
        for _, entry in ipairs( CON.AntlionSupport.active ) do
                if IsValid( entry.ent ) then
                        ApplyRelations( entry.ent, entry.team )
                end
        end
end )
