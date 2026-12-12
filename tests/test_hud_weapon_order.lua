-- HUD weapon keys follow the class loadout (primary, pistol, gadgets,
-- grenade), not the engine bucket. HL2's stock crossbow is locked to the
-- launcher bucket but must still show and switch as weapon key 1 for the
-- Resistance Sniper. hud_fastswitch 0 opens the picker instead of switching
-- immediately, and the HUD owns the binds because the stock picker is hidden.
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

local now = 10
function CurTime() return now end
local fastSwitch = true
function GetConVar( name )
 if name == "hud_fastswitch" then
  return { GetBool = function() return fastSwitch end }
 end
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
 selectCarriedKey, fastSwitchEnabled, closeWeaponPicker, confirmWeaponPicker,
 openWeaponPicker, pressWeaponKey, moveWeaponPicker, updateWeaponPicker,
 cycleCarried, lastCarried, canSwitchWeapons, weaponPicker,
 WEAPON_PICKER_HOLD = functionFrom(
 "gamemode/cl_hud.lua",
 "local function weaponSlot( wep )",
 "local function drawPlayerPanel( lp, w, h, scale )",
 "return weaponSlot, weaponSlotPos, sortCarriedWeapons, carriedWeapons, " ..
 "playerClassId, orderedCarriedWeapons, weaponKeyFor, selectWeapon, " ..
 "selectCarriedKey, fastSwitchEnabled, closeWeaponPicker, " ..
 "confirmWeaponPicker, openWeaponPicker, pressWeaponKey, " ..
 "moveWeaponPicker, updateWeaponPicker, cycleCarried, lastCarried, " ..
 "canSwitchWeapons, weaponPicker, WEAPON_PICKER_HOLD")()
assert( fastSwitchEnabled(), "hud_fastswitch 1 enables instant switching" )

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
local all = { frag, turret, stim, pistol, medkit, smg, crossbow, beacon }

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

-- Fast switch selects the numbered loadout entry immediately.
assert( selected( selectCarriedKey, sniper, 1 ) == crossbow,
 "key 1 selects the stock crossbow" )
assert( selected( selectCarriedKey, sniper, 4 ) == frag, "key 4 selects the grenade" )
assert( selected( selectCarriedKey, sniper, 9 ) == nil, "an empty key is a no-op" )
selection.weapon = nil
pressWeaponKey( sniper, 2 )
assert( selection.weapon == pistol and not weaponPicker.open,
 "hud_fastswitch 1 switches on the key press" )

-- hud_fastswitch 0 opens the picker and waits for confirmation.
fastSwitch = false
assert( not fastSwitchEnabled(), "hud_fastswitch 0 disables instant switching" )
closeWeaponPicker()
selection.weapon = nil
pressWeaponKey( sniper, 1 )
assert( weaponPicker.open and weaponPicker.index == 1 and selection.weapon == nil,
 "the first key press only opens the picker" )
pressWeaponKey( sniper, 3 )
assert( weaponPicker.index == 3 and selection.weapon == nil,
 "a different key moves the highlight without switching" )
pressWeaponKey( sniper, 3 )
assert( selection.weapon == beacon and not weaponPicker.open,
 "a second press of the same key confirms the pick" )

selection.weapon = nil
pressWeaponKey( sniper, 2 )
assert( bindHook( sniper, "+attack", true ) == true, "the confirming click is consumed" )
assert( selection.weapon == pistol and not weaponPicker.open,
 "attack confirms the highlighted weapon instead of firing" )
assert( bindHook( sniper, "+attack", true ) == nil,
 "attack without the picker open still fires normally" )

selection.weapon = nil
pressWeaponKey( sniper, 4 )
assert( bindHook( sniper, "slot4", true ) == true, "the picker key bind is consumed" )
assert( selection.weapon == frag, "the slot bind confirms the highlighted weapon" )

-- The wheel moves the highlight while the picker is open.
selection.weapon = nil
pressWeaponKey( sniper, 2 )
assert( bindHook( sniper, "invnext", true ) == true and selection.weapon == nil,
 "the wheel does not switch while the picker is open" )
assert( weaponPicker.index == 3, "the wheel moves the highlight" )
bindHook( sniper, "invprev", true )
assert( weaponPicker.index == 2, "the wheel moves both ways" )
assert( confirmWeaponPicker( sniper ) == true and selection.weapon == pistol,
 "confirm selects the highlighted weapon" )

-- The picker times out, and enabling fast switch closes it.
pressWeaponKey( sniper, 1 )
now = now + WEAPON_PICKER_HOLD + 0.1
updateWeaponPicker( sniper )
assert( not weaponPicker.open, "the picker closes after its hold time" )
pressWeaponKey( sniper, 1 )
fastSwitch = true
updateWeaponPicker( sniper )
assert( not weaponPicker.open, "enabling fast switch closes the picker" )

-- A dead player or an armed-state change closes the picker.
fastSwitch = false
local dead = player( pistol, all, nil, false, nil, "sniper" )
dead.Alive = function() return false end
pressWeaponKey( dead, 1 )
updateWeaponPicker( dead )
assert( not weaponPicker.open, "the picker closes when the player is dead" )

-- Wheel and last-weapon follow the same ordered carried list.
fastSwitch = true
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

-- The bind handler consumes the binds and leaves seat-key vehicles alone.
fastSwitch = true
local p = player( pistol, sniperList, nil, false, nil, "sniper",
 nil, nil, CON.TEAM_RESISTANCE )
selection.weapon = nil
assert( bindHook( p, "slot1", true ) == true, "slot bind is consumed" )
assert( selection.weapon == crossbow, "slot bind selects the ordered primary" )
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
