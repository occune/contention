-- Vehicle respawn point. Spawns and manages one of: jalopy, APC, helicopter.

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

	self:SetNWString( "con_vehtype", "jalopy" )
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
		-- ground guard: a saved marker with nothing solid below (placed from
		-- the flycam over the map void) used to keep dumping its vehicle into
		-- the void on every map load, one "fell out of the world" line after
		-- another. Verify ground before spawning; refuse (quietly, after one
		-- note) until the marker is moved or deleted.
		local pos = self:GetPos()
		local tr = util.TraceLine( {
			start = pos + Vector( 0, 0, 16 ),
			endpos = pos - Vector( 0, 0, 512 ),
			mask = MASK_SOLID,
		} )
		if not tr.Hit then
			if not self.warnedNoGround then
				self.warnedNoGround = true
				print( string.format(
					"[Contention] Vehicle spawn point at (%.0f %.0f %.0f) has no ground below it; not spawning until it is moved or deleted.",
					pos.x, pos.y, pos.z ) )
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
