-- Regression for assessment finding C-8: the server used to define the
-- editor operation numbers in a private table while the client sent
-- hard-coded values, so a change to one side silently called the wrong
-- operation on the other. Both sides must read one shared table.
CON = {}
dofile('gamemode/sh_editor_operations.lua')

local ops = CON.EditorOperation
assert(type(ops) == 'table', 'CON.EditorOperation must be a table')

-- The wire numbers are a fixed protocol: every value 1..14 exactly once.
local seen = {}
for name, value in pairs(ops) do
	assert(type(name) == 'string' and type(value) == 'number', 'operations map names to numbers')
	assert(not seen[value], 'operation numbers must be unique (duplicate: ' .. value .. ')')
	seen[value] = name
end
for value = 1, 14 do
	assert(seen[value], 'missing operation number ' .. value)
end
assert(ops.PLACE_CAPTURE == 1 and ops.PLACE_SPAWN == 2 and ops.PLACE_VEHICLE == 3)
assert(ops.DELETE == 4 and ops.MOVE == 5 and ops.ADJ_RADIUS == 6 and ops.ADJ_TIME == 7)
assert(ops.SAVE == 8 and ops.LOAD == 9 and ops.WIPE == 10 and ops.RENUMBER == 11)
assert(ops.SESSION == 12 and ops.SPAWN_BOTS == 13 and ops.DELETE_BOTS == 14)

-- Static contract: the server sources the shared table, the client sends
-- shared names instead of bare wire numbers, and both modules load it.
local function read(path)
	local fh = assert(io.open(path, 'r'))
	local content = fh:read('*a')
	fh:close()
	return content
end
local server = read('gamemode/sv_editor.lua')
local client = read('gamemode/cl_editor.lua')
assert(server:find('EditorOperation = CON.EditorOperation', 1, true),
	'sv_editor must source the shared operation table')
assert(not server:find('local OP = {', 1, true),
	'sv_editor must not keep a private operation table')
assert(client:find('EditorOperation = CON.EditorOperation', 1, true),
	'cl_editor must source the shared operation table')
for value = 1, 14 do
	assert(not client:find('WriteUInt( ' .. value .. ', 8 )', 1, true),
		'cl_editor must not send bare operation number ' .. value)
end

print('Shared editor operation table contract passed')
