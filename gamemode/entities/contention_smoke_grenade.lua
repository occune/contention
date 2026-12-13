-- Combine support marker. The gunship call and the headcrab shell weapons
-- throw this grenade. On impact it settles, emits a rising grey smoke plume
-- with a small orange flare at the canister, and calls the support to that
-- point: the gunship arrives ten seconds after the smoke starts, the
-- headcrab shell after `HeadcrabSmokeLandingDelay` seconds. The thrower sets
-- the call kind in the `con_smoke_call` network string ("gunship" default).

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Gunship Smoke"
ENT.Spawnable = false

if SERVER then

-- Pick a stable flow direction for the plume. The marker jet is a rising
-- column, not a ground-hugging spray: on a floor it leans steeply upward in
-- a random direction, and on a wall it climbs the surface.
local function chooseSmokeDirection( normal )
	local n = normal or Vector( 0, 0, 1 )
	local yaw
	if math.abs( n.z ) > 0.7 then
		yaw = math.Rand( 0, math.pi * 2 )
	else
		yaw = math.atan2( n.x, -n.y )
		if math.Rand( 0, 1 ) < 0.5 then yaw = yaw + math.pi end
	end
	local horizontal = 0.82
	local lift = 0.72
	local dir = Vector(
		math.cos( yaw ) * horizontal + n.x * 0.18,
		math.sin( yaw ) * horizontal + n.y * 0.18,
		lift + n.z * 0.24
	)
	local len = math.sqrt( dir.x * dir.x + dir.y * dir.y + dir.z * dir.z )
	if len < 0.0001 then return Vector( 0.7, 0, 0.72 ) end
	return Vector( dir.x / len, dir.y / len, dir.z / len )
end

function ENT:Initialize()
	self:SetModel( "models/weapons/w_eq_smokegrenade_thrown.mdl" )
	self:PhysicsInit( SOLID_VPHYSICS )
	self:SetMoveType( MOVETYPE_VPHYSICS )
	self:SetSolid( SOLID_VPHYSICS )
	self:SetCollisionGroup( COLLISION_GROUP_PROJECTILE )

	local phys = self:GetPhysicsObject()
	if IsValid( phys ) then
		phys:SetMass( 2 )
		phys:Wake()
	end

	self.armTime = CurTime() + 0.15
	self.expireAt = CurTime() + 10
	self:SetNWBool( "con_smoking", false )
	self:NextThink( CurTime() + 0.25 )
end

function ENT:StartSmoke( pos )
	local owner = self:GetOwner()
	if not IsValid( owner ) then owner = self:GetNWEntity( "con_owner" ) end
	-- A team switch during the throw must not hand the gunship to the other
	-- team; the marker still burns, but the call is cancelled.
	if IsValid( owner ) and CON.TEAM_COMBINE and owner.Team and owner:Team() ~= CON.TEAM_COMBINE then
		owner = nil
	end
	local duration = CON.GetConfig( "GunshipSmokeDuration", 30 )

	self.smokeEnds = CurTime() + duration
	self:SetNWFloat( "con_smoke_end", self.smokeEnds )
	self:SetNWBool( "con_smoking", true )

	self:EmitSound( "weapons/smokegrenade/sg_explode.wav", 80, 100 )

	-- Both calls come down from above: a marker under a roof cancels the
	-- call and hands the gadget back (build 247).
	local call = self:GetNWString( "con_smoke_call", "gunship" )
	if IsValid( owner ) and CON.OpenSkyAbove then
		local need = call == "headcrab" and CON.SKY_CLEAR_SHELL or CON.SKY_CLEAR_GUNSHIP
		local badSite = owner.IsBot and owner:IsBot() and CON.Bots and CON.Bots.StrikeSiteValid
			and not CON.Bots.StrikeSiteValid( owner, pos )
		if badSite or not CON.OpenSkyAbove( pos, need ) then
			local refund = call == "headcrab" and "contention_headcrab_shell" or "contention_gunship_smoke"
			if CON.AirSupport and CON.AirSupport.reservedUntil and call ~= "headcrab" then
				CON.AirSupport.reservedUntil[ owner:Team() ] = 0
			end
			if not badSite then
				CON.Chat( owner, "No open sky over the smoke - the call is cancelled. Throw it into the open." )
			end
			if owner:Alive() and not owner:HasWeapon( refund ) then owner:Give( refund ) end
			self.smokeEnds = CurTime() + 4
			self:SetNWFloat( "con_smoke_end", self.smokeEnds )
			return
		end
	end

	if call == "headcrab" then
		if IsValid( owner ) and CON.Swarm and CON.Swarm.SpawnShell then
			local delay = CON.GetConfig( "HeadcrabSmokeLandingDelay", 6 )
			local marker = Vector( pos.x, pos.y, pos.z )
			timer.Simple( delay, function()
				if not IsValid( owner ) or ( owner.Team and owner:Team() ~= CON.TEAM_COMBINE ) then return end
				CON.Swarm.SpawnShell( owner, marker )
			end )
			if CON.Bots and CON.Bots.SupportAction then
				CON.Bots.SupportAction( owner, "headcrab", pos )
			end
		end
		return
	end

	if IsValid( owner ) and CON.AirSupport and CON.AirSupport.SpawnGunship then
		local delay = CON.GetConfig( "GunshipSmokeLandingDelay", 10 )
		-- The throw already played the caller's skyshield request.
		CON.AirSupport.SpawnGunship( owner, pos, delay, true )
		if CON.Bots and CON.Bots.SupportAction then
			CON.Bots.SupportAction( owner, "gunship", pos )
		end
	end
