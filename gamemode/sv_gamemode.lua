-- Server: gamemode core. Teams, round state, tickets, loadouts, spawns, deaths.

-- Network strings -----------------------------------------------------------
util.AddNetworkString( "con_fx_beam" )
util.AddNetworkString( "con_reload_gesture" ) -- server -> client: restart a third-person reload gesture
util.AddNetworkString( "con_shoot_gesture" ) -- server -> client: restart a third-person firing gesture
util.AddNetworkString( "con_class" )        -- client -> server: choose class
util.AddNetworkString( "con_prim" )         -- client -> server: pick the acting primary (engineer)
util.AddNetworkString( "con_support_gadget" ) -- client -> server: team-specific Support gadget
util.AddNetworkString( "con_spawn_sel" )    -- client -> server: choose spawn point
util.AddNetworkString( "con_team" )         -- client -> server: team switch
util.AddNetworkString( "con_deploy" )       -- client -> server: spawn now
util.AddNetworkString( "con_deploy_result" ) -- server -> client: accepted or reason for refusal
util.AddNetworkString( "con_deploy_toggle" ) -- server -> client: F4 pressed; toggle the deploy menu
util.AddNetworkString( "con_spawnlist" )    -- client asks; server replies with the player's deployable spawn list
util.AddNetworkString( "con_editor" )       -- client -> server: editor ops
util.AddNetworkString( "con_editor_perm" )  -- client -> server: ask for editor
util.AddNetworkString( "con_editor_perm_res" ) -- server -> client: answer
util.AddNetworkString( "con_markers" )      -- server -> client: editor marker list (index-addressed)
util.AddNetworkString( "con_notify" )       -- server -> client: center notifications

-- Global state --------------------------------------------------------------
CON.Round = { state = 0, startedAt = 0, winner = 0, overAt = 0 } -- 0 warmup, 1 active, 2 over
CON.Tickets = { [CON.TEAM_COMBINE] = 0, [CON.TEAM_RESISTANCE] = 0 }
CON.Register = { capture = {}, spawn = {}, vehicle = {} } -- filled by entities

resource.AddWorkshop("3739182697")

local CFG = CON.Config
local bleedAccum = 0

local function GetKey( id )
        return "con_tickets_" .. id
end

function CON.UpdateTicketGlobals()
        for _, t in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
                SetGlobalInt( GetKey( t ), math.max( CON.Tickets[ t ] or 0, 0 ) )
        end
end

function CON.RegisterCapture( ent )
        if table.HasValue( CON.Register.capture, ent ) then return end
        table.insert( CON.Register.capture, ent )
end

function CON.RegisterSpawn( ent )
        if table.HasValue( CON.Register.spawn, ent ) then return end
        table.insert( CON.Register.spawn, ent )
end

function CON.RegisterVehicleSpawn( ent )
        if table.HasValue( CON.Register.vehicle, ent ) then return end
        table.insert( CON.Register.vehicle, ent )
end

function CON.GetCapturePoints()
        local out = {}
        for _, e in ipairs( CON.Register.capture ) do
                if IsValid( e ) then table.insert( out, e ) end
        end
        return out
end

function CON.CountFlags( teamId )
        local n = 0
        for _, cp in ipairs( CON.GetCapturePoints() ) do
                if cp:GetNWInt( "con_owner", 0 ) == teamId then n = n + 1 end
        end
        return n
end

-- Teams ---------------------------------------------------------------------
function CON.SetupTeams()
        team.SetUp( CON.TEAM_COMBINE, "Combine", CON.Colors[ CON.TEAM_COMBINE ] )
        team.SetUp( CON.TEAM_RESISTANCE, "Resistance", CON.Colors[ CON.TEAM_RESISTANCE ] )
end
CON.SetupTeams()

-- Round lifecycle -----------------------------------------------------------
function CON.CleanupDynamic()
        -- support turrets are real floor-turret NPCs; only OURS carry a con_owner
        -- (never touches one an admin spawned outside the mode)
        for _, e in ipairs( ents.FindByClass( "npc_turret_floor" ) ) do
                if e:GetNWInt( "con_owner", 0 ) ~= 0 then e:Remove() end
        end
        for _, c in ipairs( { "contention_ammo_crate", "contention_respawn_beacon", "contention_smoke_grenade" } ) do
                for _, e in ipairs( ents.FindByClass( c ) ) do e:Remove() end
        end
        CON.Vehicles.Cleanup()
        -- Combine air support: the Think hook only prunes gunships on expiry,
        -- so without this they survive a con_restart into the fresh round
        if CON.AirSupport and CON.AirSupport.Cleanup then
                CON.AirSupport.Cleanup()
        end
        -- The headcrab swarm has the same requirement: tracked crabs and
        -- falling shells both end with the round, and no hostile crab
        -- carries over.
        if CON.Swarm and CON.Swarm.Cleanup then
                CON.Swarm.Cleanup()
        end
        -- Resistance antlion groups expire with the round as well.
        if CON.AntlionSupport and CON.AntlionSupport.Cleanup then
                CON.AntlionSupport.Cleanup()
        end
end

-- Round-start movement lock ------------------------------------------------
-- The countdown is a ready-up beat, not live play: combatants stand still
-- while the reload and voice presentation runs. Humans keep a live camera
-- because this lock parks the move type instead of setting FL_FROZEN. Track
-- only the players this lock changed so an editor session or an admin freeze
-- is never cleared by accident.
--
-- Bots never receive FL_FROZEN. Fake clients still run their user command, so
-- the command gate in GM:StartCommand keeps them planted; a bot that was
-- never frozen cannot stay frozen after the countdown.
local roundStartLocked = setmetatable( {}, { __mode = "k" } )

function CON.RoundStartMovementLocked()
        return CON.Round.state == 0 and CON.Round.prepared
                and ( CON.Round.countdownEnd or 0 ) > CurTime()
end

function CON.LockForRoundStart( ply )
        if not IsValid( ply ) or not CON.RoundStartMovementLocked() then return false end
        if not CON.IsCombatTeam( ply:Team() ) or not ply:Alive() then return false end
        if ply:GetNWBool( "con_editing", false ) then return false end
        -- Cancel momentum already in the hull so the release does not sling
        -- the player forward. Player:SetVelocity is additive, so send back
        -- only the horizontal velocity.
        local vel = ply:GetVelocity()
        ply:SetVelocity( -Vector( vel.x, vel.y, 0 ) )
        if ply:IsBot() then return false end
        if roundStartLocked[ ply ] == nil then
                roundStartLocked[ ply ] = ply:GetMoveType()
        end
        ply:SetMoveType( MOVETYPE_NONE )
        return true
end

function CON.UnlockRoundStartPlayers()
        for ply, moveType in pairs( roundStartLocked ) do
                roundStartLocked[ ply ] = nil
                -- A dead or editing player is owned by another state now; its
                -- own respawn or editor release restores movement.
                if IsValid( ply ) and ply:Alive()
                        and not ply:GetNWBool( "con_editing", false ) then
                        ply:SetMoveType( moveType or MOVETYPE_WALK )
                end
        end
end

-- Reset the match into the pre-round hold without opening it. The countdown
-- runs after this reset so every live combatant is already on the fresh
-- loadout with the primary in hand while the start presentation plays.
-- Entities the gamemode builds from its saved map data. game.CleanUpMap
-- would delete them with everything else, so the round reset keeps them.
CON.CleanupKeepClasses = {
        "contention_capture_point",
        "contention_spawn_point",
        "contention_vehicle_spawn",
}

