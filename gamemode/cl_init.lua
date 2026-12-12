include( "shared.lua" )
include( "sh_config.lua" )
include( "sh_classes.lua" )
include( "sh_util.lua" )
include( "sh_editor_operations.lua" )
include( "sh_protocol.lua" )

-- Client-side registration of the gamemode-local entity and weapon classes.
include( "sh_register.lua" )

include( "cl_flags.lua" )
include( "cl_hud.lua" )
include( "cl_combat_feedback.lua" )
include( "cl_score_feedback.lua" )
include( "cl_scoreboard.lua" )
include( "cl_teamselect.lua" )
include( "cl_deploy.lua" )
include( "cl_editor.lua" )
include( "cl_kill_cam.lua" )
include( "cl_squads.lua" )
include( "cl_weapon_gestures.lua" )
include( "cl_gore.lua" )

print( "[Contention] Client gamemode loaded (build " .. CON.BUILD .. ")." )
