AddCSLuaFile()

-- Support: placeable auto-turret kit. Consumed on use.

SWEP.PrintName = "Turret Kit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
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

	local limit = CON.GetConfig( "MaxTurretsPerPlayer", 2 )
	if ply:GetNWInt( "con_turrets", 0 ) >= limit then
		CON.Chat( ply, "You have reached your turret limit." )
		return
	end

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

	local turret = ents.Create( "contention_turret" )
	if not IsValid( turret ) then return end
	turret:SetPos( tr.HitPos + tr.HitNormal * 6 )
	turret:SetAngles( Angle( 0, ply:GetAngles().yaw, 0 ) )
	turret:Spawn()
	turret:SetupForPlayer( ply )

	ply:SetNWInt( "con_turrets", ply:GetNWInt( "con_turrets", 0 ) + 1 )
	ply:EmitSound( "Weapon_PhysCannon.Pickup", 80 )

	StripKit( ply )
	CON.Chat( ply, "Turret deployed." )
end

function SWEP:SecondaryAttack()
	local ply = self:GetOwner()
	if IsValid( ply ) then
		CON.Chat( ply, "Turrets: " .. ply:GetNWInt( "con_turrets", 0 ) .. "/" .. CON.GetConfig( "MaxTurretsPerPlayer", 2 ) )
	end
end

function StripKit( ply )
	if IsValid( ply ) then
		ply:StripWeapon( "contention_turret_kit" )
	end
end

end -- SERVER
