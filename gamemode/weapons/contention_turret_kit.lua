AddCSLuaFile()

-- Support: placeable auto-turret kit. Consumed on use.

SWEP.PrintName = "Turret Kit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 3
SWEP.SlotPos = 1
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

	-- the deployable is the REAL combine floor turret (npc_turret_floor):
	-- target acquisition, aiming and firing are its own combat AI, so no
	-- hand-rolled target scanner exists here anymore. This side handles
	-- deployment, ownership bookkeeping and lifetime only.
	local turret = ents.Create( "npc_turret_floor" )
	if not IsValid( turret ) then return end
	turret:SetPos( tr.HitPos + tr.HitNormal * 2 )
	turret:SetAngles( Angle( 0, ply:GetAngles().yaw, 0 ) )
	turret:Spawn()
	turret:Activate()
	turret:SetMaxHealth( 350 )
	turret:SetHealth( 350 )

	turret:SetNWInt( "con_owner", ply:Team() )
	-- placer bookkeeping travels on plain fields: the EntityRemoved hook
	-- (sv_gamemode) reads these after the NPC dies/expires/gets swept -
	-- NWtables are not guaranteed readable in that hook
	turret.conContention = ply

	local lifetime = CON.GetConfig( "TurretLifetime", 240 )
	if lifetime > 0 then
		timer.Simple( lifetime, function()
			if IsValid( turret ) then turret:Remove() end
		end )
	end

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
