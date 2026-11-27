-- Shared utility helpers.

function CON.IsPlayer( e )
        return IsValid( e ) and e:IsPlayer()
end

-- Applies damage with a DamageInfo so attacker/inflictor credit works.
function CON.Damage( target, amount, attacker, inflictor, dmgType )
        if not IsValid( target ) or amount <= 0 then return end
        local dmg = DamageInfo()
        dmg:SetDamage( amount )
        dmg:SetAttacker( IsValid( attacker ) and attacker or entity( 1 ) )
        dmg:SetInflictor( IsValid( inflictor ) and inflictor or ( IsValid( attacker ) and attacker or entity( 1 ) ) )
        dmg:SetDamageType( dmgType or DMG_BULLET )
        target:TakeDamageInfo( dmg )
end

-- Radius explosion: visual + damage everyone with falloff. Friendly-fire is
-- filtered later by GM:PlayerShouldTakeDamage.
function CON.Explosion( pos, radius, dmgMax, attacker, inflictor )
        local fx = EffectData()
        fx:SetOrigin( pos )
        fx:SetNormal( Vector( 0, 0, 1 ) )
        fx:SetRadius( radius )
        util.Effect( "Explosion", fx )

        util.ScreenShake( pos, 8, 3, 0.6, radius * 2 )

        for _, ply in ipairs( player.GetAll() ) do
                if ply:Alive() then
                        local d = pos:Distance( ply:WorldSpaceCenter() )
                        if d < radius then
                                local scale = 1 - ( d / radius )
                                CON.Damage( ply, dmgMax * scale * scale, attacker, inflictor, DMG_BLAST )
                        end
                end
        end

        local physComp = ents.FindInSphere( pos, radius )
        for _, e in ipairs( physComp ) do
                local phys = ( not e:IsWorld() ) and ( not CON.IsPlayer( e ) ) and e:GetPhysicsObject()
                if IsValid( phys ) then
                        local dir = ( e:GetPos() - pos ):GetNormalized()
                        local dist = pos:Distance( e:GetPos() )
                        local power = 1200 * ( 1 - math.min( dist / radius, 1 ) )
                        phys:ApplyForceCenter( dir * power * math.min( phys:GetMass(), 300 ) )
                end
        end
end

-- The consumable kit tools (turret, ammo, beacon, gunship call, headcrab
-- shell, medkit) all open with identical viewmodel handling; one pair of
-- helpers keeps the copies aligned. KitDeploy returns the Deploy flag.
function CON.KitInit( swep )
        swep:SetHoldType( swep.HoldType )
end

function CON.KitDeploy( swep )
        swep:SetHoldType( swep.HoldType )
        swep:SendWeaponAnim( ACT_VM_DRAW )
        swep:SetNextPrimaryFire( CurTime() + 0.3 )
        return true
end

-- Refill a magazine from its owner's reserve without driving viewmodel anims.
-- The base and staged shotgun reloads share the transfer, not the animation.
function CON.RefillMagazine( swep, ply )
        local reserve = ply:GetAmmoCount( swep.Primary.Ammo )
        local need = swep.Primary.ClipSize - swep:Clip1()
        local take = math.min( need, reserve )
        if take > 0 then
                ply:RemoveAmmo( take, swep.Primary.Ammo )
                swep:SetClip1( swep:Clip1() + take )
        end
end

