-- Sniper respawn beacon: temporary friendly spawn point, destructible.
-- Players and vehicles pass through it (quirk #12) - it is a spawn
-- marker, not a bump hazard; it stays trace-hit so it can be shot down.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Respawn Beacon"
ENT.Spawnable = false

if SERVER then

function ENT:Initialize()
	self:SetModel( "models/hunter/blocks/cube025x025x025.mdl" )
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_BBOX )
	self:SetNoDraw( true )
	self:DrawShadow( false )

	self:SetNWInt( "con_owner", 0 )

	self.health = CON.GetConfig( "BeaconHealth", 120 )
	self.lifeEnds = CurTime() + CON.GetConfig( "BeaconLifetime", 180 )

	self:PhysicsInitBox( Vector( -16, -16, -2 ), Vector( 16, 16, 40 ) )
	self:SetCollisionBounds( Vector( -16, -16, -2 ), Vector( 16, 16, 40 ) )

	-- pass-through (quirk #12): this cube used to block players and
	-- vehicles physically. COLLISION_GROUP_WEAPON keeps it solid to the
	-- world and hittable by weapon traces (stays destructible), while
	-- players and vehicles no longer collide with it at all.
	self:SetCollisionGroup( COLLISION_GROUP_WEAPON )
end

function ENT:SetupForPlayer( placer )
	self:SetNWInt( "con_owner", IsValid( placer ) and placer:Team() or 0 )
	self:SetNWEntity( "con_placer", placer )
	if IsValid( placer ) then
		CON.Chat( placer, "Respawn beacon deployed. Your team can spawn here until it is destroyed." )
	end
end

function ENT:OnTakeDamage( dmginfo )
	self.health = self.health - dmginfo:GetDamage()
	if self.health <= 0 then
		local fx = EffectData()
		fx:SetOrigin( self:GetPos() + Vector( 0, 0, 20 ) )
		util.Effect( "Explosion", fx )
		self:Remove()
	end
	return true
end

function ENT:Think()
	if CurTime() >= self.lifeEnds then
		if IsValid( self:GetNWEntity( "con_placer" ) ) then
			CON.Chat( self:GetNWEntity( "con_placer" ), "Your respawn beacon expired." )
		end
		self:Remove()
		return
	end
	self:NextThink( CurTime() + 0.5 )
	return true
end

end -- SERVER
