-- Vehicle respawn point. It spawns and manages one of three vehicles: the
-- jeep with the Tau Cannon, the APC, or the helicopter.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Vehicle Spawn"
ENT.Spawnable = false

if SERVER then

function ENT:Initialize()
	self:SetModel( "models/hunter/blocks/cube025x025x025.mdl" )
	self:SetNoDraw( true )
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_NONE )
	self:DrawShadow( false )

	self:SetNWString( "con_vehtype", "jeep" )
	self:SetNWInt( "con_team", 0 )
	self:SetNWFloat( "con_cooldown", 0 )

	self.spawned = nil
	self.nextSpawnCheck = CurTime() + 1

	CON.RegisterVehicleSpawn( self )
end

function ENT:Think()
	if self.nextSpawnCheck > CurTime() then return end
	self.nextSpawnCheck = CurTime() + 1

	local live = IsValid( self.spawned )
	if not live and self.spawned ~= nil then
		-- our vehicle died: start respawn cooldown
		self.spawned = nil
		self:SetNWFloat( "con_cooldown", CurTime() + CON.GetConfig( "VehicleRespawnTime", 40 ) )
	end

	-- Vehicles only exist in the live round. The round start resets every
	-- spawner (CON.Vehicles.ResetSpawners), so the fleet appears as soon as
	-- the round timer starts.
	if not live and not ( CON.Round and CON.Round.state == 1 ) then return end

	local cooldown = self:GetNWFloat( "con_cooldown", 0 )
	if not live and CurTime() >= cooldown then
		-- Never drop a hull on a player standing on the marker.
		local vehKey = self:GetNWString( "con_vehtype", "jeep" )
		if CON.Vehicles.SpawnBlocked and CON.Vehicles.SpawnBlocked( self:GetPos(), vehKey ) then
			return
		end
		-- Ground check: there must be solid ground below, and the position
		-- must be inside the playfield (the same check that placements must
		-- pass). The old 512-unit any-solid check passed inside the sealed
		-- void basins because the basin floor is solid. A void marker placed
		-- a vehicle there, and the vehicle died at z -11128 one line after
		-- spawn (live report). Refuse the spawn with one warning until the
		-- marker is moved or deleted.
		local ok, why = CON.Vehicles.CanSpawnAt( self:GetPos() )
		if not ok then
			if not self.warnedSpawn then
				self.warnedSpawn = true
				why = why or "no land under the marker"
				print( string.format(
					"[Contention] Vehicle spawn point at (%.0f %.0f %.0f): %s; not spawning until it is moved or deleted.",
					self:GetPos().x, self:GetPos().y, self:GetPos().z, why ) )
			end
			self:SetNWFloat( "con_cooldown", CurTime() + 10 ) -- keep re-checking
			return
		end

		self.spawned = CON.Vehicles.SpawnVehicle( vehKey, self )
		if not IsValid( self.spawned ) then
			self.spawned = nil
			self:SetNWFloat( "con_cooldown", CurTime() + 5 )
		end
	end
end

function ENT:OnRemove()
	if IsValid( self.spawned ) then
		self.spawned:Remove()
	end
end

end -- SERVER
