-- Antlion pheromone weapon: team check, summon call and consumable strip.
SERVER = true
function AddCSLuaFile() end
function IsValid( e ) return type( e ) == "table" and not e.invalid end
function CurTime() return 10 end
MASK_SOLID = 1
function Vector( x, y, z ) return { x = x, y = y, z = z } end

local summoned, stripped = nil, nil
CON = {
	TEAM_RESISTANCE = 2,
	KitInit = function() end,
	KitDeploy = function() return true end,
	RequireTeam = function() return true end,
	TraceAim = function() return { Hit = true, HitPos = Vector( 10, 20, 30 ) } end,
	AntlionSupport = { Summon = function( ply, position )
		summoned = { ply = ply, position = position }
		return { true }
	end },
}
local ply = {
	Alive = function() return true end,
	GetShootPos = function() return Vector( 0, 0, 0 ) end,
	GetAimVector = function() return Vector( 1, 0, 0 ) end,
	StripWeapon = function( self, class ) stripped = class end,
}
SWEP = {}
dofile( "gamemode/weapons/contention_antlion_pheromone.lua" )
function SWEP:GetOwner() return ply end
function SWEP:SetNextPrimaryFire() end

SWEP:PrimaryAttack()
assert( summoned and summoned.ply == ply and summoned.position.x == 10 )
assert( stripped == "contention_antlion_pheromone", "successful summon consumes the item" )

summoned, stripped = nil, nil
CON.RequireTeam = function() return false end
SWEP:PrimaryAttack()
assert( summoned == nil and stripped == nil, "team check blocks the summon" )

print( "Antlion pheromone weapon check and consumable contract passed" )
