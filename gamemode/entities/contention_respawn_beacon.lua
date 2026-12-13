-- Sniper respawn beacon: temporary friendly spawn point, destructible.
-- Players and vehicles pass through it (known issue 12). It is a spawn
-- marker, not a collision hazard. It stays trace-hit, so players can shoot
-- it down.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Respawn Beacon"
ENT.Spawnable = false

if SERVER then

-- A deployed beacon plays generic radio chatter so both teams can hear where
-- it stands. HL2's prison radio clips (hl2_sound_misc) play one after another
-- with a short gap, which loops the chatter for the beacon's whole life.
ENT.ChatterSounds = {}
for i = 1, 15 do
	ENT.ChatterSounds[ i ] = "ambient/levels/prison/radio_random" .. i .. ".wav"
end
ENT.ChatterLevel = 70
ENT.ChatterGap = { 0.4, 1.5 }

function ENT:PlayChatter()
	local list = self.ChatterSounds
	local index = math.random( #list )
	if index == self.chatterIndex and #list > 1 then index = index % #list + 1 end
	self.chatterIndex = index
	local path = list[ index ]
	self.chatterSound = path
	self:EmitSound( path, self.ChatterLevel, math.random( 97, 103 ), 0.8, CHAN_VOICE )
	local length = SoundDuration and SoundDuration( path ) or 0
	if not length or length <= 0 then length = 4 end
	self.nextChatter = CurTime() + length + math.Rand( self.ChatterGap[ 1 ], self.ChatterGap[ 2 ] )
end

function ENT:StopChatter()
	if self.chatterSound then
		self:StopSound( self.chatterSound )
		self.chatterSound = nil
	end
	self.nextChatter = nil
end

function ENT:Initialize()
	-- The deployed beacon is the same citizen radio the kit carries. The
	-- old invisible cube plus team-colored beam marker is retired.
	self:SetModel( "models/props_lab/citizenradio.mdl" )
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_BBOX )
	self:DrawShadow( false )

	self:SetNWInt( "con_owner", 0 )
	self:SetNWInt( "con_squad", 0 )

	self.health = CON.GetConfig( "BeaconHealth", 120 )
	self.lifeEnds = CurTime() + CON.GetConfig( "BeaconLifetime", 180 )

	self:PhysicsInitBox( Vector( -16, -16, -2 ), Vector( 16, 16, 40 ) )
	self:SetCollisionBounds( Vector( -16, -16, -2 ), Vector( 16, 16, 40 ) )

	-- Pass-through (known issue 12): this cube used to block players and
	-- vehicles. COLLISION_GROUP_WEAPON keeps it solid to the world and
	-- hittable by weapon traces (it stays destructible), while players and
	-- vehicles no longer collide with it.
	self:SetCollisionGroup( COLLISION_GROUP_WEAPON )
end

function ENT:SetupForPlayer( placer )
	local teamId = IsValid( placer ) and placer:Team() or 0
	local squadId = ( IsValid( placer ) and placer.GetNWInt ) and placer:GetNWInt( "con_squad", 0 ) or 0
	self:SetNWInt( "con_owner", teamId )
	self:SetNWInt( "con_squad", squadId )
	self:SetNWEntity( "con_placer", placer )
	if IsValid( placer ) then
		local audience = squadId > 0 and "Your squad" or "Your team"
		CON.Chat( placer, "Respawn beacon deployed. " .. audience .. " can spawn here until it is destroyed." )
	end
	self:PlayChatter()
	if CON.BroadcastSpawnList then CON.BroadcastSpawnList() end
end

function ENT:OnRemove()
	self:StopChatter()
	-- Refresh deploy lists after removal on the next frame so IsValid(self)
	-- is already false when GetSpawnablesForPlayer scans entities.
	if CON.BroadcastSpawnList then
		timer.Simple( 0, function()
			if CON.BroadcastSpawnList then CON.BroadcastSpawnList() end
		end )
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
	if self.nextChatter and CurTime() >= self.nextChatter then
		self:PlayChatter()
	end
	self:NextThink( CurTime() + 0.25 )
	return true
end

end -- SERVER
