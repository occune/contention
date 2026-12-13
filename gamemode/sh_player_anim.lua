AddCSLuaFile()

-- Contention is standalone (there is no DeriveGamemode call), so it does not
-- inherit the base gamemode's animation hooks. Without GM:TranslateActivity
-- the engine keeps players in the unarmed HL2MP pose and never asks the
-- active weapon's hold type for a rifle, shotgun or crossbow pose. Third
-- person weapon models then follow a swinging fist: the sniper rifle hangs at
-- the hip and its stock clips through the torso.
--
-- The base gamemode's fallback table is repeated here so an empty hand still
-- gets ACT_HL2MP_IDLE/RUN instead of the raw ACT_MP_* activity. The hook is
-- shared because the server animation state drives hitboxes and must match
-- the pose every client renders.
local UNARMED_ACTIVITY = {
	[ ACT_MP_STAND_IDLE ] = ACT_HL2MP_IDLE,
	[ ACT_MP_WALK ] = ACT_HL2MP_IDLE + 1,
	[ ACT_MP_RUN ] = ACT_HL2MP_IDLE + 2,
	[ ACT_MP_CROUCH_IDLE ] = ACT_HL2MP_IDLE + 3,
	[ ACT_MP_CROUCHWALK ] = ACT_HL2MP_IDLE + 4,
	[ ACT_MP_ATTACK_STAND_PRIMARYFIRE ] = ACT_HL2MP_IDLE + 5,
	[ ACT_MP_ATTACK_CROUCH_PRIMARYFIRE ] = ACT_HL2MP_IDLE + 5,
	[ ACT_MP_RELOAD_STAND ] = ACT_HL2MP_IDLE + 6,
	[ ACT_MP_RELOAD_CROUCH ] = ACT_HL2MP_IDLE + 6,
	[ ACT_MP_JUMP ] = ACT_HL2MP_JUMP_SLAM,
	[ ACT_MP_SWIM ] = ACT_HL2MP_IDLE + 9,
	[ ACT_LAND ] = ACT_LAND,
}

function GM:TranslateActivity( ply, act )
	local translated = ply:TranslateWeaponActivity( act )
	if translated and translated ~= act then return translated end
	return UNARMED_ACTIVITY[ act ] or act
end
