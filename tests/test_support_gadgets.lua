-- Resistance Support receives exactly one validated gadget without changing its primary.
CON = {TEAM_COMBINE=1, TEAM_RESISTANCE=2}
table.HasValue = function(t,v) for _,x in ipairs(t) do if x==v then return true end end return false end
dofile('gamemode/sh_classes.lua')
local function has(list, item) return table.HasValue(list,item) end
local function check(selected, expected, absent)
 local weapons=CON.OrderLoadout('support',2,nil,selected)
 assert(weapons[1]=='contention_ar2', 'Support retains the AR2 as the first weapon')
 assert(has(weapons,expected) and not has(weapons,absent), 'exactly the selected gadget is given')
 assert(has(weapons,'contention_ammo_kit') and not has(weapons,'contention_rpg'), 'Support retains ammo pack without RPG')
end
check(nil,'contention_turret_kit','contention_antlion_pheromone')
check('invalid','contention_turret_kit','contention_antlion_pheromone')
check('contention_antlion_pheromone','contention_antlion_pheromone','contention_turret_kit')
check('contention_turret_kit','contention_turret_kit','contention_antlion_pheromone')
local combine=CON.OrderLoadout('support',1,nil,'contention_antlion_pheromone')
assert(has(combine,'contention_turret_kit') and not has(combine,'contention_headcrab_shell') and has(combine,'contention_gunship_smoke'), 'Combine defaults to turret and retains gunship')
combine=CON.OrderLoadout('support',1,nil,'contention_headcrab_shell')
assert(has(combine,'contention_headcrab_shell') and not has(combine,'contention_turret_kit') and has(combine,'contention_gunship_smoke'), 'Combine can select the headcrab shell')
local engineer=CON.OrderLoadout('engineer',2,'contention_shotgun')
assert(engineer[1]=='contention_shotgun' and not has(engineer,'contention_smg'), 'engineer primary selection remains intact')
for id in pairs(CON.Classes) do
 for _,team in ipairs({1,2}) do
  local loadout=CON.OrderLoadout(id,team,nil,nil)
  assert(has(loadout,'contention_rpg') == (id=='engineer'), id..' RPG loadout on team '..team)
 end
end
local f=assert(io.open('gamemode/sv_gamemode.lua')); local source=f:read('*a'); f:close()
local a=assert(source:find('net.Receive( "con_support_gadget"',1,true))
local b=assert(source:find('-- Deploy-menu list:',a,true))
local receiver, input
net={Receive=function(_,fn) receiver=fn end,ReadString=function() return input end}
assert(loadstring(source:sub(a,b-1)))()
local ply={conClass='support',team=2,teamChange=false,Team=function(self) return self.team end,Alive=function() return false end,SetNWString=function(self,_,v) self.network=v end}
input='contention_antlion_pheromone'; receiver(nil,ply)
assert(ply.conSupportGadget==input and ply.network==input, 'valid Resistance pick is stored')
input='weapon_frag'; receiver(nil,ply); assert(ply.conSupportGadget=='contention_antlion_pheromone', 'invalid pick is rejected')
ply.team=1; input='contention_headcrab_shell'; receiver(nil,ply); assert(ply.conSupportGadget==input, 'Combine selection is accepted')
input='contention_antlion_pheromone'; receiver(nil,ply); assert(ply.conSupportGadget=='contention_headcrab_shell', 'other team gadgets are rejected')
ply.team=2; ply.conClass='engineer'; receiver(nil,ply); assert(ply.conSupportGadget=='contention_headcrab_shell', 'other classes cannot change the selection')
print('Resistance Support gadget choice and validation passed')
