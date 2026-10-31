AddCSLuaFile()

-- Combine APC: two seated Combo vehicle (driver + gunner with a mounted gun).
-- Arcade hover-tank movement. Health handled by sv_vehicles via con_vehtype.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Combine APC"
ENT.Author = "contention"
ENT.Spawnable = false
ENT.AdminOnly = false

ENT.Model = "models/combine_apc.mdl"

if SERVER then

local RIDE_HEIGHT = 46
local MAX_SPEED = 240

function ENT:Initialize()
	local model = self.Model or "models/combine_apc.mdl"
	-- self.Model (not the global ENT) : the loader nils ENT after registration,
	-- so methods can only reach class fields through the instance itself.
	if not util.IsValidModel( model ) then
		self:SetModel( "models/hunter/plates/plate2x3.mdl" )
	else
		self:SetModel( model )
	end

	self:SetHealth( 200 ) -- cosmetic; real HP lives in CON.Vehicles.Live

	local ok = self:PhysicsInit( SOLID_VPHYSICS )
	if not ok then
		self:PhysicsInitBox( Vector( -110, -60, -12 ), Vector( 110, 60, 95 ) )
	end
	self:SetSolid( SOLID_VPHYSICS )
	self:SetMoveType( MOVETYPE_VPHYSICS )
	self:SetUseType( SIMPLE_USE )

	local phys = self:GetPhysicsObject()
	if IsValid( phys ) then
		phys:SetMass( 3000 )
		phys:EnableDrag( true )
		phys:EnableGravity( true )
		phys:Wake()
	end

	self.aimYaw = self:GetAngles().yaw
	self.hullMins = Vector( -110, -60, -12 )
	self.hullMaxs = Vector( 110, 60, 95 )
	self:SetNWFloat( "con_seatnum", 0 )

	timer.Simple( 0.1, function()
		if IsValid( self ) then self:CreateSeats() end
	end )
end

function ENT:CreateSeats()
	if not IsValid( self ) then return end
	self.seats = {}
	local fwd = self:GetForward()
	local right = self:GetRight()
	local angle = self:GetAngles()

	-- driver: front left hull, gunner: top turret
	local spots = {
		{ pos = self:GetPos() + right * 24 + fwd * 55 + Vector( 0, 0, 45 ), role = "pilot" },
		{ pos = self:GetPos() + Vector( 0, 0, 78 ), role = "gunner" },
	}

	for i, spot in ipairs( spots ) do
		local pod = ents.Create( "prop_vehicle_prisoner_pod" )
		if IsValid( pod ) then
			pod:SetKeyValue( "vehiclescript", "scripts/vehicles/prisoner_pod.txt" )
			pod:SetModel( "models/vehicles/prisoner_pod_inner.mdl" )
			pod:SetPos( spot.pos )
			pod:SetAngles( angle )
			pod:Spawn()
			pod:Fire( "Unlock", "", 0 ) -- belt and braces: Lua-spawned vehicles can come up locked
			pod:SetParent( self )
			pod:SetNWString( "con_role", spot.role )
			pod:SetNWEntity( "con_vehicle", self )
			pod:SetNWFloat( "con_seatnum", i )
			table.insert( self.seats, pod )
		end
	end
end

function ENT:GetSeat( role )
	if not self.seats then return nil end
	for _, pod in ipairs( self.seats ) do
		if IsValid( pod ) and pod:GetNWString( "con_role" ) == role then return pod end
	end
	return nil
end

-- Seat routing from the HULL. The pods sit INSIDE the hull volume (buried
-- behind the body model), so the engine's range-based mount can never reach
-- them and pressing E on the visually-obvious APC did nothing (live
-- report: "vehicles do spawn but i can't seem to enter them"): route USE on
-- the body into a free seat through a direct Lua mount.
function ENT:Use( activator )
	if not CON.IsPlayer( activator ) or not activator:Alive() then return end
	if activator:InVehicle() then return end
	if not CON.Vehicles.IsLive( self ) then return end -- exploding hull

	if not self.seats then
		CON.Chat( activator, "Seats still building - try again in a second." )
		return
	end
	local pod = self:GetSeat( "pilot" )
	if not IsValid( pod ) or IsValid( pod:GetDriver() ) then
		pod = self:GetSeat( "gunner" )
	end
	if not IsValid( pod ) or IsValid( pod:GetDriver() ) then
		CON.Chat( activator, "Vehicle full - every seat is taken." )
		return
	end
	activator:EnterVehicle( pod )
