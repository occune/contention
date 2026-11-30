-- The player-facing manual is allowed to describe classes, elite costs, and
-- console commands, but those claims must match the data and commands that
-- ship. This test skips when the manual is absent (agent-only checkouts).
CON = { TEAM_COMBINE = 1, TEAM_RESISTANCE = 2 }
table.HasValue = function( t, v )
	for _, x in ipairs( t ) do if x == v then return true end end
	return false
end
dofile( "gamemode/sh_classes.lua" )

local function read( path )
	local f = io.open( path, "r" )
	if not f then return nil end
	local text = f:read( "*a" )
	f:close()
	return text
end

local manualPath, manual
for _, path in ipairs( { "docs/manual.md", "README.md" } ) do
	local text = read( path )
	if text and text:find( "## Player Classes", 1, true ) then
		manualPath, manual = path, text
		break
	end
end
if not manual then
	print( "No player manual present; documentation cross-check skipped" )
	return
end

local classStart = assert( manual:find( "## Player Classes", 1, true ) )
local classEnd = assert( manual:find( "## Vehicles", classStart, true ) )
local classSection = manual:sub( classStart, classEnd )
for _, classId in ipairs( CON.ClassOrder ) do
	local class = CON.GetClassOrDefault( classId )
	assert( classSection:find( class.name, 1, true ),
		manualPath .. " class table does not list " .. class.name )
end

local eliteStart = assert( manual:find( "### Battle Points and Elite Classes", 1, true ) )
local eliteEnd = assert( manual:find( "F4 opens the deploy menu", eliteStart, true ) )
local eliteSection = manual:sub( eliteStart, eliteEnd )
for _, classId in ipairs( CON.EliteOrder ) do
	local elite = CON.Classes[ classId ]
	assert( eliteSection:find( elite.name, 1, true ),
		manualPath .. " elite table does not list " .. elite.name )
	assert( eliteSection:find( tostring( elite.cost ), 1, true ),
		manualPath .. " elite table does not list the " .. elite.name .. " cost" )
	local teamName = elite.team == CON.TEAM_COMBINE and "Combine" or "Resistance"
	assert( eliteSection:find( teamName, 1, true ),
		manualPath .. " elite table does not name the " .. elite.name .. " team" )
end

-- Console names are cheap to typo and expensive to debug. Every `con_*`
-- token in the manual must exist in a Lua source file.
local seen = {}
for command in manual:gmatch( "`(con_[a-z_]+)" ) do
	if not seen[ command ] then
		seen[ command ] = true
		local pipe = io.popen( 'grep -R -l --include="*.lua" "' .. command .. '" gamemode 2>/dev/null' )
		local found = pipe:read( "*l" )
		pipe:close()
		assert( found, manualPath .. " names unknown console command " .. command )
	end
end

print( "Manual class, elite, and console claims match the code" )
