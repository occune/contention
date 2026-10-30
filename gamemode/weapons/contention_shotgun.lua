AddCSLuaFile()

-- Class shotgun (Engineer secondary).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention Shotgun"
SWEP.Slot = 1
SWEP.SlotPos = 1
SWEP.HoldType = "shotgun"
SWEP.ViewModel = "models/weapons/v_shot_m3super90.mdl"
SWEP.WorldModel = "models/weapons/w_shot_m3super90.mdl"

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
SWEP.HoldReloadAnimStill = true
