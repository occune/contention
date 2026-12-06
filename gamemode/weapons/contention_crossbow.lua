AddCSLuaFile()

-- Resistance Sniper primary. HL2's stock engine crossbow is locked to the
-- launcher bucket by its VPK weapon script, and weapons.GetStored cannot
-- modify engine weapons, so this SWEP reproduces the crossbow on the primary
-- slot. The shot still spawns the stock crossbow_bolt entity, so bolt
-- physics, damage, sticking, and the Crossbow kill feed stay engine-side.

SWEP.Base = "contention_base"
SWEP.PrintName = "Crossbow"
SWEP.Slot = 0
SWEP.SlotPos = 1
SWEP.HoldType = "crossbow"
SWEP.ViewModel = "models/weapons/c_crossbow.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_crossbow.mdl"

SWEP.Primary = {
	Ammo = "XBowBolt",
	ClipSize = 1,
	DefaultClip = 1,
	Delay = 0.75,
	-- The bolt applies sk_plr_dmg_crossbow (100 by default) on impact; this
	-- value documents the shot, it is not used by contention_base.
	Damage = 100,
	Automatic = false,
	Sound = "Weapon_Crossbow.Single",
	ReloadSound = "Weapon_Crossbow.Reload",
	ReloadTime = 1.3,
	Reserve = 10,
}

SWEP.ContentionReserve = 10
SWEP.CanZoom = true
-- HL2's crossbow toggles the player FOV to 20 degrees.
SWEP.ZoomFOV = 20

function SWEP:PrimaryAttack()
	if self.reloading then return end
	if not self:CanFireNow() then return end

	local ply = self:GetOwner()
	if not IsValid( ply ) then return end

	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )
	self:TakePrimaryAmmo( 1 )

	-- Only the server owns the projectile. The client prediction copy still
	-- plays the viewmodel animation and third-person gesture.
	if SERVER then
		local bolt = ents.Create( "crossbow_bolt" )
		if IsValid( bolt ) then
			bolt:SetPos( ply:GetShootPos() )
			bolt:SetAngles( ply:EyeAngles() )
			bolt:Spawn()
			-- A Lua-created crossbow_bolt spawns with m_flDamage 0; the engine
			-- crossbow fills it from this skill convar. Do the same so the
			-- bolt's engine-side touch damage matches the stock weapon.
			local damage = 100
			local skill = GetConVar( "sk_plr_dmg_crossbow" )
			if skill then damage = skill:GetFloat() end
			if damage <= 0 then damage = 100 end
			bolt:SetKeyValue( "damage", tostring( damage ) )

			bolt:SetOwner( ply )
			-- Lua's SetAbsVelocity is a no-op on crossbow_bolt; SetVelocity is
			-- the call that actually moves the FLYGRAVITY bolt.
			bolt:SetVelocity( ply:GetAimVector() * 2500 )
		end
	end

	self:EmitSound( self.Primary.Sound, 95, math.random( 96, 104 ) )
	-- The stock crossbow also plays its bolt-flight sound on the shot.
	self:EmitSound( "Weapon_Crossbow.BoltFly", 75 )
	ply:ViewPunch( Angle( -2, 0, 0 ) )
	self:SendWeaponAnim( ACT_VM_PRIMARYATTACK )
	if CON.ShootAnim then CON.ShootAnim( ply ) end
end

-- The stock crossbow reloads itself after a shot; keep that cadence instead
-- of making the player press R with an empty clip.
function SWEP:Think()
	if CLIENT then return end
	if self.reloading or self:Clip1() > 0 then return end

	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	if ply:GetActiveWeapon() ~= self then return end
	if CurTime() < self:GetNextPrimaryFire() then return end
	if ply:GetAmmoCount( self.Primary.Ammo ) <= 0 then return end
	self:Reload()
end

function SWEP:Deploy()
	local base = self.BaseClass
	if isfunction( base and base.Deploy ) then base.Deploy( self ) end
	self.zoomLevel = 0
	local ply = self:GetOwner()
	if IsValid( ply ) then ply:SetFOV( 0, 0.1 ) end
	return true
end

function SWEP:Holster( next )
	local ply = self:GetOwner()
	if IsValid( ply ) then ply:SetFOV( 0, 0.1 ) end
	self.zoomLevel = 0
	return self.BaseClass.Holster( self, next )
end

function SWEP:OnRemove()
	local ply = self:GetOwner()
	if IsValid( ply ) then ply:SetFOV( 0, 0.1 ) end
end

function SWEP:SecondaryAttack()
	if not self.CanZoom then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end

	self.zoomLevel = ( self.zoomLevel == 1 ) and 0 or 1
	ply:SetFOV( self.zoomLevel == 1 and self.ZoomFOV or 0, 0.18 )
	ply:EmitSound( self.zoomLevel == 1 and "weapons/sniper/sniper_zoomin.wav"
		or "weapons/sniper/sniper_zoomout.wav", 60 )
	self:SetNextSecondaryFire( CurTime() + 0.2 )
end

if CLIENT then

function SWEP:DrawHUD()
	if ( self.zoomLevel or 0 ) == 0 then return end

	local w = ScrW()
	local h = ScrH()
	surface.SetDrawColor( 0, 0, 0, 255 )
	surface.DrawRect( 0, 0, w, h / 2 - h / 6 )
	surface.DrawRect( 0, h / 2 + h / 6, w, h / 2 - h / 6 )
	surface.DrawRect( 0, 0, w / 2 - h / 6, h )
	surface.DrawRect( w / 2 + h / 6, 0, w / 2 - h / 6, h )

	surface.DrawCircle( w / 2, h / 2, h / 6, 12, 12, 12 )
	surface.DrawCircle( w / 2, h / 2, h / 6 - 1, 12, 12, 12 )

	surface.SetDrawColor( 12, 12, 12, 190 )
	surface.DrawLine( w / 2 - h / 6, h / 2, w / 2 + h / 6, h / 2 )
	surface.DrawLine( w / 2, h / 2 - h / 6, w / 2, h / 2 + h / 6 )
end

end -- CLIENT
