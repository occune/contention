-- The out-of-world line must follow the map, not a fixed absolute Z.
-- gm_bigcity's street level sits near z -11100; a fixed -6000 line rejects
-- the whole playfield. Each scenario loads the real module in a fresh
-- environment so the per-map cache cannot leak between cases.
local source = assert(io.open('gamemode/sv_spawn.lua', 'r')):read('*a')

local function run(loaded, areas, checks)
	local env = setmetatable({}, { __index = _G })
	env.CON = { Register = { spawn = {} } }
	env.hook = { Add = function() end, Run = function() end }
	env.timer = { Simple = function() end, Create = function() end, Remove = function() end }
	env.util = { AddNetworkString = function() end }
	env.ents = { FindByClass = function() return {} end }
	env.player = { GetAll = function() return {} end }
	env.IsValid = function() return false end
	env.CurTime = function() return 0 end
	env.SERVER = true
	env.CLIENT = false
	env.navmesh = {
		IsLoaded = function() return loaded end,
		GetAllNavAreas = function()
			local out = {}
			for _, z in ipairs(areas) do
				out[#out + 1] = { GetCenter = function() return { z = z } end }
			end
			return out
		end,
	}
	local chunk = assert(loadstring(source))
	setfenv(chunk, env)
	chunk()
	assert(type(env.CON.OutOfWorld) == 'function', 'CON.OutOfWorld is missing')
	for _, case in ipairs(checks) do
		local got = env.CON.OutOfWorld({ z = case[1] })
		assert(got == case[2], string.format('z=%s expected %s got %s',
			tostring(case[1]), tostring(case[2]), tostring(got)))
	end
end

run(true, { -11100 }, { { -10500, false }, { -13000, true } })
run(true, { -500 }, { { -400, false }, { -3000, true } })
run(false, {}, { { -999999, false } })
print('Out-of-world line follows the navigation mesh and tolerates a missing mesh')
