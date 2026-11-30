-- Every Contention viewmodel uses a c_ model with GMod's hands enabled.
local files={
 'contention_base','contention_smg','contention_ar2','contention_shotgun','contention_sniper',
 'contention_rpg','contention_welder','contention_stim','contention_medkit','contention_ammo_kit',
 'contention_antlion_pheromone','contention_gunship_smoke','contention_headcrab_shell',
 'contention_turret_kit','contention_beacon_kit',
}
for _,name in ipairs(files) do
 local f=assert(io.open('gamemode/weapons/'..name..'.lua')); local s=f:read('*a'); f:close()
 assert(s:find('SWEP.ViewModel = "models/weapons/c_',1,true), name..' needs a hands-compatible viewmodel')
 assert(s:find('SWEP.UseHands = true',1,true), name..' must draw separate hands')
end
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local spawn=assert(s:find('function GM:PlayerSpawn(',1,true))
local model=assert(s:find('ply:SetModel( CON.GetClassModel(',spawn,true))
local hands=assert(s:find('ply:SetupHands()',spawn,true))
local stop=assert(s:find('function GM:PlayerSetHandsModel(',spawn,true))
assert(model < hands and hands < stop, 'hands are set up after the class model')
print('Contention viewmodels and hands configuration passed')
