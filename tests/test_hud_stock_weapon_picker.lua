-- The stock weapon picker must be hidden, and because hiding CHudWeaponSelection
-- also disables the engine's own weapon-switch commands, the HUD must own the
-- slot, wheel and last-weapon binds.
local f = assert(io.open("gamemode/cl_hud.lua"))
local src = f:read("*a")
f:close()

local hudShouldDraw
hook = { Add = function( event, _, fn )
 if event == "HUDShouldDraw" then hudShouldDraw = fn end
end }

local start = assert(src:find('hook.Add( "HUDShouldDraw"', 1, true))
local finish = assert(src:find("end )", start, true)) + #"end )" - 1
assert(loadstring(src:sub(start, finish)))()
assert(hudShouldDraw, "the HUD hook must be registered")
assert(hudShouldDraw("CHudWeaponSelection") == false,
 "the stock weapon picker must be hidden")
assert(hudShouldDraw("CHudAmmo") == false, "the stock ammo panel stays hidden")
assert(hudShouldDraw("CHudCrosshair") == nil,
 "unrelated HUD elements still draw")

assert(src:find('hook.Add( "PlayerBindPress", "contention_weapon_switching"', 1, true),
 "the HUD must own weapon switching after hiding the picker")
assert(src:find("^slot([1-9])$", 1, true), "slot bind must be handled")
assert(src:find("input.SelectWeapon", 1, true),
 "client switching must use input.SelectWeapon")
assert(not src:find("ply:SelectWeapon", 1, true),
 "Player:SelectWeapon is server-only and must not be used on the client")
for _, bind in ipairs( { "invnext", "invprev", "lastinv" } ) do
 assert(src:find('"' .. bind .. '"', 1, true), bind .. " bind must be handled")
end

print("Stock weapon picker hidden with the switch binds owned by the HUD")
