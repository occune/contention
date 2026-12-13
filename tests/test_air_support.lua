-- Gunship fly-in corridor probing, immediate relations, movetype lock during
-- transit, voice dispatch, arrival timer, and cleanup.
local now = 100
function CurTime() return now end
function IsValid( e ) return type( e ) == "table" and not e.removed end

local vectorMeta = {}
vectorMeta.__index = vectorMeta
function Vector( x, y, z )
	return setmetatable( { x = x, y = y, z = z }, vectorMeta )
end
function vectorMeta.__add( a, b )
	return Vector( a.x + b.x, a.y + b.y, a.z + b.z )
end
function vectorMeta.__sub( a, b )
	return Vector( a.x - b.x, a.y - b.y, a.z - b.z )
end
function vectorMeta:LengthSqr()
	return self.x * self.x + self.y * self.y + self.z * self.z
end
function vectorMeta:GetNormalized()
	local len = math.sqrt( self:LengthSqr() )
	return Vector( self.x / len, self.y / len, self.z / len )
end

function Angle( p, y, r ) return { p = p, y = y, r = r } end
MASK_SOLID_BRUSHONLY = 2
MOVETYPE_NONE = 0
MOVETYPE_FLY = 4
CHAN_VOICE = 2
D_LI = 3
D_HT = 1
D_NU = 4
DMG_BULLET = 2
DMG_BLAST = 4

local hooks = {}
local timers = {}
local simpleTimers = {}
local blockedAll = false
local relationsCalled = {}
local vehicleRelationsCalled = {}
local broadcasts = {}
local netWrite = nil

