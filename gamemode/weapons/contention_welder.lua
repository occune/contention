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

-- weapon_base underneath this SWEP is a FUNCTIONING weapon: both of its
-- attacks shoot through inherited Primary/Secondary bullet tables and R
-- does a clip refill. Shipping no overrides armed the tool's RMB - and
-- the vehicle damage hook channels ANY body damage into con_vhp, so the
-- welder could shoot the very machine it exists to repair into pieces
-- ("RMB destroyed it"). Neither input has a function on a repair tool.
function SWEP:SecondaryAttack()
	self:SetNextSecondaryFire( CurTime() + 0.5 )
end

function SWEP:Reload()
	-- nothing to refill; a repair tool doesn't take clips
end

-- Diagnostics: set con_debug_welder 1 in either realm's console and every
-- repair click prints which fork it took (trace class + distance, owner
-- refusal, full hp, or a real repair) - used to pin the "LMB does not
-- heal the vehicle" report.
local DBG = CreateConVar( "con_debug_welder", "0", { FCVAR_ARCHIVE } )
local function dbg( ... )
	if DBG:GetBool() then
		print( "[contention:welder]", ... )
	end
end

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
	local beam = tr.StartPos:Distance( tr.HitPos )
	if not tr.Hit then return nil, nil end
	if beam > REACH then
		dbg( "beamed ", tr.Entity:GetClass(), " at dist=", math.Round( beam ), " - beyond REACH" )
		return nil, nil
	end
	local ent = tr.Entity
	if not IsValid( ent ) or ent:IsWorld() then
		dbg( "nothing weldable under the beam" )
		return nil, nil
	end

	local veh = ent
	if not CON.Vehicles.IsLive( veh ) then
		-- direct call: IsValid on the METAFUNCTION veh.GetNWEntity errored
		-- ("attempt to index local 'object' (a function value)") on every
		-- LMB. Any entity implements GetNWEntity, so calling it is safe;
		-- the IsValid BELOW covers the result (nil when the visible body
		-- carries no stub backlink)
		veh = veh:GetNWEntity( "con_vehicle" )
	end
	if IsValid( veh ) and CON.Vehicles.IsLive( veh ) then
		local owner = veh:GetNWInt( "con_owner", 0 )
		-- Own team welds its machines. NEUTRAL vehicles (con_owner 0) are
		-- communal by the vehicle system's own rules - any team may
		-- damage them - so any team may maintain them too (the test APC
		-- spawned from an unclaimed Editor marker is exactly this case).
		-- Enemy hulls stay refused.
		if owner == ply:Team() or owner == 0 then
			dbg( "welding vehicle owner=", owner, " hp=", math.Round( veh:GetNWFloat( "con_vhp", 0 ) ) )
			return "vehicle", veh
		end
		dbg( "refused: enemy vehicle owner=", owner, " team=", ply:Team() )
	end

	-- friendly turret (real floor-turret NPC now; engine health heals)
	if ent:GetClass() == "npc_turret_floor" then
		if ent:GetNWInt( "con_owner", 0 ) ~= ply:Team() then
			dbg( "refused: enemy turret owner=", ent:GetNWInt( "con_owner", 0 ), " team=", ply:Team() )
		elseif ( ent:Health() or 0 ) < ent:GetMaxHealth() then
			dbg( "welding turret hp=", math.Round( ent:Health() or 0 ) )
			return "turret", ent
		else
			dbg( "turret already at full hp" )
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
		dbg( "no repair target" )
		return
	end

	local amount = REPAIR_RATE * self.Primary.Delay

	if kind == "vehicle" then
		local hp = ent:GetNWFloat( "con_vhp", 0 )
		local max = ent:GetNWFloat( "con_vhpmax", 1 )
		if hp >= max then
			dbg( "vehicle already at full hp" )
			return
		end
		CON.Vehicles.Repair( ent, amount )
		dbg( "repair +", string.format( "%.1f", amount ), " -> hp=", math.Round( ent:GetNWFloat( "con_vhp", 0 ) ) )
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
			dbg( "repair +", string.format( "%.1f", amount ), " -> turret hp=", math.Round( newhp ) )
			local fx = EffectData()
			fx:SetOrigin( ent:GetPos() + Vector( 0, 0, 18 ) )
			fx:SetScale( 0.5 )
			util.Effect( "Sparks", fx )
		end
	end
end

end -- SERVER