function CON.PrepareRoundStart()
        bleedAccum = 0
        CON.CleanupDynamic()
        -- Reset the map itself: props moved or broken, doors, debris,
        -- ragdolls and decals from the last round all return to the map's
        -- initial state.
        if game and game.CleanUpMap then
                game.CleanUpMap( false, CON.CleanupKeepClasses )
        end
        CON.Tickets[ CON.TEAM_COMBINE ] = CFG.StartTickets
        CON.Tickets[ CON.TEAM_RESISTANCE ] = CFG.StartTickets
        CON.UpdateTicketGlobals()
        CON.Round = { state = 0, startedAt = 0, winner = 0, overAt = 0, countdownEnd = 0, prepared = true }
        SetGlobalInt( "con_round_state", 0 )
        SetGlobalFloat( "con_round_endat", 0 )
        SetGlobalFloat( "con_round_countdown", 0 )
        SetGlobalInt( "con_round_winner", 0 )
        CON.ResetFlags()

        for _, ply in ipairs( player.GetAll() ) do
                ply.conSpawnChosen = nil
                ply.conReady = false
                -- PlayerDeath consumes conTeamSwitch only inside an active round,
                -- so a warmup pick-kill leaves the flag stale past this check.
                -- Without the reset here, their first active-round death would
                -- avoid a ticket that they owed. Fresh joins now pick a side
                -- during warmup through the join menu by design.
                ply.conTeamSwitch = nil
                -- Release any live map editor session so the frozen body rejoins
                if ply:GetNWBool( "con_editing", false ) then
                        -- restore the despawned editor body, then the combat respawn
                        -- below puts them back in the world properly
                        CON.EditorEndSession( ply )
                end
                -- Battle Points and elite selections belong to one round.
                if CON.ClearEliteState then CON.ClearEliteState( ply, true ) end
                -- Everyone on a combat team comes back, the dead included. Only
                -- a fresh join still choosing a class waits for their deploy.
                if CON.IsCombatTeam( ply:Team() ) and ( ply:IsBot() or not ply.conAwaitFirstDeploy ) then ply:Spawn() end
        end
end

function CON.StartRound( prepared )
        if not prepared then CON.PrepareRoundStart() end
        CON.Round = { state = 1, startedAt = CurTime(), winner = 0, overAt = 0 }
        SetGlobalInt( "con_round_state", 1 )
        SetGlobalFloat( "con_round_endat", CurTime() + CFG.RoundTime )
        SetGlobalFloat( "con_summon_unlock", CurTime() + ( CFG.SummonLockout or 300 ) )
        SetGlobalFloat( "con_round_countdown", 0 )
        SetGlobalInt( "con_round_winner", 0 )
        CON.UnlockRoundStartPlayers()

        if prepared then
                -- Bots cannot click deploy. The reset already ran before the
                -- countdown, so a bot that died during it would otherwise
                -- open the round as a corpse. The old reset respawned every
                -- bot at open; keep that guarantee for the dead ones without
                -- teleporting the bots that survived.
                for _, ply in ipairs( player.GetAll() ) do
                        if ply:IsBot() and not ply:Alive() and CON.IsCombatTeam( ply:Team() ) then
                                ply:Spawn()
                        end
                end
        end

        CON.ChatAll( "Conquest started! Capture and hold control points to bleed the enemy tickets." )
        hook.Run( "ContentionRoundStart" )
end

function CON.EndRound( winner )
        if CON.Round.state ~= 1 then return end
        CON.Round.state = 2
        CON.Round.winner = winner or 0
        CON.Round.overAt = CurTime()
        SetGlobalInt( "con_round_state", 2 )
        SetGlobalInt( "con_round_winner", CON.Round.winner )
        SetGlobalFloat( "con_round_endat", 0 )
        if CON.Round.winner == 0 then
                CON.ChatAll( "The round ended in a draw." )
        else
                CON.ChatAll( CON.TeamName( CON.Round.winner ) .. " has won the round!" )
        end
        hook.Run( "ContentionRoundEnd", CON.Round.winner )
end

function CON.RestartRound( delay )
        timer.Simple( delay or 8, function()
                -- the next round also honours the minimum-team rule: instead of
                -- launching immediately it re-enters the waiting state and opens
                -- once both sides reach the population requirement
                if CON.Round.state == 2 then CON.WaitForRound() end
        end )
end

-- Minimum team population -----------------------------------------------------
-- The round countdown (RoundTime) must not start until BOTH teams have at
-- least con_quota combat players - humans and bots count alike, since NextBot
-- bots occupy real player slots. The requirement is clamped to what the
-- server can actually hold so a small-slot server is never locked out.
local roundQuota = CreateConVar( "con_quota", tostring( CFG.MinPlayersPerTeam or 10 ),
        FCVAR_ARCHIVE + FCVAR_NOTIFY,
        "Combat players each team needs before the round countdown starts", 1, 64 )

function CON.GetRoundQuota()
        local requested = math.max( roundQuota:GetInt(), 1 )
        local capacity = math.max( 1, math.floor( ( game.MaxPlayers() - 2 ) / 2 ) )
        return math.min( requested, capacity )
end

function CON.CountCombatTeam( teamId )
        local n = 0
        for _, ply in ipairs( player.GetAll() ) do
                if ply:Team() == teamId then n = n + 1 end
        end
        return n
end

function CON.TeamsReadyForRound()
        local need = CON.GetRoundQuota()
        SetGlobalInt( "con_wait_need", need )
        for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
                if CON.CountCombatTeam( teamId ) < need then return false end
        end
        return true
end

-- The pre-round hold. Once both sides qualify, a full ten-second countdown
-- runs before the round opens. A team dropping below the requirement cancels
-- the countdown and returns the HUD to the waiting banner. The countdown end
-- time is a global so every client can show the same counter and ticks.
function CON.BeginRoundCountdown( forced )
        local length = math.max( CFG.RoundStartCountdown or 10, 0 )
        if length <= 0 or ( CON.Round.countdownEnd or 0 ) > 0 then return false end
        CON.Round.countdownEnd = CurTime() + length
        SetGlobalFloat( "con_round_countdown", CON.Round.countdownEnd )
        if forced then
                CON.ChatAll( string.format( "Admin restart. The round starts in %d seconds.", length ) )
        else
                CON.ChatAll( string.format( "Both sides are full. The round starts in %d seconds.", length ) )
        end
        hook.Run( "ContentionRoundCountdown", length )
        return true
end

function CON.CancelRoundCountdown()
        if ( CON.Round.countdownEnd or 0 ) <= 0 then return false end
        CON.Round.countdownEnd = 0
        SetGlobalFloat( "con_round_countdown", 0 )
        CON.UnlockRoundStartPlayers()
        CON.ChatAll( "Round countdown cancelled - waiting for players again." )
        return true
end

