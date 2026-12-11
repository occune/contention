-- Round-start presentation: primary selection and the cosmetic reload beat.
local f = assert( io.open( "gamemode/sv_gamemode.lua" ) )
local s = f:read( "*a" ); f:close()
local a = assert( s:find( "function CON.SelectPrimaryWeapon", 1, true ) )
local b = assert( s:find( "-- Shared NPC-to-vehicle relation rule.", a, true ) )
local lockA = assert( s:find( "-- Round-start movement lock", 1, true ) )
local lockB = assert( s:find( "-- Reset the match into the pre-round hold", lockA, true ) )

local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.removed end
local vectorMeta = {
	__unm = function( v ) return Vector( -v.x, -v.y, -v.z ) end,
}
function Vector( x, y, z )
	return setmetatable( { x = x or 0, y = y or 0, z = z or 0 }, vectorMeta )
end

local simpleTimers = {}
timer = {
	Simple = function( delay, fn )
		simpleTimers[ #simpleTimers + 1 ] = { delay = delay, fn = fn }
	end,
}
local hookEvents = {}
hook = { Run = function( name ) hookEvents[ #hookEvents + 1 ] = name end }
local players = {}
player = { GetAll = function() return players end }

local reloads = {}
CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	Round = { state = 0, prepared = true, countdownEnd = 110 },
	IsCombatTeam = function( teamId ) return teamId == 1 or teamId == 2 end,
	GetEffectiveClassId = function( ply ) return ply.classId or "assault" end,
	OrderLoadout = function( _, _, chosen )
		if chosen == "contention_shotgun" then return { "contention_shotgun", "weapon_pistol" } end
		return { "contention_smg", "weapon_pistol" }
	end,
	ReloadAnim = function( ply ) reloads[ #reloads + 1 ] = ply end,
}

assert( loadstring( s:sub( lockA, lockB - 1 ) ) )()
assert( loadstring( s:sub( a, b - 1 ) ) )()

local function makePlayer( teamId, weapons, alive, editing )
	local ply = {
		team = teamId,
		alive = alive ~= false,
		editing = editing or false,
		weapons = weapons,
		selected = nil,
		classId = "assault",
		frozen = false,
		velocity = { x = 0, y = 0, z = 0 },
	}
	function ply:Alive() return self.alive end
	function ply:Team() return self.team end
	function ply:GetNWBool( key ) return key == "con_editing" and self.editing or false end
	function ply:GetWeapon( cls ) return self.weapons[ cls ] end
	function ply:SelectWeapon( cls ) self.selected = cls end
	function ply:Freeze( state ) self.frozen = state and true or false end
	function ply:GetVelocity() return self.velocity end
	function ply:SetVelocity( v )
		-- Player:SetVelocity is additive in GMod.
		self.velocity = {
			x = self.velocity.x + v.x,
			y = self.velocity.y + v.y,
			z = self.velocity.z + v.z,
		}
	end
	return ply
end

local smg = { class = "contention_smg" }
local pistol = { class = "weapon_pistol" }
local shotgun = { class = "contention_shotgun" }
local combine = makePlayer( CON.TEAM_COMBINE, { contention_smg = smg, weapon_pistol = pistol } )
local engineer = makePlayer( CON.TEAM_RESISTANCE, {
	contention_smg = smg,
	contention_shotgun = shotgun,
	weapon_pistol = pistol,
} )
engineer.classId = "engineer"
engineer.conPrim = "contention_shotgun"
local dead = makePlayer( CON.TEAM_RESISTANCE, { contention_smg = smg }, false )
local editing = makePlayer( CON.TEAM_COMBINE, { contention_smg = smg }, true, true )

assert( CON.SelectPrimaryWeapon( combine ) == true and combine.selected == "contention_smg",
	"primary selection uses the loadout order" )
assert( CON.SelectPrimaryWeapon( engineer ) == true and engineer.selected == "contention_shotgun",
	"engineer primary selection honors the chosen gun" )
assert( CON.SelectPrimaryWeapon( dead ) == false, "dead players do not switch weapons" )

combine.velocity = { x = 120, y = -80, z = 0 }
engineer.velocity = { x = -40, y = 60, z = 15 }
players = { combine, engineer, dead, editing }
CON.PlayRoundStartPresentation()
assert( combine.selected == "contention_smg" and engineer.selected == "contention_shotgun",
	"start presentation reselects the primary for live combatants" )
assert( combine.frozen and engineer.frozen and not dead.frozen and not editing.frozen,
	"countdown movement lock freezes live combatants only" )
assert( combine.velocity.x == 0 and combine.velocity.y == 0 and engineer.velocity.x == 0
	and engineer.velocity.y == 0 and engineer.velocity.z == 15,
	"the movement lock cancels horizontal momentum but leaves vertical motion" )
assert( #simpleTimers == 1 and math.abs( simpleTimers[ 1 ].delay - 0.5 ) < 0.001,
	"start presentation schedules one cosmetic reload beat" )

now = 101
simpleTimers[ 1 ].fn()
assert( #reloads == 2 and reloads[ 1 ] == combine and reloads[ 2 ] == engineer,
	"cosmetic reload plays for live combatants only" )
assert( hookEvents[ 1 ] == "ContentionRoundStartPresentation",
	"match-start voice cue follows the reload beat" )

-- A cancelled or superseded countdown must not fire an old reload beat.
CON.PlayRoundStartPresentation()
assert( #simpleTimers == 2, "each armed countdown gets its own reload beat" )
CON.Round.state = 1
simpleTimers[ 2 ].fn()
assert( #reloads == 2, "reload beat stays silent once the round opens" )
assert( #hookEvents == 1, "a suppressed reload beat does not cue the start voice" )

-- Unfreeze releases only the players the countdown lock froze.
CON.Round = { state = 0, prepared = true, countdownEnd = 110 }
now = 101
local external = makePlayer( CON.TEAM_COMBINE, { contention_smg = smg } )
external:Freeze( true )
local editorLater = makePlayer( CON.TEAM_COMBINE, { contention_smg = smg } )
assert( CON.FreezeForRoundStart( editorLater ) == true and editorLater.frozen,
	"a live combatant can be locked" )
editorLater.editing = true
CON.UnfreezeRoundStartPlayers()
assert( not combine.frozen and not engineer.frozen, "round start releases the movement lock" )
assert( external.frozen, "the movement lock never clears an external freeze" )
assert( editorLater.frozen, "an editor session started during the countdown keeps its freeze" )

-- The lock is active only while the prepared countdown is running.
CON.Round = { state = 0, prepared = false, countdownEnd = 130 }
assert( CON.FreezeForRoundStart( combine ) == false and not combine.frozen,
	"the waiting hold does not freeze players" )
CON.Round.prepared = true
now = 130
assert( CON.FreezeForRoundStart( combine ) == false and not combine.frozen,
	"the lock expires with the countdown" )
CON.Round.countdownEnd = 140
CON.Round.state = 1
assert( CON.FreezeForRoundStart( combine ) == false and not combine.frozen,
	"the lock is released once the round opens" )

print( "Round-start primary selection, movement lock and cosmetic reload presentation passed" )
