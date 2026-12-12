AddCSLuaFile()

-- Assault and Medic medical kit. Hold the left mouse button on a teammate
-- (or on yourself at half rate) to heal.

SWEP.PrintName = "Medical Kit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/c_physcannon.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_physcannon.mdl"

-- Minimal shared tables: the engine's weapon_base consults them on BOTH
-- realms (client prediction included). Automatic keeps LMB held for the
-- continuous heal beam; the actual healing stays server-only below.
SWEP.Primary = { ClipSize = -1, Delay = 0.12, Automatic = true }
SWEP.Secondary = { ClipSize = -1, Delay = 0.3 }

SWEP.MedTotal = 60 -- total points per kit

function SWEP:Initialize()
	CON.KitInit( self )
	if SERVER then self:SetNWInt( "con_med", self.MedTotal ) end
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

function SWEP:PrimaryAttack()
	-- Keep the fire condition and the viewmodel animation shared, so
	-- prediction runs the same code on both realms. Without this override,
	-- the client weapon falls back to the generic engine attack and fires
	-- bullets.
	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )

	if not SERVER then return end

	local ply = self:GetOwner()
	if not IsValid( ply ) then return end

	local remain = self:GetNWInt( "con_med", 0 )
	if remain <= 0 then
		ply:StripWeapon( "contention_medkit" )
		CON.Chat( ply, "Medical kit depleted." )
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
	if target ~= ply then hook.Run( "ContentionPlayerHealed", ply, target, portion ) end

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
