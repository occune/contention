-- F4 is relayed by the server ShowSpare2 hook. After the post-death auto-open,
-- closing the menu with F4 must leave the toggle able to rebuild it.
local f = assert( io.open( 'gamemode/cl_deploy.lua' ) )
local source = f:read( '*a' )
f:close()

local function fragment( startText, endText )
	local a = assert( source:find( startText, 1, true ) )
	local b = assert( source:find( endText, a, true ) )
	return source:sub( a, b - 1 )
end

local now = 100
function RealTime() return now end
function IsValid( v ) return type( v ) == 'table' and not v.removed end
local player = {}
function LocalPlayer() return player end
function Color() return {} end
chat = { AddText = function() end }

local receiver
lastToggleAt = 0
net = {}
function net.Receive( name, fn )
	if name == 'con_deploy_toggle' then receiver = fn end
end

CON = { Deploy = { open = false } }
assert( loadstring( fragment( 'function CON.Deploy.Forget()', 'function CON.Deploy.Build()' ) ) )()
assert( loadstring( fragment( 'function CON.Deploy.Toggle()', '-- One F4 press' ) ) )()

local opens = 0
CON.Deploy.Build = function()
	opens = opens + 1
	CON.Deploy.frame = { Remove = function( self ) self.removed = true end }
	CON.Deploy.open = true
end

assert( loadstring( fragment( 'local function ToggleDeploy()', '-- Console fallback' ) ) )()
assert( receiver, 'the client registers the F4 relay' )

-- The 10-second post-death auto-open.
CON.Deploy.Build()
assert( CON.Deploy.open and opens == 1 )

-- F4 closes the auto-opened frame.
receiver()
assert( not CON.Deploy.open, 'F4 closes the deploy menu' )
assert( CON.Deploy.frame == nil and CON.Deploy.deployPending == false )

-- A later F4 press must rebuild it instead of leaving the menu dead.
now = now + 1
receiver()
assert( CON.Deploy.open, 'a later F4 press reopens the deploy menu' )
assert( opens == 2, 'the menu is rebuilt exactly once per press' )

-- The server hook that feeds the relay targets only the player who pressed F4.
local sf = assert( io.open( 'gamemode/sv_gamemode.lua' ) )
local server = sf:read( '*a' )
sf:close()
local ha = assert( server:find( 'function GM:ShowSpare2', 1, true ) )
local hb = assert( server:find( '\nend', ha, true ) )
local started, sent
net.Start = function( name ) started = name end
net.Send = function( ply ) sent = ply end
GM = {}
assert( loadstring( server:sub( ha, hb + 3 ) ) )()

GM:ShowSpare2( player )
assert( started == 'con_deploy_toggle' and sent == player, 'F4 is relayed to the pressing player' )
started, sent = nil, nil
GM:ShowSpare2( nil )
assert( started == nil and sent == nil, 'an invalid player is ignored' )

print( 'Deploy menu F4 relay closes and reopens the menu' )
