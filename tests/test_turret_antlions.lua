-- Turrets and summoned antlions establish symmetric team relationships.
D_LI,D_HT,D_NU=1,2,3
function IsValid(v) return type(v)=='table' and not v.invalid end
local function npc(team)
 local n={team=team,rels={}}
 function n:GetNWInt() return self.team end
 function n:AddEntityRelationship(other,disp,priority) self.rels[other]={disp,priority} end
 return n
end
local friendly=npc(2); local enemy=npc(1); local neutral=npc(0)
local antlion=npc(2); local invalid=npc(2); invalid.invalid=true
CON={AntlionSupport={active={{ent=antlion,team=2},{ent=invalid,team=2}}},RelateNPCToPlayers=function() end,RelateNPCToVehicles=function() end}
ents={FindByClass=function() return {friendly,enemy,neutral} end}
local f=assert(io.open('gamemode/sv_gamemode.lua')); local s=f:read('*a'); f:close()
local a=assert(s:find('function CON.TurretRelations()',1,true)); local b=assert(s:find('\ntimer.Create( "contention_turret_relations"',a,true))
assert(loadstring(s:sub(a,b-1)))(); CON.TurretRelations()
assert(friendly.rels[antlion][1]==D_LI and antlion.rels[friendly][1]==D_LI, 'allies are mutually friendly')
assert(enemy.rels[antlion][1]==D_HT and antlion.rels[enemy][1]==D_HT, 'opponents are mutually hostile')
assert(friendly.rels[antlion][2]==99 and antlion.rels[friendly][2]==99, 'relationship priority is explicit')
assert(not neutral.rels[antlion] and not friendly.rels[invalid], 'unowned turrets and invalid antlions are ignored')
CON.AntlionSupport=nil; CON.TurretRelations()
print('Turret and antlion team relationships passed')