end

function ENT:Think()
	local dt = FrameTime()
	if dt == 0 then return end
	if not self.seats then return end

	local pilotPod = self:GetSeat( "pilot" )
	local gunnerPod = self:GetSeat( "gunner" )
	local pilot = IsValid( pilotPod ) and pilotPod:GetDriver() or nil
	local gunner = IsValid( gunnerPod ) and gunnerPod:GetDriver() or nil

	local phys = self:GetPhysicsObject()
	if not IsValid( phys ) then return end

	-- yaw follows the pilot's look direction
	local targetYaw = self.aimYaw
	if IsValid( pilot ) then
		targetYaw = pilot:GetAimVector():Angle().yaw
	end
	self.aimYaw = math.ApproachAngle( self.aimYaw, targetYaw, dt * 90 )

	-- velocity target
	local vel = phys:GetVelocity()
	local moveDir
	if IsValid( pilot ) then
		moveDir = ( pilot:KeyDown( IN_FORWARD ) and 1 or 0 ) + ( pilot:KeyDown( IN_BACK ) and -0.4 or 0 )
	end
	local speed = ( moveDir or 0 ) * MAX_SPEED
	local yawVec = Angle( 0, self.aimYaw, 0 ):Forward()
	local targetVel = yawVec * speed
	targetVel.z = 0

	-- horizontal control
	vel.z = 0
	local newVel = LerpVector( math.min( dt * 2.2, 1 ), vel, targetVel )

	-- hover ride height
	local tr = util.TraceLine( { start = self:GetPos(), endpos = self:GetPos() - Vector( 0, 0, 200 ), filter = self, mask = MASK_SOLID_BRUSHONLY } )
	local floorZ = tr.Hit and tr.HitPos.z or ( self:GetPos().z - 46 )
	local targetZ = floorZ + RIDE_HEIGHT
	local zError = targetZ - self:GetPos().z
	newVel.z = math.Clamp( zError * 3.5, -160, 160 ) - vel.z * 0.4

	phys:SetVelocity( newVel )

	-- glide on flat yaw only: preserves collision responses from physics
	phys:SetAngles( Angle( 0, self.aimYaw, 0 ) )
	self:SetAngles( Angle( 0, self.aimYaw, 0 ) )
	phys:Wake()

	-- passenger turret
	if IsValid( gunner ) and CurTime() >= ( self.nextBurst or 0 ) then
		self.nextBurst = CurTime() + 0.11
		self:GunnerFire( gunner )
	end

	return true
end

function ENT:GunnerFire( gunner )
	local dir = gunner:GetAimVector()
	if dir:Length() < 0.1 then return end
	local src = self:GetPos() + Vector( 0, 0, 92 )

	local tr = util.TraceLine( {
		start = src,
		endpos = src + dir * 6000,
		filter = { self },
		mask = MASK_SHOT,
	} )

	-- ignore sitting teammate
	local hitEnt = tr.Entity

	CON.FXBeam( src, tr.HitPos, Color( 90, 160, 255 ), 0.3 )
	self:EmitSound( "Weapon_AR2.NPC_Single", 100, math.random( 96, 104 ) )

	if IsValid( hitEnt ) and not tr.HitWorld then
		if CON.IsPlayer( hitEnt ) and hitEnt:InVehicle() and hitEnt:GetVehicle():GetNWEntity( "con_vehicle" ) == self then
			return
		end
		if CON.IsPlayer( hitEnt ) and hitEnt:Team() == self:GetNWInt( "con_owner", 0 ) then
			return
		end
		CON.Damage( hitEnt, 18, gunner, self, DMG_BULLET )

		local fx = EffectData()
		fx:SetOrigin( tr.HitPos )
		fx:SetNormal( tr.HitNormal )
		util.Effect( "Impact", fx )
	end
end

function ENT:OnRemove()
	if self.seats then
		for _, pod in ipairs( self.seats ) do
			if IsValid( pod ) then pod:Remove() end
		end
	end
end

end -- SERVER

if CLIENT then

function ENT:Draw()
	self:DrawModel()
end

end -- CLIENT
