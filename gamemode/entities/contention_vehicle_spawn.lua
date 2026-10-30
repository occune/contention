-- Vehicle respawn point. Spawns and manages one of: jeep (Tau), APC, heli.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Vehicle Spawn"
ENT.Spawnable = false

ENT.Model = "models/editor/angles_dummy.mdl"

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

	local cooldown = self:GetNWFloat( "con_cooldown", 0 )
	if not live and CurTime() >= cooldown then
		-- ground guard: solid ground drop AND inside the playfield (same
		-- gate placements must pass). The old 512u any-solid guard passed
		-- inside the sealed void basins because basin FLOOR is solid - a
		-- void marker dumped a vehicle in, which died at z -11128 one line
		-- after spawn (live report). Refuse (loudly, once) until the marker
		-- is moved or deleted.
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

		self.spawned = CON.Vehicles.SpawnVehicle( self:GetNWString( "con_vehtype", "jalopy" ), self )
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
