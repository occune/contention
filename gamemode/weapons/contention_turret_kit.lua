AddCSLuaFile()

-- Support: placeable auto-turret kit. Consumed on use.

SWEP.PrintName = "Turret Kit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 2
SWEP.SlotPos = 1
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/c_toolgun.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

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

	local limit = CON.GetConfig( "MaxTurretsPerPlayer", 2 )
	if ply:GetNWInt( "con_turrets", 0 ) >= limit then
		CON.Chat( ply, "You have reached your turret limit." )
		return
	end

	local tr = CON.TraceAim( ply, PLACE_RANGE, MASK_SOLID )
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
	-- Match the active antlion teams immediately, before the periodic scan.
	if CON.TurretRelations then CON.TurretRelations() end
	-- The placer record travels on plain fields. The `EntityRemoved` hook
	-- (`sv_gamemode.lua`) reads these fields after the NPC dies, expires, or
	-- is removed. Network tables are not guaranteed readable in that hook.
	turret.conContention = ply

	local lifetime = CON.GetConfig( "TurretLifetime", 240 )
	if lifetime > 0 then
		timer.Simple( lifetime, function()
			if IsValid( turret ) then turret:Remove() end
		end )
	end

	ply:SetNWInt( "con_turrets", ply:GetNWInt( "con_turrets", 0 ) + 1 )
	ply:EmitSound( "Weapon_PhysCannon.Pickup", 80 )

	ply:StripWeapon( "contention_turret_kit" )
	CON.Chat( ply, "Turret deployed." )
end

function SWEP:SecondaryAttack()
	local ply = self:GetOwner()
	if IsValid( ply ) then
		CON.Chat( ply, "Turrets: " .. ply:GetNWInt( "con_turrets", 0 ) .. "/" .. CON.GetConfig( "MaxTurretsPerPlayer", 2 ) )
	end
end

end -- SERVER
