-- Deployment replies leave the menu open on rejection and close on acceptance.
local f=assert(io.open('gamemode/cl_deploy.lua')); local source=f:read('*a'); f:close()
local a=assert(source:find('net.Receive( "con_deploy_result"',1,true))
local b=assert(source:find('-- Open once per death',a,true))
local receiver,accepted,message; net={Receive=function(_,fn) receiver=fn end,ReadBool=function() return accepted end,ReadString=function() return message end}
function IsValid(v) return type(v)=='table' and not v.removed end
function Color() return {} end
local feedback; chat={AddText=function(_,_,_,text) feedback=text end}
local frame={Remove=function(self) self.removed=true end}
local button={SetEnabled=function(self,v) self.enabled=v end,SetText=function(self,v) self.text=v end}
CON={Deploy={open=true,deployPending=true,frame=frame,deployButton=button}}
assert(loadstring(source:sub(a,b-1)))()
accepted=false; message='Round ending'; receiver()
assert(CON.Deploy.open and not frame.removed and not CON.Deploy.deployPending, 'rejection keeps menu open')
assert(button.enabled and button.text=='DEPLOY' and feedback=='Round ending', 'rejection explains and re-arms')
CON.Deploy.deployPending=true; accepted=true; message=''; receiver()
assert(frame.removed and not CON.Deploy.open, 'accepted deployment closes menu')
CON.Deploy.deployPending=false; frame.removed=false; receiver(); assert(not frame.removed, 'unsolicited reply does not close menu')
print('Deploy confirmation and rejection handling passed')