end

function ENT:Settle( hitPos, hitNormal )
	self.landed = true
	local pos = hitPos or self:GetPos()
	if hitNormal then pos = pos + hitNormal * 3 end

	self:SetPos( pos )
	-- Freeze the canister in place but keep the prop itself. Destroying the
	-- physics body made the marker vanish as soon as it landed; the canister
	-- must stay visible for the whole smoke duration.
	local phys = self:GetPhysicsObject()
	if IsValid( phys ) then
		phys:EnableMotion( false )
		phys:Sleep()
	end
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_NONE )
	self:SetCollisionGroup( COLLISION_GROUP_NONE )

	-- Share the trail axis with every client so the plume looks the same for
	-- everyone. The fallback in the client emitter covers late network data.
	local normal = hitNormal or Vector( 0, 0, 1 )
	self:SetNWVector( "con_smoke_normal", normal )
	self:SetNWVector( "con_smoke_dir", chooseSmokeDirection( normal ) )

	-- The marker must not bury itself in the surface; keep the canister just
	-- clear of props so the smoke column starts at the impact point.
	self:StartSmoke( pos )
end

function ENT:PhysicsCollide( data, phys )
	if not SERVER or self.landed or CurTime() < self.armTime then return end
	local owner = self:GetOwner()
	if IsValid( owner ) and data.HitEntity == owner then return end

	self.landed = true
	local hitPos = data.HitPos
	local hitNormal = data.HitNormal
	-- Do not move a physics entity from inside a collision callback.
	timer.Simple( 0, function()
		if IsValid( self ) and not self.smokeEnds then
			self:Settle( hitPos, hitNormal )
		end
	end )
end

function ENT:Think()
	if self.smokeEnds then
		if CurTime() >= self.smokeEnds then
			self:Remove()
			return
		end
	elseif self.expireAt and CurTime() >= self.expireAt then
		self:Remove()
		return
	end

	self:NextThink( CurTime() + 0.25 )
	return true
end

end -- SERVER

if CLIENT then

function ENT:Initialize()
	self:NextThink( CurTime() + 0.1 )
end

local SMOKE_MODEL = "particle/particle_smokegrenade"
-- UnlitGeneric additive glow. The SpriteCard variant needs shader data the
-- old ParticleEmitter does not supply and can render stretched vertices.
local GLOW_MODEL = "particle/particle_glow_05_addnofog"

local function finite( n )
	return type( n ) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function normalize( v )
	if not v or not finite( v.x ) or not finite( v.y ) or not finite( v.z ) then
		return Vector( 1, 0, 0 )
	end
	local len = math.sqrt( v.x * v.x + v.y * v.y + v.z * v.z )
	if not finite( len ) or len < 0.0001 then return Vector( 1, 0, 0 ) end
	return Vector( v.x / len, v.y / len, v.z / len )
end

-- The server picks the plume axis on impact so every client sees the same
-- column. Before that value arrives, derive a stable direction from the
-- entity index instead of letting the stream flip between frames.
local function readSmokeBasis( self )
	local dir = self.GetNWVector and self:GetNWVector( "con_smoke_dir" ) or nil
	if not dir or ( dir.x == 0 and dir.y == 0 and dir.z == 0 ) then
		local seed = ( self.EntIndex and self:EntIndex() ) or 0
		local yaw = seed * 2.39996323
		dir = Vector( math.cos( yaw ) * 0.82, math.sin( yaw ) * 0.82, 0.72 )
	end
	local normal = self.GetNWVector and self:GetNWVector( "con_smoke_normal" ) or nil
	if not normal or ( normal.x == 0 and normal.y == 0 and normal.z == 0 ) then
		normal = Vector( 0, 0, 1 )
	end
	return normalize( dir ), normalize( normal )
end

local TRAIL_LENGTH = 260

