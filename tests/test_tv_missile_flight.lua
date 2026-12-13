-- The TV missile must steer through its real flight velocity. A plain
-- Entity:SetVelocity on rpg_missile only feeds base velocity (build 245
-- srcds probe): the missile ignored the mouse and flew at ~3500 u/s.
local f = assert( io.open( "gamemode/entities/contention_veh_heli.lua", "r" ) )
local src = f:read( "*a" ); f:close()
local a = assert( src:find( "local function driveTVMissile", 1, true ), "driveTVMissile helper missing" )
local b = assert( src:find( "\nend", a, true ) )
local body = src:sub( a, b )
assert( body:find( "SetLocalVelocity( dir * TV_MISSILE_SPEED )", 1, true ), "TV missile must use SetLocalVelocity" )
assert( not src:find( "SetVelocity( dir * TV_MISSILE_SPEED )", 1, true ), "TV missile speed must not go through SetVelocity" )
local fire = assert( src:find( "function ENT:FireTVMissile", 1, true ) )
local upd = assert( src:find( "function ENT:UpdateTVMissile", 1, true ) )
assert( src:find( "driveTVMissile( rocket, dir )", fire, true ) < upd, "launch must drive the missile" )
assert( src:find( "driveTVMissile( rocket, dir )", upd, true ), "guidance must drive the missile" )
local speed = tonumber( src:match( "local TV_MISSILE_SPEED = (%d+)" ) )
assert( speed and speed == 776, "TV missile speed is 776 u/s" )
print( "TV missile flight velocity contracts passed" )
