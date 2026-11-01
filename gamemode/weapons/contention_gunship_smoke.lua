AddCSLuaFile()

-- Combine-only Support: calls in a friendly gunship air strike. Consumed on use.

SWEP.PrintName = "Gunship Call"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 2
SWEP.SlotPos = 3
SWEP.AdminOnly = false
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

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 1.2 )

	if ply:Team() ~= CON.TEAM_COMBINE then
		CON.Chat( ply, "This gear is Combine-only." )
		return
	end

	local tr = util.TraceLine( {
		start = ply:GetShootPos(),
		endpos = ply:GetShootPos() + ply:GetAimVector() * 4000,
		filter = ply,
		mask = MASK_SOLID,
	} )

	local pos = tr.Hit and tr.HitPos or ply:GetShootPos() + ply:GetAimVector() * 2000

	local already = false
	for _, entry in ipairs( CON.AirSupport.active ) do
		local ent = entry.ent
		if IsValid( ent ) and ent.GetNWEntity and ent:GetNWEntity( "con_caller" ) == ply then already = true end
	end
	if already then
		CON.Chat( ply, "Air support already on station." )
		return
	end

	local gunship = CON.AirSupport.SpawnGunship( ply, pos )
	if IsValid( gunship ) then
		ply:StripWeapon( "contention_gunship_smoke" )
	end
end

end -- SERVER
