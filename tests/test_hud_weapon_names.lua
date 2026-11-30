-- HUD weapon labels resolve HL2 localization tokens and keep the compact
-- chips readable. Live report this pins: weapon_pistol rendered as
-- "#HL2_PISTOL" because the panel used SWEP.PrintName verbatim.
function IsValid(x) return type(x)=='table' and not x.invalid end

local function functionFrom(path,startMarker,endMarker,append)
 local f=assert(io.open(path)); local s=f:read('*a'); f:close()
 local a=assert(s:find(startMarker,1,true)); local b=assert(s:find(endMarker,a,true))
 return assert(loadstring(s:sub(a,b-1).."\n"..(append or "")))
end

local names = {
 HL2_Pistol = "Pistol",
 HL2_Frag = "Frag Grenade",
}
language = { GetPhrase = function(key) return names[key] or key end }

local localizedName, weaponLabel, shortWeaponLabel = functionFrom(
 "gamemode/cl_hud.lua",
 "local function localizedName( name )",
 "local function weaponAmmo( lp, wep )",
 "return localizedName, weaponLabel, shortWeaponLabel")()

local pistol = { GetPrintName = function() return "#HL2_Pistol" end }
assert(weaponLabel(pistol)=="PISTOL","HL2 token resolved before uppercasing")
assert(shortWeaponLabel(pistol)=="PISTOL","localized pistol chip")

local frag = { GetPrintName = function() return "#HL2_Frag" end }
assert(weaponLabel(frag)=="FRAG GRENADE","multi-word localization")
assert(shortWeaponLabel(frag)=="FRAG","chip keeps the first word, not a mid-word cut")

local smg = { GetPrintName = function() return "Contention SMG" end }
assert(weaponLabel(smg)=="SMG","brand prefix stripped from the panel name")
assert(shortWeaponLabel(smg)=="SMG","brand prefix stripped from chips")

local crossbow = { GetPrintName = function() return "Contention Crossbow" end }
assert(weaponLabel(crossbow)=="CROSSBOW","crossbow panel name")
assert(shortWeaponLabel(crossbow)=="XBOW","long chip names use the concept's abbreviation")

local beacon = { GetPrintName = function() return "Contention Respawn Beacon Kit" end }
assert(shortWeaponLabel(beacon)=="BEACON","first-word alias keeps chips short")

local unknown = { GetPrintName = function() return "#HL2_Unknown" end }
assert(localizedName("#HL2_Unknown")=="HL2_Unknown","missing translation falls back without the #")
assert(weaponLabel(unknown)=="HL2_UNKNOWN","fallback token still renders as text")
assert(localizedName("Pistol")=="Pistol","non-token names are untouched")
