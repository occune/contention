AddCSLuaFile()

-- Sniper: deployable squad respawn beacon. Placeable once per deploy cycle.

SWEP.PrintName = "Respawn Beacon Kit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 2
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

local PLACE_RANGE = 140

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 1.0 )

	local tr = util.TraceLine( {
		start = ply:GetShootPos(),
		endpos = ply:GetShootPos() + ply:GetAimVector() * PLACE_RANGE,
		filter = ply,
		mask = MASK_SOLID,
	} )
	if not tr.Hit then
		CON.Chat( ply, "Aim at the ground within reach to place the beacon." )
		return
	end

	-- only one beacon per team at a time
	local already = nil
	for _, b in ipairs( ents.FindByClass( "contention_respawn_beacon" ) ) do
		if b:GetNWInt( "con_owner", 0 ) == ply:Team() then already = b end
	end
	if IsValid( already ) then
		CON.Chat( ply, "Your team already has a beacon. Destroy it or wait for it to expire." )
		return
	end

	local beacon = ents.Create( "contention_respawn_beacon" )
	if not IsValid( beacon ) then return end
	beacon:SetPos( tr.HitPos + tr.HitNormal * 4 )
	beacon:SetAngles( Angle( 0, ply:GetAngles().yaw, 0 ) )
	beacon:Spawn()
	beacon:SetupForPlayer( ply )

	ply:EmitSound( "Weapon_PhysCannon.Pickup", 80 )
	-- quirk list #22: the plant broadcast WAS global (CON.ChatAll to the
	-- whole server) - the quirk's own text orders removal when it turns
	-- out global, and it is; only the placer's private confirmation (the
	-- "Respawn beacon deployed" line from SetupForPlayer) remains.
	ply:StripWeapon( "contention_beacon_kit" )
end

end -- SERVER
