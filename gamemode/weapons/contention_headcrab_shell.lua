AddCSLuaFile()

-- Combine-only Support: pins a headcrab shell strike on the aimed spot.
-- Consumed on use - the shell arcs down and bursts into a real crab swarm
-- (loyal to Combine for the loyalty window, then feral everywhere).

SWEP.PrintName = "Headcrab Shell"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 2
SWEP.SlotPos = 4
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

	if not CON.RequireTeam( ply, CON.TEAM_COMBINE, "This gear is Combine-only." ) then return end

	local tr = CON.TraceAim( ply, 4000, MASK_SOLID )

	local pos = tr.Hit and tr.HitPos or ply:GetShootPos() + ply:GetAimVector() * 2000

	-- the swarm module saturates (cap) by refusing itself with a chat
	-- line - the weapon stays until a real shell goes out
	local shell = CON.Swarm.SpawnShell( ply, pos )
	if IsValid( shell ) then
		ply:StripWeapon( "contention_headcrab_shell" )
	end
end

end -- SERVER
