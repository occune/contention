AddCSLuaFile()

-- Sniper: deployable squad respawn beacon. Placeable once per deploy cycle.

SWEP.PrintName = "Respawn Beacon Kit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.Slot = 2
SWEP.SlotPos = 1
-- HL2's SLAM hold pose in third person; first person uses the C4 hands
-- (draw, keypad press) holding the citizen radio used as the beacon
-- transmitter (CON.KitViewSetup).
SWEP.HoldType = "slam"
SWEP.ViewModel = "models/weapons/cstrike/c_c4.mdl"
SWEP.UseHands = true
if CON and CON.KitViewSetup then
	CON.KitViewSetup( SWEP, { anchor = "c4", model = "models/props_lab/citizenradio.mdl",
		layout = "upright", scale = 0.5, center = { x = 0.55, y = 0, z = 8.55 } } )
end
SWEP.WorldModel = "models/props_lab/citizenradio.mdl"

function SWEP:Initialize()
	CON.KitInit( self )
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

if SERVER then

local PLACE_RANGE = 140

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 1.0 )

	local tr = CON.TraceAim( ply, PLACE_RANGE, MASK_SOLID )
	if not tr.Hit then
		CON.Chat( ply, "Aim at the ground within reach to place the beacon." )
		return
	end

	-- One active beacon per squad, or one unsquadded team beacon when solo.
	local teamId = ply:Team()
	local squadId = ply.GetNWInt and ply:GetNWInt( "con_squad", 0 ) or 0
	local already = nil
	for _, b in ipairs( ents.FindByClass( "contention_respawn_beacon" ) ) do
		if b:GetNWInt( "con_owner", 0 ) == teamId then
			local bSquad = b:GetNWInt( "con_squad", 0 )
			if ( squadId > 0 and bSquad == squadId ) or ( squadId <= 0 and bSquad <= 0 ) then
				already = b
			end
		end
	end
	if IsValid( already ) then
		local ownerLabel = squadId > 0 and "Your squad" or "Your team"
		CON.Chat( ply, ownerLabel .. " already has a beacon. Destroy it or wait for it to expire." )
		return
	end

	local beacon = ents.Create( "contention_respawn_beacon" )
	if not IsValid( beacon ) then return end
	beacon:SetPos( tr.HitPos + tr.HitNormal * 4 )
	beacon:SetAngles( Angle( 0, ply:GetAngles().yaw, 0 ) )
	beacon:Spawn()
	beacon:SetupForPlayer( ply )

	if CON.Bots and CON.Bots.SupportAction then
		CON.Bots.SupportAction( ply, "beacon", beacon:GetPos() )
	end

	ply:EmitSound( "Weapon_PhysCannon.Pickup", 80 )
	-- Known issue list 22: the plant broadcast was global (`CON.ChatAll` to
	-- the whole server). The known issue text requires removal when the
	-- broadcast is global, and it is. Only the private confirmation for the
	-- placer remains (the "Respawn beacon deployed" line from
	-- `SetupForPlayer`).
	ply:StripWeapon( "contention_beacon_kit" )
end

end -- SERVER
