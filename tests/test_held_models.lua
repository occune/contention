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
	assert( entry.swep.ViewModel == "models/weapons/c_slam.mdl",
		entry.name .. " uses the HL2 SLAM holding viewmodel" )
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
assert( source:find( '["weapon_crossbow"] = 10', 1, true ),
	"the crossbow is allowed by the stock loadout pickup path" )

-- The stock crossbow is an engine weapon locked to the launcher bucket, so
-- the Resistance Sniper uses a Contention SWEP on weapon key 1 instead.
local crossbow = loadSwep( "gamemode/weapons/contention_crossbow.lua" )
assert( crossbow.Slot == 0 and crossbow.SlotPos == 1,
	"the crossbow is a primary weapon" )
assert( crossbow.HoldType == "crossbow",
	"the crossbow uses the HL2 crossbow hold pose" )
assert( crossbow.ViewModel == "models/weapons/c_crossbow.mdl"
	and crossbow.WorldModel == "models/weapons/w_crossbow.mdl",
	"the crossbow keeps the HL2 view and world models" )
assert( crossbow.Primary.Ammo == "XBowBolt" and crossbow.Primary.ClipSize == 1,
	"the crossbow keeps the stock bolt ammunition and single-shot clip" )

print( "Held sniper, crossbow slot, crate, radio and SLAM hold pose contracts passed" )
