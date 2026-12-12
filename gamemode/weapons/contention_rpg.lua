AddCSLuaFile()

-- Resistance Support: rocket launcher. Single-shot tube, splash damage.
-- Fires the engine's rpg_missile, so blast physics and kill credit stay
-- engine-handled; team damage is gated by GM:PlayerShouldTakeDamage and
-- vehicles route through the vehicle-system health hook (sv_vehicles'
-- EntityTakeDamage -> con_vhp, not engine HP).

SWEP.PrintName = "RPG"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention"
SWEP.Spawnable = false
SWEP.Slot = 2
SWEP.SlotPos = 4
SWEP.AdminOnly = false
SWEP.DrawCrosshair = true
SWEP.ContentionGun = true

SWEP.HoldType = "rpg"
SWEP.ViewModel = "models/weapons/c_rpg.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_rocket_launcher.mdl"

SWEP.Primary = {
	Ammo = "RPG_Round",
	ClipSize = 1,
	Delay = 1.4,
}
SWEP.Secondary = { ClipSize = -1, Delay = 0.25 }

-- Loadout bookkeeping: CON.GiveLoadout tops the reserve up with this.
SWEP.ContentionReserve = 3

local ROCKET_SPEED = 1450
local RELOAD_TIME = 2.6
-- Engine rpg_missiles spawn with m_flDamage = 0 through ents.Create: the
-- C++ CRPG::CreateRocket path that seeds sk_plr_dmg_rpg never runs for us,
-- so the detonation took zero HP off anything it touched ("does no damage
-- at all at any object", build 64). 200 is the engine's own default
-- (CMissile::Spawn), which is what players expect from an RPG.
local ROCKET_DAMAGE = 200

function SWEP:Initialize()
	self:SetHoldType( self.HoldType )
end

function SWEP:Deploy()
	-- The base deploy owns the frame-deferred draw (the shared viewmodel
	-- can still carry the previous weapon's sequence at call time); the
	-- launcher keeps its longer ready-out.
	self:SetNextPrimaryFire( CurTime() + 0.6 )
	return self.BaseClass.Deploy( self )
end

-- Dry-fire handling: auto-reload while reserve rockets remain, click
-- otherwise (the same shape the base guns' CanFireNow uses).
function SWEP:CanFire()
	if self:Clip1() > 0 then return true end
	local ply = self:GetOwner()
	if IsValid( ply ) and ply:GetAmmoCount( self.Primary.Ammo ) > 0 then
		self:Reload()
	else
		self:EmitSound( "Weapon_Pistol.Empty", 70 )
		self:SetNextPrimaryFire( CurTime() + 0.5 )
	end
	return false
end

function SWEP:PrimaryAttack()
	if not self:CanFire() then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end

	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )
	self:SetClip1( self:Clip1() - 1 )

	-- "Weapon_RPG.NeoSingle" ships nowhere: GMod's game_sounds_weapons
	-- defines only Weapon_RPG.{Single,NPC_Single,LaserOn,LaserOff}, and
	-- an EmitSound with a fake script name fails silently - the whole
	-- "no shoot sound" report. Single is the real launch clatter
	-- (weapons/rpg/rocketfire1.wav).
	self:EmitSound( "Weapon_RPG.Single", 95, math.random( 96, 104 ) )
	self:SendWeaponAnim( ACT_VM_PRIMARYATTACK )
	-- Read the aim before the new kick is added: the current punch is the
	-- crosshair's position, and the rocket must follow it.
	local dir = CON.AimWithViewPunch( ply )
	-- Negative pitch kicks the view up (Source adds punch pitch to the view).
	ply:ViewPunch( Angle( -3.2, math.Rand( -1.4, 1.4 ), 0 ) )
	ply:MuzzleFlash()
	if CON.ShootAnim then CON.ShootAnim( ply ) end

	if not SERVER then return end

	-- nudged past the wide launcher hull so the missile never clips the
	-- shooter's own collision on the exit frame
	local rocket = ents.Create( "rpg_missile" )
	if not IsValid( rocket ) then return end
	rocket:SetOwner( ply )
	rocket:SetPos( ply:GetShootPos() + dir * 40 )
	rocket:SetAngles( dir:Angle() )
	rocket:Spawn()
	-- Damage must be seeded after `Spawn`, so an engine default cannot replace
	-- it (the Facepunch reproduction is identical: Lua-spawned rpg_missile
	-- detonates silently until m_flDamage is set).
	rocket:SetSaveValue( "m_flDamage", ROCKET_DAMAGE )
	rocket:SetVelocity( dir * ROCKET_SPEED )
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
	self:SetNextPrimaryFire( CurTime() + RELOAD_TIME )

	-- Lua SWEPs get no anim events, so the reload clatter is emitted
	-- manually against the ACT_VM_RELOAD timeline: the tube slides
	-- open, the rocket seats into the rear tube, the spring flick
	-- closes it out. GMod's RPG sound script has no reload entries for
	-- us (only the laser beeps), so the AR2 mechanical family is the
	-- closest shipped set. Stages land only while the weapon is still
	-- held live; the refill below completes regardless.
	self:EmitSound( "Weapon_AR2.Reload", 75 )
	timer.Simple( 1.25, function()
		if self.reloading and IsValid( ply ) and ply:Alive() and ply:GetActiveWeapon() == self then
			self:EmitSound( "Weapon_AR2.Reload_Push", 75 )
		end
	end )
	timer.Simple( 2.15, function()
		if self.reloading and IsValid( ply ) and ply:Alive() and ply:GetActiveWeapon() == self then
			self:EmitSound( "Weapon_AR2.Reload_Rotate", 75 )
		end
	end )

	timer.Simple( RELOAD_TIME, function()
		if not IsValid( self ) or not IsValid( ply ) or not ply:Alive() then
			return
		end
		self.reloading = false
		local take = math.min( self.Primary.ClipSize - self:Clip1(), ply:GetAmmoCount( self.Primary.Ammo ) )
		if take > 0 then
			ply:RemoveAmmo( take, self.Primary.Ammo )
			self:SetClip1( self:Clip1() + take )
		end
		-- never drive the anim state of a holstered weapon (stale-viewmodel
		-- sequence family); the refill above still completes
		if ply:GetActiveWeapon() == self then
			self:SendWeaponAnim( ACT_VM_IDLE )
		end
	end )
end

function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire( CurTime() + self.Secondary.Delay )
end

function SWEP:OnDrop()
	self.reloading = false
end
