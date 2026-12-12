-- Gadgets (kits, tools, and support equipment) have no ammunition pool. The
-- HUD must leave their count blank in the active-weapon panel and the chips
-- instead of rendering a zero or "NO AMMO".
function IsValid(x) return type(x)=='table' and not x.invalid end

local function functionFrom(path,startMarker,endMarker,append)
 local f=assert(io.open(path)); local s=f:read('*a'); f:close()
 local a=assert(s:find(startMarker,1,true)); local b=assert(s:find(endMarker,a,true))
 return assert(loadstring(s:sub(a,b-1).."\n"..(append or "")))
end

local isGadget = functionFrom(
 "gamemode/cl_hud.lua",
 "local function isGadget( wep )",
 "-- Weapon slot helpers.",
 "return isGadget")()

local function weapon( primary )
 return { Primary = primary }
end

assert(isGadget(weapon(nil)), "a SWEP without Primary is a gadget")
assert(isGadget(weapon({})), "a Primary without an ammunition type is a gadget")
assert(isGadget(weapon({ Ammo = "" })), "an empty ammunition type is a gadget")
assert(isGadget(weapon({ Ammo = "none" })), "the none sentinel is a gadget")
assert(not isGadget(weapon({ Ammo = "SMG1" })), "a firearm with ammunition is not a gadget")
assert(not isGadget(weapon({ Ammo = "grenade" })), "the grenade keeps its count")
assert(not isGadget(nil), "a missing weapon is not a gadget")
assert(not isGadget({ invalid = true }), "an invalid weapon is not a gadget")

-- The draw paths must consult the helper: the active-weapon ammunition
-- block and each chip count.
local sourceFile = assert(io.open("gamemode/cl_hud.lua"))
local source = sourceFile:read("*a")
sourceFile:close()
assert(source:find("if not isGadget( wep ) then", 1, true),
 "the active-weapon ammunition block is gated")
assert(source:find("if not isGadget( other ) then", 1, true),
 "chip counts are gated")
print("Gadget ammunition counts stay hidden in the HUD")
