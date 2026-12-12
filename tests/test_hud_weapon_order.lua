-- HUD weapon keys follow the class loadout (primary, pistol, gadgets,
-- grenade), not the engine bucket. HL2's stock crossbow is locked to the
-- launcher bucket but must still show and switch as weapon key 1 for the
-- Resistance Sniper. Number keys switch directly; there is no selection menu
-- and the engine's hud_fastswitch setting is ignored.
function IsValid(x) return type(x)=='table' and not x.invalid end

local bindHook
hook = { Add = function( event, _, fn )
 if event == "PlayerBindPress" then bindHook = fn end
end }

-- Player:SelectWeapon is server-only. Client switching must go through
-- input.SelectWeapon, which also lets the test prove the player method is
-- not used: the mock player has no SelectWeapon at all.
local selection = { weapon = nil }
input = { SelectWeapon = function( wep ) selection.weapon = wep end }

local function selected( fn, ... )
 selection.weapon = nil
 fn( ... )
 return selection.weapon
end

CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
table.HasValue = function( t, value )
 for _, item in ipairs( t ) do
  if item == value then return true end
 end
 return false
end
CreateConVar = function()
 return { GetBool = function() return true end }
end
dofile( "gamemode/sh_classes.lua" )

local function functionFrom(path,startMarker,endMarker,append)
 local f=assert(io.open(path)); local s=f:read('*a'); f:close()
 local a=assert(s:find(startMarker,1,true)); local b=assert(s:find(endMarker,a,true))
 return assert(loadstring(s:sub(a,b-1).."\n"..(append or "")))
end

local weaponSlot, weaponSlotPos, sortCarriedWeapons, carriedWeapons,
 playerClassId, orderedCarriedWeapons, weaponKeyFor, selectWeapon,
 selectCarriedKey, cycleCarried, lastCarried, canSwitchWeapons = functionFrom(
 "gamemode/cl_hud.lua",
 "local function weaponSlot( wep )",
 "local function drawPlayerPanel( lp, w, h, scale )",
 "return weaponSlot, weaponSlotPos, sortCarriedWeapons, carriedWeapons, " ..
 "playerClassId, orderedCarriedWeapons, weaponKeyFor, selectWeapon, " ..
 "selectCarriedKey, cycleCarried, lastCarried, canSwitchWeapons")()

local hudFile = assert( io.open( "gamemode/cl_hud.lua" ) )
local hudSource = hudFile:read( "*a" )
hudFile:close()
assert( not hudSource:find( "weaponPicker", 1, true ),
 "the HUD must not keep selection-menu state" )
assert( not hudSource:find( "SELECT WEAPON", 1, true ),
 "the HUD must not draw a select-weapon menu" )
assert( not hudSource:find( "hud_fastswitch", 1, true ),
 "weapon switching must ignore the hud_fastswitch setting" )

-- Any GetConVar lookup during a switch means the engine setting leaked back
-- in. The direct path must not call it at all.
GetConVar = function( name )
 error( "weapon switching must not read " .. tostring( name ) )
end

local function weapon( class, slot, pos )
 return {
  GetClass = function() return class end,
  GetSlot = function() return slot end,
  GetSlotPos = function() return pos end,
  IsWeapon = function() return true end,
 }
end

local function player( active, list, previous, inVehicle, allowWeapons,
 classId, prim, gadget, teamId )
 local p = {
  GetActiveWeapon = function() return active end,
  GetWeapons = function() return list end,
  GetPreviousWeapon = function() return previous end,
  InVehicle = function() return inVehicle or false end,
  Team = function() return teamId or CON.TEAM_RESISTANCE end,
  GetNWString = function( _, key, default )
   if key == "con_class" then return classId or "assault" end
   if key == "con_elite" then return "" end
   if key == "con_prim" then return prim or "" end
   if key == "con_support_gadget" then return gadget or "" end
   return default
  end,
 }
 if allowWeapons ~= nil then
  p.GetAllowWeaponsInVehicle = function() return allowWeapons end
 end
 return p
end

