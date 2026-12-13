-- Combine Support picks between a gunship call and a headcrab shell. The
-- Resistance still has one option, so its picker stays hidden; the turret
-- kit is Engineer equipment and never appears here.
TOP=1
function Color(r,g,b) return {r=r,g=g,b=b} end
table.HasValue=function(t,v) for _,x in ipairs(t) do if x==v then return true end end return false end
CON={TEAM_COMBINE=1,TEAM_RESISTANCE=2}; dofile('gamemode/sh_classes.lua')
local panel={}; panel.__index=panel
function panel:Add(kind) local x=setmetatable({kind=kind,children={}},panel); self.children[#self.children+1]=x; return x end
function panel:Dock() end; function panel:DockMargin() end; function panel:SetFont() end; function panel:SizeToContents() end
function panel:SetText(v) self.text=v end; function panel:SetTextColor(v) self.color=v end
function panel:SetTall() end; function panel:SetVisible(v) self.visible=v end; function panel:Clear() self.children={} end
local left=setmetatable({children={}},panel); local state={}; local player={team=2,chosen='',Team=function(self) return self.team end,GetNWString=function(self) return self.chosen end}
local sent={}; net={Start=function(name) sent.name=name end,WriteString=function(v) sent.value=v end,SendToServer=function() sent.sent=true end}
local f=assert(io.open('gamemode/cl_deploy.lua')); local s=f:read('*a'); f:close()
-- The shared deploy style (palette and button skin) precedes the menu.
local sa=assert(s:find('CON.DeployStyle = {',1,true)); local sb=assert(s:find('function CON.Deploy.Forget',sa,true))
assert(loadstring(s:sub(sa,sb-1)))()
local a=assert(s:find('\tlocal gadgetTitle =',1,true)); local b=assert(s:find('\n\t-- Team switching:',a,true))
local build=assert(loadstring('return function(left,self,lp) local buildGadgetRow\n'..s:sub(a,b-1)..'\nreturn buildGadgetRow end'))()(left,state,player)
local title=left.children[1]

-- Resistance has one option: no row, and it is still carried by default.
build('support')
assert(#state.gadgetButtons==0, 'one-option Resistance picker stays hidden')
assert(title.visible==false, 'the Resistance gadget title stays hidden')

-- Combine has both faction support items.
player.team=1
build('support')
assert(title.visible==true and #state.gadgetButtons==2, 'Combine Support shows both gadget choices')
assert(state.gadgetButtons[1].text=='GUNSHIP CALL' and state.gadgetButtons[2].text=='HEADCRAB SHELL',
 'Combine choices are labelled in loadout order')
assert(state.gadgetButtons[1].color==CON.DeployStyle.on and state.gadgetButtons[2].color==CON.DeployStyle.text,
 'the first choice is highlighted when nothing is stored')

-- A stored choice survives the next menu rebuild and is highlighted.
player.chosen='contention_headcrab_shell'
build('support')
assert(state.gadgetButtons[1].color==CON.DeployStyle.text and state.gadgetButtons[2].color==CON.DeployStyle.on,
 'the stored headcrab choice is highlighted')

-- Clicking the second row sends the exact weapon class to the server.
state.gadgetButtons[2].DoClick(state.gadgetButtons[2])
assert(sent.name=='con_support_gadget' and sent.value=='contention_headcrab_shell' and sent.sent,
 'clicking a gadget sends the selected Support item')

assert(title.text=='EQUIPMENT', 'the picker row is labelled as equipment')
-- Engineers pick between the Contention RPG and the laser-guided HL2 RPG.
player.chosen=''
build('engineer'); assert(#state.gadgetButtons==2 and title.visible==true, 'engineer shows the rocket launcher choice')
assert(state.gadgetButtons[1].text=='RPG' and state.gadgetButtons[2].text=='LASER-GUIDED RPG', 'engineer launcher labels')
build('assault'); assert(#state.gadgetButtons==0 and title.visible==false, 'other classes hide the picker')
print('Equipment picker offers gunship call or headcrab shell, and the engineer RPG choice')