-- Waiting state: the round global stays 0 (warmup) - the HUD shows a
-- WAITING FOR PLAYERS banner, capture stays idle and players may roam and
-- pick classes - while a 1s poll watches the population. When both sides
-- qualify it arms the countdown, and it opens the round when the countdown
-- expires. Chat keeps everyone posted about the deficit or a cancellation.
-- `force` runs the same countdown immediately without the population gate;
-- con_restart uses it so an admin override still shows the start flow.
function CON.WaitForRound( force )
        CON.Round = { state = 0, startedAt = 0, winner = 0, overAt = 0, countdownEnd = 0 }
        SetGlobalInt( "con_round_state", 0 )
        SetGlobalFloat( "con_round_endat", 0 )
        SetGlobalFloat( "con_round_countdown", 0 )
        SetGlobalInt( "con_round_winner", 0 )
        CON.Tickets[ CON.TEAM_COMBINE ] = 0
        CON.Tickets[ CON.TEAM_RESISTANCE ] = 0
        CON.UpdateTicketGlobals()
        -- Re-entering the waiting hold always releases a stale ready-up lock
        -- (for example when an admin restarts the wait during a countdown).
        CON.UnlockRoundStartPlayers()

        local forced = force and true or false
        local announced = 0
        local function poll()
                if CON.Round.state ~= 0 then
                        timer.Remove( "contention_roundwait" )
                        return
                end
                -- An admin restart keeps its countdown armed even when the
                -- population is below the normal requirement.
                local ready = forced or CON.TeamsReadyForRound()
                if ( CON.Round.countdownEnd or 0 ) > 0 then
                        if not ready then
                                CON.CancelRoundCountdown()
                                announced = CurTime()
                                return
                        end
                        if CurTime() < CON.Round.countdownEnd then return end
                        CON.Round.countdownEnd = 0
                        SetGlobalFloat( "con_round_countdown", 0 )
                        timer.Remove( "contention_roundwait" )
                        -- The match was already reset before the countdown.
                        CON.StartRound( true )
                        return
                end
                if not ready then
                        if CurTime() - announced > 20 then
                                announced = CurTime()
                                CON.ChatAll( string.format( "Waiting for players - Combine %d, Resistance %d. The round timer starts when both sides field %d.",
                                        CON.CountCombatTeam( CON.TEAM_COMBINE ),
                                        CON.CountCombatTeam( CON.TEAM_RESISTANCE ),
                                        GetGlobalInt( "con_wait_need", CFG.MinPlayersPerTeam or 10 ) ) )
                        end
                        return
                end
                if not CON.Round.prepared then CON.PrepareRoundStart() end
                if CON.BeginRoundCountdown( forced ) then
                        CON.PlayRoundStartPresentation()
                else
                        -- A zero-length configured countdown opens at once.
                        timer.Remove( "contention_roundwait" )
                        CON.StartRound( true )
                end
        end

        timer.Remove( "contention_roundwait" )
        timer.Create( "contention_roundwait", 1, 0, poll )
        if forced then poll() end
end

-- Chat helpers --------------------------------------------------------------
function CON.ChatAll( msg )
        for _, ply in ipairs( player.GetAll() ) do
                ply:ChatPrint( "[Contention] " .. msg )
        end
        print( "[Contention] " .. msg )
end

function CON.CenterNotifyAll( msg, life )
        net.Start( "con_notify" )
        net.WriteString( msg )
        net.WriteFloat( life or 4 )
        net.Broadcast()
end

function CON.Chat( ply, msg )
        if IsValid( ply ) then ply:ChatPrint( "[Contention] " .. msg ) end
end

-- Tickets -------------------------------------------------------------------
function CON.AddTickets( teamId, delta )
        local before = CON.Tickets[ teamId ] or 0
        CON.Tickets[ teamId ] = math.max( before + delta, 0 )
        CON.UpdateTicketGlobals()
        -- One low-ticket announcement per team per round, on the drop that
        -- crosses the warning line (sv_voice.lua plays the lines).
        local warnAt = CFG.TicketWarning or 50
        local after = CON.Tickets[ teamId ]
        if CON.Round.state == 1 and before > warnAt and after <= warnAt and after > 0 then
                CON.Round.ticketWarned = CON.Round.ticketWarned or {}
                if not CON.Round.ticketWarned[ teamId ] then
                        CON.Round.ticketWarned[ teamId ] = true
                        hook.Run( "ContentionTicketsLow", teamId, after )
                end
        end
end

function GM:Think()
        if CON.Round.state ~= 1 then return end

        local timeLeft = GetGlobalFloat( "con_round_endat", 0 ) - CurTime()
        if timeLeft <= 0 then
                local a = CON.Tickets[ CON.TEAM_COMBINE ]
                local b = CON.Tickets[ CON.TEAM_RESISTANCE ]
                if a > b then
                        CON.EndRound( CON.TEAM_COMBINE )
                elseif b > a then
                        CON.EndRound( CON.TEAM_RESISTANCE )
                else
                        CON.EndRound( 0 )
                end
                CON.RestartRound( 10 )
                return
        end

        bleedAccum = bleedAccum + FrameTime()
        if bleedAccum >= CFG.BleedInterval then
                bleedAccum = 0
                local f1 = CON.CountFlags( CON.TEAM_COMBINE )
                local f2 = CON.CountFlags( CON.TEAM_RESISTANCE )
                if f1 > f2 then
                        CON.AddTickets( CON.TEAM_RESISTANCE, -CFG.TicketsPerFlagAdvantage * ( f1 - f2 ) )
                elseif f2 > f1 then
                        CON.AddTickets( CON.TEAM_COMBINE, -CFG.TicketsPerFlagAdvantage * ( f2 - f1 ) )
                end

                if CON.Tickets[ CON.TEAM_COMBINE ] <= 0 then
                        CON.EndRound( CON.TEAM_RESISTANCE )
                        CON.RestartRound( 10 )
                elseif CON.Tickets[ CON.TEAM_RESISTANCE ] <= 0 then
                        CON.EndRound( CON.TEAM_COMBINE )
                        CON.RestartRound( 10 )
                end
        end
end

-- Overlap ghosting ------------------------------------------------------------
-- Bots are real player entities, and live fire often makes players and bots
-- overlap. Overlapping entities look incorrect (live-tester request: make
-- overlapping entities transparent until they separate). Every 0.33 seconds,
-- each living combat player whose hull intersects another hull is rendered
-- translucent until the hulls separate.
local function hullsOverlap( a, b )
        local pa, pb = a:GetPos(), b:GetPos()
        if math.abs( pa.x - pb.x ) >= 32 then return false end
        if math.abs( pa.y - pb.y ) >= 32 then return false end
        return math.abs( pa.z - pb.z ) < 72
end

