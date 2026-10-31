AddCSLuaFile()

-- Two-manned combat helicopter (pilot + gunner). Arcade flight physics.
-- Health managed by sv_vehicles (con_vehtype).

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Combat Helicopter"
ENT.Author = "contention"
ENT.Spawnable = false
ENT.AdminOnly = false

if SERVER then

local MAX_SPEED = 520
local CLIMB = 260

function ENT:Initialize()
	self:SetModel( "models/combine_helicopter.mdl" )

	local ok = self:PhysicsInit( SOLID_VPHYSICS )
	if not ok then
		self:PhysicsInitBox( Vector( -140, -70, -60 ), Vector( 140, 70, 70 ) )
	end
	self:SetSolid( SOLID_VPHYSICS )
	self:SetMoveType( MOVETYPE_VPHYSICS )
	self:SetUseType( SIMPLE_USE )

	local phys = self:GetPhysicsObject()
	if IsValid( phys ) then
		phys:SetMass( 2000 )
		phys:EnableDrag( false )
		phys:EnableGravity( false )
		phys:Wake()
	end

	self:SetHealth( 200 )

	self.aimYaw = self:GetAngles().yaw
	self.visPitch = 0
	self.visRoll = 0
	self.rotorSpin = 0

	timer.Simple( 0.1, function()
		if IsValid( self ) then self:CreateSeats() end
	end )
end

function ENT:CreateSeats()
	if not IsValid( self ) then return end
	self.seats = {}
	local fwd = self:GetForward()
	local right = self:GetRight()
	local up = self:GetUp()
	local baseAngle = Angle( 0, self:GetAngles().yaw, 0 )

	local spots = {
		{ pos = self:GetPos() + fwd * 40 + right * 0 + up * 30, role = "pilot" },
		{ pos = self:GetPos() - fwd * 70 + up * 20, role = "gunner" },
	}

	for i, spot in ipairs( spots ) do
		local pod = ents.Create( "prop_vehicle_prisoner_pod" )
		if IsValid( pod ) then
			pod:SetKeyValue( "vehiclescript", "scripts/vehicles/prisoner_pod.txt" )
			pod:SetModel( "models/vehicles/prisoner_pod_inner.mdl" )
			pod:SetPos( spot.pos )
			pod:SetAngles( baseAngle )
			pod:Spawn()
			pod:Fire( "Unlock", "", 0 ) -- belt and braces: Lua-spawned vehicles can come up locked
			pod:SetParent( self )
			pod:SetNWString( "con_role", spot.role )
			pod:SetNWEntity( "con_vehicle", self )
			pod:SetNWFloat( "con_seatnum", i )
			table.insert( self.seats, pod )
		end
	end

	-- dummy motor sound placeholder: play hover hum from body
	self:EmitSound( "ambient/rotor_blade_loop1.wav", 90, 90 )
end

function ENT:GetSeat( role )
	if not self.seats then return nil end
	for _, pod in ipairs( self.seats ) do
		if IsValid( pod ) and pod:GetNWString( "con_role" ) == role then return pod end
	end
	return nil
end

-- Seat routing from the HULL (same reason as the APC): the pods are buried
-- inside the helicopter body, so the engine's range-based mount never finds
-- them - USE on the hull seats you into a free pod (driver first, gunner
-- as the fallback when it is taken).
function ENT:Use( activator )
	if not CON.IsPlayer( activator ) or not activator:Alive() then return end
	if activator:InVehicle() then return end
	if not CON.Vehicles.IsLive( self ) then return end -- dying hull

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

	local phys = self:GetPhysicsObject()
	if not IsValid( phys ) then return end

	local pilotPod = self:GetSeat( "pilot" )
	local gunnerPod = self:GetSeat( "gunner" )
	local pilot = IsValid( pilotPod ) and pilotPod:GetDriver() or nil
	local gunner = IsValid( gunnerPod ) and gunnerPod:GetDriver() or nil

	local vel = phys:GetVelocity()
	local eyeYaw = self.aimYaw
	if IsValid( pilot ) then
		eyeYaw = pilot:GetAimVector():Angle().yaw
	end
	self.aimYaw = math.ApproachAngle( self.aimYaw, eyeYaw, dt * 120 )

	-- translate inputs into target velocity relative to yaw
	local fwdAmt, strafeAmt, liftAmt = 0, 0, 0
	if IsValid( pilot ) then
		fwdAmt = ( pilot:KeyDown( IN_FORWARD ) and 1 or 0 ) + ( pilot:KeyDown( IN_BACK ) and -0.5 or 0 )
		strafeAmt = ( pilot:KeyDown( IN_MOVERIGHT ) and 0.6 or 0 ) + ( pilot:KeyDown( IN_MOVELEFT ) and -0.6 or 0 )
		liftAmt = ( pilot:KeyDown( IN_JUMP ) and 1 or 0 ) + ( pilot:KeyDown( IN_DUCK ) and -1 or 0 )
	end

	local dirVec = Angle( 0, self.aimYaw, 0 )
	local targetVel = dirVec:Forward() * fwdAmt * MAX_SPEED + dirVec:Right() * strafeAmt * MAX_SPEED * 0.4
	targetVel = targetVel + Vector( 0, 0, liftAmt * CLIMB )

	-- auto-hover fallback when pilot absent: gentle descent
	if not IsValid( pilot ) and self:GetPos().z > 300 then
		targetVel.z = math.max( targetVel.z, -60 )
	elseif not IsValid( pilot ) then
		targetVel.z = 0
	end

	local newVel = LerpVector( math.min( dt * 3.4, 1 ), vel, targetVel )
	phys:SetVelocity( newVel )

	-- banking visuals
	self.visPitch = math.Approach( self.visPitch, fwdAmt * -0.12, dt * 0.9 )
	self.visRoll = math.Approach( self.visRoll, strafeAmt * 0.28, dt * 1.4 )
	phys:SetAngles( Angle( self.visPitch, self.aimYaw, self.visRoll ) )
	phys:Wake()

	-- rotor blade speed visual
	self.rotorSpin = math.min( ( self.rotorSpin or 0 ) + dt * 14, 30 )

	-- gunner mounted gun
	if IsValid( gunner ) and CurTime() >= ( self.nextBurst or 0 ) then
		self.nextBurst = CurTime() + 0.08
		self:GunnerFire( gunner )
	end

	return true
end

function ENT:GunnerFire( gunner )
	local dir = gunner:GetAimVector()
	if dir:Length() < 0.1 then return end
	local src = self:GetPos() + dir * 110 + Vector( 0, 0, 25 )

	local tr = util.TraceLine( {
		start = src,
		endpos = src + dir * 7000,
		filter = { self },
		mask = MASK_SHOT,
	} )
	local hitEnt = tr.Entity

	if math.random( 0, 1 ) == 0 then
		CON.FXBeam( src, tr.HitPos, Color( 255, 190, 90 ), 0.22 )
		self:EmitSound( "Weapon_Alyx_Gun.Single", 95, math.random( 96, 112 ) )
	end

	if IsValid( hitEnt ) and not tr.HitWorld then
		if CON.IsPlayer( hitEnt ) and hitEnt:InVehicle() and hitEnt:GetVehicle():GetNWEntity( "con_vehicle" ) == self then
			return
		end
		if CON.IsPlayer( hitEnt ) and hitEnt:Team() == self:GetNWInt( "con_owner", 0 ) then
			return
		end
		CON.Damage( hitEnt, 15, gunner, self, DMG_BULLET )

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
