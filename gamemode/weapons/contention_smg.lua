AddCSLuaFile()

-- Class SMG (Assault / Engineer primary).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention SMG"
SWEP.Slot = 1
SWEP.SlotPos = 1
SWEP.HoldType = "smg"
SWEP.ViewModel = "models/weapons/v_smg1.mdl"
SWEP.WorldModel = "models/weapons/w_smg1.mdl"

SWEP.Primary = {
	Ammo = "SMG1",
	ClipSize = 40,
	Delay = 0.085,
	Automatic = true, -- hold to fire
	Damage = 14,
	Spread = 1.6,
	NumShots = 1,
	Sound = "Weapon_SMG1.Single",
	ReloadSound = "Weapon_SMG1.Reload",
	ReloadTime = 1.5,
	Reserve = 240,
	Force = 200,
	TracerName = "Tracer",
	Recoil = 0.45,
}
SWEP.ContentionReserve = 240