-- The smooth trail from the first marker pass: small, fast, unlit particles
-- placed along the flow axis so the plume reads as a narrow ribbon instead of
-- a chain of rough puffs. A slight upward curve at the tip follows buoyancy.
local function addTrail( emitter, pos, dir, normal, count )
	for i = 1, count do
		local distance = math.Rand( 0, TRAIL_LENGTH )
		local away = distance / TRAIL_LENGTH
		local spread = 1.5 + distance * 0.05
		local curve = away * away * 70
		local offset = Vector(
			dir.x * distance + normal.x * math.Rand( 1, 4 ) + math.Rand( -spread, spread ),
			dir.y * distance + normal.y * math.Rand( 1, 4 ) + math.Rand( -spread, spread ),
			dir.z * distance + normal.z * math.Rand( 1, 4 ) + curve + math.Rand( -spread * 0.3, spread * 0.6 )
		)
		local particle = emitter:Add( SMOKE_MODEL, pos + offset )
		if particle then
			local shade = math.random( 190, 240 )
			local speed = math.Rand( 60, 140 )
			particle:SetColor( shade, math.floor( shade * 0.96 ), math.floor( shade * 0.9 ) )
			particle:SetStartAlpha( math.max( 60, math.Rand( 120, 180 ) - away * 40 ) )
			particle:SetEndAlpha( 0 )
			particle:SetStartSize( 4 + away * 3 + math.Rand( -1, 1 ) )
			particle:SetEndSize( 18 + away * 12 + math.Rand( -2, 2 ) )
			particle:SetDieTime( math.Rand( 0.8, 1.3 ) )
			particle:SetVelocity( Vector(
				dir.x * speed + math.Rand( -12, 12 ),
				dir.y * speed + math.Rand( -12, 12 ),
				dir.z * speed + math.Rand( 4, 16 )
			) )
			-- Keep the sprite square. Leaving the length at the particle
			-- default lets the renderer stretch the quad along its velocity.
			particle:SetStartLength( 0 )
			particle:SetEndLength( 0 )
			particle:SetAirResistance( 12 )
			particle:SetGravity( Vector( 0, 0, math.Rand( 8, 16 ) ) )
			particle:SetRoll( math.Rand( -180, 180 ) )
			particle:SetRollDelta( math.Rand( -0.6, 0.6 ) )
			particle:SetCollide( false )
			particle:SetLighting( false )
		end
	end
end

-- The little white-hot flare at the canister mouth. Keep it short-lived so
-- it reads as a nozzle spark rather than another smoke body.
local function addGlow( emitter, pos, dir, count )
	for i = 1, count do
		local offset = Vector( math.Rand( -1.5, 1.5 ), math.Rand( -1.5, 1.5 ), math.Rand( -1, 2 ) )
		local particle = emitter:Add( GLOW_MODEL, pos + offset )
		if particle then
			particle:SetColor( 255, math.random( 185, 225 ), math.random( 110, 160 ) )
			particle:SetStartAlpha( 230 )
			particle:SetEndAlpha( 0 )
			particle:SetStartSize( math.Rand( 2.5, 4.5 ) )
			particle:SetEndSize( 0 )
			particle:SetDieTime( math.Rand( 0.14, 0.3 ) )
			particle:SetVelocity( Vector(
				dir.x * math.Rand( 25, 80 ) + math.Rand( -18, 18 ),
				dir.y * math.Rand( 25, 80 ) + math.Rand( -18, 18 ),
				math.Rand( 0, 28 )
			) )
			particle:SetStartLength( 0 )
			particle:SetEndLength( 0 )
			particle:SetAirResistance( 45 )
			particle:SetGravity( Vector( 0, 0, 0 ) )
			particle:SetCollide( false )
			particle:SetLighting( false )
		end
	end
end

function ENT:Think()
	if not self:GetNWBool( "con_smoking" ) then
		self:NextThink( CurTime() + 0.1 )
		return true
	end

	local ends = self:GetNWFloat( "con_smoke_end", 0 )
	if ends > 0 and CurTime() >= ends then
		self:NextThink( CurTime() + 0.5 )
		return true
	end

	local dir, normal = readSmokeBasis( self )
	local base = self:GetPos()
	if not ( base and finite( base.x ) and finite( base.y ) and finite( base.z ) ) then
		self:NextThink( CurTime() + 0.1 )
		return true
	end
	local origin = Vector(
		base.x + normal.x * 3 + dir.x * 4,
		base.y + normal.y * 3 + dir.y * 4,
		base.z + normal.z * 3 + dir.z * 4
	)

	local emitter = ParticleEmitter( origin )
	if not emitter then
		self:NextThink( CurTime() + 0.04 )
		return true
	end

	local first = not self.smokeBurst
	self.smokeBurst = true
	self.smokeTick = ( self.smokeTick or 0 ) + 1

	addTrail( emitter, origin, dir, normal, first and 20 or 4 )
	if first or self.smokeTick % 3 == 0 then
		addGlow( emitter, origin, dir, first and 3 or 1 )
	end
	emitter:Finish()

	self:NextThink( CurTime() + 0.04 )
	return true
end

end -- CLIENT
