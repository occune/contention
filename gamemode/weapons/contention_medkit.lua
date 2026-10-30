AddCSLuaFile()

-- Assault/Medic medkit. Hold LMB on a teammate (or yourself, half rate) to heal.

SWEP.PrintName = "Medkit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/v_physcannon.mdl"
SWEP.WorldModel = "models/weapons/w_physcannon.mdl"

-- Minimal shared tables: the engine's weapon_base consults them on BOTH
-- realms (client prediction included). Automatic keeps LMB held for the
-- continuous heal beam; the actual healing stays server-only below.
SWEP.Primary = { ClipSize = -1, Delay = 0.12, Automatic = true }
SWEP.Secondary = { ClipSize = -1, Delay = 0.3 }

SWEP.MedTotal = 60 -- total points per kit

function SWEP:Initialize()
	self:SetHoldType( self.HoldType )
	if SERVER then self:SetNWInt( "con_med", self.MedTotal ) end
end

function SWEP:Deploy()
	self:SetHoldType( self.HoldType )
	self:SendWeaponAnim( ACT_VM_DRAW )
	self:SetNextPrimaryFire( CurTime() + 0.3 )
	return true
end

function SWEP:PrimaryAttack()
	-- Keep the fire gate + viewmodel animation shared so prediction runs
	-- matching code on both realms; without this override the client-side
	-- weapon falls back to the engine's generic attack and fires bullets.
	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )

	if not SERVER then return end

	local ply = self:GetOwner()
	if not IsValid( ply ) then return end

	local remain = self:GetNWInt( "con_med", 0 )
	if remain <= 0 then
		ply:StripWeapon( "contention_medkit" )
		CON.Chat( ply, "Medkit depleted." )
		return
	end

	-- find heal target
	local tr = util.TraceLine( {
		start = ply:GetShootPos(),
		endpos = ply:GetShootPos() + ply:GetAimVector() * 220,
		filter = { ply },
		mask = MASK_SHOT,
	} )
	local target = tr.Entity
	if not IsValid( target ) or not target:IsPlayer() or not target:Alive() then return end
	if target:Team() ~= ply:Team() then return end

	local portion = 4
	if target ~= ply then portion = 8 end
	local missing = target:GetMaxHealth() - target:Health()
	if missing <= 0 then
		CON.Chat( ply, "Target is at full health." )
		return
	end
	portion = math.min( portion, missing, remain )

	target:SetHealth( target:Health() + portion )
	self:SetNWInt( "con_med", remain - portion )

	target:EmitSound( "items/medshot4.wav", 70 )
	if target ~= ply then
		CON.Chat( target, "You are being healed by " .. ply:Nick() .. "." )
	end

	local fx = EffectData()
	fx:SetOrigin( target:GetPos() + Vector( 0, 0, 45 ) )
	fx:SetNormal( Vector( 0, 0, 1 ) )
	util.Effect( "Impact", fx )
end

-- Empty secondary so both realms run matching (no-op) code in prediction.
function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire( CurTime() + self.Secondary.Delay )
end
