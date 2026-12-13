AddCSLuaFile()

-- Combine-only Support: thrown smoke grenade that marks a headcrab shell
-- strike, the same marker the gunship call uses (`contention_smoke_grenade`
-- with `con_smoke_call` "headcrab"). The shell lands on the smoke a few
-- seconds after it pops; the crabs climb out of the landed shell (loyal to
-- the Combine for the loyalty window, then hostile to everyone). Consumed
-- when thrown.

SWEP.PrintName = "Headcrab Shell"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.ContentionGadget = true
SWEP.Slot = 2
SWEP.SlotPos = 4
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

	-- Refuse before the throw while the swarm cap is full; the weapon stays.
	if CON.Swarm and CON.Swarm.Saturated and CON.Swarm.Saturated() then
		CON.Chat( ply, "Shell swarm saturated - wait for the crabs to die off." )
		return
	end

	local smoke = ents.Create( "contention_smoke_grenade" )
	if not IsValid( smoke ) then return end

	smoke:SetPos( ply:GetShootPos() + ply:GetAimVector() * 20 )
	smoke:SetAngles( Angle( 0, 0, 0 ) )
	smoke:SetOwner( ply )
	smoke:SetNWEntity( "con_owner", ply )
	smoke:SetNWInt( "con_team", ply:Team() )
	smoke:SetNWString( "con_smoke_call", "headcrab" )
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

	if CON.VoiceEvent then CON.VoiceEvent( ply, "pod" ) end
	ply:StripWeapon( "contention_headcrab_shell" )
end
