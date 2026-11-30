-- HUD weapon chips follow the engine slot order (primary, secondary, gadget
-- 1, gadget 2, grenade) and display the matching key number. Slot fields on
-- the registered SWEP are not the live entity values; the HUD must use the
-- weapon's GetSlot/GetSlotPos accessors with a field fallback. The stock
-- picker is hidden, so the HUD also owns the slot, wheel and last-weapon
-- binds that the engine weapon-selection element normally handles.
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

local function functionFrom(path,startMarker,endMarker,append)
 local f=assert(io.open(path)); local s=f:read('*a'); f:close()
 local a=assert(s:find(startMarker,1,true)); local b=assert(s:find(endMarker,a,true))
 return assert(loadstring(s:sub(a,b-1).."\n"..(append or "")))
end

local weaponSlot, weaponSlotPos, sortCarriedWeapons, selectCarriedSlot,
 cycleCarried, lastCarried, canSwitchWeapons, selectWeapon = functionFrom(
 "gamemode/cl_hud.lua",
 "local function weaponSlot( wep )",
 "local function drawPlayerPanel( lp, w, h, scale )",
 "return weaponSlot, weaponSlotPos, sortCarriedWeapons, " ..
 "selectCarriedSlot, cycleCarried, lastCarried, canSwitchWeapons, " ..
 "selectWeapon")()

local function weapon( class, slot, pos )
 return {
  GetClass = function() return class end,
  GetSlot = function() return slot end,
  GetSlotPos = function() return pos end,
  IsWeapon = function() return true end,
 }
end

local function player( active, list, previous, inVehicle, allowWeapons )
 local p = {
  GetActiveWeapon = function() return active end,
  GetWeapons = function() return list end,
  GetPreviousWeapon = function() return previous end,
  InVehicle = function() return inVehicle or false end,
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
local frag = weapon( "weapon_frag", 4, 0 )
local all = { frag, turret, stim, pistol, medkit, smg }

local carried = { frag, turret, stim, pistol, medkit, smg }
sortCarriedWeapons( carried )
local expected = { smg, pistol, medkit, stim, turret, frag }
for i = 1, #expected do
 assert( carried[ i ] == expected[ i ], "engine slot order at position " .. i )
end

assert( weaponSlot( smg ) + 1 == 1, "primary shows key 1" )
assert( weaponSlot( pistol ) + 1 == 2, "secondary shows key 2" )
assert( weaponSlot( medkit ) + 1 == 3, "gadget 1 shows key 3" )
assert( weaponSlot( turret ) + 1 == 4, "gadget 2 shows key 4" )
assert( weaponSlot( frag ) + 1 == 5, "grenade shows key 5" )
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

-- Client selection uses input.SelectWeapon with the live entity.
assert( selected( selectWeapon, smg ) == smg, "selection uses the weapon entity" )
assert( selected( selectWeapon, nil ) == nil, "an invalid target is ignored" )

-- Slot keys select the requested engine slot and cycle same-slot gadgets.
local p = player( pistol, all )
assert( selected( selectCarriedSlot, p, 0 ) == smg, "slot 1 selects the primary" )
p = player( pistol, all )
assert( selected( selectCarriedSlot, p, 1 ) == nil, "a single weapon in the slot is a no-op" )
p = player( medkit, all )
assert( selected( selectCarriedSlot, p, 2 ) == stim, "repeated gadget key cycles" )
p = player( stim, all )
assert( selected( selectCarriedSlot, p, 2 ) == medkit, "gadget cycle wraps" )
p = player( pistol, all )
assert( selected( selectCarriedSlot, p, 2 ) == medkit, "gadget key starts at the lowest SlotPos" )

-- Wheel and last-weapon follow the same sorted carried list.
p = player( pistol, all )
assert( selected( cycleCarried, p, 1 ) == medkit, "next follows slot then position" )
p = player( frag, all )
assert( selected( cycleCarried, p, 1 ) == smg, "next wraps to the first weapon" )
p = player( smg, all )
assert( selected( cycleCarried, p, -1 ) == frag, "previous wraps to the last weapon" )
p = player( smg, { smg } )
assert( selected( cycleCarried, p, 1 ) == nil, "a single carried weapon is a no-op" )
p = player( pistol, all, smg )
assert( selected( lastCarried, p ) == smg, "last weapon selects the previous weapon" )
p = player( smg, all, smg )
assert( selected( lastCarried, p ) == nil, "last weapon ignores the active weapon" )

-- Vehicle weapons are inert unless the seat opts in (jeep passenger).
assert( canSwitchWeapons( player( pistol, all ) ), "on foot can switch" )
assert( not canSwitchWeapons( player( pistol, all, nil, true, false ) ),
 "a vehicle without handheld weapons blocks switching" )
assert( canSwitchWeapons( player( pistol, all, nil, true, true ) ),
 "an armed passenger can switch" )

-- The bind handler consumes the binds and leaves seat-key vehicles alone.
p = player( pistol, all )
selection.weapon = nil
assert( bindHook( p, "slot1", true ) == true, "slot bind is consumed" )
assert( selection.weapon == smg, "slot bind selects the primary" )
p = player( pistol, all )
selection.weapon = nil
assert( bindHook( p, "invnext", true ) == true, "wheel bind is consumed" )
assert( selection.weapon == medkit, "wheel bind cycles" )
p = player( pistol, all, smg )
selection.weapon = nil
assert( bindHook( p, "lastinv", true ) == true, "last-weapon bind is consumed" )
assert( selection.weapon == smg, "last-weapon bind selects the previous" )
p = player( pistol, all, nil, true, false )
selection.weapon = nil
assert( bindHook( p, "invnext", true ) == true, "disabled vehicle wheel is consumed" )
assert( selection.weapon == nil, "disabled vehicle wheel does not switch" )

vehicleHudInfo = function() return { } end
p = player( pistol, all, nil, true, true )
selection.weapon = nil
assert( bindHook( p, "slot1", true ) == true, "seat-key slot bind is consumed" )
assert( selection.weapon == nil, "seat-key vehicles keep number keys for seats" )
vehicleHudInfo = nil

assert( bindHook( player( pistol, all ), "slot1", false ) == nil,
 "releasing the key does not switch" )
