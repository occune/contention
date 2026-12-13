-- Support ammunition pack: a placeable crate that resupplies friendly players.
-- The crate has a limited number of uses.

AddCSLuaFile()

ENT.Type = "anim"
ENT.PrintName = "Ammunition Pack"
ENT.Spawnable = false

if SERVER then

local COOLDOWN_PER_PLAYER = 6

-- The breakable HL2 supply crate (build 243 request), the same model the
-- ammunition pack kit carries.
local CRATE_MODEL = "models/items/item_item_crate.mdl"

function ENT:Initialize()
	self:SetModel( CRATE_MODEL )
	self:SetMoveType( MOVETYPE_NONE )
	self:SetSolid( SOLID_BBOX )
	self:SetCollisionBounds( self:OBBMins(), self:OBBMaxs() )
	-- Teammates walk through their own crate (ShouldCollide below); enemies
	-- and bullets still hit it.
	self:SetCustomCollisionCheck( true )
	self.health = CON.GetConfig( "AmmoCrateHealth", 100 )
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
				if self.uses > 0 and CON.RefillPlayerAmmo( ply ) then
					self.recent[ ply ] = CurTime()
					self.uses = self.uses - 1
					self:SetNWInt( "con_uses", self.uses )
					ply:EmitSound( "items/ammo_pickup.wav", 70 )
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

-- Resolve player and owned-entity damage without relying on the inflictor
-- being a player (rockets, turrets and vehicles can deal the actual hit).
local function damageTeam( entity )
	if not IsValid( entity ) then return nil end
	if entity.IsPlayer and entity:IsPlayer() then return entity:Team() end
	if entity.GetNWInt then
		local team = entity:GetNWInt( "con_owner", 0 )
		if CON.IsCombatTeam( team ) then return team end
	end
	local owner = entity.GetOwner and entity:GetOwner() or nil
	if IsValid( owner ) and owner.IsPlayer and owner:IsPlayer() then return owner:Team() end
	return nil
end

function ENT:OnTakeDamage( damage )
	local owner = self:GetNWInt( "con_owner", 0 )
	local attackerTeam = damageTeam( damage:GetAttacker() ) or damageTeam( damage:GetInflictor() )
	if CON.IsCombatTeam( owner ) and attackerTeam == owner then return end
	local amount = damage:GetDamage()
	if amount <= 0 then return end
	self.health = self.health - amount
	if self.health <= 0 then self:Remove() end
end

function ENT:Use( activator )
	self:Think()
end

end -- SERVER

-- Shared so client prediction agrees: a crate never blocks its own team.
if hook then
	hook.Add( "ShouldCollide", "contention_ammo_crate_friendly", function( a, b )
		local crate, other
		if IsValid( a ) and a:GetClass() == "contention_ammo_crate" then crate, other = a, b
		elseif IsValid( b ) and b:GetClass() == "contention_ammo_crate" then crate, other = b, a
		else return end
		if IsValid( other ) and other:IsPlayer() then
			local owner = crate:GetNWInt( "con_owner", 0 )
			if owner ~= 0 and other:Team() == owner then return false end
		end
	end )
end
