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
	self.thinkAt = CurTime()

	CON.RegisterCapture( self )
end

function ENT:SetPointName( str )
	self:SetNWString( "con_name", str )
end

function ENT:Think()
	if self.thinkAt > CurTime() then
		return true
	end
	self.thinkAt = CurTime() + 0.2
	self:NextThink( CurTime() + 0.2 )

	local radius = self:GetNWFloat( "con_radius", 300 )
	local pos = self:GetPos()
	local counts = { [CON.TEAM_COMBINE] = 0, [CON.TEAM_RESISTANCE] = 0 }

	for _, ply in ipairs( player.GetAll() ) do
		if ply:Alive() and CON.IsCombatTeam( ply:Team() ) then
			local ppos = ply:GetPos()
			if ply:InVehicle() and IsValid( ply:GetVehicle() ) then
				ppos = ply:GetVehicle():GetPos()
			end
			local d = Vector( ppos.x - pos.x, ppos.y - pos.y, 0 ):Length()
			if d <= radius then
				counts[ ply:Team() ] = counts[ ply:Team() ] + 1
			end
		end
	end

	local a = counts[ CON.TEAM_COMBINE ]
	local b = counts[ CON.TEAM_RESISTANCE ]
	local owner = self:GetNWInt( "con_owner", 0 )
	local progress = self:GetNWFloat( "con_progress", 0 )

	if a > 0 and b > 0 then
		-- contested: nobody gains or loses
		self:SetNWBool( "con_contested", true )
		return true
	end
	self:SetNWBool( "con_contested", false )

	local present = a > 0 and CON.TEAM_COMBINE or ( b > 0 and CON.TEAM_RESISTANCE or nil )

	if present then
		local speed = self:GetNWFloat( "con_capturespeed", 0.07 )
		local count = math.min( ( a > 0 ) and a or b, CON.GetConfig( "CaptureMaxCappers", 3 ) )
		local rate = speed * ( 1 + ( count - 1 ) * 0.5 )

		if owner == present then
			-- already ours: any enemy progress is fought back
			if progress > 0 then
				progress = CON.Clamp01( progress - rate * 0.2 )
				self:SetNWFloat( "con_progress", progress )
			end
			return true
		end

		if self.progressTeam ~= present then
			self.progressTeam = present
			progress = 0
		end

		progress = CON.Clamp01( progress + rate * 0.2 )
		self:SetNWFloat( "con_progress", progress )
		self:SetNWInt( "con_capturing", present )

		if progress >= 1 then
			self:SetNWInt( "con_owner", present )
			progress = 0
			self:SetNWFloat( "con_progress", 0 )
			CON.ChatAll( CON.TeamName( present ) .. " captured " .. self:GetNWString( "con_name", "a point" ) .. "!" )
			local fx = EffectData()
			fx:SetOrigin( pos + Vector( 0, 0, 40 ) )
			util.Effect( "Explosion", fx )
		end
	else
		if progress > 0 then
			local decayscale = self:GetNWFloat( "con_decayscale", 1/28 )
			progress = math.max( 0, progress - decayscale * 0.2 )
			self:SetNWFloat( "con_progress", progress )
			if progress == 0 then
				self.progressTeam = 0
				self:SetNWInt( "con_capturing", 0 )
			end
		end
	end

	return true
end

end -- SERVER
