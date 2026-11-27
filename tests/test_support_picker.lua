-- The F4 gadget picker follows the selected class and team.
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
local a=assert(s:find('\tlocal gadgetTitle =',1,true)); local b=assert(s:find('\n\t-- Team switching:',a,true))
local build=assert(loadstring('return function(left,self,lp) local buildGadgetRow\n'..s:sub(a,b-1)..'\nreturn buildGadgetRow end'))()(left,state,player)
build('support'); assert(#state.gadgetButtons==2 and state.gadgetButtons[1].text=='TURRET' and state.gadgetButtons[2].text=='BUGBAIT')
assert(state.gadgetButtons[1].color.g==255, 'turret is highlighted by default')
state.gadgetButtons[2]:DoClick(); assert(sent.name=='con_support_gadget' and sent.value=='contention_antlion_pheromone' and sent.sent)
build('engineer'); assert(#state.gadgetButtons==0, 'other classes hide the picker')
player.team=1; build('support'); assert(#state.gadgetButtons==2 and state.gadgetButtons[2].text=='HEADCRAB SHELL', 'Combine sees its own options')
sent={}; state.gadgetButtons[2]:DoClick(); assert(sent.name=='con_support_gadget' and sent.value=='contention_headcrab_shell' and sent.sent)
print('Resistance Support gadget picker passed')
