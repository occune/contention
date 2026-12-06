-- The under-reticle capture bar is an action prompt, not a permanent zone
-- label: it appears while the local player's point is being captured or
-- contested and stays hidden once the point is secure. The state decision is
-- kept as a pure helper so this contract can be checked without a renderer.
CON = { IsCombatTeam = function( t ) return t == 1 or t == 2 end }

local f = assert(io.open("gamemode/cl_hud.lua"))
local src = f:read("*a")
f:close()

local function functionFrom(path, startMarker, endMarker, append)
 local handle = assert(io.open(path))
 local text = handle:read("*a")
 handle:close()
 local a = assert(text:find(startMarker, 1, true))
 local b = assert(text:find(endMarker, a, true))
 return assert(loadstring(text:sub(a, b - 1) .. "\n" .. (append or "")))()
end

local status = functionFrom("gamemode/cl_hud.lua",
 "local function captureStatusState",
 "local function drawCaptureStatus",
 "return captureStatusState")

assert(status(0, false, 1, 1) == "CAPTURING", "own team's capture must be named")
assert(status(0, false, 2, 1) == "NEUTRALIZING", "enemy capture must be named")
assert(status(0, true, 0, 1) == "CONTESTED", "contested state outranks ownership")
assert(status(0, true, 1, 1) == "CONTESTED", "contested state outranks capture")
assert(status(0, false, 0, 1) == "CAPTURE", "neutral, unworked point prompts capture")
assert(status(2, false, 0, 1) == "CAPTURE", "enemy point prompts capture")
assert(status(1, false, 0, 1) == nil, "secure owned point hides the bar")
assert(status(1, false, 1, 1) == "CAPTURING", "a running recapture stays visible")

assert(src:find("drawCaptureStatus( lp, w, h, scale, myTeam )", 1, true),
 "the capture bar must stay wired into the HUD")
assert(src:find("surface.DrawPoly", 1, true), "the zone letter uses the diamond tile")
assert(src:find("draw.NoTexture", 1, true), "the diamond is drawn untextured")

local zoneTarget = functionFrom("gamemode/cl_hud.lua",
	"local function zoneTarget",
	"-- capture ticking:",
	"return zoneTarget")

CON.CaptureHud = {
	list = {
		{ pos = { x = 1000, y = 2000, z = 400 }, radius = 300, letter = "B", owner = 0, contested = false, capturing = 1, progress = 0.5 },
	},
}

local insidePly = { GetPos = function() return { x = 1150, y = 2000, z = 0 } end }
local outsidePly = { GetPos = function() return { x = 1500, y = 2000, z = 0 } end }

local hit = zoneTarget(insidePly)
assert(hit and hit.letter == "B", "zoneTarget must match snapshot entry within 2D radius even when z differs")
assert(zoneTarget(outsidePly) == nil, "zoneTarget must return nil outside radius + margin")

print("Capture status panel states and visibility passed")
