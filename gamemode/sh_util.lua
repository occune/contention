-- Shared utility helpers.

function CON.IsPlayer( e )
        return IsValid( e ) and e:IsPlayer()
end

-- Player:GetAimVector ignores the view punch, while the rendered crosshair
-- includes it. Folding the current punch into the shot keeps bullets on the
-- crosshair during recoil; call this before ViewPunch adds the next kick.
function CON.AimWithViewPunch( ply )
        if not IsValid( ply ) then return Vector( 0, 0, 0 ) end
        local aim = ply:GetAimVector()
        if not ( ply.GetViewPunchAngles and aim.Angle ) then return aim end
        local punch = ply:GetViewPunchAngles()
        if not punch or ( punch.p == 0 and punch.y == 0 ) then return aim end
        local aimAngle = aim:Angle()
        aimAngle.p = aimAngle.p + punch.p
        aimAngle.y = aimAngle.y + punch.y
        return aimAngle:Forward()
end

-- Contextual faction line for a gameplay event (reload, turret placement,
-- support call). Server-only and silent when the voice module is absent, so
-- test stubs and early boot stay safe.
function CON.VoiceEvent( ply, context )
        if not SERVER or not CON.Voice or not CON.Voice.Try then return false end
        return CON.Voice.Try( ply, context )
end

-- Applies damage with a DamageInfo so attacker/inflictor credit works.
function CON.Damage( target, amount, attacker, inflictor, dmgType )
        if not IsValid( target ) or amount <= 0 then return end
        local fallback = ( game and game.GetWorld and game.GetWorld() ) or ( Entity and Entity( 0 ) )
        local resolvedAttacker = IsValid( attacker ) and attacker or fallback
        local resolvedInflictor = IsValid( inflictor ) and inflictor or resolvedAttacker
        local dmg = DamageInfo()
        dmg:SetDamage( amount )
        if resolvedAttacker then dmg:SetAttacker( resolvedAttacker ) end
        if resolvedInflictor then dmg:SetInflictor( resolvedInflictor ) end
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
        local damaged = {}
        for _, e in ipairs( physComp ) do
                if IsValid( e ) and not e:IsWorld() and not CON.IsPlayer( e ) then
                        local dist = pos:Distance( e:WorldSpaceCenter() )
                        if dist < radius then
                                local scale = 1 - ( dist / radius )
                                local target = e
                                if CON.Vehicles and CON.Vehicles.IsLive then
                                        if not CON.Vehicles.IsLive( target ) and target.GetNWEntity then
                                                local parent = target:GetNWEntity( "con_vehicle" )
                                                if IsValid( parent ) and CON.Vehicles.IsLive( parent ) then target = parent end
                                        end
                                        if CON.Vehicles.IsLive( target ) and target ~= inflictor and not damaged[ target ] then
                                                damaged[ target ] = true
                                                CON.Damage( target, dmgMax * scale * scale, attacker, inflictor, DMG_BLAST )
                                        elseif e:IsNPC() and e ~= inflictor and not damaged[ e ] then
                                                damaged[ e ] = true
                                                CON.Damage( e, dmgMax * scale * scale, attacker, inflictor, DMG_BLAST )
                                        end
                                elseif e:IsNPC() and e ~= inflictor and not damaged[ e ] then
                                        damaged[ e ] = true
                                        CON.Damage( e, dmgMax * scale * scale, attacker, inflictor, DMG_BLAST )
                                end
                        end
                        local phys = e:GetPhysicsObject()
                        if IsValid( phys ) then
                                local dir = ( e:GetPos() - pos ):GetNormalized()
                                local pdist = pos:Distance( e:GetPos() )
                                local power = 1200 * ( 1 - math.min( pdist / radius, 1 ) )
                                phys:ApplyForceCenter( dir * power * math.min( phys:GetMass(), 300 ) )
                        end
                end
        end
end

-- The consumable kit tools (turret, ammunition pack, beacon, gunship call,
-- headcrab shell, and medical kit) all use the same viewmodel handling. One
-- pair of helpers keeps the copies aligned. `KitDeploy` returns the deploy
-- flag.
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

