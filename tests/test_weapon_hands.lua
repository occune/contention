-- Every Contention viewmodel uses a c_ model with GMod's hands enabled.
-- The Combine sniper is the exception: HL2 has no c_/v_ version, so its
-- world model is the first-person model and has no hand bones.
local files={
 'contention_base','contention_smg','contention_ar2','contention_shotgun','contention_sniper',
 'contention_crossbow','contention_rpg','contention_welder','contention_stim','contention_medkit','contention_ammo_kit',
 'contention_antlion_pheromone','contention_gunship_smoke','contention_headcrab_shell',
 'contention_turret_kit','contention_beacon_kit',
}
for _,name in ipairs(files) do
 local f=assert(io.open('gamemode/weapons/'..name..'.lua')); local s=f:read('*a'); f:close()
 local viewmodel=assert(s:match('SWEP%.ViewModel%s*=%s*"([^"]+)"'), name..' needs a viewmodel')
 if name=='contention_sniper' then
  assert(viewmodel=='models/weapons/w_combine_sniper.mdl', name..' reuses the Combine world model')
  assert(not s:find('SWEP.UseHands = true',1,true), name..' cannot use c_ hands with the world model')
 else
  assert(viewmodel:find('/c_',1,true), name..' needs a hands-compatible viewmodel')
  assert(s:find('SWEP.UseHands = true',1,true), name..' must draw separate hands')
 end
end
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local spawn=assert(s:find('function GM:PlayerSpawn(',1,true))
local model=assert(s:find('ply:SetModel( CON.GetClassModel(',spawn,true))
local hands=assert(s:find('ply:SetupHands()',spawn,true))
local stop=assert(s:find('function GM:PlayerSetHandsModel(',spawn,true))
assert(model < hands and hands < stop, 'hands are set up after the class model')
local skin=assert(s:find('ply:SetSkin( CON.GetClassSkin(',spawn,true))
assert(model < skin and skin < hands, 'the class skin is applied after the model and before hands')
print('Contention viewmodels and hands configuration passed')
