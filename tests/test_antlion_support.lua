-- Antlion support: summon count, team relations, limit, expiry and cleanup.
local hooks, timers = {}, {}
hook = { Add = function( event, name, fn ) hooks[ name ] = fn end }
timer = { Create = function( name, interval, repetitions, fn ) timers[ name ] = fn end }
local now = 10
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
local V = {}
V.__index = V
function Vector( x, y, z ) return setmetatable( { x = x, y = y, z = z }, V ) end
function V.__add( a, b ) return Vector( a.x + b.x, a.y + b.y, a.z + b.z ) end
function V.__mul( a, b )
        if type( a ) == "number" then return Vector( a * b.x, a * b.y, a * b.z ) end
        return Vector( a.x * b, a.y * b, a.z * b )
end
function Angle( p, y, r ) return { p = p, y = y, r = r } end
MASK_SOLID_BRUSHONLY = 1
D_LI, D_HT, D_NT = 1, 2, 3

local chats, vehicleCalls, playerCalls, created = {}, {}, {}, {}
local combine = { Team = function() return 1 end }
local resistance = { Team = function() return 2 end }
local players = { combine, resistance }
player = { GetAll = function() return players end }

CON = {
        TEAM_COMBINE = 1,
        TEAM_RESISTANCE = 2,
        IsCombatTeam = function( teamId ) return teamId == 1 or teamId == 2 end,
        Chat = function( ply, message ) chats[ #chats + 1 ] = message end,
        RelateNPCToVehicles = function( ent, teamId, disposition )
                vehicleCalls[ #vehicleCalls + 1 ] = { ent = ent, team = teamId, disposition = disposition }
        end,
        -- mock of the shared sh_util relation rule; reproduces its contract so the
        -- per-antlion relation assertions below keep checking the full path
        RelateNPCToPlayers = function( ent, teamId )
                playerCalls[ #playerCalls + 1 ] = { ent = ent, team = teamId }
                for _, ply in ipairs( players ) do
                        if CON.IsCombatTeam( ply:Team() ) then
                                ent:AddEntityRelationship( ply, ply:Team() == teamId and D_LI or D_HT, 99 )
                        end
                end
        end,
}

ents = {
        Create = function( class )
                assert( class == "npc_antlion" )
                local ent = { nw = {}, relations = {}, calls = {} }
                function ent:SetPos( pos ) self.calls.SetPos = pos end
                function ent:SetAngles( angles ) self.calls.SetAngles = angles end
                function ent:SetKeyValue( key, value ) self.calls[key] = value end
                function ent:Fire( input, value, delay ) self.calls[input] = delay end
                function ent:Spawn() self.calls.Spawn = true end
                function ent:Activate() self.calls.Activate = true end
                function ent:SetNWInt( key, value ) self.nw[ key ] = value end
                function ent:SetNWEntity( key, value ) self.nw[ key ] = value end
                function ent:AddEntityRelationship( target, disposition, priority )
                        self.relations[ #self.relations + 1 ] = { target = target, disposition = disposition, priority = priority }
                end
                function ent:Remove() self.removed = true; self.invalid = true end
                created[ #created + 1 ] = ent
                return ent
        end,
}

util = { TraceLine = function() return { Hit = true, HitPos = Vector( 0, 0, 0 ) } end }

local caller = { Team = function() return 2 end, Nick = function() return "Caller" end }

local relationRefreshes = 0
CON.TurretRelations = function()
        relationRefreshes = relationRefreshes + 1
        assert( #CON.AntlionSupport.active > 0, "antlions are registered before turret relationships refresh" )
end
dofile( "gamemode/sv_antlion_support.lua" )
local group = assert( CON.AntlionSupport.Summon( caller, Vector( 0, 0, 0 ) ) )
assert( #group == 3 and #created == 3 and #CON.AntlionSupport.active == 3 )
assert( relationRefreshes == 1, "summoning immediately refreshes turret relationships" )
assert( chats[ #chats ]:find( "3 antlions", 1, true ), "summon reports the antlion count" )

for _, antlion in ipairs( created ) do
        assert( antlion.nw.con_owner == CON.TEAM_RESISTANCE )
        assert( antlion.nw.con_caller == caller )
        assert( antlion.calls.Spawn and antlion.calls.Activate and antlion.calls.SetPos )
        assert( antlion.calls.startburrowed == "1" and antlion.calls.Unburrow ~= nil, "spawn with native unburrow input" )
        local friendly, hostile = false, false
        for _, relation in ipairs( antlion.relations ) do
                if relation.target == resistance then friendly = relation.disposition == D_LI end
                if relation.target == combine then hostile = relation.disposition == D_HT end
        end
        assert( friendly and hostile, "antlions are friendly to the Resistance and hostile to the Combine" )
end
assert( #vehicleCalls == 3 )
for _, call in ipairs( vehicleCalls ) do
        assert( call.team == CON.TEAM_RESISTANCE and call.disposition == D_NT )
end
assert( #playerCalls == 3 )
for _, call in ipairs( playerCalls ) do
        assert( call.team == CON.TEAM_RESISTANCE )
end

-- The global limit refuses a fourth group (12 active antlions).
for _ = 1, 3 do
        assert( CON.AntlionSupport.Summon( caller, Vector( 0, 0, 0 ) ) )
end
assert( #CON.AntlionSupport.active == 12 )
assert( CON.AntlionSupport.Summon( caller, Vector( 0, 0, 0 ) ) == nil )
assert( chats[ #chats ]:find( "limit", 1, true ), "limit refusal uses the limit message" )

-- Expired antlions are removed by the lifecycle pass.
now = now + 91
hooks.contention_antlion_lifecycle()
assert( #CON.AntlionSupport.active == 0 )
for _, antlion in ipairs( created ) do assert( antlion.removed ) end

-- Round cleanup removes the current group and clears the registry.
created = {}
assert( CON.AntlionSupport.Summon( caller, Vector( 0, 0, 0 ) ) )
assert( #CON.AntlionSupport.active == 3 )
CON.AntlionSupport.Cleanup()
assert( #CON.AntlionSupport.active == 0 )
for _, antlion in ipairs( created ) do assert( antlion.removed ) end

-- If no ground can be traced, retain the previous normal-spawn fallback.
created = {}
util.TraceLine = function() return { Hit = false } end
assert( CON.AntlionSupport.Summon( caller, Vector( 0, 0, 0 ) ) )
for _, antlion in ipairs( created ) do
        assert( not antlion.calls.startburrowed and antlion.calls.Unburrow == nil, "no unburrow without ground" )
end
CON.AntlionSupport.Cleanup()

print( "Antlion summon, relations, limit, expiry and cleanup passed" )
