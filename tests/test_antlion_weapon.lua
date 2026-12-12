-- Bugbait is thrown, summons on impact once, and is kept on failure.
SERVER = true
function AddCSLuaFile() end
function IsValid(e) return type(e)=='table' and not e.invalid end
function CurTime() return 10 end
MOVETYPE_VPHYSICS, SOLID_VPHYSICS, COLLISION_GROUP_PROJECTILE, ACT_VM_THROW = 1,2,3,4
local V={}; V.__index=V
function V.__add(a,b) return setmetatable({x=a.x+b.x,y=a.y+b.y,z=a.z+b.z},V) end
function V.__mul(a,b) return setmetatable({x=a.x*b,y=a.y*b,z=a.z*b},V) end
function Vector(x,y,z) return setmetatable({x=x,y=y,z=z},V) end
local stripped, summoned, success, teamAllowed, timers, bait = nil, nil, true, true, {}, nil
local supportActions = {}
local ply={Alive=function() return true end,Team=function() return 2 end,GetShootPos=function() return Vector(0,0,0) end,
 GetAimVector=function() return Vector(1,0,0) end,GetVelocity=function() return Vector(5,0,0) end,
 StripWeapon=function(_,name) stripped=name end}
timer={Simple=function(delay,fn) timers[#timers+1]={delay=delay,fn=fn} end}
local function runTimers(delay)
 local pending=timers; timers={}
 for _,t in ipairs(pending) do if t.delay==delay then t.fn() else timers[#timers+1]=t end end
end
local createOK, physicsOK=true,true
ents={Create=function(class)
 assert(class=='prop_physics')
 if not createOK then return nil end
 bait={}; local physics={Wake=function(self) self.awake=true end,SetVelocity=function(self,v) self.velocity=v end}
 function bait:SetModel(v) self.model=v end; function bait:SetPos(v) self.pos=v end; function bait:SetOwner(v) self.owner=v end
 function bait:Spawn() end; function bait:PhysicsInitSphere() end; function bait:SetMoveType() end; function bait:SetSolid() end; function bait:SetCollisionGroup() end
 function bait:GetPhysicsObject() return physicsOK and physics or nil end
 function bait:AddCallback(_,fn) self.collide=fn end
 function bait:Remove() self.invalid=true end
 bait.physics=physics; return bait
end}
CON={TEAM_RESISTANCE=2,KitInit=function() end,KitDeploy=function() return true end,RequireTeam=function() return teamAllowed end,
 AntlionSupport={Summon=function(owner,pos) summoned={owner,pos}; return success and {true} or nil end},
 Bots={SupportAction=function(owner,action,pos) supportActions[#supportActions+1]={owner=owner,action=action,pos=pos} end}}
SWEP={}; dofile('gamemode/weapons/contention_antlion_pheromone.lua')
function SWEP:GetOwner() return ply end; function SWEP:SetNextPrimaryFire() end; function SWEP:SendWeaponAnim() end
assert(SWEP.ViewModel=='models/weapons/c_bugbait.mdl' and SWEP.WorldModel=='models/weapons/w_bugbait.mdl')
SWEP:PrimaryAttack(); assert(bait and bait.model=='models/weapons/w_bugbait.mdl' and bait.owner==ply and bait.physics.velocity.x==905)
assert(not summoned and not stripped, 'throw does not summon before impact')
local first=bait; first.collide(first,{HitEntity=ply,HitPos=Vector(1,2,3)}); runTimers(0); assert(not summoned, 'owner collision ignored')
first.collide(first,{HitPos=Vector(10,20,30)}); first.collide(first,{HitPos=Vector(1,2,3)}); assert(not first.invalid, 'collision removal is deferred')
runTimers(0); assert(first.invalid and summoned[1]==ply and summoned[2].x==10 and stripped=='contention_antlion_pheromone')
assert(#supportActions==1 and supportActions[1].owner==ply and supportActions[1].action=='antlion'
 and supportActions[1].pos.x==10 and supportActions[1].pos.y==20 and supportActions[1].pos.z==30,
 'successful summon confirms the bugbait call at the impact point')
summoned=nil; runTimers(10); assert(not summoned, 'timeout cannot summon again')
assert(#supportActions==1, 'timeout cannot confirm a bugbait call')
stripped=nil; success=false; SWEP:PrimaryAttack(); bait.collide(bait,{HitPos=Vector(4,5,6)}); runTimers(0)
assert(summoned and not stripped and not SWEP.conBugbaitInFlight, 'failed summon keeps the item usable')
assert(#supportActions==1, 'failed summon does not confirm a bugbait call')
summoned=nil; SWEP:PrimaryAttack(); runTimers(10); assert(not summoned and not stripped and not SWEP.conBugbaitInFlight, 'timeout keeps the item')
assert(#supportActions==1, 'later timeout does not confirm a bugbait call')
teamAllowed=false; bait=nil; SWEP:PrimaryAttack(); assert(not bait, 'team check blocks throwing')
teamAllowed=true; createOK=false; SWEP:PrimaryAttack(); assert(not SWEP.conBugbaitInFlight, 'creation failure keeps the item')
createOK=true; physicsOK=false; SWEP:PrimaryAttack(); assert(bait.invalid and not SWEP.conBugbaitInFlight, 'physics failure cleans up without consuming')
CLIENT=true; local oldBait=bait; SWEP:PrimaryAttack(); assert(bait==oldBait, 'client attack does not create a projectile or use inherited fire')
CLIENT=false
print('Bugbait throw, collision, failure and timeout contracts passed')
