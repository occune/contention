AddCSLuaFile()

-- Assault stimulant: a temporary run speed and reload speed boost with a
-- cooldown.

SWEP.PrintName = "Stimulant"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.Slot = 2
SWEP.SlotPos = 2
-- The medkit hands (draw, press-to-apply) hold a health vial as the stim
-- injector (CON.KitViewSetup); the world model is the same vial.
SWEP.HoldType = "slam"
SWEP.ViewModel = "models/weapons/c_medkit.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/healthvial.mdl"
if CON and CON.KitViewSetup then
	CON.KitViewSetup( SWEP, { anchor = "medkit", model = "models/healthvial.mdl",
		layout = "upright", scale = 0.8, center = { x = 0.15, y = -0.2, z = 5.15 } } )
end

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
		CON.Chat( ply, "Stimulant recharging (" .. left .. "s)." )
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
		-- Always clear the network flag, dead or alive. The old early return
		-- left `con_stim` true after a death during the boost, and the HUD
		-- then showed a permanent stimulant. Dead players skip only the speed
		-- restore (the respawn applies the class speeds again).
		ply:SetNWBool( "con_stim", false )
		if not ply:Alive() then return end
		if ply.conClass then
			local c = CON.GetClassOrDefault( ply.conClass )
			ply:SetRunSpeed( c.speeds.run )
			ply:SetWalkSpeed( c.speeds.walk )
		end
	end )

	CON.Chat( ply, "Stimulant active. Speed and reload boosted." )
end

function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire( CurTime() + self.Secondary.Delay )

	if not SERVER then return end

	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local left = math.max( 0, math.ceil( ( ply.stimReadyAt or 0 ) - CurTime() ) )
	CON.Chat( ply, left > 0 and ( "Stimulant recharging (" .. left .. "s)." ) or "Stimulant ready." )
end

if CLIENT then

-- The tooltip draws in `cl_hud.lua` (both realms read the `con_stim`
-- network variable and the `con_stimends` float there). Nothing shows while
-- the stimulant is only selected. A SWEP-side draw works only while the
-- player holds the weapon, so the tooltip appeared missing as soon as the
-- player swapped to a gun (live report).

end -- CLIENT
