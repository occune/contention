-- Verify client feed caps, lifetimes and kill-marker precedence.
TEXT_ALIGN_LEFT=0; TEXT_ALIGN_CENTER=1
local now=1; function CurTime() return now end; function ScrW() return 800 end; function ScrH() return 600 end
function math.Clamp(v,a,b) return math.max(a,math.min(v,b)) end
function Color(r,g,b,a) return {r=r,g=g,b=b,a=a} end
local vars={}; function CreateClientConVar(name,def,save) assert(save); local c={enabled=def=='1'}; function c:GetBool() return self.enabled end; vars[name]=c; return c end
local receivers,queue={},{}; net={Receive=function(n,f) receivers[n]=f end,ReadBool=function() return table.remove(queue,1) end,ReadString=function() return table.remove(queue,1) end,ReadUInt=function() return table.remove(queue,1) end}
local events={}; hook={Add=function(ev,_,f) events[ev]=f end}
local calls={texts={},lines={},sounds=0,rects=0}
local validFonts={DermaDefaultBold=true}
surface={SetFont=function(f) assert(validFonts[f],'invalid font '..tostring(f)) end,GetTextSize=function(t) return #t*7,12 end,PlaySound=function() calls.sounds=calls.sounds+1 end,SetDrawColor=function(r,g,b,a) calls.color={r,g,b,a} end,DrawRect=function() calls.rects=calls.rects+1 end,DrawLine=function() table.insert(calls.lines,calls.color) end}
draw={SimpleText=function(t) table.insert(calls.texts,t) end}; render={SetScissorRect=function() end}
CON={IsCombatTeam=function(t) return t==1 or t==2 end}
CON.Hud={Scale=function() return 1 end,EnsureFonts=function() validFonts.ConHUD_name=true; validFonts.ConHUD_small=true end}
local lp={Team=function() return 1 end,GetNWBool=function() return false end}; function LocalPlayer() return lp end; function IsValid(x) return x~=nil end
dofile('gamemode/cl_combat_feedback.lua')
local function hit(k) queue={k}; receivers.con_combat_hit() end
local function death(k) queue={k,1,'SMG','Victim',2}; receivers.con_combat_death() end
local function paint() calls.texts={}; calls.lines={}; calls.rects=0; events.HUDPaint() end
hit(false); hit(false); assert(calls.sounds==1); paint(); assert(#calls.lines>0 and calls.lines[#calls.lines][2]==245)
now=1.08; hit(true); hit(false); paint(); assert(calls.lines[#calls.lines][2]==80)
vars.con_hitmarker.enabled=false; paint(); assert(#calls.lines==0)
for i=1,7 do death('attacker'..i) end; paint(); assert(calls.rects==5)
now=9; paint(); assert(calls.rects==0)
print('HUD hitmarkers and bounded kill feed passed')
