AddCSLuaFile()

-- Class AR2 pulse rifle (Support primary).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention AR2"
SWEP.Slot = 2
SWEP.HoldType = "ar2"
SWEP.ViewModel = "models/weapons/v_ar2.mdl"
SWEP.WorldModel = "models/weapons/w_ar2.mdl"

SWEP.Primary = {
	Ammo = "AR2",
	ClipSize = 30,
	Delay = 0.135,
	Automatic = true, -- hold to fire
	Damage = 27,
	Spread = 0.9,
	NumShots = 1,
	Sound = "Weapon_AR2.Single",
	ReloadSound = "Weapon_AR2.Reload",
	ReloadTime = 2.1,
	Reserve = 180,
	Force = 320,
	TracerName = "Tracer",
	Recoil = 0.9,
}
SWEP.ContentionReserve = 180
