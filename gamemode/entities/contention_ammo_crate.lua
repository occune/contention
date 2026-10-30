-- Support ammo pack: placeable crate that resupplies friendly players, limited uses.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Ammo Pack"
ENT.Spawnable = false

if SERVER then

local COOLDOWN_PER_PLAYER = 6

function ENT:Initialize()
	self:SetModel( "models/props_junk/cardboard_box001a.mdl" )
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_BBOX )
	self:SetUseType( SIMPLE_USE )
	self.uses = CON.GetConfig( "AmmoCrateUses", 6 )
	self.recent = {}
	self:SetNWInt( "con_uses", self.uses )
	self.thinkAt = CurTime() + 0.3
end

function ENT:SetupForPlayer( placer )
	self:SetNWInt( "con_owner", IsValid( placer ) and placer:Team() or 0 )
end

function ENT:Think()
	if self.thinkAt > CurTime() then return end
	self.thinkAt = CurTime() + 0.4

	local teamId = self:GetNWInt( "con_owner", 0 )
	for _, ply in ipairs( player.GetAll() ) do
		if ply:Alive() and ply:Team() == teamId and self:GetPos():Distance( ply:GetPos() ) < 110 then
			if not self.recent[ ply ] or CurTime() - self.recent[ ply ] > COOLDOWN_PER_PLAYER then
				if self.uses > 0 then
					CON.RefillPlayerAmmo( ply )
					self.recent[ ply ] = CurTime()
					self.uses = self.uses - 1
					self:SetNWInt( "con_uses", self.uses )
					ply:EmitSound( "items/suitcharge1.wav", 70 )
					if self.uses <= 0 then
						self:Remove()
						return
					end
				end
			end
		end
	end

	return true
end

function ENT:Use( activator )
	self:Think()
end

end -- SERVER
