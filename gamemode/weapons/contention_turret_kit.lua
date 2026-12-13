AddCSLuaFile()

-- Engineer: placeable auto-turret kit. Consumed on use.

SWEP.PrintName = "Turret Kit"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
-- Weapon slot 4 (SWEP slots are zero-based): the turret gets its own key
-- instead of cycling with the Engineer's welder/RPG, which stay in slot 3.
SWEP.Slot = 3
SWEP.SlotPos = 1
-- First person: the CS:S C4 hands carry a folded floor turret (see
-- CON.KitViewSetup); the third-person pose stays HL2's SLAM hold.
SWEP.HoldType = "slam"
SWEP.ViewModel = "models/weapons/cstrike/c_c4.mdl"
SWEP.UseHands = true
if CON and CON.KitViewSetup then
	CON.KitViewSetup( SWEP, { anchor = "c4", model = "models/combine_turrets/floor_turret.mdl",
		layout = "lying", scale = 0.22, center = { x = 0, y = 0, z = 32 } } )
end
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

function SWEP:Initialize()
	CON.KitInit( self )
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

local PLACE_RANGE = 160
local TURRET_MODEL = "models/combine_turrets/floor_turret.mdl"

if SERVER then

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 0.8 )

	local limit = CON.GetConfig( "MaxTurretsPerPlayer", 2 )
	if ply:GetNWInt( "con_turrets", 0 ) >= limit then
		CON.Chat( ply, "You have reached your turret limit." )
		return
	end

	local tr = CON.TraceAim( ply, PLACE_RANGE, MASK_SOLID )
	if not tr.Hit then
		CON.Chat( ply, "Aim at the ground within reach to deploy." )
		return
	end

	-- the deployable is the REAL combine floor turret (npc_turret_floor):
	-- target acquisition, aiming and firing are its own combat AI, so no
	-- hand-rolled target scanner exists here anymore. This side handles
	-- deployment, ownership bookkeeping and lifetime only.
	local turret = ents.Create( "npc_turret_floor" )
	if not IsValid( turret ) then return end
	turret:SetPos( tr.HitPos + tr.HitNormal * 2 )
	turret:SetAngles( Angle( 0, ply:GetAngles().yaw, 0 ) )
	turret:Spawn()
	turret:Activate()
	turret:SetMaxHealth( 350 )
	turret:SetHealth( 350 )

	turret:SetNWInt( "con_owner", ply:Team() )
	-- Match the active antlion teams immediately, before the periodic scan.
	if CON.TurretRelations then CON.TurretRelations() end
	-- The placer record travels on plain fields. The `EntityRemoved` hook
	-- (`sv_gamemode.lua`) reads these fields after the NPC dies, expires, or
	-- is removed. Network tables are not guaranteed readable in that hook.
	turret.conContention = ply

	local lifetime = CON.GetConfig( "TurretLifetime", 240 )
	if lifetime > 0 then
		timer.Simple( lifetime, function()
			if IsValid( turret ) then turret:Remove() end
		end )
	end

	ply:SetNWInt( "con_turrets", ply:GetNWInt( "con_turrets", 0 ) + 1 )
	ply:EmitSound( "Weapon_PhysCannon.Pickup", 80 )
	if CON.VoiceEvent then CON.VoiceEvent( ply, "turret" ) end
	if CON.Bots and CON.Bots.SupportAction then
		CON.Bots.SupportAction( ply, "turret", turret:GetPos() )
	end

	ply:StripWeapon( "contention_turret_kit" )
	CON.Chat( ply, "Turret deployed." )
end

function SWEP:SecondaryAttack()
	local ply = self:GetOwner()
	if IsValid( ply ) then
		CON.Chat( ply, "Turrets: " .. ply:GetNWInt( "con_turrets", 0 ) .. "/" .. CON.GetConfig( "MaxTurretsPerPlayer", 2 ) )
	end
end

end -- SERVER

if CLIENT then

local ghostModel = nil

local function clearGhost()
	if IsValid( ghostModel ) then
		ghostModel:Remove()
	end
	ghostModel = nil
end

function SWEP:Holster()
	clearGhost()
	return true
end

function SWEP:OnRemove()
	clearGhost()
end

-- Client-only translucent placement preview; never networked or drawn for
-- other players. Matches the server PrimaryAttack trace and spawn offset.
hook.Add( "PostDrawTranslucentRenderables", "contention_turret_preview", function( bDepth, bSkybox )
	if bDepth or bSkybox then return end
	local lp = LocalPlayer()
	if not IsValid( lp ) or not lp:Alive() or lp:InVehicle() or lp:GetNWBool( "con_editing", false ) then
		clearGhost()
		return
	end
	local wep = lp:GetActiveWeapon()
	if not IsValid( wep ) or wep:GetClass() ~= "contention_turret_kit" then
		clearGhost()
		return
	end

	local shoot = lp:GetShootPos()
	local tr = util.TraceLine( {
		start = shoot,
		endpos = shoot + lp:GetAimVector() * PLACE_RANGE,
		filter = lp,
		mask = MASK_SOLID,
	} )
	if not tr or not tr.Hit then
		return
	end

	if not IsValid( ghostModel ) then
		ghostModel = ClientsideModel( TURRET_MODEL, RENDERGROUP_TRANSLUCENT )
		if not IsValid( ghostModel ) then return end
		ghostModel:SetNoDraw( true )
		if ghostModel.SetRenderMode and RENDERMODE_TRANSALPHA then
			ghostModel:SetRenderMode( RENDERMODE_TRANSALPHA )
		end
	end

	local limit = CON and CON.GetConfig and CON.GetConfig( "MaxTurretsPerPlayer", 2 ) or 2
	local canPlace = lp:GetNWInt( "con_turrets", 0 ) < limit
	ghostModel:SetPos( tr.HitPos + tr.HitNormal * 2 )
	ghostModel:SetAngles( Angle( 0, lp:GetAngles().yaw, 0 ) )
	if ghostModel.SetupBones then ghostModel:SetupBones() end

	if render and render.SetColorModulation and render.SetBlend then
		if canPlace then
			render.SetColorModulation( 0.35, 0.95, 1.0 )
		else
			render.SetColorModulation( 1.0, 0.3, 0.3 )
		end
		render.SetBlend( 0.45 )
		ghostModel:DrawModel()
		render.SetBlend( 1 )
		render.SetColorModulation( 1, 1, 1 )
	else
		ghostModel:DrawModel()
	end
end )

end -- CLIENT