timer.Create( "contention_ghost_overlap", 0.33, 0, function()
        -- The ready-up countdown owns movement: do not shove or teleport
        -- overlapping bots while the round-start lock is active. Ghost
        -- transparency still updates so stacked spawns stay readable.
        local movementLocked = CON.RoundStartMovementLocked and CON.RoundStartMovementLocked()
        local living = {}
        for _, e in ipairs( player.GetAll() ) do
                if e:Alive() and CON.IsCombatTeam( e:Team() )
                        and not e:InVehicle() and not e:GetNWBool( "con_editing", false ) then
                        table.insert( living, e )
                end
        end

        local ghosted = {}

        -- live-tester follow-up: ghosted bots kept knotting INSIDE each other --
        -- transparency fixes the look, not the overlapping hulls. Overlapping
        -- bot pairs get a horizontal separation impulse each pass; humans keep
        -- control of their own movement.
        local function shove( e, from )
                if not e:IsBot() or not e:OnGround() then return end
                local push = e:GetPos() - from:GetPos()
                push.z = 0
                if push:LengthSqr() < 1 then push = VectorRand() end
                push:Normalize()
                -- Player:SetVelocity is additive for players; offsetting by current
                -- horizontal speed keeps this a steady ~220u/s kick either way
                local cur = e:GetVelocity()
                e:SetVelocity( push * 220 - Vector( cur.x, cur.y, 0 ) )
        end

        -- Second layer: a pair can stay together when both bots keep moving
        -- toward the same objective (groups on the same route). A positional
        -- correction therefore applies after the bots do not separate.
        local function separate( e, other )
                local pos = e:GetPos()
                local dirs = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }
                for _, d in ipairs( dirs ) do
                        local cand = pos + Vector( d[ 1 ] * 60, d[ 2 ] * 60, 0 )
                        local tr = util.TraceHull( {
                                start = pos + Vector( 0, 0, 4 ),
                                endpos = cand + Vector( 0, 0, 4 ),
                                mins = Vector( -16, -16, 0 ),
                                maxs = Vector( 16, 16, 72 ),
                                mask = MASK_SOLID,
                                filter = { e, other },
                        } )
                        if not tr.StartSolid and not tr.Hit then
                                e:SetPos( cand )
                                local cur = e:GetVelocity()
                                e:SetVelocity( -Vector( cur.x, cur.y, 0 ) )
                                return true
                        end
                end
                return false
        end

        for i = 1, #living do
                for j = i + 1, #living do
                        local a, b = living[ i ], living[ j ]
                        if hullsOverlap( a, b ) then
                                ghosted[ a ] = true
                                ghosted[ b ] = true
                                if not movementLocked then
                                        shove( a, b )
                                        shove( b, a )
                                end
                                a.conOverlapSince = a.conOverlapSince or CurTime()
                                b.conOverlapSince = b.conOverlapSince or CurTime()
                                -- fused for over a second: hard-untangle ONE of the pair
                                -- (bots only, humans are in control of their own body)
                                local mover = ( a:IsBot() and a ) or ( b:IsBot() and b )
                                if not movementLocked and mover
                                        and CurTime() - ( mover.conOverlapSince or CurTime() ) > 1.2 then
                                        separate( mover, ( mover == a ) and b or a )
                                        mover.conOverlapSince = CurTime()
                                end
                        end
                end
        end

        -- separated pairs drop their fuse clocks
        for _, e in ipairs( living ) do
                if not ghosted[ e ] and e.conOverlapSince then e.conOverlapSince = nil end
        end

        -- only touch rendering on state changes so a stable overlap never
        -- re-networks color updates
        local function setGhost( e, ghost )
                e.conGhost = ghost and true or nil
                e:SetRenderMode( ghost and RENDERMODE_TRANSALPHA or RENDERMODE_NORMAL )
                e:SetColor( ghost and Color( 255, 255, 255, 70 ) or color_white )
        end

        for _, e in ipairs( living ) do
                if ghosted[ e ] and not e.conGhost then
                        setGhost( e, true )
                elseif not ghosted[ e ] and e.conGhost then
                        setGhost( e, false )
                end
        end

        -- dead or respawned entities drop any ghost state they were carrying
        for _, e in ipairs( player.GetAll() ) do
                local inactive = not e:Alive() or not CON.IsCombatTeam( e:Team() )
                        or e:InVehicle() or e:GetNWBool( "con_editing", false )
                if e.conGhost and inactive then
                        setGhost( e, false )
                end
                if e.conOverlapSince and inactive then
                        e.conOverlapSince = nil
                end
        end
end )

-- Loadout -------------------------------------------------------------------
-- Reserves for the stock HL2 loadout weapons (engine SWEPs carry no
-- ContentionReserve); keyed by weapon class. This table is also the
-- PlayerCanPickupWeapon allowance below, so every stock loadout weapon
-- must appear here or it is created but never holstered.
local HL2_RESERVES = {
        ["weapon_pistol"] = 72,
        ["weapon_frag"] = 3,
        -- The crossbow carries as many shots as the Combine sniper rifle:
        -- 1 loaded bolt + 41 reserve = 6 + 36 (contention_sniper).
        ["weapon_crossbow"] = 41,
        ["weapon_slam"] = 5,
        -- The HL2 laser-guided launcher (Engineer option) carries as many
        -- rockets as the Contention RPG: 1 loaded + 3 reserve. HL2's RPG has
        -- no magazine, so all four sit in the reserve.
        ["weapon_rpg"] = 4,
}

-- HL2 RPG rockets come from the engine launcher with the skill value
-- sk_plr_dmg_rpg, which can differ from the Contention RPG's 200. Seed the
-- same damage so the two launcher options hit equally hard.
local HL2_RPG_DAMAGE = 200
hook.Add( "OnEntityCreated", "contention_hl2_rpg_damage", function( ent )
        if not IsValid( ent ) or ent:GetClass() ~= "rpg_missile" then return end
        timer.Simple( 0, function()
                if not IsValid( ent ) then return end
                local owner = ent:GetOwner()
                if not ( IsValid( owner ) and owner:IsPlayer() ) then return end
                local wep = owner:GetActiveWeapon()
                if not ( IsValid( wep ) and wep:GetClass() == "weapon_rpg" ) then return end
                ent:SetSaveValue( "m_flDamage", HL2_RPG_DAMAGE )
        end )
end )

function CON.GiveLoadout( ply )
        local classId = CON.GetEffectiveClassId( ply )
        local teamId = ply:Team()
        ply:StripWeapons()
        ply:StripAmmo()

        local primary
        for _, wepClass in ipairs( CON.OrderLoadout( classId, teamId, ply.conPrim, ply.conSupportGadget ) ) do
                local wep = ply:Give( wepClass )
                if IsValid( wep ) then
                        local reserve = wep.ContentionReserve or HL2_RESERVES[ wepClass ]
                        local at = wep:GetPrimaryAmmoType()
                        if reserve and at and at >= 0 then
                                if HL2_RESERVES[ wepClass ] then
                                        -- Set, do not top up. The engine give path also
                                        -- applies its default ammunition grant on top of
                                        -- this value (build 56 diagnostic: the pistol
                                        -- received 72 + 160 from the engine default, and
                                        -- the grenade received 3 + 1). Addition would
                                        -- count the grant twice.
                                        ply:SetAmmo( reserve, at )
                                else
                                        ply:GiveAmmo( reserve, at, true )
                                end
                        end
                        -- Deterministic first magazine for the engine
                        -- sidearms: fill to the clip size immediately
                        -- (grenades have no clip and skip this step).
                        if HL2_RESERVES[ wepClass ] and wep:GetMaxClip1() > 0 then
                                wep:SetClip1( wep:GetMaxClip1() )
                        end
                        if not primary then primary = wepClass end
                end
        end

        if primary then ply:SelectWeapon( primary ) end
end

-- Put the acting primary back in the player's hands. This is the same order
-- GiveLoadout uses (chosen engineer primary or selected faction gadget first),
-- so a player who was holding a sidearm during warmup starts the countdown
-- with the weapon they will actually fight with.
function CON.SelectPrimaryWeapon( ply )
        if not IsValid( ply ) or not ply:Alive() then return false end
        local classId = CON.GetEffectiveClassId( ply )
        for _, wepClass in ipairs( CON.OrderLoadout( classId, ply:Team(), ply.conPrim, ply.conSupportGadget ) ) do
                local wep = ply.GetWeapon and ply:GetWeapon( wepClass ) or nil
                if IsValid( wep ) then
                        ply:SelectWeapon( wepClass )
                        return true
                end
        end
        return false
end

