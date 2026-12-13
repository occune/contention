AddCSLuaFile()

-- Support: ammunition pack gadget (drops an ammunition crate). Consumed on use.

SWEP.PrintName = "Ammunition Pack"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.Slot = 2
SWEP.SlotPos = 2
-- HL2's SLAM hold pose with the hands from c_slam; the carried model is
-- the stock supply crate.
SWEP.HoldType = "slam"
SWEP.ViewModel = "models/weapons/cstrike/c_c4.mdl"
SWEP.UseHands = true
-- First person: the C4 hands carry a small supply crate (CON.KitViewSetup).
if CON and CON.KitViewSetup then
	CON.KitViewSetup( SWEP, { anchor = "c4", model = "models/items/item_item_crate.mdl",
		layout = "upright", scale = 0.38, center = { x = 1, y = -1, z = 12 } } )
end
SWEP.WorldModel = "models/items/item_item_crate.mdl"

function SWEP:Initialize()
	CON.KitInit( self )
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

if SERVER then

local PLACE_RANGE = 160

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 0.8 )

	local tr = CON.TraceAim( ply, PLACE_RANGE, MASK_SOLID )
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

	if CON.Bots and CON.Bots.SupportAction then
		CON.Bots.SupportAction( ply, "ammo", crate:GetPos() )
	end

	ply:EmitSound( "Weapon_PhysCannon.Pickup", 80 )
	ply:StripWeapon( "contention_ammo_kit" )
	CON.Chat( ply, "Ammunition pack deployed. Supplies are limited." )
end

end -- SERVER