-- pushes a colorized beam to clients (used for tau cannon / tracer lines)
if SERVER then
        -- registered later in sv_gamemode via util.AddNetworkString
        function CON.FXBeam( start, endpos, color, life )
                net.Start( "con_fx_beam" )
                net.WriteVector( start )
                net.WriteVector( endpos )
                net.WriteColor( color )
                net.WriteFloat( life or 1 )
                net.Broadcast()
        end

        -- Vehicle low-health burn (quirk #6): light the hull when its health
        -- drops into the burn band (<= 25%, the HL2 APC's burn-before-death
        -- pattern) and extinguish when welded back above it. The engine's
        -- flames bleed damage back through the vehicle health hook, so a
        -- burning hull keeps losing con_vhp until death (normal Explode
        -- path) or repair - no new damage model. IsOnFire guards both edges:
        -- re-Igniting every tick would reset the fuel, re-Extinguishing is
        -- just redundant traffic. hp < 0 (missing seed) skips instead of
        -- burning a full-health hull.
        local BURN_FRACTION = 0.25
        function CON.VehicleBurn( body, hp, max )
                if not IsValid( body ) or ( hp or 0 ) < 0 then return end
                if ( hp / math.max( max or 1, 1 ) ) <= BURN_FRACTION then
                        if not body:IsOnFire() then body:Ignite( 20, 0 ) end
                elseif body:IsOnFire() then
                        body:Extinguish()
                end
        end

        -- The kits' place/deliver ray is one shape: an eye-origin trace down the
        -- player's aim with the kit excluded. reach is the range, mask the trace
        -- mask (MASK_SOLID at every current call site).
        function CON.TraceAim( ply, reach, mask )
                return util.TraceLine( {
                        start = ply:GetShootPos(),
                        endpos = ply:GetShootPos() + ply:GetAimVector() * reach,
                        filter = ply,
                        mask = mask,
                } )
        end

        -- Support abilities aim at the hit point, or a shorter point along
        -- the same aim vector when the trace does not hit anything.
        function CON.SupportTarget( ply )
                local trace = CON.TraceAim( ply, 4000, MASK_SOLID )
                return trace.Hit and trace.HitPos or ply:GetShootPos() + ply:GetAimVector() * 2000
        end

        -- Team gate carrying the shared Combine-only chat copy.
        function CON.RequireTeam( ply, teamId, why )
                if ply:Team() == teamId then return true end
                CON.Chat( ply, why )
                return false
        end

        -- Shared construction for hidden APC/helicopter rider pods. The registry
        -- hull and the physical parent can differ (the APC uses an engine body).
        function CON.CreateVehicleSeat( hull, parent, offsetPos, offsetAng, index, role )
                local pod = ents.Create( "prop_vehicle_prisoner_pod" )
                if not IsValid( pod ) then return nil end
                pod:SetKeyValue( "vehiclescript", "scripts/vehicles/prisoner_pod.txt" )
                pod:SetKeyValue( "limitview", "0" )
                pod:SetModel( "models/vehicles/prisoner_pod_inner.mdl" )
                pod:SetPos( hull:LocalToWorld( offsetPos ) )
                pod:SetAngles( hull:LocalToWorldAngles( offsetAng ) )
                pod:Spawn()
                pod:Fire( "Unlock", "", 0 )
                pod:SetParent( IsValid( parent ) and parent or hull )
                pod:SetNoDraw( true )
                pod:SetCollisionGroup( COLLISION_GROUP_IN_VEHICLE )
                pod:SetNWEntity( "CombineVehicleParent", hull )
                pod:SetNWEntity( "con_vehicle", hull )
                pod:SetNWString( "con_role", role )
                pod:SetNWFloat( "con_seatnum", index )
                hull:DeleteOnRemove( pod )
                hull.Pods[ index ] = pod
                hull.seats = hull.Pods
                return pod
        end

        -- Vehicle seat combat, shared by the heli and APC hulls. Weapons aim
        -- through the seat's CLIENT-uploaded camera angle (seat.con_aim, see
        -- CON.VehicleOrbitView in the CLIENT block) and fall back to the
        -- replicated eye vector - the server's own view of the shooter is the
        -- hull-composed pointer (build 23/24 probes), which is why guessing the
        -- aim here cannot be trusted and the upload is the real channel.
        function CON.SeatCrosshairDir( shooter )
                local seat = shooter:GetVehicle()
                if IsValid( seat ) and seat.con_aim then
                        return seat.con_aim:Forward()
                end
                return shooter:GetAimVector()
        end

        -- Damage gate for hull-fired shots: alive, not the hull itself, not the
        -- shooter, not the hull's own rider pods, and not the vehicle team's
        -- players (neutral = owner 0 = hurt everyone).
        function CON.SeatIsEnemyOf( victim, shooter, body )
                if not IsValid( victim ) then return false end
                if victim == body then return false end
                if victim == shooter then return false end
                -- own rider pods: never damage them (the hull is friendly to its seats)
                if victim.GetNWEntity then
                        local seatOf = victim:GetNWEntity( "con_vehicle" )
                        if IsValid( seatOf ) and seatOf == body then return false end
                end
                -- same team as the vehicle owner (neutral = owner 0 = hurt everyone)
                local ownerTeam = body:GetNWInt( "con_owner", 0 )
                if ownerTeam ~= 0 and victim:IsPlayer() and victim:Team() == ownerTeam then
                        return false
                end
                return true
        end

        -- Shared NPC-vs-player relation sweep: the support turret (sv_gamemode),
        -- the Combine gunship (sv_air_support) and the antlion group
        -- (sv_antlion_support) all carried the same loop - combat players of
        -- the caller's team are D_LI, the other combat team D_HT, priority 99.
        -- One sweep keeps the copies from drifting; pair it with the shared
        -- NPC-vs-vehicle sweep (CON.RelateNPCToVehicles, sv_gamemode) for the
        -- vehicle half.
        function CON.RelateNPCToPlayers( ent, teamId )
                for _, ply in ipairs( player.GetAll() ) do
                        if CON.IsCombatTeam( ply:Team() ) then
                                ent:AddEntityRelationship( ply, ply:Team() == teamId and D_LI or D_HT, 99 )
                        end
                end
        end
