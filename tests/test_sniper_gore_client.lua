-- The server's GetRagdollEntity() is an hl2mp_ragdoll proxy, so the visible
-- death ragdoll must hide its head clientside. A NW2 flag marks the victim;
-- this test covers both network orderings (flag before or after the ragdoll).
CLIENT = true
SERVER = false
function IsValid( e ) return type( e ) == "table" and not e.invalid and not e.removed end
function Vector( x, y, z ) return { x = x, y = y, z = z } end
CON = {}

local hooks = {}
hook = {
	Add = function( event, name, fn )
		hooks[ event ] = hooks[ event ] or {}
		hooks[ event ][ name ] = fn
	end,
}
local timers = {}
timer = {
	Simple = function( delay, fn )
		timers[ #timers + 1 ] = { delay = delay, fn = fn }
	end,
}
local function runTimers()
	while #timers > 0 do
		local pending = timers
		timers = {}
		for _, entry in ipairs( pending ) do entry.fn() end
	end
end

local function makeRagdoll( options )
	options = options or {}
	local ragdoll = { scales = {} }
	function ragdoll:LookupBone( name )
		if options.fallback then return nil end
		if name == "ValveBiped.Bip01_Head1" then return 5 end
		return nil
	end
	function ragdoll:GetBoneCount() return 8 end
	function ragdoll:GetBoneName( index )
		if options.fallback and index == 3 then return "some_head_bone" end
		return "bone" .. index
	end
	function ragdoll:ManipulateBoneScale( index, scale ) self.scales[ index ] = scale end
	return ragdoll
end

local function makePlayer( flag )
	local ply = { nw2 = { con_sniper_headless = flag == true }, ragdoll = nil }
	function ply:IsPlayer() return true end
	function ply:GetNW2Bool( name ) return self.nw2[ name ] == true end
	function ply:SetNW2Bool( name, value ) self.nw2[ name ] = value end
	function ply:GetRagdollEntity() return self.ragdoll end
	return ply
end

dofile( "gamemode/cl_gore.lua" )

local create = assert( hooks.CreateClientsideRagdoll.contention_sniper_headless,
	"the client hooks ragdoll creation" )
local changed = assert( hooks.EntityNetworkedVarChanged.contention_sniper_headless,
	"the client reacts to the headless flag" )
assert( CON.Gore and CON.Gore.FindHeadBone and CON.Gore.HideHead,
	"the head helpers stay inspectable" )

-- A normal corpse keeps its head.
local normal = makePlayer( false )
local normalRagdoll = makeRagdoll()
normal.ragdoll = normalRagdoll
create( normal, normalRagdoll )
assert( next( normalRagdoll.scales ) == nil, "unflagged corpses keep their head" )

-- Flag already on the player when the ragdoll arrives: hide it immediately.
local marked = makePlayer( true )
local markedRagdoll = makeRagdoll()
marked.ragdoll = markedRagdoll
create( marked, markedRagdoll )
local headScale = markedRagdoll.scales[ 5 ]
assert( headScale and headScale.x == 0 and headScale.y == 0 and headScale.z == 0,
	"the clientside ragdoll head bone is scaled to zero" )
assert( markedRagdoll.scales[ 4 ] == nil and markedRagdoll.scales[ 6 ] == nil,
	"only the head bone is scaled" )

-- Flag arrives after the ragdoll was created: retries catch it.
local late = makePlayer( false )
local lateRagdoll = makeRagdoll()
late.ragdoll = lateRagdoll
changed( late, "con_sniper_headless", false, true )
late:SetNW2Bool( "con_sniper_headless", true )
runTimers()
headScale = lateRagdoll.scales[ 5 ]
assert( headScale and headScale.x == 0, "a late flag still hides the head" )

-- Flag before the ragdoll: the creation hook catches the next ragdoll.
local early = makePlayer( false )
changed( early, "con_sniper_headless", false, true )
early:SetNW2Bool( "con_sniper_headless", true )
runTimers()
local earlyRagdoll = makeRagdoll()
early.ragdoll = earlyRagdoll
create( early, earlyRagdoll )
assert( earlyRagdoll.scales[ 5 ] and earlyRagdoll.scales[ 5 ].x == 0,
	"a corpse that appears after the flag is still hidden" )

-- The fallback name search handles models without the exact bone name.
local fallback = makePlayer( true )
local fallbackRagdoll = makeRagdoll( { fallback = true } )
fallback.ragdoll = fallbackRagdoll
create( fallback, fallbackRagdoll )
assert( fallbackRagdoll.scales[ 3 ] and fallbackRagdoll.scales[ 3 ].x == 0,
	"a head-named bone is found when the exact name is missing" )

-- No head bone: leave the ragdoll alone instead of erroring.
local headlessModel = makePlayer( true )
local headlessRagdoll = makeRagdoll()
headlessRagdoll.LookupBone = function() return nil end
headlessRagdoll.GetBoneName = function() return "bone" end
headlessModel.ragdoll = headlessRagdoll
create( headlessModel, headlessRagdoll )
assert( next( headlessRagdoll.scales ) == nil, "a model without a head bone is left alone" )

-- Other entities, other variables and false values are ignored.
local prop = { IsPlayer = function() return false end }
local propRagdoll = makeRagdoll()
create( prop, propRagdoll )
changed( prop, "con_sniper_headless", false, true )
runTimers()
assert( next( propRagdoll.scales ) == nil, "non-players are ignored" )

local unrelated = makePlayer( false )
local unrelatedRagdoll = makeRagdoll()
unrelated.ragdoll = unrelatedRagdoll
changed( unrelated, "some_other_var", false, true )
runTimers()
assert( next( unrelatedRagdoll.scales ) == nil, "other networked variables are ignored" )

local cleared = makePlayer( true )
local clearedRagdoll = makeRagdoll()
cleared.ragdoll = clearedRagdoll
create( cleared, clearedRagdoll )
local scaleCalls = 1
local originalScale = clearedRagdoll.ManipulateBoneScale
function clearedRagdoll:ManipulateBoneScale( index, scale )
	scaleCalls = scaleCalls + 1
	originalScale( self, index, scale )
end
changed( cleared, "con_sniper_headless", true, false )
cleared:SetNW2Bool( "con_sniper_headless", false )
runTimers()
assert( scaleCalls == 1, "clearing the flag does not touch the existing corpse" )

-- Missing ragdolls are harmless in both paths.
create( makePlayer( true ), nil )
changed( makePlayer( true ), "con_sniper_headless", false, true )
runTimers()

print( "Combine sniper clientside head hiding, network ordering and bone fallback passed" )
