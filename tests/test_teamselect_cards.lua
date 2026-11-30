-- The team cards use the rebel/combine models, bonemerge team-appropriate
-- weapons (SMG for Resistance, AR2 for Combine), and leave selection to buttons.
local file=assert(io.open('gamemode/cl_teamselect.lua')); local source=file:read('*a'); file:close()
assert(source:find('models/player/group03/male_02.mdl',1,true), 'Resistance uses a rebel model')
assert(source:find('models/weapons/w_smg1.mdl',1,true), 'Resistance card uses the SMG world model')
assert(source:find('models/weapons/w_irifle.mdl',1,true), 'Combine card uses the AR2 world model')
assert(not source:find('root.OnMousePressed',1,true), 'cards and backgrounds do not select teams')
local first=assert(source:find('local function makeCard(',1,true)); local last=assert(source:find('\nlocal function pickTeam(',first,true))
local v={}; v.__index=v; function v.__sub() return setmetatable({},v) end
function v:GetNormalized() return self end; function v:Angle() return {} end
function Vector() return setmetatable({},v) end; function Angle() return {} end
function IsValid(e) return type(e)=='table' and not e.invalid end
function Color() return {} end
TOP=1; RENDERGROUP_OPAQUE=0; ACT_HL2MP_IDLE_AR2=1; ACT_HL2MP_IDLE_SMG1=2; EF_BONEMERGE=1
CON={TEAM_COMBINE=1,TEAM_RESISTANCE=2,TeamSelect={refs={}}}; CARD_MODEL={[1]='combine',[2]='resistance'}; CARD_WEAPON={[1]='ar2',[2]='smg'}
local char={LookupSequence=function() return 1 end,SetSequence=function() end,SetCycle=function() end,SetPlaybackRate=function() end}
local pnl={Entity=char}; for _,k in ipairs({'SetPaintBackground','SetModel','SetMouseInputEnabled','SetFOV','SetCamPos','SetLookAng','SetAmbientLight','SetDirectionalLight'}) do pnl[k]=function() end end
vgui={Create=function() return pnl end}
local gun
local spawnedModels={}
function ClientsideModel(path)
	gun={path=path,draws=0,effects={},SetParent=function(self,p) self.parent=p end,AddEffects=function(self,fx) self.effects[fx]=true end,
		SetNoDraw=function(self,value) self.hidden=value end,InvalidateBoneCache=function(self) self.invalidated=true end,
		SetupBones=function(self) self.bonesSetup=true end,DrawModel=function(self) assert(not self.hidden); self.draws=self.draws+1 end}
	spawnedModels[#spawnedModels+1]=gun
	return gun
end
local make=assert(loadstring(source:sub(first,last-1)..'\nreturn makeCard'))()
make({},2,0); assert(gun.hidden and gun.parent==char and gun.effects[EF_BONEMERGE] and #CON.TeamSelect.refs==2, 'weapon bonemerges onto character and is hidden outside the panel')
assert(spawnedModels[1].path=='smg', 'Resistance receives SMG weapon model')
pnl.PostDrawModel(pnl,char); assert(gun.draws==1 and gun.hidden and gun.invalidated and gun.bonesSetup, 'weapon draws bonemerged and becomes hidden again')
make({},1,0); assert(spawnedModels[2].path=='ar2', 'Combine receives AR2 weapon model')
print('Team selection models and click targets passed')