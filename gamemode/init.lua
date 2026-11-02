AddCSLuaFile( "cl_init.lua" )
AddCSLuaFile( "shared.lua" )
AddCSLuaFile( "sh_config.lua" )
AddCSLuaFile( "sh_classes.lua" )
AddCSLuaFile( "sh_util.lua" )
AddCSLuaFile( "cl_flags.lua" )
AddCSLuaFile( "cl_hud.lua" )
AddCSLuaFile( "cl_deploy.lua" )
AddCSLuaFile( "cl_editor.lua" )
AddCSLuaFile( "sh_register.lua" )

include( "shared.lua" )
include( "sh_config.lua" )
include( "sh_classes.lua" )
include( "sh_util.lua" )

-- Register the gamemode-local entities and weapons on the server as well as
-- shipping them to clients (see sh_register.lua).
include( "sh_register.lua" )

include( "sv_gamemode.lua" )
include( "sv_conquest.lua" )
include( "sv_vehicles.lua" )
include( "sv_vehicles_slam.lua" )
include( "sv_vehicles_tau_mount.lua" )
include( "sv_editor.lua" )
include( "sv_bots.lua" )

print( "[Contention] Server gamemode loaded (build " .. CON.BUILD .. ")." )
