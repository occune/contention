AddCSLuaFile()

-- Engineer welding tool: hold LMB on a friendly vehicle or turret to repair.

SWEP.PrintName = "Welding Tool"
SWEP.Author = "contention"
SWEP.Base = "weapon_base"
SWEP.Category = "Contention Tools"
SWEP.Spawnable = false
SWEP.Slot = 2
SWEP.SlotPos = 1
SWEP.HoldType = "physgun"
SWEP.ViewModel = "models/weapons/v_toolgun.mdl"
SWEP.WorldModel = "models/weapons/w_toolgun.mdl"

SWEP.Primary = { Delay = 0.1 }

function SWEP:Initialize()
	self:SetHoldType( self.HoldType )
end

function SWEP:Deploy()
	self:SetHoldType( self.HoldType )
	-- deferred draw like the class guns: at call time the shared viewmodel
	-- can still carry the PREVIOUS weapon's sequence (the switch race)
	timer.Simple( 0, function()
		if not IsValid( self ) or not IsValid( self:GetOwner() ) or not self:GetOwner():Alive() then return end
		if self:GetOwner():GetActiveWeapon() ~= self then return end
		self:SendWeaponAnim( ACT_VM_DRAW )
	end )
	self:SetNextPrimaryFire( CurTime() + 0.3 )
	return true
end

if SERVER then

local REACH = 200
local REPAIR_RATE = 55 -- per second

-- Hull trace, not the old FindInCone: that call passed 25 as its fourth
-- argument, which is a DOT-PRODUCT threshold (cosine, 0..1), so no entity
-- could ever satisfy it and every query returned an empty list - LMB did
-- literally nothing. A trace also hits the VISIBLE engine body of an APC,
-- while the vehicle registry (and Repair) is keyed by its management
-- stub; targets resolve through the engine body's con_vehicle backlink
-- exactly the way sv_vehicles channels seat damage to the stub.
local function findRepairTarget( ply )
	local tr = ply:GetEyeTrace()
	if not tr.Hit then return nil, nil end
	if tr.StartPos:Distance( tr.HitPos ) > REACH then return nil, nil end
	local ent = tr.Entity
	if not IsValid( ent ) or ent:IsWorld() then return nil, nil end

	local veh = ent
	if not CON.Vehicles.IsLive( veh ) then
		-- direct call: IsValid on the METAFUNCTION veh.GetNWEntity errored
		-- ("attempt to index local 'object' (a function value)") on every
		-- LMB. Any entity implements GetNWEntity, so calling it is safe;
		-- the IsValid BELOW covers the result (nil when the visible body
		-- carries no stub backlink)
		veh = veh:GetNWEntity( "con_vehicle" )
	end
	if IsValid( veh ) and CON.Vehicles.IsLive( veh ) and veh:GetNWInt( "con_owner", 0 ) == ply:Team() then
		return "vehicle", veh
	end

	-- friendly turret (real floor-turret NPC now; engine health heals)
	if ent:GetClass() == "npc_turret_floor" and ent:GetNWInt( "con_owner", 0 ) == ply:Team() then
		if ( ent:Health() or 0 ) < ent:GetMaxHealth() then
			return "turret", ent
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
		local hp = ent:Health() or 0
		local newhp = math.min( ent:GetMaxHealth(), hp + amount )
		if newhp > hp then
			ent:SetHealth( newhp )
			local fx = EffectData()
			fx:SetOrigin( ent:GetPos() + Vector( 0, 0, 18 ) )
			fx:SetScale( 0.5 )
			util.Effect( "Sparks", fx )
		end
	end
end

end -- SERVER
