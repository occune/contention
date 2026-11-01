AddCSLuaFile()

-- Engineer welding tool: HOLD LMB onto a friendly vehicle or turret for a
-- continuous repair stream. A hull that was just damaged carries a short
-- repair cooldown, so active combat fire cannot be out-healed.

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
local REPAIR_RATE = 55 -- hp per second while held
local WELD_TICK = 0.25 -- seconds between spark puffs while welding
local WELD_HUM = 0.5
local WELD_ZAP = 0.55 -- toolgun zap anim cadence
local WELD_DAMAGE_GRACE = 4 -- seconds a hull stays unweldable after its last hit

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

-- Weld cooldown stamps: a hit now defines the start of a hull's combat
-- cooldown - it stays unweldable until its damage has been quiet for
-- WELD_DAMAGE_GRACE seconds, so repairs cannot sustain a machine through
-- active fire. Stamps mirror the vehicle system's channeling: damage on
-- an APC's visible body stamps the registry stub it links back to.
local lastDamage = {}

hook.Add( "EntityTakeDamage", "contention_welder_stamp", function( target )
	if not IsValid( target ) then return end
	local ent = target
	if not CON.Vehicles.IsLive( ent ) then
		local stub = ent:GetNWEntity( "con_vehicle" )
		if IsValid( stub ) and CON.Vehicles.IsLive( stub ) then
			ent = stub
		end
	end
	if CON.Vehicles.IsLive( ent ) or ent:GetClass() == "npc_turret_floor" then
		lastDamage[ ent ] = CurTime()
	end
end )

function SWEP:PrimaryAttack()
	-- Welding is a continuous LMB HOLD driven by Think (below). The click
	-- hook remains only to swallow the input so the inherited weapon_base
	-- attack can never fire anything.
	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )
end

-- HUD state transitions: con_weldtarget / con_welding / con_weldcool on
-- the engineer tell the client bar what to draw. NW vars only network on
-- change, but the writes are still keyed on transitions so the debug log
-- reads as state flow, not per-tick noise.
function SWEP:SetWeldState( ply, state, ent, kind )
	local key = state .. ":" .. tostring( ent )
	if self.weldKey == key then return end
	self.weldKey = key
	self.sparksAcc = 0
	self.humAcc = 0
	self.zapAcc = 0
	ply:SetNWEntity( "con_weldtarget", ent or NULL )
	ply:SetNWBool( "con_welding", state == "weld" )
	ply:SetNWBool( "con_weldcool", state == "cool" )
	if state == "weld" then
		dbg( "weld started on ", kind or "?", " (", IsValid( ent ) and ent:GetClass() or "?", ")" )
	elseif state == "cool" then
		dbg( "weld cooling: hull damaged recently" )
	else
		dbg( "weld stopped" )
	end
end

-- Continuous weld driver (SERVER): while LMB is held the beam target is
-- re-resolved every tick - walking out of range or onto another hull
-- moves the stream with you. HP climbs at REPAIR_RATE per second until
-- the hull is full or the target enters its combat cooldown and locks
-- the stream.
function SWEP:Think()
	if not SERVER then return end
	local ply = self:GetOwner()

	if not ( IsValid( ply ) and ply:Alive() and ply:GetActiveWeapon() == self ) then
		if IsValid( ply ) then
			self:SetWeldState( ply, "idle" )
		end
		return
	end

	if not ply:KeyDown( IN_ATTACK ) then
		self:SetWeldState( ply, "idle" )
		return
	end

	local kind, ent = findRepairTarget( ply )
	if not ent then
		self:SetWeldState( ply, "idle" )
		return
	end

	-- anti-abuse gate: a hull hit recently waits out its cooldown
	local stamp = lastDamage[ ent ] or 0
	if stamp > 0 and ( CurTime() - stamp ) < WELD_DAMAGE_GRACE then
		self:SetWeldState( ply, "cool", ent )
		return
	end
	self:SetWeldState( ply, "weld", ent, kind )

	local dt = math.max( FrameTime(), 0.001 )
	local share = REPAIR_RATE * dt
	-- the same cached per-tick beam findRepairTarget used: sparks land
	-- where the beam actually hits the hull
	local origin = ply:GetEyeTrace().HitPos

	if kind == "vehicle" then
		local hp = ent:GetNWFloat( "con_vhp", 0 )
		local max = ent:GetNWFloat( "con_vhpmax", 1 )
		if hp >= max then
			self:SetWeldState( ply, "idle" )
			return
		end
		CON.Vehicles.Repair( ent, share )
		local now = ent:GetNWFloat( "con_vhp", 0 )
		if now >= max then
			CON.Chat( ply, "Vehicle fully repaired!" )
			dbg( "hull restored to ", math.Round( now ) )
			self:SetWeldState( ply, "idle" )
			return
		end
	else
		local hp = ent:Health() or 0
		local max = ent:GetMaxHealth()
		if hp >= max then
			self:SetWeldState( ply, "idle" )
			return
		end
		ent:SetHealth( math.min( max, hp + share ) )
		if ( ent:Health() or 0 ) >= max then
			dbg( "turret restored to full" )
			self:SetWeldState( ply, "idle" )
			return
		end
	end

	self.sparksAcc = ( self.sparksAcc or 0 ) + dt
	if self.sparksAcc >= WELD_TICK then
		self.sparksAcc = 0
		local fx = EffectData()
		fx:SetOrigin( origin )
		fx:SetScale( kind == "vehicle" and 0.7 or 0.5 )
		util.Effect( "Sparks", fx )
		local current = kind == "vehicle" and ent:GetNWFloat( "con_vhp", 0 ) or ( ent:Health() or 0 )
		dbg( "repair -> hp=", math.Round( current ) )
	end

	self.humAcc = ( self.humAcc or 0 ) + dt
	if self.humAcc >= WELD_HUM then
		self.humAcc = 0
		ent:EmitSound( "Weapon_PhysCannon.Charge", 70 )
	end

	self.zapAcc = ( self.zapAcc or 0 ) + dt
	if self.zapAcc >= WELD_ZAP then
		self.zapAcc = 0
		self:SendWeaponAnim( ACT_VM_SECONDARYATTACK )
	end
end

end -- SERVER
