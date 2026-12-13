AddCSLuaFile()

-- Combine-only Support: thrown smoke grenade. The grenade marks the call
-- point with a rising marker plume; the gunship follows the marker down and
-- arrives ten seconds after the smoke pops. Consumed when thrown.

SWEP.PrintName = "Gunship Call"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.Slot = 2
SWEP.SlotPos = 3
SWEP.AdminOnly = false
SWEP.HoldType = "grenade"
SWEP.ViewModel = "models/weapons/cstrike/c_eq_smokegrenade.mdl"
SWEP.UseHands = true
SWEP.WorldModel = "models/weapons/w_eq_smokegrenade.mdl"

local THROW_SPEED = 900

function SWEP:Initialize()
	CON.KitInit( self )
end

function SWEP:Deploy()
	return CON.KitDeploy( self )
end

function SWEP:PrimaryAttack()
	-- Override weapon_base in both realms. Only the server creates the grenade.
	if CLIENT then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + 1.2 )

	if not CON.RequireTeam( ply, CON.TEAM_COMBINE, "This gear is Combine-only." ) then return end
	if CON.SummonAllowed and not CON.SummonAllowed( ply ) then return end

	local already = false
	for _, entry in ipairs( CON.AirSupport.active ) do
		local ent = entry.ent
		if IsValid( ent ) and ent.GetNWEntity and ent:GetNWEntity( "con_caller" ) == ply then already = true end
	end
	if already then
		CON.Chat( ply, "Air support already on station." )
		return
	end
	-- Bots share one gunship per team and wait out a cooldown after the last
	-- one is destroyed or leaves (build 243 report: bots called two at once).
	if ply.IsBot and ply:IsBot() and CON.AirSupport.BotCanCall then
		if not CON.AirSupport.BotCanCall( ply:Team() ) then return end
		CON.AirSupport.ReserveCall( ply:Team() )
	end

	local smoke = ents.Create( "contention_smoke_grenade" )
	if not IsValid( smoke ) then return end

	smoke:SetPos( ply:GetShootPos() + ply:GetAimVector() * 20 )
	smoke:SetAngles( Angle( 0, 0, 0 ) )
	smoke:SetOwner( ply )
	smoke:SetNWEntity( "con_owner", ply )
	smoke:SetNWInt( "con_team", ply:Team() )
	smoke:Spawn()
	smoke:Activate()
	smoke:SetCollisionGroup( COLLISION_GROUP_PROJECTILE )

	local phys = smoke:GetPhysicsObject()
	if not IsValid( phys ) then
		smoke:Remove()
		return
	end

	self:SendWeaponAnim( ACT_VM_THROW )
	if CON.ShootAnim then CON.ShootAnim( ply ) end
	phys:Wake()
	phys:SetVelocity( ply:GetAimVector() * THROW_SPEED + ply:GetVelocity() )

	-- The gunship call keeps its own skyshield request instead of borrowing
	-- the frag-grenade throw pool. The smoke entity suppresses the duplicate
	-- request when the delayed gunship finally deploys.
	if CON.AirSupport and CON.AirSupport.PlayCallVoice then
		CON.AirSupport.PlayCallVoice( ply )
	end
	ply:StripWeapon( "contention_gunship_smoke" )
end
