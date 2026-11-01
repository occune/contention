AddCSLuaFile()

-- Class shotgun (Engineer secondary).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention Shotgun"
SWEP.Slot = 0
SWEP.SlotPos = 1
SWEP.HoldType = "shotgun"
-- GMod's own weapon_shotgun assets: the right-handed SPAS-12 the game
-- already ships; the old M3-name path drew without hands
SWEP.ViewModel = "models/weapons/v_shotgun.mdl"
SWEP.WorldModel = "models/weapons/w_shotgun.mdl"
SWEP.UseHands = true
SWEP.ViewModelFlip = false

SWEP.Primary = {
	Ammo = "Buckshot",
	ClipSize = 8,
	Delay = 0.9,
	Damage = 7,
	Spread = 5.2,
	NumShots = 9,
	Sound = "Weapon_Shotgun.Single",
	ReloadSound = "Weapon_Shotgun.Reload",
	ReloadTime = 2.4,
	Reserve = 48,
	Force = 90,
	TracerName = "Tracer",
	Recoil = 3.2,
}
SWEP.ContentionReserve = 48

-- SPAS-12 plumbing: HL2's own shotgun driver pumps after every shot and
-- reloads through the model's shotgun-specific stages (v_shotgun has no
-- generic ACT_VM_RELOAD sequence, which is why the build-60 reload played
-- nothing). Activity names are from the GMod ACT enum, the pump clack is
-- the Special1 sound slot of the engine shotgun (no Weapon_Shotgun.Pump
-- exists in game_sounds_weapons).
SWEP.PumpDelay = 0.45

function SWEP:PrimaryAttack()
	local before = self:Clip1()
	self.BaseClass.PrimaryAttack( self )
	-- the base also auto-reloads on a dry click; only a ROUND actually
	-- spent out of the tube earns a pump
	if before - self:Clip1() <= 0 then return end
	timer.Simple( self.PumpDelay, function()
		if not IsValid( self ) or not IsValid( self:GetOwner() ) or not self:GetOwner():Alive() then return end
		if self:GetOwner():GetActiveWeapon() ~= self then return end
		if self.reloading then return end
		self:SendWeaponAnim( ACT_SHOTGUN_PUMP )
		self:EmitSound( "Weapon_Shotgun.Special1", 75 )
	end )
end

-- Refill WITHOUT the base's idle anim: the reload paths below own the
-- shotgun's anim stages (and must not drive an ineligible VM).
function SWEP:FinishReload()
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local reserve = ply:GetAmmoCount( self.Primary.Ammo )
	local need = self.Primary.ClipSize - self:Clip1()
	local take = math.min( need, reserve )
	if take > 0 then
		ply:RemoveAmmo( take, self.Primary.Ammo )
		self:SetClip1( self:Clip1() + take )
	end
end

function SWEP:Reload()
	if self.reloading then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	if self:Clip1() >= self.Primary.ClipSize then return end
	if ply:GetAmmoCount( self.Primary.Ammo ) <= 0 then return end

	self.reloading = true
	local total = self.Primary.ReloadTime * ( ply:GetNWBool( "con_stim", false ) and 0.68 or 1 )
	self:SetNextPrimaryFire( CurTime() + total )
	self:EmitSound( self.Primary.ReloadSound or self.Primary.Sound, 75 )

	-- START dips the barrel while the shell door is open, FINISH raises it
	-- back to ready; the single-phase fill completes at the FINISH boundary.
	-- A switch away mid-reload still refills silently (never animates a
	-- holstered weapon - the bad-sequence family).
	self:SendWeaponAnim( ACT_SHOTGUN_RELOAD_START )
	timer.Simple( math.max( 0.1, total - 0.6 ), function()
		if not IsValid( self ) or not IsValid( self:GetOwner() ) or not self:GetOwner():Alive() then
			return
		end
		self.reloading = false
		self:FinishReload()
		if self:GetOwner():GetActiveWeapon() ~= self then return end
		self:SendWeaponAnim( ACT_SHOTGUN_RELOAD_FINISH )
		timer.Simple( 0.65, function()
			if not IsValid( self ) or not IsValid( self:GetOwner() ) or self:GetOwner():GetActiveWeapon() ~= self then return end
			if self.reloading then return end
			self:SendWeaponAnim( ACT_VM_IDLE )
		end )
	end )
end
