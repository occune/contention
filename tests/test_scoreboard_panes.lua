-- Scoreboard teams occupy independently updated and scrolled panes.
GM = {}
CON = {TEAM_COMBINE = 1, TEAM_RESISTANCE = 2, GetClassOrDefault = function() return {name = 'Assault'} end}
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a} end
function IsValid(v) return type(v) == 'table' and not v.removed end
local sw, sh, now = 1000, 800, 0
function ScrW() return sw end
function ScrH() return sh end
function CurTime() return now end
function LocalPlayer() return nil end
function GetGlobalInt() return 200 end
TOP, FILL, TEXT_ALIGN_LEFT, TEXT_ALIGN_RIGHT, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP = 1,2,3,4,5,6
surface = {SetDrawColor=function() end, DrawRect=function() end}
render = {SetScissorRect=function() end}
local text = {}
draw = {SimpleText=function(value) text[#text+1] = value end}
timer = {Simple=function(_, fn) fn() end}
local panel = {}; panel.__index = panel
function panel:Dock() end
function panel:SetTall(h) self.h = h end
function panel:SetSize(w,h) self.w,self.h=w,h end
function panel:SetPos(x,y) self.x,self.y=x,y end
function panel:Center() end
function panel:DockPadding() end
function panel:MakePopup() end
function panel:SetKeyboardInputEnabled() end
function panel:GetParent() return self.parent end
function panel:Remove() self.removed=true end
function panel:GetVBar() return self.bar end
function panel:GetCanvas() return self.canvas end
function panel:InvalidateLayout() end
function panel:Clear() self.children={}; self.clears=(self.clears or 0)+1 end
function panel:GetWide() return self.w end
function panel:GetTall() return self.h end
function panel:LocalToScreen(x,y) return x,y end
local created = {}
vgui = {Create=function(kind,parent)
 local p=setmetatable({kind=kind,parent=parent and parent.canvas or parent,children={},w=472,h=29},panel)
 if parent then parent.children[#parent.children+1]=p end
 if kind=='DScrollPanel' then
  p.bar={value=0,GetScroll=function(self) return self.value end,SetScroll=function(self,v) self.value=v end}
  p.canvas=setmetatable({parent=p,w=472,h=600},panel)
 end
 created[#created+1]=p; return p
end}
local function makePlayer(id,team,score)
 return {Team=function() return team end,EntIndex=function() return id end,UserID=function() return id end,
 Nick=function() return 'Player'..id end,GetNWInt=function(_,key) return key=='con_score' and score or 0 end,
 GetNWString=function(_,_,default) return default end,IsBot=function() return false end,Ping=function() return 42 end}
end
local roster={makePlayer(1,1,10),makePlayer(2,2,20),makePlayer(3,0,0)}
player={GetAll=function() return roster end}
dofile('gamemode/cl_scoreboard.lua')
GM:ScoreboardShow()
local board=created[1]
assert(board.combine and board.resistance and board.combine ~= board.resistance, 'two independent scroll panes')
board.panes:PerformLayout(952,600)
assert(board.combine.x == 0 and board.combine.w == 472 and board.resistance.x == 480 and board.resistance.w == 472, 'equal side-by-side panes')
board:Think()
assert(board.combine.clears==1 and board.resistance.clears==1, 'both teams built on first refresh')
board.combine.bar.value=30; board.resistance.bar.value=60
now=1; roster[1]=makePlayer(4,1,30); board:Think()
assert(board.combine.clears==2 and board.resistance.clears==1, 'changing one roster does not rebuild the other pane')
assert(board.combine.bar.value==30 and board.resistance.bar.value==60, 'independent scroll offsets survive refresh')
text={}
for _, child in ipairs(board.resistance.children) do if child.Paint then child:Paint(472,34) end end
local names={}; for _,v in ipairs(text) do names[v]=true end
assert(names['Resistance  (1)'] and names['Unassigned  (1)'], 'unassigned players remain visible')
board.panes:PerformLayout(301,400)
assert(board.combine.w == 146 and board.resistance.w == 147 and board.resistance.x == 154, 'small layouts stay inside the panel')
text={}; board.combine.children[1]:Paint(146,25)
local labels={}; for _,v in ipairs(text) do labels[v]=true end
assert(labels.Player and labels.S and labels.K and labels.D and not labels.Ping, 'compact headers keep player and combat columns readable')
GM:ScoreboardHide(); assert(board.removed, 'hide removes scoreboard')
print('Two-pane scoreboard layout and independent refresh passed')