local smg = weapon( "contention_smg", 0, 1 )
local pistol = weapon( "weapon_pistol", 1, 0 )
local medkit = weapon( "weapon_medkit", 2, 1 )
local stim = weapon( "contention_stim", 2, 2 )
local turret = weapon( "contention_turret_kit", 3, 1 )
local crossbow = weapon( "weapon_crossbow", 3, 0 )
local frag = weapon( "weapon_frag", 4, 0 )
local beacon = weapon( "contention_beacon_kit", 2, 0 )
local all = { frag, turret, stim, pistol, medkit, smg }

-- Engine slot order survives as the fallback for weapons outside the
-- loadout. Slot fields on registered SWEPs are not live entity values.
local carried = { frag, turret, stim, pistol, medkit, smg }
sortCarriedWeapons( carried )
local expected = { smg, pistol, medkit, stim, turret, frag }
for i = 1, #expected do
 assert( carried[ i ] == expected[ i ], "engine slot order at position " .. i )
end
assert( weaponSlot( smg ) + 1 == 1, "primary engine slot" )
assert( weaponSlot( pistol ) + 1 == 2, "secondary engine slot" )
assert( weaponSlot( medkit ) + 1 == 3, "gadget engine slot" )
assert( weaponSlotPos( stim ) == 2, "slot position orders gadgets" )

local legacy = { Slot = 2, SlotPos = 4, GetClass = function() return "legacy" end }
assert( weaponSlot( legacy ) == 2, "field fallback keeps the slot" )
assert( weaponSlotPos( legacy ) == 4, "field fallback keeps the slot position" )

local both = {
	Slot = 4, SlotPos = 4,
	GetSlot = function() return 0 end,
	GetSlotPos = function() return 1 end,
	GetClass = function() return "both" end,
}
assert( weaponSlot( both ) == 0, "live accessor wins over the registration field" )
assert( weaponSlotPos( both ) == 1, "live position accessor wins over the field" )
assert( weaponSlot( { invalid = true } ) == 0, "invalid weapons have no key" )

