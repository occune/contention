-- Capture point: the heart of Conquest. Invisible marker; clients draw the zone.

AddCSLuaFile()

ENT.Type = "point"
ENT.PrintName = "Capture Point"
ENT.Author = "contention"
ENT.Spawnable = false
ENT.AdminOnly = false

if SERVER then

function ENT:Initialize()
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_NONE )
	self:SetNoDraw( true )
	self:DrawShadow( false )

	self:SetNWInt( "con_owner", 0 )
	self:SetNWFloat( "con_progress", 0 )
	self:SetNWBool( "con_contested", false )
	self:SetNWFloat( "con_radius", CON.GetConfig( "CaptureRadius", 300 ) )
	self:SetNWFloat( "con_capturespeed", 1 / CON.GetConfig( "CaptureTime", 14 ) )
	self:SetNWFloat( "con_decayscale", 1 / CON.GetConfig( "CaptureDecayTime", 28 ) )

	self.progressTeam = 0
	self.nameIndex = 0

	CON.RegisterCapture( self )
end

function ENT:SetPointName( str )
	self:SetNWString( "con_name", str )
end

-- Capture logic does NOT live in ENT:Think on this Type = "point" entity:
-- point-class entities have unreliable think scheduling across gmod builds.
-- The per-point loop runs from a fixed server timer in sv_conquest.lua.

end -- SERVER