-- The countdown presentation: primary in hand, then one cosmetic reload
-- gesture. The gesture is third-person only and uses the active weapon's
-- hold type, so it is purely visual. The presentation hook after the reload
-- beat lets sv_voice.lua cue the match-start lines in the intended order.
local roundStartSerial = 0
function CON.PlayRoundStartPresentation()
        roundStartSerial = roundStartSerial + 1
        local serial = roundStartSerial
        local players = {}
        for _, ply in ipairs( player.GetAll() ) do
                if IsValid( ply ) and ply:Alive() and CON.IsCombatTeam( ply:Team() )
                        and not ply:GetNWBool( "con_editing", false ) then
                        CON.SelectPrimaryWeapon( ply )
                        CON.LockForRoundStart( ply )
                        players[ #players + 1 ] = ply
                end
        end
        if not ( timer and timer.Simple ) then return end
        timer.Simple( 0.5, function()
                if serial ~= roundStartSerial or CON.Round.state ~= 0 then return end
                if ( CON.Round.countdownEnd or 0 ) <= CurTime() then return end
                for _, ply in ipairs( players ) do
                        if IsValid( ply ) and ply:Alive() and not ply:GetNWBool( "con_editing", false )
                                and CON.ReloadAnim then
                                CON.ReloadAnim( ply )
                        end
                end
                hook.Run( "ContentionRoundStartPresentation" )
        end )
end

-- Shared NPC-to-vehicle relation rule. The turret, the air support, and the
-- headcrab swarm all use the same rule shape: owner 0 hulls receive one
-- disposition, owned hulls receive a match or hate disposition, the priority
-- is 90, and the rule excludes the entity itself. One rule keeps the copies
-- aligned. Each caller passes its own owner-0 disposition.
function CON.RelateNPCToVehicles( ent, teamId, neutralDisp )
        for _, other in ipairs( ents.FindByClass( "contention_veh_*" ) ) do
                if other ~= ent then
                        local otherOwner = other.GetNWInt and other:GetNWInt( "con_owner", 0 ) or 0
                        if otherOwner == 0 then
                                ent:AddEntityRelationship( other, neutralDisp, 90 )
                        else
                                ent:AddEntityRelationship( other, otherOwner == teamId and D_LI or D_HT, 90 )
                        end
                end
        end
end

-- Support turret -------------------------------------------------------------
-- The deployable is the REAL HL2 floor turret (npc_turret_floor) and fights
-- with its own AI; these hooks only keep team relationships fresh (players,
-- bots and our vehicles) and settle placer bookkeeping whenever a turret
-- leaves the world for any reason.
function CON.TurretRelations()
        for _, t in ipairs( ents.FindByClass( "npc_turret_floor" ) ) do
                local teamId = t:GetNWInt( "con_owner", 0 )
                if teamId ~= 0 then
                        CON.RelateNPCToPlayers( t, teamId )
                        -- Only summoned antlions are team-owned; leave map NPCs alone.
                        for _, entry in ipairs( CON.AntlionSupport and CON.AntlionSupport.active or {} ) do
                                local antlion = entry.ent
                                if IsValid( antlion ) then
                                        local disposition = entry.team == teamId and D_LI or D_HT
                                        t:AddEntityRelationship( antlion, disposition, 99 )
                                        antlion:AddEntityRelationship( t, disposition, 99 )
                                end
                        end
                        -- Headcrab swarm: loyal crabs and their own side's
                        -- turrets leave each other alone; enemy and feral
                        -- crabs are fought (sv_swarm.lua).
                        for _, entry in ipairs( CON.Swarm and CON.Swarm.active or {} ) do
                                local crab = entry.ent
                                if IsValid( crab ) and crab.AddEntityRelationship and CON.Swarm.Disposition then
                                        local disposition = CON.Swarm.Disposition( entry.team, entry.feral, teamId )
                                        t:AddEntityRelationship( crab, disposition, 99 )
                                        crab:AddEntityRelationship( t, disposition, 99 )
                                end
                        end
                        -- Vehicles are prop-based scripted entities, and the
                        -- shared rule covers them. Neutral vehicles (owner 0,
                        -- for example an unassigned helicopter marker) must not
                        -- receive D_HT, or every deployed turret attacks parked
                        -- unclaimed helicopters (live report: "bots attack it
                        -- (its neutral)"). The D_NU argument to the shared rule
                        -- records that requirement.
                        CON.RelateNPCToVehicles( t, teamId, D_NU )
                end
        end
end

-- A knocked-over floor turret lies harmless, and bots kept shooting at it
-- (build 243 report). A tipped turret that nobody stands back up within
-- TURRET_TIP_LIFETIME seconds is destroyed.
local TURRET_TIP_LIFETIME = 45

function CON.TurretTipped( t )
        return IsValid( t ) and t.GetUp ~= nil and t:GetUp().z < 0.5
end

function CON.TurretTipCheck( now )
        for _, t in ipairs( ents.FindByClass( "npc_turret_floor" ) ) do
                if t:GetNWInt( "con_owner", 0 ) ~= 0 then
                        if CON.TurretTipped( t ) then
                                t.conTippedAt = t.conTippedAt or now
                                if now - t.conTippedAt >= TURRET_TIP_LIFETIME then
                                        local fx = EffectData()
                                        fx:SetOrigin( t:WorldSpaceCenter() )
                                        util.Effect( "Explosion", fx )
                                        t:Remove()
                                end
                        else
                                t.conTippedAt = nil
                        end
                end
        end
end

timer.Create( "contention_turret_relations", 4, 0, function()
        CON.TurretRelations()
        CON.TurretTipCheck( CurTime() )
end )

hook.Add( "EntityRemoved", "contention_turret_account", function( ent )
        if not ent.conContention then return end
        local placer = ent.conContention
        if IsValid( placer ) then
                placer:SetNWInt( "con_turrets", math.max( 0, placer:GetNWInt( "con_turrets", 0 ) - 1 ) )
        end
end )

-- Used by the resupply pulse of the ammunition pack crate.
local REFILL = {
        ["SMG1"] = 120,
        ["AR2"] = 90,
        ["RPG_Round"] = 4,
        ["Buckshot"] = 32,
        ["357"] = 18,
        ["Pistol"] = 72,
        ["Grenade"] = 3,
        -- The crossbow reloads one bolt at a time, so its reserve refills to
        -- the sniper rifle's 18 reserve plus 5 of its 6 round magazine.
        ["XBowBolt"] = 23,
}

function CON.RefillPlayerAmmo( ply )
        if not IsValid( ply ) or not ply:Alive() then return false end
        local changed = false
        for ammo, amount in pairs( REFILL ) do
                local cur = ply:GetAmmoCount( ammo )
                local need = amount - cur
                if need > 0 then
                        ply:GiveAmmo( need, ammo, true )
                        local after = ply:GetAmmoCount( ammo )
                        if after < cur then
                                ply:GiveAmmo( cur - after, ammo, true ) -- never reduce existing reserves
                        elseif after > cur then
                                changed = true
                        end
                end
        end
        for _, wep in ipairs( ply:GetWeapons() ) do
                if IsValid( wep ) and wep.ContentionGun and wep:Clip1() < wep:GetMaxClip1() then
                        wep:SetClip1( wep:GetMaxClip1() )
                        changed = true
                end
        end
        return changed
end

-- Player hooks --------------------------------------------------------------
function GM:PlayerInitialSpawn( ply )
        -- team balance: a spawned bot joins its queued side (CON.BotsTakePending,
        -- sv_bots middleware over CreateNextBot), an un-queued bot auto-balances
        -- to the lower-count side, a fresh join of an existing combat team keeps
        -- its side - and a fresh HUMAN join is left team 0 on purpose: the join
        -- menu (cl_teamselect) turns the decision over to the joiner via
        -- "PLAY AS RESISTANCE / PLAY AS COMBINE", the old silent lower-count
        -- assignment chose for them with no say in it. con_team's first-pick
        -- branch below resolves the menu.
        local pending = CON.BotsTakePending( ply )
        if pending then
                ply:SetTeam( pending )
        elseif ply:IsBot() then
                local n1 = 0
                local n2 = 0
                for _, other in ipairs( player.GetAll() ) do
                        if other ~= ply then
                                if other:Team() == CON.TEAM_COMBINE then n1 = n1 + 1 end
                                if other:Team() == CON.TEAM_RESISTANCE then n2 = n2 + 1 end
                        end
                end
                ply:SetTeam( n1 <= n2 and CON.TEAM_COMBINE or CON.TEAM_RESISTANCE )
        elseif CON.IsCombatTeam( ply:Team() ) then
                -- keep
        end

        if not ply:IsBot() and not CON.IsCombatTeam( ply:Team() ) then
                ply.conAwaitFirstDeploy = true
        end
        ply.conClass = ply.conClass or "assault"
        ply:SetNWString( "con_class", ply.conClass )
        ply.conReady = false
        ply.conSpawnChosen = nil
        ply:SetNWInt( "con_score", 0 )
        -- Battle Points and elite selections belong to one round.
        if CON.ClearEliteState then CON.ClearEliteState( ply, true ) end
end

function GM:PlayerSpawn( ply )
        local teamId = ply:Team()
        if not ply:IsBot() and ( not CON.IsCombatTeam( teamId ) or ply.conAwaitFirstDeploy ) then
                ply:StripWeapons()
                ply:StripAmmo()
                ply:Spectate( OBS_MODE_ROAMING )
                ply:GodEnable()
                return
        end
        ply.conDiedAt = nil
        ply:SetNWFloat( "con_diedat", 0 )
        ply:UnSpectate()
        ply:GodDisable()
        CON.EquipClass( ply )

        local pos, ang, spawnSource = CON.ChooseSpawnPos( ply )
        if pos then
                ply:SetPos( pos )
                ply:SetAngles( ang or angle_zero )
                ply:SetEyeAngles( ang or angle_zero )
                CON.ScoreBeaconSpawn( ply, spawnSource )
        end
        -- Bots use this to avoid dropping supplies on their own spawn pad.
        if pos then ply.conSpawnPos = pos end
        ply.conSpawnChosen = nil

        -- A player who deploys during the countdown joins the ready-up hold
        -- with everyone else.
        CON.LockForRoundStart( ply )
        hook.Run( "ContentionPlayerSpawned", ply )
end

-- Apply the selected class to a living body: model, hands, speeds, health
-- and loadout. PlayerSpawn runs it before placing the player, and a class
-- change at a respawn point runs it in place (CON.ChangeClassInPlace).
function CON.EquipClass( ply )
        local teamId = ply:Team()
        -- An elite selection applies to this life only. The helper deducts the
        -- cost and clears the selection before the loadout is built.
        local eliteId = CON.TakeEliteForSpawn and CON.TakeEliteForSpawn( ply ) or nil
        ply.conEliteActive = eliteId
        ply:SetNWString( "con_elite", eliteId or "" )
        local classId = eliteId or ply.conClass or "assault"

        local class = CON.GetClassOrDefault( classId )
        ply:SetModel( CON.GetClassModel( classId, teamId ) )
        ply:SetSkin( CON.GetClassSkin( classId, teamId ) )
        ply:SetupHands()
        ply:SetWalkSpeed( class.speeds.walk )
        ply:SetRunSpeed( class.speeds.run )
        ply:SetJumpPower( 190 )
        ply:SetHealth( class.health )
        ply:SetMaxHealth( class.health )
        -- Player armor is retired; clear any value carried from an older life or addon.
        ply:SetArmor( 0 )
        ply:SetNWString( "con_class", ply.conClass or "assault" )
        ply:SetNWFloat( "con_spawnedat", CurTime() )
        ply.conReady = false

        -- clear overlap ghosting carried across a death/respawn
        if ply.conGhost then
                ply.conGhost = nil
                ply:SetRenderMode( RENDERMODE_NORMAL )
                ply:SetColor( color_white )
        end
        ply.conOverlapSince = nil

        CON.GiveLoadout( ply )
end

-- Class changes at a respawn point. A living player who presses DEPLOY used
-- to be killed so the new class applied on the respawn. Standing within this
-- distance of one of their own spawn options (team base, owned point or
-- beacon; squad mates do not count), the new class applies on the spot.
local CLASS_CHANGE_RADIUS = 350

function CON.RespawnPointNear( ply, radius )
        if not IsValid( ply ) or not CON.GetSpawnablesForPlayer then return nil end
        radius = radius or CLASS_CHANGE_RADIUS
        local pos = ply:GetPos()
        for _, e in ipairs( CON.GetSpawnablesForPlayer( ply ) or {} ) do
                if e.kind ~= "squad" and IsValid( e.ent ) and e.ent:GetPos():Distance( pos ) <= radius then
                        return e.ent
                end
        end
        return nil
end

-- True when the change was applied in place. A player who picked a
-- different spawn point in the deploy menu still redeploys there.
function CON.ChangeClassInPlace( ply )
        if not IsValid( ply ) or not ply:Alive() then return false end
        if ply.InVehicle and ply:InVehicle() then return false end
        local near = CON.RespawnPointNear( ply )
        if not near then return false end
        if IsValid( ply.conSpawnChosen ) and ply.conSpawnChosen ~= near then return false end
        ply.conSpawnChosen = nil
        CON.EquipClass( ply )
        if CON.SelectPrimaryWeapon then CON.SelectPrimaryWeapon( ply ) end
        CON.Chat( ply, "Class changed at the respawn point." )
        return true
end

function GM:PlayerSetHandsModel( ply, ent )
        if ply:Team() == CON.TEAM_COMBINE then
                ent:SetModel( "models/weapons/c_arms_combine.mdl" )
        else
                ent:SetModel( "models/weapons/c_arms_citizen.mdl" )
        end
        return true
end

function GM:PlayerDeath( victim, inflictor, attacker )
        victim.conDiedAt = CurTime()
        victim.conReady = false
        victim:SetNWFloat( "con_diedat", CurTime() )
        -- The elite class covers one life. Clear the active grant here so the
        -- next respawn returns to the selected standard class.
        if CON.ClearEliteActive then CON.ClearEliteActive( victim ) end

        -- alive F4 DEPLOY = redeploy request (see the con_deploy receiver):
        -- re-arm respawn immediately while the executing kill runs, so the
        -- redeploy comes back after the plain respawn delay at the queued point
        if victim.conRedeploy then
                victim.conRedeploy = nil
                victim.conReady = true
        end
        -- conSpawnChosen deliberately SURVIVES death: the natural flow is
        -- "click Combine Base, click DEPLOY" and the F4 DEPLOY click only sets
        -- conReady while dead - wiping the choice here sent the respawn to an
        -- auto-picked point instead (live report: "Choose Base" listed but
        -- deploying elsewhere). PlayerSpawn consumes-and-clears it; StartRound
        -- and team switching are the only conditions that reset it.

        if CON.Round.state ~= 1 then return end
        if not CON.IsCombatTeam( victim:Team() ) then return end

        -- deaths triggered by team switching do not charge the (new) team a ticket
        local teamSwitch = victim.conTeamSwitch
        if teamSwitch then
                victim.conTeamSwitch = nil
        else
                CON.AddTickets( victim:Team(), -CFG.TicketsPerDeath )
        end

        local function resolveKiller( ent )
                if not IsValid( ent ) then return nil end
                if ent.IsPlayer and ent:IsPlayer() then return ent end
                if IsValid( ent.conContention ) and ent.conContention.IsPlayer and ent.conContention:IsPlayer() then
                        return ent.conContention
                end
                if ent.GetNWEntity and ( not ent.GetNWInt or ent:GetNWInt( "con_owner", -1 ) ~= 0 ) then
                        local caller = ent:GetNWEntity( "con_caller" )
                        if IsValid( caller ) and caller.IsPlayer and caller:IsPlayer() then return caller end
                end
                if ent.GetOwner then
                        local owner = ent:GetOwner()
                        if IsValid( owner ) and owner.IsPlayer and owner:IsPlayer() then return owner end
                end
                return nil
        end
        local credited = resolveKiller( attacker ) or resolveKiller( inflictor )
        if IsValid( credited ) and credited ~= victim and CON.IsCombatTeam( credited:Team() ) and credited:Team() ~= victim:Team() then
                credited:SetNWInt( "con_kills", credited:GetNWInt( "con_kills", 0 ) + 1 )
                if not teamSwitch then CON.AwardScore( credited, "kill", CON.ScoreRewards.kill ) end
        end
        victim:SetNWInt( "con_deaths", victim:GetNWInt( "con_deaths", 0 ) + 1 )

        if CON.Tickets[ victim:Team() ] <= 0 then
                local winner = victim:Team() == CON.TEAM_COMBINE and CON.TEAM_RESISTANCE or CON.TEAM_COMBINE
                CON.EndRound( winner )
                CON.RestartRound( 10 )
        end
end

function GM:PlayerDeathThink( ply )
        if not CON.IsCombatTeam( ply:Team() ) then return false end
        if CON.Round.state == 2 then return false end

        local diedAt = ply.conDiedAt or CurTime()
        -- the delay applies in every open state - warmup has live fire too, so
        -- the old blanket state-0 fast-respawn is unified with the normal flow
        if CurTime() - diedAt < CFG.RespawnDelay then return false end

        if ply:IsBot() then
                -- bots have no F4 deploy menu: fake clients are NOT respawned by
                -- acknowledging readiness (the boolean return parks clients in a
                -- respawnable state only - live report: dead bots stayed corpses
                -- forever). They spawn themselves once the delay lapses.
                ply.conReady = true
                ply:Spawn()
                return true
        end

        if not ply.conReady then return false end

        -- READY: the boolean return does not spawn real clients either. This
        -- is the same engine behavior that the bots encounter (live report: a
        -- dead human stayed a corpse after the player clicked DEPLOY on the
        -- chosen base). Spawn directly, as the bot branch does.
        if not ply:Alive() then ply:Spawn() end
        return true
end

-- F4. The engine calls this on the server when the gm_showspare2 bind runs
-- (the default F4 bind). The client cannot rely on PlayerButtonDown in
-- singleplayer, where predicted hooks do not run in the client realm, so the
-- server relays the press back and the client toggles its deploy frame.
function GM:ShowSpare2( ply )
	if not IsValid( ply ) then return end
	net.Start( "con_deploy_toggle" )
	net.Send( ply )
end

-- Respawn scan: `PlayerDeathThink` is the primary path, but the engine
-- spawns nothing from the boolean return alone (see the explicit `Spawn` in
-- that hook), and the hook behavior for fake clients varies by build. This
-- 0.5-second pass over all combat players (bots and humans) is the minimum
-- enforcement: bots respawn automatically after the delay, and humans spawn
-- only after they choose DEPLOY.
timer.Create( "contention_respawn_sweep", 0.5, 0, function()
        if CON.Round.state == 2 then return end
        for _, ply in ipairs( player.GetAll() ) do
                if ply.conDiedAt and not ply:Alive() and CON.IsCombatTeam( ply:Team() )
                        and not ply:GetNWBool( "con_editing", false ) then
                        local elapsed = CurTime() - ply.conDiedAt
                        local ready = ply.conReady or ply:IsBot()
                        if elapsed >= CFG.RespawnDelay and ready then
                                ply:Spawn()
                        end
                end
        end
end )

-- Ground pickups stay contention-only. The engine's own give path consults
-- this hook too, so loadout-given engine classes need an allowance here or
-- they come back created-but-never-holstered (build 55 live report: "I don't
-- see any new weapons" - the pistols and grenades dropped out at exactly
-- this check).
-- They never drop on death either, so there is no new loot leak.
function GM:PlayerCanPickupWeapon( ply, wep )
        local cls = wep:GetClass()
        if string.find( cls, "^contention_", 1, false ) then return true end
        -- The vanilla sandbox medical kit is granted by the loadout like the
        -- sidearms, so the same allowance applies to it.
        if HL2_RESERVES[ cls ] or cls == "weapon_medkit" then return true end
        return false
end

-- Player armor is retired. The spawn path clears any stale value; this stops
-- map batteries from quietly reintroducing armor mid-life.
function GM:PlayerCanPickupItem( ply, item )
        if item:GetClass() == "item_battery" then return false end
end

function GM:PlayerShouldTakeDamage( victim, attacker )
        -- The parked editor body (map editor free camera session) is out of
        -- the fight.
        if victim:GetNWBool( "con_editing", false ) then return false end
        if IsValid( attacker ) and attacker:IsPlayer() and attacker ~= victim then
                if attacker:Team() ~= CON.TEAM_NONE and attacker:Team() == victim:Team() then return false end
        end
        return true
end

function GM:CanPlayerSuicide( ply )
        return CON.Round.state ~= 2
end

-- Client -> server receivers ------------------------------------------------
net.Receive( "con_class", function( _, ply )
        local id = net.ReadString()
        local picked = CON.GetClass( id )
        if not picked or picked.elite then return end
        local changed = ply.conClass ~= id
        ply.conClass = id
        ply:SetNWString( "con_class", id )
        -- a real class change re-folds the primary pick (it belongs to the
        -- previous class); the DEPLOY button also re-sends the CURRENT class,
        -- and that repeat must not wipe the pick
        if changed then
                ply.conPrim = nil
                ply:SetNWString( "con_prim", "" )
        end
        -- A standard class selection cancels a pending elite selection. The
        -- active elite class still covers the current life.
        if CON.ClearEliteChoice and CON.ClearEliteChoice( ply ) then
                CON.Chat( ply, "Elite class selection cleared. The standard class applies on your next respawn." )
        end
        if ply:Alive() and not CON.RespawnPointNear( ply ) then
                CON.Chat( ply, "Class change applies on your next respawn." )
        end
end )

net.Receive( "con_prim", function( _, ply )
        local id = net.ReadString()
        local c = CON.GetClass( ply.conClass or "assault" )
        if not c or not c.primaries or not table.HasValue( c.primaries, id ) then return end
        ply.conPrim = id
        ply:SetNWString( "con_prim", id )
        if ply:Alive() then
                CON.Chat( ply, "Primary change applies on your next respawn." )
        end
end )

net.Receive( "con_support_gadget", function( _, ply )
        local id = net.ReadString()
        local choices = CON.GetGadgets( ply.conClass or "assault", ply:Team() )
        if not choices or not table.HasValue( choices, id ) then return end
        ply.conSupportGadget = id
        ply:SetNWString( "con_support_gadget", id )
        if ply:Alive() then
                CON.Chat( ply, "Equipment change applies on your next respawn." )
        end
end )

-- Deploy-menu list: server-driven. The F4 menu asks, and the reply carries
-- exactly the spawns that this player may use now. A marker placed in the
-- map editor a second ago therefore appears immediately instead of falling
-- behind a client-side copy of the availability rules (live report).
function CON.SendSpawnList( ply )
        local entries = CON.GetSpawnablesForPlayer( ply ) or {}
        net.Start( "con_spawnlist" )
        net.WriteUInt( #entries, 8 )
        for _, e in ipairs( entries ) do
                local kindCode = ( e.kind == "beacon" ) and 2 or ( e.kind == "squad" and 3 or 1 )
                net.WriteUInt( kindCode, 2 )
                -- Edict INDEX, not an entity reference: markers outside a player's
                -- PVS never reach the client, so net.ReadEntity returned NULL there
                -- and the deploy menu silently dropped each such row (live report:
                -- "No available spawn points." with markers placed all over the map
                -- from the editor free camera; PVS-distant markers are the
                -- norm). The index resolves on the server at selection, where
                -- full knowledge is available.
                net.WriteUInt( ( IsValid( e.ent ) and e.ent:EntIndex() or 0 ), 13 )
                net.WriteString( e.label or "Spawn" )
                -- Preview camera position for the deploy menu (protocol 7): the
                -- marker or teammate eye, and whether the row is refused now.
                local pos = vector_origin
                if IsValid( e.ent ) then
                        pos = ( e.ent.IsPlayer and e.ent:IsPlayer() ) and e.ent:EyePos() or ( e.ent:GetPos() + Vector( 0, 0, 64 ) )
                end
                net.WriteVector( pos )
                net.WriteBool( e.blocked == true )
        end
        net.Send( ply )
end

function CON.BroadcastSpawnList()
        for _, other in ipairs( player.GetAll() ) do
                if IsValid( other ) and not other:IsBot() then
                        CON.SendSpawnList( other )
                end
        end
end

net.Receive( "con_spawnlist", function( _, ply )
        CON.SendSpawnList( ply )
end )

net.Receive( "con_spawn_sel", function( _, ply )
        local idx = net.ReadUInt( 13 )
        local sp = ( idx ~= 0 ) and Entity( idx ) or nil
        if not IsValid( sp ) then return end
        local cls = sp.GetClass and sp:GetClass() or nil
        local isSquadMate = sp.IsPlayer and sp:IsPlayer()
        if not isSquadMate
                and cls ~= "contention_spawn_point"
                and cls ~= "contention_respawn_beacon"
                and cls ~= "contention_capture_point" then
                return
        end
        -- selection must come from the sender's OWN filtered list (the index
        -- form means the client never validated identity - a raw message could
        -- otherwise pick another team's bases or beacons straight off the wire)
        for _, e in ipairs( CON.GetSpawnablesForPlayer( ply ) or {} ) do
                if e.ent == sp and not e.blocked then
                        ply.conSpawnChosen = sp
                        return
                end
        end
end )

net.Receive( "con_team", function( _, ply )
        local teamId = net.ReadUInt( 3 )
        if not CON.IsCombatTeam( teamId ) then return end
        if CON.Round.state == 2 then return end
        local fresh = not CON.IsCombatTeam( ply:Team() )
        if ply:Team() == teamId then return end

        if CON.Squads then CON.Squads.Remove( ply ) end
        ply:SetTeam( teamId )
        -- Elite classes are team-specific. A team switch clears the selection.
        if CON.ClearEliteChoice then CON.ClearEliteChoice( ply ) end
        if CON.Squads then timer.Simple( 0, function() if IsValid( ply ) then CON.Squads.Assign( ply ) end end ) end
        ply.conSpawnChosen = nil
        if fresh and not ply:IsBot() then
                -- The initial observer never becomes a combat body until Deploy.
                ply.conAwaitFirstDeploy = true
                ply.conReady = false
                ply.conDiedAt = CurTime() - CFG.RespawnDelay
                CON.Chat( ply, "Choose your class and spawn point, then deploy." )
        else
                if ply:Alive() then
                        ply.conTeamSwitch = true
                        ply:Kill()
                end
                CON.Chat( ply, "Team switched. Choose your spawn point and deploy." )
        end
end )

local function deployResult( ply, accepted, message )
        net.Start( "con_deploy_result" )
        net.WriteBool( accepted )
        net.WriteString( message or "" )
        net.Send( ply )
end

net.Receive( "con_deploy", function( _, ply )
        if CON.Round.state == 2 then
                deployResult( ply, false, "Round ending. Deploy when the next round starts." )
                return
        end
        if not CON.IsCombatTeam( ply:Team() ) then
                deployResult( ply, false, "Choose a team before deploying." )
                return
        end
        -- Observer mode does not guarantee a dead state or death hooks.
        if ply.conAwaitFirstDeploy then
                ply.conAwaitFirstDeploy = nil
                ply.conReady = false
                ply:UnSpectate()
                ply:Spawn()
                deployResult( ply, true )
                return
        end
        if not ply:Alive() then
                if not ply:IsBot() and ply.conDiedAt
                        and CurTime() - ply.conDiedAt < CFG.RespawnMenuDelay then
                        deployResult( ply, false, "Wait until the respawn countdown finishes." )
                        return
                end
                ply.conReady = true
                deployResult( ply, true )
                return
        end
        if ply:GetNWBool( "con_editing", false ) then
                deployResult( ply, false, "Finish the map edit before deploying." )
                return
        end
        -- At a respawn point the new class applies without a death.
        if CON.ChangeClassInPlace( ply ) then
                deployResult( ply, true )
                return
        end
        ply.conRedeploy = true
        ply:Kill()
        deployResult( ply, true )
end )

-- Startup -------------------------------------------------------------------
function GM:InitPostEntity()
        -- Enable the base gamemode's speed-scaled (Source-style) fall damage.
        -- Set once per map; admins can still change mp_falldamage afterwards.
        -- This is an engine convar, so its Lua ConVar:SetBool method cannot write it.
        RunConsoleCommand( "mp_falldamage", "1" )
        CON.Editor.LoadMapData()
        -- the round never opens straight away: it waits in the warmup state
        -- until both teams reach the population minimum
        CON.WaitForRound()
        hook.Run( "ContentionInitialized" )
end

-- Admin console commands ----------------------------------------------------
concommand.Add( "con_restart", function( ply )
        if IsValid( ply ) and not ply:IsAdmin() then return end
        -- The restart ends the current round and re-enters the waiting hold.
        -- It honours con_quota: the countdown and the round start only once
        -- both sides field the required players.
        CON.WaitForRound( false )
        if CON.TeamsReadyForRound() then
                CON.CenterNotifyAll( "Round restarting", 3 )
        else
                CON.CenterNotifyAll( "Round restarting - waiting for players", 3 )
                CON.ChatAll( string.format( "Round restart: the round starts when both sides field %d players (con_quota).",
                        CON.GetRoundQuota() ) )
        end
end )

-- Fallback: overwritten by sv_bots when it loads.
-- Fallback: preserve sv_bots' implementation across hot reloads.
CON.BotsTakePending = CON.BotsTakePending or function( ply )
        return nil
end

concommand.Add( "con_tickets", function( ply )
        print( "Combine tickets: " .. CON.Tickets[ CON.TEAM_COMBINE ] .. " | Resistance: " .. CON.Tickets[ CON.TEAM_RESISTANCE ] )
end )
