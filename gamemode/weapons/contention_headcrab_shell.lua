AddCSLuaFile()

-- Combine-only Support: calls a headcrab shell strike on the aimed spot.
-- Consumed on use. The shell arcs down and releases a real headcrab swarm
-- (loyal to the Combine for the loyalty window, then hostile to everyone).

SWEP.PrintName = "Headcrab Shell"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.Slot = 2
SWEP.SlotPos = 4
SWEP.AdminOnly = false
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/c_toolgun.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

function SWEP:Initialize()
	CON.KitInit( self )
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

if SERVER then

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 1.2 )

	if not CON.RequireTeam( ply, CON.TEAM_COMBINE, "This gear is Combine-only." ) then return end

	local pos = CON.SupportTarget( ply )

	-- The headcrab swarm module reaches its limit and refuses the call with
	-- a chat line. The weapon stays until a shell is launched.
	local shell = CON.Swarm.SpawnShell( ply, pos )
	if IsValid( shell ) then
		if CON.VoiceEvent then CON.VoiceEvent( ply, "pod" ) end
		if CON.Bots and CON.Bots.SupportAction then
			CON.Bots.SupportAction( ply, "headcrab", pos )
		end
		ply:StripWeapon( "contention_headcrab_shell" )
	end
end

end -- SERVER
