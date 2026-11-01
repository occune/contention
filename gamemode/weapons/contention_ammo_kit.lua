AddCSLuaFile()

-- Support: ammo pack gadget (drops an ammo crate). Consumed on use.

SWEP.PrintName = "Ammo Pack"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 3
SWEP.SlotPos = 2
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/v_toolgun.mdl"
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

function SWEP:Initialize()
	self:SetHoldType( self.HoldType )
end

function SWEP:Deploy()
	self:SetHoldType( self.HoldType )
	self:SendWeaponAnim( ACT_VM_DRAW )
	self:SetNextPrimaryFire( CurTime() + 0.3 )
	return true
end

if SERVER then

local PLACE_RANGE = 160

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 0.8 )

	local tr = util.TraceLine( {
		start = ply:GetShootPos(),
		endpos = ply:GetShootPos() + ply:GetAimVector() * PLACE_RANGE,
		filter = ply,
		mask = MASK_SOLID,
	} )
	if not tr.Hit then
		CON.Chat( ply, "Aim at the ground within reach to deploy." )
		return
	end

	local crate = ents.Create( "contention_ammo_crate" )
	if not IsValid( crate ) then return end
	crate:SetPos( tr.HitPos + tr.HitNormal * 8 )
	crate:SetAngles( Angle( 0, ply:GetAngles().yaw, 0 ) )
	crate:Spawn()
	crate:SetupForPlayer( ply )

	ply:EmitSound( "Weapon_PhysCannon.Pickup", 80 )
	ply:StripWeapon( "contention_ammo_kit" )
	CON.Chat( ply, "Ammo pack deployed. Supplies are limited." )
end

end -- SERVER
