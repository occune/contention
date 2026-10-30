-- Support class auto-turret. Destructible, team-filtered, expires optionally.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Auto Turret"
ENT.Spawnable = false

if SERVER then

local RANGE = 1100
local FIRE_RATE = 0.16
local DAMAGE = 11

function ENT:Initialize()
	-- the HL2 combine floor turret, not the rollermine ball (live-tester
	-- report: "the turret must have the actual turret model"); model path
	-- verified against the installed HL2 content
	self:SetModel( "models/combine_turrets/floor_turret.mdl" )
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_BBOX )
	self:DrawShadow( true )

	self.fireAt = 0
	self.aimVec = Vector( 1, 0, 0 )
	self.dieAt = 0
	self.owner = nil

	if CON.GetConfig( "TurretLifetime", 240 ) > 0 then
		self.dieAt = CurTime() + CON.GetConfig( "TurretLifetime", 240 )
	end

	self:SetName( "" )
end

function ENT:SetupForPlayer( placer )
	self.owner = placer
	self:SetNWInt( "con_owner", IsValid( placer ) and placer:Team() or 0 )
	self:SetNWEntity( "con_placer", placer )
	self:SetNWFloat( "con_hp", 350 )
	self.health = 350
end

function ENT:TakeDamageAmount( dmg )
	self.health = ( self.health or 350 ) - dmg
	self:SetNWFloat( "con_hp", math.max( self.health, 0 ) )
	if self.health <= 0 then self:Explode() end
end

function ENT:OnTakeDamage( dmginfo )
	self:TakeDamageAmount( dmginfo:GetDamage() )
	return true
end

function ENT:Explode()
	CON.Explosion( self:GetPos(), 240, 90, self, self )
	if IsValid( self:GetNWEntity( "con_placer" ) ) then
		local placer = self:GetNWEntity( "con_placer" )
		placer:SetNWInt( "con_turrets", math.max( 0, placer:GetNWInt( "con_turrets", 0 ) - 1 ) )
	end
	self:Remove()
end

function ENT:Think()
	if self.dieAt > 0 and CurTime() >= self.dieAt then
		self:Remove()
		return
	end

	local myTeam = self:GetNWInt( "con_owner", 0 )
	local best, bestDist = nil, RANGE
	local eyes = self:GetPos() + Vector( 0, 0, 26 )

	for _, ply in ipairs( player.GetAll() ) do
		if ply:Alive() and ply:Team() ~= myTeam and CON.IsCombatTeam( ply:Team() ) then
			local targetPos
			if ply:InVehicle() and IsValid( ply:GetVehicle() ) then targetPos = ply:GetVehicle():GetPos() else targetPos = ply:WorldSpaceCenter() end
			local d = eyes:Distance( targetPos )
			if d < bestDist then
				local tr = util.TraceLine( { start = eyes, endpos = targetPos, filter = self, mask = MASK_BLOCKLOS } )
				if not tr.Hit then
					best, bestDist = ply, d
				end
			end
		end
	end

	if not best then
		-- shoot vehicles too
		for veh, st in pairs( CON.Vehicles.Live ) do
			if IsValid( veh ) and veh:GetNWInt( "con_owner", 0 ) ~= myTeam then
				local d = eyes:Distance( veh:WorldSpaceCenter() )
				if d < bestDist then
					local tr = util.TraceLine( { start = eyes, endpos = veh:WorldSpaceCenter(), filter = self, mask = MASK_BLOCKLOS } )
					if not tr.Hit then best, bestDist = veh, d end
				end
			end
		end
	end

	if IsValid( best ) then
		local targetPos = best:IsPlayer() and ( best:InVehicle() and best:GetVehicle():GetPos() or best:WorldSpaceCenter() ) or best:WorldSpaceCenter()
		self.aimVec = LerpVector( 0.5, self.aimVec, ( targetPos - eyes ):GetNormalized() )

		if CurTime() >= self.fireAt then
			self.fireAt = CurTime() + FIRE_RATE
			local src = eyes + self.aimVec * 18
			local spread = VectorRand() * 2.6
			local tr = util.TraceLine( { start = src, endpos = src + ( self.aimVec + spread * 0.02 ):GetNormalized() * bestDist + 60, filter = self, mask = MASK_SHOT } )

			CON.FXBeam( src, tr.HitPos, Color( 255, 120, 60 ), 0.2 )
			self:EmitSound( "Weapon_SMG1.NPC_Single", 85, math.random( 92, 108 ) )

			if IsValid( tr.Entity ) and not tr.HitWorld then
				CON.Damage( tr.Entity, DAMAGE, self, self, DMG_BULLET )
			end
		end
	end

	self:NextThink( CurTime() + 0.1 )
	return true
end

end -- SERVER
