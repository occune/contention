AddCSLuaFile()

-- Class sniper rifle (Sniper primary). Right click cycles zoom, tight hipfire.

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention Sniper"
SWEP.Slot = 0
SWEP.SlotPos = 1
SWEP.HoldType = "ar2"
SWEP.ViewModel = "models/weapons/c_357.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_357.mdl"

SWEP.Primary = {
	Ammo = "357",
	ClipSize = 6,
	Delay = 1.5,
	Damage = 60,
	Spread = 0.4,
	NumShots = 1,
	Sound = "Weapon_357.Single",
	ReloadSound = "Weapon_357.Reload",
	ReloadTime = 2.2,
	Reserve = 36,
	Force = 600,
	TracerName = "Tracer",
	Recoil = 4.5,
}
SWEP.ContentionReserve = 36

SWEP.CanZoom = true

function SWEP:Deploy()
	local base = self.BaseClass
	if isfunction( base and base.Deploy ) then
		base.Deploy( self )
	end
	self.zoomLevel = 0
	return true
end

function SWEP:OnRemove()
	local ply = self:GetOwner()
	if IsValid( ply ) then
		ply:SetFOV( 0, 0.1 )
		ply:EmitSound( "buttons/button9.wav", 60 )
	end
end

function SWEP:Reload()
	local ply = self:GetOwner()
	self.zoomLevel = 0
	if IsValid( ply ) then ply:SetFOV( 0, 0.2 ) end
	self.BaseClass.Reload( self )
end

function SWEP:SecondaryAttack()
	if not self.CanZoom then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	self.zoomLevel = ( ( self.zoomLevel or 0 ) + 1 ) % 3
	local fovs = { 0, 40, 18 }
	ply:SetFOV( fovs[ self.zoomLevel + 1 ], 0.18 )
	ply:EmitSound( "buttons/button15.wav", 60 )
	self.BaseClass.SecondaryAttack( self )
end

function SWEP:SpreadVec()
	local spread = self.BaseClass.SpreadVec( self )
	if ( self.zoomLevel or 0 ) > 0 then
		return Vector( spread.x * 0.08, spread.y * 0.08, 0 )
	end
	return Vector( spread.x * 3.2, spread.y * 3.2, 0 )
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