-- Third-person weapon gestures. SendWeaponAnim only drives the first-person
-- viewmodel; without a player gesture the model keeps its idle pose through
-- the whole reload or burst. Contention is a standalone gamemode (no "base"
-- key and no DeriveGamemode call), so there is no GM:DoAnimationEvent for
-- Player:DoReloadEvent/DoAttackEvent to invoke - those calls are no-ops here.
-- Gesture slots are also client-local (AnimRestartGesture must run on each
-- client to be seen), so the server broadcasts the hold-type-appropriate
-- activity and every client restarts it on its copy of the player.
--
-- Entity:SetAnimation(PLAYER_ATTACK1/PLAYER_RELOAD) is a legacy GoldSrc
-- leftover and does not drive these gestures in current GMod, even though
-- stock weapon_base still calls it.
--
-- The stock player animation models only carry gestures for the HL2 hold
-- types. RPG has a range-attack gesture but no reload gesture, so its reload
-- borrows the AR2 rifle gesture. Only hold types used by Contention weapons
-- are listed; unknown hold types fall back to SMG. The grenade firing entry
-- is for the gunship smoke throw (contention_gunship_smoke).
local RELOAD_GESTURES = {
        smg = "ACT_HL2MP_GESTURE_RELOAD_SMG1",
        ar2 = "ACT_HL2MP_GESTURE_RELOAD_AR2",
        shotgun = "ACT_HL2MP_GESTURE_RELOAD_SHOTGUN",
        rpg = "ACT_HL2MP_GESTURE_RELOAD_AR2",
        crossbow = "ACT_HL2MP_GESTURE_RELOAD_CROSSBOW",
}
local DEFAULT_RELOAD_GESTURE = "ACT_HL2MP_GESTURE_RELOAD_SMG1"

local ATTACK_GESTURES = {
        smg = "ACT_HL2MP_GESTURE_RANGE_ATTACK_SMG1",
        ar2 = "ACT_HL2MP_GESTURE_RANGE_ATTACK_AR2",
        shotgun = "ACT_HL2MP_GESTURE_RANGE_ATTACK_SHOTGUN",
        rpg = "ACT_HL2MP_GESTURE_RANGE_ATTACK_RPG",
        crossbow = "ACT_HL2MP_GESTURE_RANGE_ATTACK_CROSSBOW",
        grenade = "ACT_HL2MP_GESTURE_RANGE_ATTACK_GRENADE",
}
local DEFAULT_ATTACK_GESTURE = "ACT_HL2MP_GESTURE_RANGE_ATTACK_SMG1"

local function activeHoldType( ply )
        local wep = ply.GetActiveWeapon and ply:GetActiveWeapon() or nil
        return IsValid( wep ) and wep.GetHoldType and wep:GetHoldType() or nil
end

function CON.ReloadGestureActivity( ply )
        if not IsValid( ply ) then return nil end
        local name = RELOAD_GESTURES[ activeHoldType( ply ) or "" ] or DEFAULT_RELOAD_GESTURE
        return _G[ name ]
end

function CON.AttackGestureActivity( ply )
        if not IsValid( ply ) then return nil end
        local name = ATTACK_GESTURES[ activeHoldType( ply ) or "" ] or DEFAULT_ATTACK_GESTURE
        return _G[ name ]
end

local function broadcastGesture( ply, message, act )
        net.Start( message )
        net.WriteEntity( ply )
        net.WriteUInt( act, 16 )
        net.Broadcast()
end

function CON.ReloadAnim( ply )
        if not SERVER or not IsValid( ply ) then return false end
        local act = CON.ReloadGestureActivity( ply )
        if not act then return false end
        broadcastGesture( ply, "con_reload_gesture", act )
        return true
end

