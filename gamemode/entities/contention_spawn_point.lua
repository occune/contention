AddCSLuaFile()

-- Spawn point marker. Fixed team spawns act as bases; neutral spawns belong to
-- whoever owns their nearest capture point. Invisible; drawn clientside.

AddCSLuaFile()

ENT.Type = "point"
ENT.PrintName = "Spawn Point"
ENT.Spawnable = false

if SERVER then

function ENT:Initialize()
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_NONE )
	self:SetNoDraw( true )
	self:DrawShadow( false )

	self:SetNWInt( "con_team", 0 )
	self:SetNWEntity( "con_link" )
	self:SetNWFloat( "con_radius", 64 )

	CON.RegisterSpawn( self )
	self:ReassignLink()
end

function ENT:OnRemove()
	CON.Register.spawn = CON.Register.spawn or {}
	for i = #CON.Register.spawn, 1, -1 do
		if not IsValid( CON.Register.spawn[ i ] ) then table.remove( CON.Register.spawn, i ) end
	end
end

-- Binds this spawn to the nearest capture point within CaptureLinkDist.
function ENT:ReassignLink()
	if self:GetNWInt( "con_team", 0 ) ~= 0 then
		self:SetNWEntity( "con_link" )
		return
	end
	local best, bestDist = nil, CON.GetConfig( "CaptureLinkDist", 1400 )
	for _, cp in ipairs( CON.GetCapturePoints() ) do
		if IsValid( cp ) then
			local d = cp:GetPos():Distance( self:GetPos() )
			if d < bestDist then
				best, bestDist = cp, d
			end
		end
	end
	if best then
		self:SetNWEntity( "con_link", best )
	else
		self:SetNWEntity( "con_link" )
	end
end

end -- SERVER
