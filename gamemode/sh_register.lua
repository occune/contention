-- Contention: manual registration of the scripted entities and weapons that
-- live in gamemode/entities and gamemode/weapons. The engine's automatic
-- loader only scans the lua/entities, lua/weapons and lua/effects workloads,
-- so every class in a gamemode has to be included and registered by hand.
-- Runs on both realms: the server builds and registers the classes, and the
-- client needs the very same tables for drawing, prediction and HUD code.
--
-- Layout note: the class folders sit *inside* the gamemode script folder on
-- purpose. A gamemode's include()-able Lua filesystem is <name>/gamemode/**
-- (its script folder), so class files kept in sibling folders on the gamemode
-- root are inaccessible there and end up unregistered clientside. Each file
-- calls AddCSLuaFile() on itself, which ships it to connecting clients
-- without extra bookkeeping here. GM.Folder is documented as the gamemode
-- folder prepended with "gamemodes/" (e.g. "gamemodes/contention"), which is
-- what file.Find resolves under the "GAME" search path.

-- Registration-order notes:
--   * entity/weapon tables are derived at register() time from the classes
--     ALREADY in the registry, so a class must register after anything it
--     derives from. Discovery below is alphabetical and can violate that
--     between our own files (contention_ar2 derives from contention_base
--     but sorts before it) - the sort() call fixes the file order.
--   * engine base classes (base_gmodentity, base_anim, base_point,
--     weapon_base, ...) reach the registry when the engine finishes
--     booting, which can be AFTER a gamemode loads - never set
--     ENT.Base/SWEP.Base to an engine class from here: the derive fails
--     ("Trying to derive entity X from non existant entity base_gmodentity")
--     and, for anim SENTS, the dead base link kills the default client
--     draw (live: both vehicle hulls invisible in builds 18/20, visible in
--     19 only through an explicit ENT:Draw).

local function GamemodeName()
	-- GM.FolderName is set automatically by the engine ("contention").
	if isstring( GM.FolderName ) and GM.FolderName ~= "" then
		return GM.FolderName
	end

	-- Fallback: GM.Folder is "gamemodes/<name>".
	return string.gsub( GM.Folder, "gamemodes/", "" )
end

-- Collect the class file names in <gamemode>/gamemode/<folder>/ for the
-- current realm, trying the search paths gamemode files live under.
local function FindClassFiles( folder )
	local name = GamemodeName()

	local scriptRoot = GM.Folder .. "/gamemode/" .. folder .. "/*.lua"		-- gamemodes/contention/gamemode/entities/
	local searches = {
		{ scriptRoot, "GAME" },					-- real gamemode folder / local install
		{ name .. "/gamemode/" .. folder .. "/*.lua", "LUA" },	-- files downloaded by a joining client
		{ scriptRoot, "LUA" },
	}

	for _, s in ipairs( searches ) do
		local files = file.Find( s[ 1 ], s[ 2 ] )
		local names = {}

		if istable( files ) then
			for _, f in ipairs( files ) do
				if string.EndsWith( f, ".lua" ) then
					table.insert( names, f )
				end
			end
		end

		if #names > 0 then return names end
	end

	return nil
end

local function IncludeClass( candidates, file, template )
	local lastError = nil

	for _, prefix in ipairs( candidates ) do
		_G[ template ] = {}	-- fresh class table for the file to fill in

		local ok, err = pcall( include, prefix .. file )
		local class = _G[ template ]
		_G[ template ] = nil

		if ok then return class end
		if lastError == nil then lastError = err end
	end

	print( "[Contention] Could not load " .. template .. " file '" .. file .. "':" )
	print( "  " .. tostring( lastError ) )
	print( "  Tried: " .. table.concat( candidates, ", " ) )
	return nil
end

