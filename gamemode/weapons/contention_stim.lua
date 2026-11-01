AddCSLuaFile()

-- Assault stim: temporary run speed & reload speed boost with cooldown.

SWEP.PrintName = "Stim"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 2
SWEP.SlotPos = 2
SWEP.HoldType = "pistol"
SWEP.ViewModel = "models/weapons/v_toolgun.mdl"
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

-- Minimal shared tables: the engine's weapon_base consults them on BOTH
-- realms (client prediction included), so they must be declared up here.
SWEP.Primary = { ClipSize = -1, Delay = 0.45, Automatic = false }
SWEP.Secondary = { ClipSize = -1, Delay = 0.45 }

local CFG = CON.GetConfig -- server-side convenience, unused on clients

function SWEP:Initialize()
	self:SetHoldType( self.HoldType )
end

function SWEP:Deploy()
	self:SetHoldType( self.HoldType )
	self:SendWeaponAnim( ACT_VM_DRAW )
	self:SetNextPrimaryFire( CurTime() + 0.4 )
	return true
end

-- Primary/Secondary live on both realms: on the client they are what stops
-- prediction from falling back to the engine's generic bullet-firing attack,
-- while every gameplay effect stays in the server-only half of each function.
function SWEP:PrimaryAttack()
	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )
	self:SendWeaponAnim( ACT_VM_PRIMARYATTACK )

	if not SERVER then return end

	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	if not ply:Alive() then return end

	local cooldown = CFG( "StimCooldown", 22 )
	if CurTime() < ( ply.stimReadyAt or 0 ) then
		local left = math.ceil( ( ply.stimReadyAt or 0 ) - CurTime() )
		CON.Chat( ply, "Stim recharging (" .. left .. "s)." )
		return
	end

	ply.stimReadyAt = CurTime() + cooldown
	ply.stimEnds = CurTime() + CFG( "StimDuration", 8 )
	ply:SetNWBool( "con_stim", true )
	ply:SetNWFloat( "con_stimready", ply.stimReadyAt )
	ply:SetNWFloat( "con_stimends", ply.stimEnds )

	local class = CON.GetClassOrDefault( ply.conClass )
	ply:SetRunSpeed( class.speeds.run * 1.45 )
	ply:SetWalkSpeed( class.speeds.walk * 1.25 )

	ply:EmitSound( "Weapon_StunStick.Activate", 75, math.random( 105, 120 ) )

	timer.Simple( CFG( "StimDuration", 8 ), function()
		if not IsValid( ply ) then return end
		-- ALWAYS clear the networked flag, dead or alive: the old early-return
		-- left con_stim true forever after dying mid-boost, which read to the
		-- HUD as a permanent stim. Dead players skip only the speed restore
		-- (respawn re-applies the class speeds anyway).
		ply:SetNWBool( "con_stim", false )
		if not ply:Alive() then return end
		if ply.conClass then
			local c = CON.GetClassOrDefault( ply.conClass )
			ply:SetRunSpeed( c.speeds.run )
			ply:SetWalkSpeed( c.speeds.walk )
		end
	end )

	CON.Chat( ply, "Stim active! Speed and reload boosted." )
end

function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire( CurTime() + self.Secondary.Delay )

	if not SERVER then return end

	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local left = math.max( 0, math.ceil( ( ply.stimReadyAt or 0 ) - CurTime() ) )
	CON.Chat( ply, left > 0 and ( "Stim recharging (" .. left .. "s)." ) or "Stim ready." )
end

if CLIENT then

-- The tooltip draws cl_hud.lua (both realms read the con_stim NWBool /
-- con_stimends float there), so NOTHING shows while the stim is merely
-- selected - a SWEP-side draw only works while held, which read as
-- "tooltip missing" the moment its user swapped to a gun (live report).

end -- CLIENT