hook = { Add = function( name, _, fn ) hooks[ name ] = fn end }
timer = {
	Create = function( name, _, _, fn ) timers[ name ] = fn end,
	Simple = function( delay, fn ) simpleTimers[ #simpleTimers + 1 ] = { delay = delay, fn = fn } end,
}
net = {
	Start = function( name ) netWrite = { name = name } end,
	WriteString = function( val ) netWrite.path = val end,
	Broadcast = function() broadcasts[ #broadcasts + 1 ] = netWrite end,
}
util = {
	AddNetworkString = function() end,
	Effect = function() end,
	TraceHull = function( trace )
		if blockedAll and trace.endpos.z == trace.start.z then
			return { Hit = true, Fraction = 0.05, HitPos = trace.start }
		end
		return { Hit = false, Fraction = 1 }
	end,
}
function EffectData()
	return { SetOrigin = function() end, SetStart = function() end }
end

ents = {
	Create = function( cls )
		return {
			cls = cls,
			nw = {},
			fires = {},
			saveValues = {},
			posHistory = {},
			moveType = MOVETYPE_FLY,
			IsNPC = function() return true end,
			GetClass = function( self ) return self.cls end,
			GetNWInt = function( self, key, default ) return self.nw[ key ] or default end,
			SetPos = function( self, p ) self.pos = p; self.posHistory[ #self.posHistory + 1 ] = p end,
			GetPos = function( self ) return self.pos end,
			SetAngles = function( self, a ) self.ang = a end,
			SetLocalVelocity = function( self, v ) self.vel = v end,
			SetSaveValue = function( self, k, v ) self.saveValues[ k ] = v end,
			SetMoveType = function( self, mt ) self.moveType = mt end,
			GetMoveType = function( self ) return self.moveType end,
			ClearEnemyMemory = function( self ) self.clearedMemory = true end,
			Spawn = function( self ) self.spawned = true end,
			Activate = function( self ) self.activated = true end,
			Fire = function( self, inp, val ) self.fires[ #self.fires + 1 ] = { inp, val } end,
			SetNWEntity = function( self, k, v ) self.nw[ k ] = v end,
			SetNWInt = function( self, k, v ) self.nw[ k ] = v end,
			Remove = function( self ) self.removed = true end,
		}
	end,
}

CON = {
	TEAM_COMBINE = 1,
	TEAM_RESISTANCE = 2,
	GetConfig = function( key, fallback )
		if key == "GunshipDuration" then return 90 end
		return fallback
	end,
	IsCombatTeam = function( teamId ) return teamId == 1 or teamId == 2 end,
	RelateNPCToPlayers = function( ent, teamId )
		relationsCalled[ #relationsCalled + 1 ] = { ent, teamId }
	end,
	RelateNPCToVehicles = function( ent, teamId, disp )
		vehicleRelationsCalled[ #vehicleRelationsCalled + 1 ] = { ent, teamId, disp }
	end,
	Chat = function() end,
	ChatAll = function() end,
}

dofile( "gamemode/sv_air_support.lua" )

local emitted = {}
local caller = {
	Team = function() return CON.TEAM_COMBINE end,
	GetPos = function() return Vector( -1000, 0, 0 ) end,
	EmitSound = function( _, path ) emitted[ #emitted + 1 ] = path end,
}

-- Clear sky: spawns off-station, locks MoveType during transit, applies
-- relations immediately, and plays soldier + Overwatch voice lines.
local gunship = CON.AirSupport.SpawnGunship( caller, Vector( 0, 0, 0 ) )
assert( IsValid( gunship ) )
assert( gunship.posHistory[ 1 ].x == 0 and gunship.posHistory[ 1 ].z == 900,
	"gunship spawns at stationPos first so engine home anchor is on station" )
assert( gunship.pos.x < -3000 and gunship.pos.z == 900, "gunship moves to fly-in start position before first snapshot" )
assert( gunship.moveType == MOVETYPE_NONE, "fly-in locks MoveType to prevent engine jitter" )
assert( #relationsCalled == 1 and relationsCalled[ 1 ][ 1 ] == gunship and relationsCalled[ 1 ][ 2 ] == CON.TEAM_COMBINE,
	"player relations apply immediately at spawn" )
assert( #vehicleRelationsCalled == 1 and vehicleRelationsCalled[ 1 ][ 3 ] == D_NU,
	"vehicle relations apply immediately at spawn" )
assert( gunship.clearedMemory, "enemy memory cleared at spawn" )
assert( gunship:GetNWInt( "con_owner", 0 ) == CON.TEAM_COMBINE, "gunship carries its owner team" )
assert( emitted[ 1 ] == "npc/combine_soldier/vo/overwatchrequestskyshield.wav", "caller requests skyshield" )
assert( #simpleTimers == 1 and simpleTimers[ 1 ].delay == 2.0, "Overwatch response scheduled after caller line" )
simpleTimers[ 1 ].fn()
assert( #broadcasts == 1 and broadcasts[ 1 ].name == "con_overwatch_vo"
	and broadcasts[ 1 ].path == "npc/overwatch/cityvoice/fprison_airwatchdispatched.wav",
	"Overwatch airwatch dispatch broadcast runs globally" )

local entry = CON.AirSupport.active[ 1 ]
assert( not entry.arrived )

-- Step up to 4.5 seconds in 0.1s ticks: gunship advances ~3600u and arrives on station.
local arrivedAt = nil
for _ = 1, 45 do
	now = now + 0.1
	hooks.Think()
	if entry.arrived and not arrivedAt then arrivedAt = now end
end
assert( entry.arrived and arrivedAt, "gunship arrives on station after fly-in ticks" )
assert( math.abs( gunship.pos.x ) <= 120 and gunship.pos.z == 900, "gunship reaches station position" )
assert( gunship.saveValues.m_vecDesiredPosition == entry.stationPos, "desired position anchored to station on arrival" )
assert( gunship.moveType == MOVETYPE_FLY, "original MoveType restores on arrival" )
assert( math.abs( entry.expires - ( arrivedAt + 90 ) ) < 0.01, "station duration begins upon arrival" )
local patrolFired = false
for _, f in ipairs( gunship.fires ) do
	if f[ 1 ] == "StartPatrol" then patrolFired = true end
end
assert( patrolFired, "StartPatrol fires on arrival" )

-- After arrival, Lua stops calling SetPos so native AI controls movement cleanly.
local posAtArrival = Vector( gunship.pos.x, gunship.pos.y, gunship.pos.z )
now = now + 0.1
hooks.Think()
assert( gunship.pos.x == posAtArrival.x and gunship.pos.y == posAtArrival.y,
	"Lua stops overriding position once arrived on station" )

-- A smoke call can be far from the fight. Re-anchor the called-in gunship
-- above its current enemy instead of firing across the map through geometry.
local followTarget = {
	IsPlayer = function() return false end,
	GetPos = function() return Vector( 2000, 0, 0 ) end,
}
gunship.GetEnemy = function() return followTarget end
local patrolsBeforeFollow = #gunship.fires
now = now + 1.1
hooks.Think()
-- The station stays on a leash around the call point (1500 units), so the
-- enemy at 2000 units pulls the station only to the leash edge.
assert( entry.followGoal and entry.followGoal.x == 1500 and entry.followGoal.z == 900,
	"called-in gunship chooses a station toward a distant enemy, within its leash" )
assert( gunship.saveValues.m_vecDesiredPosition == entry.followGoal,
	"called-in gunship re-anchors its desired position on the enemy" )
assert( #gunship.fires == patrolsBeforeFollow + 1 and gunship.fires[ #gunship.fires ][ 1 ] == "StartPatrol",
	"called-in gunship resumes patrol at the new station" )
now = now + 1.1
hooks.Think()
assert( #gunship.fires == patrolsBeforeFollow + 1,
	"called-in gunship does not restart patrol for an unchanged goal" )

-- Expiry: the gunship turns neutral and flies away, then despawns. It no
-- longer counts as the team's active gunship once it is leaving.
now = entry.expires
hooks.Think()
assert( entry.leaving and not gunship.removed, "expired gunship flies away instead of exploding" )
assert( not CON.AirSupport.TeamBusy( entry.team ), "a leaving gunship frees the team's call" )
for _ = 1, 200 do
	if gunship.removed then break end
	now = now + 0.1
	hooks.Think()
end
assert( gunship.removed and #CON.AirSupport.active == 0, "leaving gunship despawns" )
assert( not CON.AirSupport.BotCanCall( entry.team ), "bots wait after a gunship leaves" )

-- Blocked sky fallback: spawns directly on station with native MoveType and StartPatrol.
blockedAll = true
now = 300
local indoor = CON.AirSupport.SpawnGunship( caller, Vector( 0, 0, 0 ) )
local indoorEntry = CON.AirSupport.active[ 1 ]
assert( indoor.pos.x == 0 and indoor.pos.y == 0 and indoor.pos.z == 900 )
assert( indoor.moveType == MOVETYPE_FLY and indoorEntry.arrived and indoorEntry.expires == 390 )

CON.AirSupport.Cleanup()
assert( indoor.removed and #CON.AirSupport.active == 0 )

-- Smoke call: the actual spawn is deferred so the gunship does not sit
-- visible waiting; it deploys just early enough to land ten seconds later.
blockedAll = false
now = 500
local timersBeforeSmoke = #simpleTimers
local emittedBeforeSmoke = #emitted
-- The smoke weapon plays the request on the throw, so the delayed gunship
-- deployment must not repeat it ten seconds later.
local smokeCall = CON.AirSupport.SpawnGunship( caller, Vector( 0, 0, 0 ), 10, true )
assert( smokeCall == nil, "delayed smoke call does not spawn a waiting gunship" )
assert( #emitted == emittedBeforeSmoke, "skipped caller line stays silent on the delayed deployment" )
assert( #CON.AirSupport.active == 0, "no gunship exists during the ten-second delay" )
assert( #simpleTimers == timersBeforeSmoke + 2, "delayed smoke call schedules dispatch and deploy timers" )
local deployTimer = simpleTimers[ #simpleTimers ]
assert( deployTimer.delay > 6 and deployTimer.delay < 6.2,
	"gunship deployment waits until just before the final approach" )

now = now + deployTimer.delay
deployTimer.fn()
assert( #CON.AirSupport.active == 1, "gunship deploys at the end of the delay" )
local smokeEntry = CON.AirSupport.active[ 1 ]
local smokeGunship = smokeEntry.ent
assert( IsValid( smokeGunship ) and smokeGunship.pos.x < -3400 and smokeGunship.pos.x > -3700,
	"smoke call uses the full approach corridor" )
assert( smokeGunship.moveType == MOVETYPE_NONE, "deployed smoke call starts its fly-in" )
local smokeArrivedAt = nil
for _ = 1, 40 do
	now = now + 0.1
	hooks.Think()
	if smokeEntry.arrived and not smokeArrivedAt then smokeArrivedAt = now end
end
assert( smokeEntry.arrived and smokeArrivedAt and math.abs( smokeArrivedAt - 510 ) < 0.21,
	"smoke call lands ten seconds after the call" )
CON.AirSupport.Cleanup()

-- Damage floor: campaign skill values deal only 3 damage per gunship round to
-- players. Our gunships raise that to a usable floor, leave the engine's
-- post-cap 1-damage rounds, friendly players, and map-placed gunships alone,
-- and keep other damage types untouched.
local damageHook = hooks.EntityTakeDamage
assert( damageHook, "gunship damage floor hook is registered" )
local function damageInfo( attacker, amount, damageType )
	return {
		damage = amount,
		damageType = damageType or DMG_BULLET,
		GetAttacker = function() return attacker end,
		GetDamage = function( self ) return self.damage end,
		SetDamage = function( self, value ) self.damage = value end,
		IsDamageType = function( self, kind ) return self.damageType == kind end,
	}
end
local enemyPlayer = { IsPlayer = function() return true end, Team = function() return CON.TEAM_RESISTANCE end }
local friendlyPlayer = { IsPlayer = function() return true end, Team = function() return CON.TEAM_COMBINE end }
local enemyNpc = { IsPlayer = function() return false end }
local supportGunship = {
	GetClass = function() return "npc_combinegunship" end,
	GetNWInt = function( self, key, default )
		if key == "con_owner" then return CON.TEAM_COMBINE end
		return default
	end,
}
local hit = damageInfo( supportGunship, 3 )
damageHook( enemyPlayer, hit )
assert( hit.damage == 12, "gunship cannon floors player damage at 12" )
hit = damageInfo( supportGunship, 1 )
damageHook( enemyPlayer, hit )
assert( hit.damage == 1, "gunship cannon keeps the engine's post-cap 1-damage rounds" )
hit = damageInfo( supportGunship, 0 )
damageHook( enemyPlayer, hit )
assert( hit.damage == 12, "gunship cannon floors a missing player skill value" )
hit = damageInfo( supportGunship, 0 )
damageHook( enemyNpc, hit )
assert( hit.damage == 40, "gunship cannon floors a missing NPC skill value" )
hit = damageInfo( supportGunship, 3 )
damageHook( friendlyPlayer, hit )
assert( hit.damage == 3, "gunship cannon leaves friendly player damage alone" )
hit = damageInfo( supportGunship, 10 )
damageHook( enemyNpc, hit )
assert( hit.damage == 40, "gunship cannon floors NPC damage at 40" )
local mapGunship = { GetClass = function() return "npc_combinegunship" end, GetNWInt = function() return 0 end }
hit = damageInfo( mapGunship, 3 )
damageHook( enemyPlayer, hit )
assert( hit.damage == 3, "map-placed gunships keep their campaign damage" )
local helicopter = { GetClass = function() return "npc_helicopter" end, GetNWInt = function() return 1 end }
hit = damageInfo( helicopter, 3 )
damageHook( enemyPlayer, hit )
assert( hit.damage == 3, "other NPC attackers keep their damage" )
hit = damageInfo( supportGunship, 3, DMG_BLAST )
damageHook( enemyPlayer, hit )
assert( hit.damage == 3, "gunship blast damage keeps its engine value" )

-- Aim correction: the engine fires at the stitching origin, which trails a
-- moving enemy. Called-in gunships redirect each round at the enemy's center
-- so the burst lands; map gunships and friendly targets keep engine aim.
local aimHook = hooks.EntityFireBullets
assert( aimHook, "gunship aim hook is registered" )
local aimEnemy = {
	IsPlayer = function() return false end,
	WorldSpaceCenter = function() return Vector( 0, 100, 0 ) end,
}
local aimGunship = {
	GetClass = function() return "npc_combinegunship" end,
	GetNWInt = function( self, key, default )
		if key == "con_owner" then return CON.TEAM_COMBINE end
		return default
	end,
	GetEnemy = function() return aimEnemy end,
}
local function fireData( damage, playerDamage )
	return { Src = Vector( 0, 0, 0 ), Dir = Vector( 0, 0, 1 ), Damage = damage, PlayerDamage = playerDamage }
end
local shot = fireData()
aimHook( aimGunship, shot )
assert( math.abs( shot.Dir.y - 1 ) < 0.001 and math.abs( shot.Dir.z ) < 0.001,
	"called-in gunship rounds aim at the enemy center" )
local friendlyGunship = {
	GetClass = function() return "npc_combinegunship" end,
	GetNWInt = function( self, key, default )
		if key == "con_owner" then return CON.TEAM_COMBINE end
		return default
	end,
	GetEnemy = function()
		return {
			IsPlayer = function() return true end,
			Team = function() return CON.TEAM_COMBINE end,
			WorldSpaceCenter = function() return Vector( 0, 100, 0 ) end,
		}
	end,
}
shot = fireData()
aimHook( friendlyGunship, shot )
assert( shot.Dir.z == 1, "gunship keeps engine aim on a friendly target" )
local mapAimGunship = {
	GetClass = function() return "npc_combinegunship" end,
	GetNWInt = function() return 0 end,
	GetEnemy = function() return aimEnemy end,
}
shot = fireData()
aimHook( mapAimGunship, shot )
assert( shot.Dir.z == 1, "map-placed gunships keep engine aim" )

-- A server without skill.cfg reports zero base damage. The fire hook supplies
-- a nonzero baseline so the floor can apply; post-cap 1-damage rounds survive.
local zeroShot = fireData( 0, 0 )
aimHook( aimGunship, zeroShot )
assert( zeroShot.Damage == 3 and zeroShot.PlayerDamage == 3,
	"called-in gunship rounds carry a nonzero fallback base damage" )
local cappedShot = fireData( 0, 1 )
aimHook( aimGunship, cappedShot )
assert( cappedShot.Damage == 3 and cappedShot.PlayerDamage == 1,
	"fallback keeps the engine's post-cap 1-damage rounds" )

print( "Gunship fly-in, smoke landing delay, relations, voice lines, arrival timer, aim and cleanup passed" )

-- GMod has no D_NT; a nil disposition crashed AddEntityRelationship
-- (build 243 fly-away). Only the engine's D_* names may appear.
for _, path in ipairs( { "gamemode/sv_air_support.lua", "gamemode/sv_antlion_support.lua" } ) do
	local f = assert( io.open( path, "r" ) ); local src = f:read( "*a" ); f:close()
	assert( not src:find( "D_NT", 1, true ), path .. " uses the nonexistent D_NT" )
end
