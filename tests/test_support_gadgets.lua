-- Support carries its ammunition pack and exactly one team support item.
-- Combine Support chooses a gunship call or a headcrab shell; Resistance
-- carries bugbait. The turret kit belongs to Engineer and stays out.
CON = {TEAM_COMBINE=1, TEAM_RESISTANCE=2}
table.HasValue = function(t,v) for _,x in ipairs(t) do if x==v then return true end end return false end
dofile('gamemode/sh_classes.lua')
local function has(list, item) return table.HasValue(list,item) end
local function check(team, gadget, otherGadget)
 local weapons=CON.OrderLoadout('support',team,nil,nil)
 assert(weapons[1]=='contention_ar2', 'Support retains the AR2 as the first weapon')
 assert(not has(weapons,'contention_turret_kit'), 'turret kit is Engineer equipment on team '..team)
 assert(has(weapons,gadget) and not has(weapons,otherGadget), 'exactly the default team support gadget is given on team '..team)
 assert(has(weapons,'contention_ammo_kit') and not has(weapons,'contention_rpg'), 'Support carries its ammunition pack without RPG')
end
check(1,'contention_gunship_smoke','contention_headcrab_shell')
check(2,'contention_antlion_pheromone','contention_gunship_smoke')

-- Combine can swap the default gunship call for the headcrab shell.
local gunship=CON.OrderLoadout('support',1,nil,'contention_gunship_smoke')
assert(has(gunship,'contention_gunship_smoke') and not has(gunship,'contention_headcrab_shell'),
 'selecting the gunship call excludes the headcrab shell')
local shell=CON.OrderLoadout('support',1,nil,'contention_headcrab_shell')
assert(has(shell,'contention_headcrab_shell') and not has(shell,'contention_gunship_smoke'),
 'selecting the headcrab shell excludes the gunship call')

-- A stale turret selection from an older build must not add it back, and
-- defaults to the first listed option.
for _,team in ipairs({1,2}) do
 local weapons=CON.OrderLoadout('support',team,nil,'contention_turret_kit')
 local gadget=team==1 and 'contention_gunship_smoke' or 'contention_antlion_pheromone'
 assert(not has(weapons,'contention_turret_kit') and has(weapons,gadget),
  'stale turret selection stays out of the Support kit on team '..team)
end

-- Combine offers both faction items; Resistance keeps its single option.
local combineChoices=CON.GetGadgets('support',1)
assert(combineChoices and #combineChoices==2 and combineChoices[1]=='contention_gunship_smoke'
 and has(combineChoices,'contention_headcrab_shell') and not has(combineChoices,'contention_turret_kit'),
 'Combine Support offers gunship call and headcrab shell without the turret')
local resistanceChoices=CON.GetGadgets('support',2)
assert(resistanceChoices and #resistanceChoices==1 and resistanceChoices[1]=='contention_antlion_pheromone'
 and not has(resistanceChoices,'contention_turret_kit'),
 'Resistance Support keeps bugbait and no turret')

local engineer=CON.OrderLoadout('engineer',2,'contention_shotgun')
assert(engineer[1]=='contention_shotgun' and not has(engineer,'contention_smg'), 'engineer primary selection remains intact')
for id in pairs(CON.Classes) do
 for _,team in ipairs({1,2}) do
  local loadout=CON.OrderLoadout(id,team,nil,nil)
  assert(has(loadout,'contention_rpg') == (id=='engineer'), id..' RPG loadout on team '..team)
 end
end

-- Server receiver: only a valid choice for the player's current class/team.
local f=assert(io.open('gamemode/sv_gamemode.lua')); local source=f:read('*a'); f:close()
local a=assert(source:find('net.Receive( "con_support_gadget"',1,true))
local b=assert(source:find('-- Deploy-menu list:',a,true))
local receiver, input
net={Receive=function(_,fn) receiver=fn end,ReadString=function() return input end}
assert(loadstring(source:sub(a,b-1)))()
local ply={conClass='support',team=2,teamChange=false,Team=function(self) return self.team end,Alive=function() return false end,SetNWString=function(self,_,v) self.network=v end}
input='contention_antlion_pheromone'; receiver(nil,ply)
assert(ply.conSupportGadget==input and ply.network==input, 'valid Resistance pick is stored')
input='contention_turret_kit'; receiver(nil,ply)
assert(ply.conSupportGadget=='contention_antlion_pheromone', 'turret is not a selectable gadget')
input='weapon_frag'; receiver(nil,ply); assert(ply.conSupportGadget=='contention_antlion_pheromone', 'invalid pick is rejected')
ply.team=1
input='contention_gunship_smoke'; receiver(nil,ply); assert(ply.conSupportGadget==input, 'Combine gunship pick is accepted')
input='contention_headcrab_shell'; receiver(nil,ply); assert(ply.conSupportGadget==input, 'Combine headcrab pick is accepted')
input='contention_antlion_pheromone'; receiver(nil,ply); assert(ply.conSupportGadget=='contention_headcrab_shell', 'other team gadgets are rejected')
input='contention_turret_kit'; receiver(nil,ply); assert(ply.conSupportGadget=='contention_headcrab_shell', 'Combine turret pick is rejected')
ply.team=2; ply.conClass='engineer'; receiver(nil,ply); assert(ply.conSupportGadget=='contention_headcrab_shell', 'other classes cannot change the selection')
print('Support kit offers the Combine gadget choice and validates picks')
