AddCSLuaFile()

-- Contention base weapon: standard hitscan plumbing used by all class guns.

SWEP.Base = "weapon_base"
SWEP.Category = "Contention"
SWEP.Author = "contention"
SWEP.Spawnable = false
SWEP.AdminOnly = false

SWEP.ContentionGun = true
SWEP.DrawCrosshair = true

SWEP.HoldType = "smg"
SWEP.ViewModel = "models/weapons/c_smg1.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_smg1.mdl"

SWEP.Primary = {
	Ammo = "SMG1",
	ClipSize = 35,
	Delay = 0.09,
	-- The engine's weapon_base reads this table on both realms: without an
	-- Automatic flag it gates primary fire to one round per click.
	Automatic = false,
	Damage = 13,
	Spread = 1.4,
	NumShots = 1,
	Sound = "Weapon_SMG1.Single",
	ReloadSound = "Weapon_SMG1.Reload",
	ReloadTime = 1.6,
	Reserve = 200,
	Force = 240,
	TracerName = "Tracer",
}

SWEP.Secondary = { ClipSize = -1, Delay = 0.25 }

function SWEP:Initialize()
	self:SetHoldType( self.HoldType )
end

function SWEP:Deploy()
	self:SetHoldType( self.HoldType )
	-- One-frame deferral: at deploy time the shared player viewmodel can
	-- still carry the PREVIOUS weapon's sequence. Resolving the draw against
	-- the stale model networks an out-of-range sequence onto the fresh
	-- model (the "Bad sequence (8 out of 6) for v_RPG" report) and the VM
	-- stalls until the next anim. Waiting a frame resolves the draw against
	-- the settled model and pushes a VALID sequence, clearing the stale
	-- index state as well.
	timer.Simple( 0, function()
		if not IsValid( self ) or not IsValid( self:GetOwner() ) or not self:GetOwner():Alive() then return end
		if self:GetOwner():GetActiveWeapon() ~= self then return end
		self:SendWeaponAnim( ACT_VM_DRAW )
	end )
	self:SetNextPrimaryFire( CurTime() + 0.45 )
	return true
end

function SWEP:SpreadVec()
	local ply = self:GetOwner()
	if not IsValid( ply ) then return Vector( 0, 0, 0 ) end
	local base = self.Primary.Spread

	local mult = 1
	local speed = ply:GetVelocity():Length()
	if ply:KeyDown( IN_DUCK ) then
		mult = 0.55
	elseif speed > 200 then
		mult = 1.6
	elseif speed > 40 then
		mult = 1.25
	end
	if not ply:OnGround() then mult = mult + 0.9 end

	-- Stimulant reload and fire boost: the spread is lower while the player
	-- has perfect control.
	if ply:GetNWBool( "con_stim", false ) then mult = mult * 0.8 end

	local rad = math.rad( base * mult ) / 2
	return Vector( math.tan( rad ), math.tan( rad ), 0 )
end

function SWEP:CanFireNow()
	local ply = self:GetOwner()
	if self:Clip1() <= 0 then
		if IsValid( ply ) and ply:GetAmmoCount( self.Primary.Ammo ) > 0 then
			self:Reload()
		else
			self:EmitSound( "Weapon_Pistol.Empty", 70 )
			self:SetNextPrimaryFire( CurTime() + 0.4 )
		end
		return false
	end
	return true
end

