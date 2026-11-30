-- Finding C-6: the BotAllowed configuration now gates bot creation in
-- CON.Bots.Sync. The editor bot spawner and the con_bots command both queue
-- their creation through that one entry point. The check blocks creation
-- only: existing bots stay in play and removals keep working.
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
CON.Config = { BotAllowed = true }
function CON.IsCombatTeam( t ) return t == 1 or t == 2 end
function CON.GetConfig( k, f ) local v = CON.Config[ k ]; if v == nil then return f end return v end
function CON.TeamName( t ) return t == 1 and "Combine" or "Resistance" end
CON.ChatAll = function() end

GM = {}
local hooks = {}
hook = { Add = function( event, name, fn ) hooks[ event ] = hooks[ event ] or {}; hooks[ event ][ name ] = fn end }
local queuedSimple = 0
timer = {
	Create = function() end,
	Simple = function() queuedSimple = queuedSimple + 1 end,
	Remove = function() end,
}
concommand = { Add = function() end }
function CreateConVar()
	return { GetBool = function() return false end, GetFloat = function() return 10 end, GetInt = function() return 10 end }
end
function SysTime() return 0 end
function CurTime() return 100 end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
math.NormalizeAngle = function( a ) return ( a + 180 ) % 360 - 180 end
math.AngleDifference = function( a, b ) return math.NormalizeAngle( a - b ) end

local V = {}
V.__index = V
function Vector( x, y, z ) return setmetatable( { x = x or 0, y = y or 0, z = z or 0 }, V ) end
function V:Distance( o ) return math.sqrt( ( self.x - o.x ) ^ 2 + ( self.y - o.y ) ^ 2 + ( self.z - o.z ) ^ 2 ) end

local players = 0
player = { GetCount = function() return players end, GetBots = function() return {} end }
game = { MaxPlayers = function() return 32 end }

dofile( "gamemode/sv_bots.lua" )

local function fakeBot( teamId )
	return { Team = function() return teamId end, Kick = function() end }
end

-- Creation refused while the configuration disables bots.
CON.Config.BotAllowed = false
CON.Bots.desired[ CON.TEAM_COMBINE ] = 3
queuedSimple = 0
CON.Bots.Sync()
assert( queuedSimple == 0, "no bot creation is queued while BotAllowed is false" )

-- The same target queues once the configuration allows bots.
CON.Config.BotAllowed = true
queuedSimple = 0
CON.Bots.Sync()
assert( queuedSimple == 3, "the pending target queues once BotAllowed allows creation" )

-- Existing bots survive a Sync while the check is on.
CON.Config.BotAllowed = false
CON.Bots.desired[ CON.TEAM_COMBINE ] = 3
local bot = fakeBot( CON.TEAM_COMBINE )
CON.Bots.bots[ bot ] = {}
queuedSimple = 0
CON.Bots.Sync()
assert( CON.Bots.bots[ bot ] ~= nil, "existing bots are not removed by the gate" )

-- Removal still works while the check is on: dropping the target kicks the excess.
CON.Bots.desired[ CON.TEAM_COMBINE ] = 0
local kicked = 0
bot.Kick = function() kicked = kicked + 1 end
CON.Bots.Sync()
assert( kicked == 1, "removal still works while creation is disabled" )

print( "BotAllowed gate contracts passed" )