end

function CON.Clamp01( n )
        return math.Clamp( n, 0, 1 )
end

-- The HL2 helicopter model's weapon_pitch is the negative local pitch;
-- its verified pose ranges are yaw [-40, 40], pitch [-90, 20].
function CON.ClampHeliGunnerAim( body, worldAim )
        local localAim = body:WorldToLocalAngles( worldAim )
        local pitch = math.Clamp( math.NormalizeAngle( localAim.p ), -20, 90 )
        local yaw = math.Clamp( math.NormalizeAngle( localAim.y ), -40, 40 )
        local world = body:LocalToWorldAngles( Angle( pitch, yaw, 0 ) )
        return world:Forward():Angle()
end

if CLIENT then
        -- Shared vehicle aim and third-person orbit (heli pilot + APC): the orbit
        -- camera sits behind the mouse-aim angles, anchored to the hull
        -- center with an anti-clip trace; mouse look spins the seat's eye
        -- angles and this view follows. The smoothed angle this client renders
        -- is the uplink the server's weapons aim with (CON.SeatCrosshairDir) -
        -- vars written clientside do not reach the server (the build 24 probe
        -- read 0.0 0.0 back), hence it travels over net. Sends only when the
        -- smoothed view changed: an idle mouse sends nothing. defDist and
        -- defHeight are the hull's orbit defaults (overridable via its
        -- CamDistance/CamHeight fields).
        local camSmooth = {}
        local lastAimSeat

        -- The same camera angles drive APC/heli weapons on the server. Send once
        -- on every new seat session even if the mouse has not moved.
        function CON.VehicleViewAim( ply, seat, body )
                local aim = ply:EyeAngles()
                local heliGunner = body:GetClass() == "contention_veh_heli"
                        and ( seat:GetNWString( "con_role", "" ) == "gunner" or seat:GetNWFloat( "con_seatnum", 0 ) == 2 )
                if heliGunner then
                        aim = CON.ClampHeliGunnerAim( body, aim )
                else
                        aim = Angle( math.Clamp( aim.p, -58, 62 ), aim.y, 0 )
                end
                local id = body:EntIndex()
                local sm = camSmooth[ id ] or aim
                sm = LerpAngle( math.min( FrameTime() * 8, 1 ), sm, aim )
                if heliGunner then sm = CON.ClampHeliGunnerAim( body, sm ) else sm.r = 0 end
                camSmooth[ id ] = sm

                -- Refresh a gunner upload periodically even if the view is stationary:
                -- a same-tick exit/re-entry can otherwise miss the client session hook.
                if lastAimSeat ~= seat or not seat.conAimSent
                        or ( heliGunner and CurTime() >= ( seat.conAimNextRefresh or 0 ) )
                        or math.abs( sm.p - seat.conAimSent.p ) > 0.3
                        or math.abs( math.NormalizeAngle( sm.y - seat.conAimSent.y ) ) > 0.3 then
                        seat.conAimSent = Angle( sm.p, sm.y, sm.r )
                        if heliGunner then seat.conAimNextRefresh = CurTime() + 0.5 end
                        net.Start( "contention_setvehaim" )
                        net.WriteAngle( sm )
                        net.SendToServer()
                end
                lastAimSeat = seat
                return sm
        end

        hook.Add( "Think", "contention_veh_aim_session", function()
                local ply = LocalPlayer()
                if not IsValid( ply ) or ply:GetVehicle() ~= lastAimSeat then lastAimSeat = nil end
        end )

        function CON.VehicleOrbitView( ply, class, defDist, defHeight, fov )
                local seat = ply:GetVehicle()
                if not IsValid( seat ) then return nil end
                local body = seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil
                if not IsValid( body ) or body:GetClass() ~= class then return nil end

                local sm = CON.VehicleViewAim( ply, seat, body )

                local pivot = body:WorldSpaceCenter()
                local dist = body.CamDistance or defDist
                local desired = pivot - sm:Forward() * dist + Vector( 0, 0, body.CamHeight or defHeight )

                local tr = util.TraceLine( { start = pivot, endpos = desired, filter = { body, seat }, mask = MASK_SOLID_BRUSHONLY } )
                if tr.Hit then
                        desired = tr.HitPos - sm:Forward() * 12
                end

                return { origin = desired, angles = sm, fov = fov }
        end

        -- camera cache cleanup when a hull is removed (one hook for every hull)
        hook.Add( "EntityRemoved", "contention_veh_camclean", function( ent )
                camSmooth[ ent:EntIndex() ] = nil
        end )
end
