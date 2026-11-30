-- The team cards use the rebel model, draw rifles, and leave selection to buttons.
local file=assert(io.open('gamemode/cl_teamselect.lua')); local source=file:read('*a'); file:close()
assert(source:find('models/player/group03/male_02.mdl',1,true), 'Resistance uses a rebel model')
assert(source:find('models/weapons/w_irifle.mdl',1,true), 'cards use the installed AR2 world model')
assert(not source:find('root.OnMousePressed',1,true), 'cards and backgrounds do not select teams')
local first=assert(source:find('local function makeCard(',1,true)); local last=assert(source:find('\nlocal function pickTeam(',first,true))
local v={}; v.__index=v; function v.__sub() return setmetatable({},v) end
function v:GetNormalized() return self end; function v:Angle() return {} end
function Vector() return setmetatable({},v) end; function Angle() return {} end
function IsValid(e) return type(e)=='table' and not e.invalid end
function Color() return {} end
TOP=1; RENDERGROUP_OPAQUE=0; ACT_HL2MP_IDLE_AR2=1
CON={TeamSelect={refs={}}}; CARD_MODEL={[1]='combine',[2]='resistance'}; CARD_WEAPON='rifle'
local char={LookupSequence=function() return 1 end,SetSequence=function() end,SetCycle=function() end,SetPlaybackRate=function() end,
 LookupBone=function() return 7 end,GetBoneMatrix=function(_,bone) assert(bone==7); return {GetTranslation=function() return {} end,GetAngles=function() return {} end} end}
local pnl={Entity=char}; for _,k in ipairs({'SetPaintBackground','SetModel','SetMouseInputEnabled','SetFOV','SetCamPos','SetLookAng','SetAmbientLight','SetDirectionalLight'}) do pnl[k]=function() end end
vgui={Create=function() return pnl end}
local gun={draws=0,SetNoDraw=function(self,value) self.hidden=value end,SetPos=function() end,SetAngles=function() end,SetupBones=function() end,DrawModel=function(self) assert(not self.hidden); self.draws=self.draws+1 end}
function ClientsideModel() return gun end
function LocalToWorld() return {},{} end
local make=assert(loadstring(source:sub(first,last-1)..'\nreturn makeCard'))()
make({},2,0); assert(gun.hidden and #CON.TeamSelect.refs==2, 'rifle is hidden outside the panel and tracked for cleanup')
pnl.PostDrawModel(pnl,char); assert(gun.draws==1 and gun.hidden, 'rifle draws at the hand and becomes hidden again')
print('Team selection models and click targets passed')