local groups = {
	{
		folder = "entities",
		template = "ENT",
		register = scripted_ents.Register,
		fallback = {
			"contention_ammo_crate.lua",
			"contention_capture_point.lua",
			"contention_respawn_beacon.lua",
			"contention_smoke_grenade.lua",
			"contention_spawn_point.lua",
			"contention_veh_apc.lua",
			"contention_veh_heli.lua",
			"contention_vehicle_spawn.lua",
		},
	},
	{
		folder = "weapons",
		template = "SWEP",
		register = weapons.Register,
		fallback = {
			"contention_ammo_kit.lua",
			"contention_antlion_pheromone.lua",
			"contention_ar2.lua",
			"contention_base.lua",
			"contention_beacon_kit.lua",
			"contention_gunship_smoke.lua",
			"contention_headcrab_shell.lua",
			"contention_medkit.lua",
			"contention_rpg.lua",
			"contention_shotgun.lua",
			"contention_smg.lua",
			"contention_sniper.lua",
			"contention_stim.lua",
			"contention_turret_kit.lua",
			"contention_welder.lua",
		},
	},
}

-- The vanilla sandbox medical kit ships in a slot of its own (5), but every
-- gadget the loadouts hand out lives in Gadget row 3 (BF4 layout), so
-- realign it and mark it so the HUD hides its inherited weapon_base
-- ammunition count. Vanilla weapon scripts register before any gamemode
-- code, so the stored table exists by the time this runs.
local vanillaMedkit = weapons.GetStored( "weapon_medkit" )
if vanillaMedkit then
	vanillaMedkit.Slot = 2
	vanillaMedkit.SlotPos = 1
	vanillaMedkit.ContentionGadget = true
end

local classesRegistered = false

function CON.RegisterClasses()

	if classesRegistered then return end
	classesRegistered = true

	local ourEnts = {}
	local ourWeapons = {}
	local name = GamemodeName()

	for _, group in ipairs( groups ) do
		local files = FindClassFiles( group.folder ) or group.fallback

		-- Dependency-first order: tables derive at register() time from the
		-- classes already stored, so bases of our own files must register
		-- first (alphabetical discovery would register contention_ar2
		-- before the contention_base.lua it derives from).
		table.sort( files, function( a, b )
			local aBase = a == "contention_base.lua"
			local bBase = b == "contention_base.lua"
			if aBase ~= bBase then return aBase end
			return a < b
		end )

		-- include() path styles, tried in order until one resolves.
		local prefixes = {
			group.folder .. "/",			-- relative to this file's folder
			name .. "/gamemode/" .. group.folder .. "/",	-- gamemode-mounted absolute path
			GM.Folder .. "/gamemode/" .. group.folder .. "/",	-- alternate mapping keeping "gamemodes/"
		}

		local count = 0

		for _, f in ipairs( files ) do
			local class = IncludeClass( prefixes, f, group.template )

			if istable( class ) then
				group.register( class, string.StripExtension( f ) )
				count = count + 1
				table.insert( group.template == "ENT" and ourEnts or ourWeapons, string.StripExtension( f ) )
			end
		end

		print( "[Contention] Registered " .. count .. " " .. group.folder .. " classes." )
	end

	-- Mirror the engine's post-load baseclass snapshot, but only for OUR
	-- classes, so BaseClass-based weapon methods work even though they
	-- registered outside the normal load order. The engine registers its
	-- internal base classes (base_anim, base_point, weapon_base, ...) while
	-- finishing its boot, which can happen AFTER a gamemode loads early on a
	-- listen server; entity spawns derive their tables live at creation time
	-- regardless, so this only affects direct BaseClass lookups.
	local function MirrorBaseClasses()
		if not scripted_ents.GetStored( "base_anim" ) then return false end
		if not scripted_ents.GetStored( "base_point" ) then return false end
		if not weapons.GetStored( "weapon_base" ) then return false end

		for _, n in ipairs( ourEnts ) do
			baseclass.Set( n, scripted_ents.Get( n ) )
		end
		for _, n in ipairs( ourWeapons ) do
			baseclass.Set( n, weapons.Get( n ) )
		end
		return true
	end

	if not MirrorBaseClasses() then
		-- The engine's own boot pass will normally cover us once those base
		-- classes appear; in case it does not, retry the mirror once later.
		timer.Simple( 5, function()
			MirrorBaseClasses()
		end )
	end
end

CON.RegisterClasses()