-- Automatic fire restarts the gesture per shot; that is the same cadence as
-- the stock GM:DoAnimationEvent and costs one tiny net message per shot.
function CON.ShootAnim( ply )
        if not SERVER or not IsValid( ply ) then return false end
        local act = CON.AttackGestureActivity( ply )
        if not act then return false end
        broadcastGesture( ply, "con_shoot_gesture", act )
        return true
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

        -- Vehicle low-health burn (known issue 6). The hull ignites when its
        -- health enters the burn band (<= 25%, the HL2 APC burn-before-death
        -- pattern). It extinguishes when a weld raises health above that
        -- value. The engine flames send damage back through the vehicle
        -- health hook. A burning hull therefore continues to lose `con_vhp`
        -- until death (the normal `Explode` path) or repair. This code adds
        -- no new damage model. `IsOnFire` guards both edges: `Ignite` on every tick
        -- would reset the fuel, and `Extinguish` on every tick is redundant
        -- traffic. A negative health value (missing seed) skips the check
        -- instead of burning a full-health hull.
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

        -- Team check with the shared Combine-only chat text.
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

        -- Vehicle seat combat, shared by the helicopter and APC hulls. The
        -- weapons aim with the camera angle that the client sends for the
        -- seat (`seat.con_aim`; see `CON.VehicleOrbitView` in the client
        -- block). They fall back to the replicated eye vector. The server
        -- view of the shooter is the hull-composed pointer (build 23 and 24
        -- probes). The server therefore cannot estimate the aim, and the
        -- client upload is the only reliable channel.
        function CON.SeatCrosshairDir( shooter )
                local seat = shooter:GetVehicle()
                if IsValid( seat ) and seat.con_aim then
                        return seat.con_aim:Forward()
                end
                return shooter:GetAimVector()
        end

        -- Damage check for hull-fired shots. The target must be alive. It
        -- must not be the hull, the shooter, a rider pod of the hull, or a
        -- player on the vehicle team. Neutral means owner 0, which can damage
        -- everyone.
        function CON.SeatIsEnemyOf( victim, shooter, body )
                if not IsValid( victim ) then return false end
                if victim == body then return false end
                if victim == shooter then return false end
                -- own rider pods: never damage them (the hull is friendly to its seats)
                if victim.GetNWEntity then
                        local seatOf = victim:GetNWEntity( "con_vehicle" )
                        if IsValid( seatOf ) and seatOf == body then return false end
                end
                -- Filter friendly players by shooter team so stolen enemy
                -- vehicles can shoot enemies and neutral vehicles cannot FF.
                local shooterTeam = CON.IsPlayer( shooter ) and shooter:Team() or body:GetNWInt( "con_owner", 0 )
                if shooterTeam ~= 0 and victim:IsPlayer() and victim:Team() == shooterTeam then
                        return false
                end
                return true
        end

        -- Shared NPC-to-player relation rule. The support turret
        -- (`sv_gamemode.lua`), the Combine gunship (`sv_air_support.lua`), and
        -- the antlion group (`sv_antlion_support.lua`) all used the same loop.
        -- Combat players on the caller team receive D_LI. The other combat
        -- team receives D_HT. The priority is 99. One rule keeps the copies
        -- aligned. Pair it with the shared NPC-to-vehicle rule
        -- (`CON.RelateNPCToVehicles` in `sv_gamemode.lua`) for vehicles.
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
        -- Shared vehicle aim and third-person orbit (helicopter pilot and
        -- APC). The orbit camera sits behind the mouse-aim angles and is
        -- anchored to the hull center with an anti-clip trace. Mouse look
        -- turns the seat eye angles, and this view follows. The smoothed
        -- angle that the client renders is the upload that the server weapons
        -- aim with (`CON.SeatCrosshairDir`). Client-side variables do not
        -- reach the server (the build 24 probe read 0.0 0.0 back), so the
        -- angle travels over the network. The client sends only when the
        -- smoothed view changes; an idle mouse sends nothing. `defDist` and
        -- `defHeight` are the orbit defaults for the hull (the
        -- `CamDistance` and `CamHeight` fields can override them).
        local camSmooth = {}
        local lastAimSeat

        -- The same camera angles drive the APC and helicopter weapons on the
        -- server. Send once for each new seat session, even if the mouse has
        -- not moved. `free` drops the helicopter turret gimbal clamp; the
        -- gunner steers the TV-guided missile with it.
        function CON.VehicleViewAim( ply, seat, body, free )
                local aim = ply:EyeAngles()
                local heliGunner = not free and body:GetClass() == "contention_veh_heli"
                        and ( seat:GetNWString( "con_role", "" ) == "gunner" or seat:GetNWFloat( "con_seatnum", 0 ) == 2 )
                if free then
                        aim = Angle( math.Clamp( math.NormalizeAngle( aim.p ), -89, 89 ), aim.y, 0 )
                elseif heliGunner then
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
                local now = CurTime()
                local forceSend = lastAimSeat ~= seat or not seat.conAimSent
                        or ( heliGunner and now >= ( seat.conAimNextRefresh or 0 ) )
                local moved = seat.conAimSent
                        and ( math.abs( sm.p - seat.conAimSent.p ) > 0.3
                                or math.abs( math.NormalizeAngle( sm.y - seat.conAimSent.y ) ) > 0.3 )
                if forceSend or ( moved and now >= ( seat.conAimNextSend or 0 ) ) then
                        seat.conAimSent = Angle( sm.p, sm.y, sm.r )
                        seat.conAimNextSend = now + 0.033
                        if heliGunner then seat.conAimNextRefresh = now + 0.5 end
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
                        desired = tr.HitPos + sm:Forward() * 12
                end

                return { origin = desired, angles = sm, fov = fov }
        end

        -- camera cache cleanup when a hull is removed (one hook for every hull)
        hook.Add( "EntityRemoved", "contention_veh_camclean", function( ent )
                camSmooth[ ent:EntIndex() ] = nil
        end )
end
