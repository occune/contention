-- The shared NPC-vs-player relation sweep (sh_util SERVER block), pinned
-- directly: friendly to its own team, hostile to the other combat team,
-- priority 99, non-combat players skipped. SERVER is set so the sweep's
-- server-only block is defined; every other helper in that block defers
-- its engine calls to invocation time and is never run here.
SERVER = true
CON = {
        TEAM_NONE = 0,
        TEAM_COMBINE = 1,
        TEAM_RESISTANCE = 2,
        IsCombatTeam = function( teamId ) return teamId == 1 or teamId == 2 end,
}
D_LI, D_HT = 1, 2

dofile( "gamemode/sh_util.lua" )
assert( CON.RelateNPCToPlayers, "the shared player-relation sweep is defined" )

local relations = {}
local function newPlayer( teamId )
        return { Team = function() return teamId end }
end
local combine, resistance, spectator = newPlayer( 1 ), newPlayer( 2 ), newPlayer( 0 )
player = { GetAll = function() return { combine, resistance, spectator } end }

local ent = {}
function ent:AddEntityRelationship( target, disposition, priority )
        relations[ #relations + 1 ] = { target = target, disposition = disposition, priority = priority }
end

CON.RelateNPCToPlayers( ent, CON.TEAM_COMBINE )
assert( #relations == 2, "non-combat players are skipped" )
assert( relations[ 1 ].target == combine and relations[ 1 ].disposition == D_LI and relations[ 1 ].priority == 99,
        "own team is friendly at priority 99" )
assert( relations[ 2 ].target == resistance and relations[ 2 ].disposition == D_HT and relations[ 2 ].priority == 99,
        "the enemy combat team is hostile at priority 99" )

relations = {}
CON.RelateNPCToPlayers( ent, CON.TEAM_RESISTANCE )
assert( #relations == 2 )
assert( relations[ 1 ].target == combine and relations[ 1 ].disposition == D_HT )
assert( relations[ 2 ].target == resistance and relations[ 2 ].disposition == D_LI )

print( "Shared NPC player-relation sweep passed" )
