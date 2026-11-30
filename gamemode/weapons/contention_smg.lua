AddCSLuaFile()

-- Class SMG (Assault / Engineer primary).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention SMG"
-- Bucket 0: the engine pistol owns bucket 1 pos 0 and cannot be
-- rescripted, so primaries claim 0 to sort BEFORE it. Rows read
-- primary / pistol / gadget 1 / gadget 2 / grenade (slots 0 / 1 / 2 / 3 / 4).
SWEP.Slot = 0
SWEP.SlotPos = 1
SWEP.HoldType = "smg"
SWEP.ViewModel = "models/weapons/c_smg1.mdl"
SWEP.UseHands = true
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
