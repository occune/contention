-- Gadgets (kits, tools, and support equipment) mark their SWEP with
-- ContentionGadget. weapon_base gives every SWEP a Pistol clip by default, so
-- the HUD must use the marker instead of the inherited ammunition type. The
-- count stays blank in both the active-weapon panel and the chips.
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

assert(isGadget({ ContentionGadget = true }), "the marker identifies a gadget")
assert(not isGadget({ ContentionGadget = false }), "an explicit false is not a gadget")
assert(not isGadget({ Primary = { Ammo = "none" } }),
 "the inherited ammunition type alone is not a gadget")
assert(not isGadget({ Primary = { Ammo = "Pistol" } }),
 "weapon_base's Pistol default is not a gadget")
assert(not isGadget(nil), "a missing weapon is not a gadget")
assert(not isGadget({ invalid = true }), "an invalid weapon is not a gadget")

-- Every shipped utility class carries the marker. New gadgets must add it,
-- or their inherited Pistol clip comes back to the HUD.
local gadgetClasses = {
 "contention_ammo_kit",
 "contention_antlion_pheromone",
 "contention_beacon_kit",
 "contention_gunship_smoke",
 "contention_headcrab_shell",
 "contention_medkit",
 "contention_stim",
 "contention_turret_kit",
 "contention_welder",
}
for _, class in ipairs(gadgetClasses) do
 local path = "gamemode/weapons/" .. class .. ".lua"
 local file = assert(io.open(path), "missing gadget class " .. class)
 local source = file:read("*a")
 file:close()
 assert(source:find("SWEP.ContentionGadget = true", 1, true),
  class .. " is marked as a gadget")
end

-- The stock medical kit's file belongs to the engine, so registration marks
-- its stored table instead.
local registerFile = assert(io.open("gamemode/sh_register.lua"))
local registerSource = registerFile:read("*a")
registerFile:close()
assert(registerSource:find("vanillaMedkit.ContentionGadget = true", 1, true),
 "the stock medical kit is marked during registration")

-- Firearms and the rocket launcher keep their counts.
local gunClasses = { "contention_base", "contention_rpg", "contention_smg",
 "contention_ar2", "contention_shotgun", "contention_sniper" }
for _, class in ipairs(gunClasses) do
 local file = assert(io.open("gamemode/weapons/" .. class .. ".lua"))
 local source = file:read("*a")
 file:close()
 assert(not source:find("SWEP.ContentionGadget = true", 1, true),
  class .. " must keep its ammunition count")
end

-- The draw paths must consult the helper: the active-weapon ammunition
-- block and each chip count.
local hudFile = assert(io.open("gamemode/cl_hud.lua"))
local hudSource = hudFile:read("*a")
hudFile:close()
assert(hudSource:find("if not isGadget( wep ) then", 1, true),
 "the active-weapon ammunition block is gated")
assert(hudSource:find("if not isGadget( other ) then", 1, true),
 "chip counts are gated")
print("Gadget ammunition counts stay hidden in the HUD")