-- Resistance Sniper: order comes from the loadout, so the stock crossbow is
-- key 1 even though its engine bucket is the launcher slot. A pickup follows
-- the loadout in engine order.
local sniperList = { frag, beacon, crossbow, pistol, smg }
local sniper = player( pistol, sniperList, nil, false, nil, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
local ordered = orderedCarriedWeapons( sniper )
local sniperExpected = { crossbow, pistol, beacon, frag, smg }
for i = 1, #sniperExpected do
 assert( ordered[ i ] == sniperExpected[ i ], "Sniper loadout order at position " .. i )
end
assert( weaponKeyFor( ordered, crossbow ) == 1, "stock crossbow shows weapon key 1" )
assert( weaponKeyFor( ordered, pistol ) == 2, "pistol follows the crossbow" )
assert( weaponKeyFor( ordered, beacon ) == 3, "beacon follows the pistol" )
assert( weaponKeyFor( ordered, frag ) == 4, "grenade follows the gadget" )
assert( weaponKeyFor( ordered, smg ) == 5, "pickup follows the loadout" )
assert( weaponKeyFor( ordered, turret ) == nil, "uncarried weapons have no key" )

-- Both gadgets in a class loadout keep their authored order.
local assaultList = { frag, stim, medkit, pistol, smg }
local assault = player( smg, assaultList, nil, false, nil, "assault",
 nil, nil, CON.TEAM_COMBINE )
ordered = orderedCarriedWeapons( assault )
assert( weaponKeyFor( ordered, medkit ) == 3 and weaponKeyFor( ordered, stim ) == 4,
 "medical kit then stimulant keep the authored gadget order" )
assert( weaponKeyFor( ordered, frag ) == 5, "grenade stays last" )

-- The selected Support gadget replaces the other team option.
local ammo = weapon( "contention_ammo_kit", 2, 0 )
local shell = weapon( "contention_headcrab_shell", 2, 3 )
local smoke = weapon( "contention_gunship_smoke", 2, 2 )
local support = player( pistol, { frag, smoke, shell, ammo, pistol }, nil, false,
 nil, "support", nil, "contention_headcrab_shell", CON.TEAM_COMBINE )
ordered = orderedCarriedWeapons( support )
assert( weaponKeyFor( ordered, shell ) == 3 and weaponKeyFor( ordered, smoke ) == 5,
 "the selected gadget stays in order; the unselected pickup follows the loadout" )

-- Elite selections override the standard class until the next death.
local elite = player( pistol, { pistol, smg }, nil, false, nil, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
elite.GetNWString = function( _, key, default )
 if key == "con_elite" then return "alyx" end
 if key == "con_class" then return "sniper" end
 return default
end
assert( playerClassId( elite ) == "alyx", "the elite class owns the loadout order" )
ordered = orderedCarriedWeapons( elite )
assert( ordered[ 1 ] == smg and ordered[ 2 ] == pistol,
 "Alyx orders the SMG before the pistol" )

-- Client selection uses input.SelectWeapon with the live entity.
assert( selected( selectWeapon, smg ) == smg, "selection uses the weapon entity" )
assert( selected( selectWeapon, nil ) == nil, "an invalid target is ignored" )

-- Number keys select the numbered loadout entry immediately, regardless of
-- the player's hud_fastswitch setting.
assert( selected( selectCarriedKey, sniper, 1 ) == crossbow,
 "key 1 selects the stock crossbow" )
assert( selected( selectCarriedKey, sniper, 4 ) == frag, "key 4 selects the grenade" )
assert( selected( selectCarriedKey, sniper, 9 ) == nil, "an empty key is a no-op" )

-- Wheel and last-weapon follow the same ordered carried list.
assert( selected( cycleCarried, sniper, 1 ) == beacon, "next follows the loadout order" )
assert( selected( cycleCarried, sniper, -1 ) == crossbow, "previous wraps around the loadout" )
local onlySniper = player( crossbow, { crossbow } )
assert( selected( cycleCarried, onlySniper, 1 ) == nil, "a single carried weapon is a no-op" )
local withPrevious = player( pistol, sniperList, crossbow )
assert( selected( lastCarried, withPrevious ) == crossbow,
 "last weapon selects the previous weapon" )
local samePrevious = player( crossbow, sniperList, crossbow )
assert( selected( lastCarried, samePrevious ) == nil,
 "last weapon ignores the active weapon" )

-- Vehicle weapons are inert unless the seat opts in (jeep passenger).
assert( canSwitchWeapons( player( pistol, all ) ), "on foot can switch" )
assert( not canSwitchWeapons( player( pistol, all, nil, true, false ) ),
 "a vehicle without handheld weapons blocks switching" )
assert( canSwitchWeapons( player( pistol, all, nil, true, true ) ),
 "an armed passenger can switch" )

-- The bind handler consumes the binds, switches directly, and leaves
-- seat-key vehicles alone.
local p = player( pistol, sniperList, nil, false, nil, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
selection.weapon = nil
assert( bindHook( p, "slot1", true ) == true, "slot bind is consumed" )
assert( selection.weapon == crossbow, "slot bind selects the ordered primary at once" )
p = player( pistol, sniperList, nil, false, nil, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
selection.weapon = nil
assert( bindHook( p, "slot4", true ) == true, "grenade key bind is consumed" )
assert( selection.weapon == frag, "slot bind selects the grenade at once" )
p = player( pistol, sniperList, nil, false, nil, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
selection.weapon = nil
assert( bindHook( p, "invnext", true ) == true, "wheel bind is consumed" )
assert( selection.weapon == beacon, "wheel bind cycles" )
p = player( pistol, sniperList, crossbow, false, nil, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
selection.weapon = nil
assert( bindHook( p, "lastinv", true ) == true, "last-weapon bind is consumed" )
assert( selection.weapon == crossbow, "last-weapon bind selects the previous" )
p = player( pistol, all, nil, true, false )
selection.weapon = nil
assert( bindHook( p, "invnext", true ) == true, "disabled vehicle wheel is consumed" )
assert( selection.weapon == nil, "disabled vehicle wheel does not switch" )

vehicleHudInfo = function() return { } end
p = player( pistol, sniperList, nil, true, true, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
selection.weapon = nil
assert( bindHook( p, "slot1", true ) == true, "seat-key slot bind is consumed" )
assert( selection.weapon == nil, "seat-key vehicles keep number keys for seats" )
vehicleHudInfo = nil

assert( bindHook( player( pistol, all ), "slot1", false ) == nil,
 "releasing the key does not switch" )
