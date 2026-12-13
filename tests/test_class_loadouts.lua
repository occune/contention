-- Standard class loadouts stay mirrored across teams apart from the
-- documented faction-only gear.
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
table.HasValue = function( t, v ) for _, x in ipairs( t ) do if x == v then return true end end return false end
dofile( "gamemode/sh_classes.lua" )

local factionOnly = {
	[CON.TEAM_COMBINE] = { contention_gunship_smoke = true, contention_headcrab_shell = true, contention_sniper = true },
	[CON.TEAM_RESISTANCE] = { contention_antlion_pheromone = true, weapon_crossbow = true },
}

local function commonLoadout( classId, teamId )
	local list = {}
	for _, item in ipairs( CON.GetLoadout( classId, teamId ) ) do
		if not factionOnly[ teamId ][ item ] then list[ #list + 1 ] = item end
	end
	return list
end

local function sameList( a, b )
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[ i ] ~= b[ i ] then return false end
	end
	return true
end

for _, classId in ipairs( CON.ClassOrder ) do
	assert( sameList( commonLoadout( classId, CON.TEAM_COMBINE ), commonLoadout( classId, CON.TEAM_RESISTANCE ) ),
		classId .. " common loadout differs between teams" )
end

for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
	assert( table.HasValue( CON.GetLoadout( "engineer", teamId ), "contention_turret_kit" ),
		"Engineer carries the turret kit on team " .. teamId )
	assert( not table.HasValue( CON.GetLoadout( "support", teamId ), "contention_turret_kit" ),
		"Support does not carry the Engineer turret on team " .. teamId )
end

assert( CON.GetClassSkin( "engineer", CON.TEAM_COMBINE ) == 1,
	"Combine Engineer uses the shotgunner skin" )
assert( CON.GetClassSkin( "engineer", CON.TEAM_RESISTANCE ) == 0,
	"Resistance Engineer keeps the default citizen skin" )
assert( CON.GetClassSkin( "support", CON.TEAM_COMBINE ) == 0,
	"classes without a skin table fall back to skin 0" )

local supportCombine = CON.GetLoadout( "support", CON.TEAM_COMBINE )
local supportResistance = CON.GetLoadout( "support", CON.TEAM_RESISTANCE )
assert( table.HasValue( supportCombine, "contention_ammo_kit" ) and table.HasValue( supportResistance, "contention_ammo_kit" ),
	"Support ammunition pack is carried by both teams" )
assert( table.HasValue( supportCombine, "contention_gunship_smoke" ) and not table.HasValue( supportResistance, "contention_gunship_smoke" ),
	"gunship call stays Combine-only" )
assert( table.HasValue( supportCombine, "contention_headcrab_shell" ) and not table.HasValue( supportResistance, "contention_headcrab_shell" ),
	"headcrab shell stays Combine-only" )
assert( table.HasValue( supportResistance, "contention_antlion_pheromone" ) and not table.HasValue( supportCombine, "contention_antlion_pheromone" ),
	"bugbait stays Resistance-only" )

local sniperCombine = CON.GetLoadout( "sniper", CON.TEAM_COMBINE )
local sniperResistance = CON.GetLoadout( "sniper", CON.TEAM_RESISTANCE )
assert( table.HasValue( sniperCombine, "contention_sniper" ) and not table.HasValue( sniperCombine, "weapon_crossbow" ),
	"Combine Sniper carries the Contention rifle" )
assert( table.HasValue( sniperResistance, "weapon_crossbow" ) and not table.HasValue( sniperResistance, "contention_sniper" ),
	"Resistance Sniper carries HL2's stock crossbow" )
assert( table.HasValue( sniperCombine, "contention_beacon_kit" ) and table.HasValue( sniperResistance, "contention_beacon_kit" ),
	"both Snipers carry the respawn beacon kit" )
assert( table.HasValue( sniperCombine, "weapon_slam" ) and table.HasValue( sniperResistance, "weapon_slam" ),
	"both Snipers carry HL2's SLAM as their second gadget" )

-- Elite classes are team-locked by design, but each still needs a valid
-- fallback loadout for the other team during spawn validation.
for _, classId in ipairs( CON.EliteOrder ) do
	local elite = CON.Classes[ classId ]
	assert( elite and elite.elite and ( elite.team == CON.TEAM_COMBINE or elite.team == CON.TEAM_RESISTANCE ),
		classId .. " is a team-locked elite class" )
	assert( sameList( CON.GetLoadout( classId, CON.TEAM_COMBINE ), CON.GetLoadout( classId, CON.TEAM_RESISTANCE ) ),
		classId .. " fallback loadout differs between teams" )
end

-- Every Contention loadout item must have a weapon file, and every selectable
-- primary/gadget must be carried by the class. This is the executable form of
-- the class wiring that the player documentation used to describe.
local function fileExists( path )
	local f = io.open( path, "r" )
	if f then f:close() return true end
	return false
end

for classId, class in pairs( CON.Classes ) do
	for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		for _, item in ipairs( CON.GetLoadout( classId, teamId ) ) do
			if item:sub( 1, 11 ) == "contention_" then
				assert( fileExists( "gamemode/weapons/" .. item .. ".lua" ),
					classId .. " loadout item has no weapon file: " .. item )
			end
		end
	end
	for _, item in ipairs( class.primaries or {} ) do
		assert( table.HasValue( CON.GetLoadout( classId, CON.TEAM_COMBINE ), item ),
			classId .. " primary is not in the loadout: " .. item )
	end
	for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
		for _, item in ipairs( ( class.gadgets and class.gadgets[ teamId ] ) or {} ) do
			assert( table.HasValue( CON.GetLoadout( classId, teamId ), item ),
				classId .. " gadget is not in the loadout: " .. item )
		end
	end
end

-- Player armor is retired; classes must not reintroduce it.
for classId, class in pairs( CON.Classes ) do
	assert( class.armor == nil, classId .. " still defines player armor" )
end

print( "Standard class loadouts are mirrored apart from faction-only gear" )
