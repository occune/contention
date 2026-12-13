-- Held gear: the Combine Sniper rifle world model, the stock supply crate
-- and citizen radio, and the shared HL2 SLAM holding pose on the three
-- consumable kits.
function AddCSLuaFile() end

local function loadSwep( path )
	SWEP = {}
	dofile( path )
	return SWEP
end

local sniper = loadSwep( "gamemode/weapons/contention_sniper.lua" )
assert( sniper.WorldModel == "models/weapons/w_combine_sniper.mdl",
	"Combine Sniper carries the HL2 Combine sniper world model" )
assert( sniper.ViewModel == "models/weapons/w_combine_sniper.mdl",
	"Combine Sniper reuses that model in first person" )
assert( sniper.UseHands == false,
	"Combine Sniper disables c_ hands because the world model has no hand bones" )
assert( sniper.HoldType == "rpg",
	"Combine Sniper uses the shouldered RPG pose so the stock stays at the shoulder" )
assert( sniper.Primary.Sound == "npc/sniper/sniper1.wav",
	"Combine Sniper fires with the HL2 sniper sound" )
assert( sniper.Primary.ReloadSound == "npc/sniper/reload1.wav",
	"Combine Sniper reloads with the HL2 sniper sound" )
assert( sniper.Primary.AimJitter == 0,
	"Combine Sniper fires exactly where the scope aims" )

local turret = loadSwep( "gamemode/weapons/contention_turret_kit.lua" )
local ammo = loadSwep( "gamemode/weapons/contention_ammo_kit.lua" )
local beacon = loadSwep( "gamemode/weapons/contention_beacon_kit.lua" )

for _, entry in ipairs( {
	{ name = "turret kit", swep = turret },
	{ name = "ammunition pack", swep = ammo },
	{ name = "respawn beacon kit", swep = beacon },
} ) do
	assert( entry.swep.HoldType == "slam",
		entry.name .. " uses HL2's SLAM holding pose" )
	-- Build 247: no kit keeps the generic SLAM viewmodel; the C4 hands
	-- carry the real item (CON.KitViewSetup in sh_util.lua).
	assert( entry.swep.ViewModel == "models/weapons/cstrike/c_c4.mdl",
		entry.name .. " uses the C4 hands viewmodel" )
end

assert( ammo.WorldModel == "models/items/item_item_crate.mdl",
	"ammunition pack is carried as the stock supply crate" )
assert( beacon.WorldModel == "models/props_lab/citizenradio.mdl",
	"respawn beacon kit is carried as the citizen radio" )

-- Stock loadout weapons must be in the pickup allowlist in sv_gamemode or
-- the engine creates them and never holsters them.
local f = assert( io.open( "gamemode/sv_gamemode.lua" ) )
local source = f:read( "*a" )
f:close()
-- The crossbow holds one bolt, so 41 in reserve matches the Combine sniper
-- rifle's 6 + 36.
assert( source:find( '["weapon_crossbow"] = 41', 1, true ),
	"the crossbow is allowed by the stock loadout pickup path with the sniper's ammunition" )
assert( source:find( '["weapon_slam"] =', 1, true ),
	"the stock SLAM is allowed by the stock loadout pickup path" )
assert( source:find( '["XBowBolt"] = 23', 1, true ),
	"ammunition packs refill crossbow bolts" )

print( "Held sniper, stock crossbow pickup, crate, radio and SLAM hold pose contracts passed" )
