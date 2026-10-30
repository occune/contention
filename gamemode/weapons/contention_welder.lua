AddCSLuaFile()

-- Engineer welding tool: hold LMB onto a friendly vehicle or turret to repair.

SWEP.PrintName = "Welding Tool"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/v_toolgun.mdl"
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

SWEP.Primary = { Delay = 0.1 }

function SWEP:Initialize()
	self:SetHoldType( self.HoldType )
end

function SWEP:Deploy()
	self:SetHoldType( self.HoldType )
	self:SendWeaponAnim( ACT_VM_DRAW )
	self:SetNextPrimaryFire( CurTime() + 0.3 )
	return true
end

if SERVER then

local REACH = 200
local REPAIR_RATE = 55 -- per second

local function findRepairTarget( ply )
	local src = ply:GetShootPos()
	local dir = ply:GetAimVector()
	for _, ent in ipairs( ents.FindInCone( src, dir, REACH, 25 ) ) do
		if IsValid( ent ) and not ent:IsWorld() then
			-- friendly vehicle?
			if CON.Vehicles.IsLive( ent ) and ent:GetNWInt( "con_owner", 0 ) == ply:Team() then
				return "vehicle", ent
			end
			-- friendly turret?
			local cls = ent:GetClass()
			if cls == "contention_turret" and ent:GetNWInt( "con_owner", 0 ) == ply:Team() then
				local hp = ent:GetNWFloat( "con_hp", 350 )
				if hp < 350 then return "turret", ent end
			end
		end
	end
	return nil, nil
end

function SWEP:PrimaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) or not ply:Alive() then return end
	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )

	local kind, ent = findRepairTarget( ply )
	if not ent then
		return
	end

	local amount = REPAIR_RATE * self.Primary.Delay

	if kind == "vehicle" then
		local hp = ent:GetNWFloat( "con_vhp", 0 )
		local max = ent:GetNWFloat( "con_vhpmax", 1 )
		if hp >= max then return end
		CON.Vehicles.Repair( ent, amount )
		local fx = EffectData()
		fx:SetOrigin( ent:WorldSpaceCenter() )
		fx:SetScale( 0.7 )
		util.Effect( "Sparks", fx )
		if not self.nextWeldSound or CurTime() >= self.nextWeldSound then
			self.nextWeldSound = CurTime() + 0.5
			ent:EmitSound( "Weapon_PhysCannon.Charge", 70 )
		end
		if ent:GetNWFloat( "con_vhp", 0 ) >= max then
			CON.Chat( ply, "Vehicle fully repaired!" )
		end
	else
		local hp = ent:GetNWFloat( "con_hp", 350 )
		local newhp = math.min( 350, hp + amount )
		if newhp > hp then
			ent.health = newhp
			ent:SetNWFloat( "con_hp", newhp )
			local fx = EffectData()
			fx:SetOrigin( ent:GetPos() + Vector( 0, 0, 18 ) )
			fx:SetScale( 0.5 )
			util.Effect( "Sparks", fx )
		end
	end
end

function SWEP:SecondaryAttack()
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local kind, ent = findRepairTarget( ply )
	if IsValid( ent ) then
		CON.Chat( ply, kind == "vehicle" and "Target: vehicle " .. string.format( "%.0f%%", ent:GetNWFloat( "con_vhp" ) / ent:GetNWFloat( "con_vhpmax", 1 ) * 100 ) or "Target: turret" )
	end
end

end -- SERVER