function SWEP:PrimaryAttack()
	if self.reloading then return end
	if not self:CanFireNow() then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end

	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )

	local power = self:SpreadVec()
	-- FireBullets already applies `power`; this extra direction jitter is a
	-- second, larger cone layered on top of it. Precision weapons opt out
	-- (AimJitter = 0) so the reticle actually matches the bullet.
	local jitter = self.Primary.AimJitter
	if jitter == nil then jitter = 0.02 end
	local aimDir = ply:GetAimVector()
	if jitter > 0 then
		aimDir = aimDir + Vector(
			math.Rand( -jitter, jitter ),
			math.Rand( -jitter, jitter ),
			math.Rand( -jitter * 0.5, jitter * 0.5 )
		)
	end

	local ignoreVeh = nil
	if ply.InVehicle and ply:InVehicle() and ply.GetVehicle then
		local seat = ply:GetVehicle()
		if IsValid( seat ) then
			local body = seat.GetNWEntity and seat:GetNWEntity( "con_vehicle" ) or nil
			ignoreVeh = IsValid( body ) and body or seat
		end
	end

	local ignoreVeh = nil
	if ply.InVehicle and ply:InVehicle() and ply.GetVehicle then
		local seat = ply:GetVehicle()
		if IsValid( seat ) then
			local body = seat.GetNWEntity and seat:GetNWEntity( "con_vehicle" ) or nil
			ignoreVeh = IsValid( body ) and body or seat
		end
	end

	ply:FireBullets( {
		Num = self.Primary.NumShots,
		Src = ply:GetShootPos(),
		Dir = aimDir:GetNormalized(),
		Spread = power,
		Damage = self.Primary.Damage,
		Attacker = ply,
		Inflictor = self,
		IgnoreEntity = ignoreVeh,
		Force = self.Primary.Force,
		Tracer = self.Primary.TracerName ~= "",
		TracerName = self.Primary.TracerName,
	} )

	self:TakePrimaryAmmo( 1 )

	if self.Primary.Sound then
		self:EmitSound( self.Primary.Sound, 95, math.random( 96, 104 ) )
	end

	-- Source adds the punch pitch to the view, and positive pitch looks
	-- down; negate the configured magnitude so recoil kicks upward.
	local kick = math.Rand( -0.7, 0.7 )
	ply:ViewPunch( Angle( -( self.Primary.Recoil or 0.6 ), kick, 0 ) )

	self:SendWeaponAnim( ACT_VM_PRIMARYATTACK )
	ply:MuzzleFlash()
	if CON.ShootAnim then CON.ShootAnim( ply ) end
end

function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire( CurTime() + self.Secondary.Delay )
end

function SWEP:TakePrimaryAmmo( n )
	local cur = self:Clip1()
	if cur < n then return end
	self:SetClip1( cur - n )
end

function SWEP:Reload()
	if self.reloading then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	if self:Clip1() >= self.Primary.ClipSize then return end
	if ply:GetAmmoCount( self.Primary.Ammo ) <= 0 then return end

	if CON.VoiceEvent then CON.VoiceEvent( ply, "reload" ) end

	self.reloading = true
	self:SendWeaponAnim( ACT_VM_RELOAD )
	if CON.ReloadAnim then CON.ReloadAnim( ply ) end

	local scale = ply:GetNWBool( "con_stim", false ) and 0.68 or 1
	self:SetNextPrimaryFire( CurTime() + self.Primary.ReloadTime * scale )

	self:EmitSound( self.Primary.ReloadSound or self.Primary.Sound, 75 )

	timer.Simple( self.Primary.ReloadTime * scale, function()
		if not IsValid( self ) or not IsValid( self:GetOwner() ) or not self:GetOwner():Alive() then
			return
		end
		self.reloading = false
		self:FinishReload()
	end )
end

function SWEP:FinishReload()
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	CON.RefillMagazine( self, ply )
	-- settle back to idle instead of replaying the whole draw animation
	-- (ACT_VM_DRAW made the viewmodel look like it respawned every reload);
	-- holstered weapons must not drive anims: the expiry timer can run on
	-- an INELIGIBLE weapon after a switch, and a sequence pushed onto it is
	-- the same stale-model family as the bad-sequence report. The refill
	-- still completes.
	if ply:GetActiveWeapon() == self then
		self:SendWeaponAnim( ACT_VM_IDLE )
	end
end

function SWEP:OnDrop()
	self.reloading = false
end
