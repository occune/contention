AddCSLuaFile()

-- Resistance-only Support: releases antlion pheromone at the aimed point.
-- Consumed on use. The antlion group is friendly to the Resistance and
-- hostile to the Combine. The group expires after a fixed lifetime.

SWEP.PrintName = "Antlion Pheromone"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 2
SWEP.SlotPos = 5
SWEP.AdminOnly = false
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/v_toolgun.mdl"
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

function SWEP:Initialize()
	CON.KitInit( self )
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

if SERVER then

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 1.2 )

	if not CON.RequireTeam( ply, CON.TEAM_RESISTANCE, "This gear is Resistance-only." ) then return end

	local trace = CON.TraceAim( ply, 4000, MASK_SOLID )
	local position = trace.Hit and trace.HitPos or ply:GetShootPos() + ply:GetAimVector() * 2000

	local group = CON.AntlionSupport.Summon( ply, position )
	if group then
		ply:StripWeapon( "contention_antlion_pheromone" )
	end
end

end -- SERVER
