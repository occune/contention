AddCSLuaFile()

-- Class AR2 pulse rifle (Support primary).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention AR2"
SWEP.Slot = 0
SWEP.SlotPos = 1
SWEP.HoldType = "ar2"
-- Model note: the AR2 family does NOT exist as v_ar2/w_ar2 in the mounted
-- content (verified against the install's VPKs - that path renders error.mdl,
-- live report). HL2's pulse rifle files are named irifle; both paths below
-- confirmed shipped on every install via GMod's own content.
SWEP.ViewModel = "models/weapons/c_irifle.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_irifle.mdl"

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
