AddCSLuaFile()

-- Resistance Support throws bugbait. A successful impact summons a group;
-- the item remains available if projectile creation or summoning fails.
SWEP.PrintName = "Bugbait"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.Slot = 2
SWEP.SlotPos = 5
SWEP.AdminOnly = false
SWEP.HoldType = "grenade"
SWEP.ViewModel = "models/weapons/c_bugbait.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_bugbait.mdl"

function SWEP:Initialize()
	CON.KitInit( self )
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

local THROW_SPEED = 900
local PROJECTILE_LIFETIME = 10

function SWEP:PrimaryAttack()
	-- Override weapon_base in both realms. Only the server creates the bait.
	if CLIENT then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() or self.conBugbaitInFlight then return end
	self:SetNextPrimaryFire( CurTime() + 1.2 )
	if not CON.RequireTeam( ply, CON.TEAM_RESISTANCE, "This gear is Resistance-only." ) then return end
	if CON.SummonAllowed and not CON.SummonAllowed( ply ) then return end

	local bait = ents.Create( "prop_physics" )
	if not IsValid( bait ) then return end
	bait:SetModel( "models/weapons/w_bugbait.mdl" )
	bait:SetPos( ply:GetShootPos() + ply:GetAimVector() * 24 )
	bait:SetOwner( ply )
	bait:Spawn()
	bait:PhysicsInitSphere( 4, "flesh" )
	bait:SetMoveType( MOVETYPE_VPHYSICS )
	bait:SetSolid( SOLID_VPHYSICS )
	bait:SetCollisionGroup( COLLISION_GROUP_PROJECTILE )
	local physics = bait:GetPhysicsObject()
	if not IsValid( physics ) then bait:Remove(); return end

	self.conBugbaitInFlight = true
	local resolved = false
	local function finish( position )
		if resolved then return end
		resolved = true
		if IsValid( bait ) then bait:Remove() end
		if not IsValid( self ) then return end
		self.conBugbaitInFlight = false
		if not position or not IsValid( ply ) or ply:Team() ~= CON.TEAM_RESISTANCE then return end
		-- A bot's bait that landed somewhere pointless (its own base, a held
		-- point with no enemy near) is not spent.
		if ply.IsBot and ply:IsBot() and CON.Bots and CON.Bots.StrikeSiteValid
			and not CON.Bots.StrikeSiteValid( ply, position ) then return end
		if CON.AntlionSupport.Summon( ply, position ) then
			if CON.Bots and CON.Bots.SupportAction then
				CON.Bots.SupportAction( ply, "antlion", position )
			end
			ply:StripWeapon( "contention_antlion_pheromone" )
		end
	end
	local impactQueued = false
	bait:AddCallback( "PhysicsCollide", function( _, data )
		if data.HitEntity == ply or impactQueued or resolved then return end
		impactQueued = true
		local position = data.HitPos
		-- Do not remove physics entities from inside a collision callback.
		timer.Simple( 0, function() finish( position ) end )
	end )
	timer.Simple( PROJECTILE_LIFETIME, function() finish() end )
	physics:Wake()
	physics:SetVelocity( ply:GetAimVector() * THROW_SPEED + ply:GetVelocity() )
	self:SendWeaponAnim( ACT_VM_THROW )
end
