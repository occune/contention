AddCSLuaFile()

-- Engineer welding tool: HOLD LMB onto a friendly vehicle or turret for a
-- continuous repair stream, usable mid-combat at will. The gates: a hull
-- rests shortly after a weld session ends (anti chain-abuse), the TOOL
-- rests after 10 seconds of actual welding (the operator's budget - every
-- target waits it out together), and a full-health target shows a
-- tooltip instead of a dead hold.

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

-- The hammer: weapon_base underneath is a FUNCTIONING weapon - any stray
-- inherited fire path (or a stale SWEP definition) has to be structurally
-- unable to shoot bullets out of a repair tool. Ammo "none", empty clip
-- and zero damage make even a full inherited ShootBullets path a no-op.
SWEP.Primary = {
	Delay = 0.1,
	Ammo = "none",
	ClipSize = -1,
	DefaultClip = -1,
	Automatic = false,
	Damage = 0,
	NumShots = 1,
	Cone = 0.02,
}

SWEP.Secondary = {
	Damage = 0,
	NumShots = 1,
	Cone = 0.02,
	Ammo = "none",
	ClipSize = -1,
	DefaultClip = -1,
	Automatic = false,
}

-- Neither input has a function on a repair tool (the dead RMB, and the
-- channel-everything vehicle damage hook, is the "RMB destroyed it" story).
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
local WELD_LATCH = 0.25 -- lost-beam / input-edge window a held weld rides out
local WELD_REPAIR_COOLDOWN = 6 -- seconds after the last repair before it welds again
local WELD_USE_BUDGET = 10 -- seconds of actual welding per tool budget
local WELD_USE_COOLDOWN = 8 -- tool rest once the budget runs dry
-- the weld arc color (seen by everyone nearby)
local WELD_ARC_COLOR = Color( 240, 225, 170 )

-- Hull trace, not the old FindInCone: that call passed 25 as its fourth
-- argument, which is a DOT-PRODUCT threshold (cosine, 0..1), so no entity
-- could ever satisfy it and every query returned an empty list - LMB did
-- literally nothing. A trace also hits the VISIBLE engine body of an APC,
-- while the vehicle registry (and Repair) is keyed by its management
-- stub; targets resolve through the engine body's con_vehicle backlink
-- exactly the way sv_vehicles channels seat damage to the stub.
--
-- Fork logging uses a memo key: Think re-resolves ~60x/s while held, so
-- identical findings print once per fork instead of flooding the log.
local lastForkKey
local function dbgOnce( key, ... )
	if lastForkKey == key then return end
	lastForkKey = key
	dbg( ... )
end

local function findRepairTarget( ply )
	local tr = ply:GetEyeTrace()
	local beam = tr.StartPos:Distance( tr.HitPos )
	if not tr.Hit then return nil, nil end
	if beam > REACH then
		dbgOnce( "reach:" .. tostring( tr.Entity ), "beamed ", tr.Entity:GetClass(), " at dist=", math.Round( beam ), " - beyond REACH" )
		return nil, nil
	end
	local ent = tr.Entity
	if not IsValid( ent ) or ent:IsWorld() then
		dbgOnce( "world", "nothing weldable under the beam" )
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
			return "vehicle", veh
		end
		dbgOnce( "refusedv:" .. tostring( veh ), "refused: enemy vehicle owner=", owner, " team=", ply:Team() )
	end

	-- friendly turret (real floor-turret NPC now; engine health heals)
	if ent:GetClass() == "npc_turret_floor" then
		if ent:GetNWInt( "con_owner", 0 ) ~= ply:Team() then
			dbgOnce( "refusedt:" .. tostring( ent ), "refused: enemy turret owner=", ent:GetNWInt( "con_owner", 0 ), " team=", ply:Team() )
		elseif ( ent:Health() or 0 ) < ent:GetMaxHealth() then
			return "turret", ent
		else
			dbgOnce( "tfull:" .. tostring( ent ), "turret already at full hp" )
		end
	end

	return nil, nil
end

-- Hull rest: a hull is un-weldable for WELD_REPAIR_COOLDOWN after its
-- LAST weld SESSION ended (stamped in SetWeldState), so a chain abuser
-- can't walk straight back into another weld session. Welding
-- mid-combat itself is always allowed - there is no "in combat" rule.
local repairUntil = {}

-- Tool budget: the TOOL rests for WELD_USE_COOLDOWN after
-- WELD_USE_BUDGET seconds of actual welding (per player, keyed by the
-- player entity so redeployment can't reset it). Only ticks that truly
-- weld accrue - pausing mid-work doesn't spend the budget, and the rest
-- locks every target, not just the one in front.
local useAcc = {}
local useCoolUntil = {}

function SWEP:PrimaryAttack()
	-- Welding is a continuous LMB HOLD driven by Think (below). This hook
	-- remains only to swallow the input so the inherited weapon_base
	-- attack can never fire anything. The print is the stale-build
	-- separator: "still shoots bullets" WITH this line appearing per
	-- click means the bullets are a visual reading of the FX; WITHOUT
	-- the line, the running SWEP is not this file at all - restart.
	dbg( "primary click - no fire path" )
	self:SetNextPrimaryFire( CurTime() + self.Primary.Delay )
end

-- HUD state transitions: con_weldtarget / con_welding / con_weldcool /
-- con_weldcoolend / con_weldhot / con_weldhotend / con_weldfull on the
-- engineer tell the client bar what to draw. NW
-- vars only network on change, but the writes are still keyed on
-- transitions so the debug log reads as state flow, not per-tick noise.
-- Post-repair cooldown stamps: the rest starts when a weld SESSION ends,
-- NOT at each repair tick. The per-tick refresh locked the stream out of
-- its own repair - one welded tick, then the next Think saw "repair
-- cooldown 6.0s" - so a held weld cycled: countdown reached zero, one
-- repair tick, countdown back at 6.0. Reported as the cooldown showing
-- even after the six seconds. Stamping on this transition instead: while
-- you hold, you weld; the countdown starts once, when the stream stops.
function SWEP:SetWeldState( ply, state, ent, kind, reason, clockEnd )
	local key = state .. ":" .. tostring( ent )
	if self.weldKey == key then return end
	if state ~= "weld" or self.weldTarget ~= ent then
		if IsValid( self.weldTarget ) then
			repairUntil[ self.weldTarget ] = CurTime() + WELD_REPAIR_COOLDOWN
			dbg( "weld session ended on ", self.weldTarget:GetClass(), " - ", WELD_REPAIR_COOLDOWN, "s rest" )
		end
		self.weldTarget = state == "weld" and ent or nil
	end
	self.weldKey = key
	self.sparksAcc = 0
	self.humAcc = 0
	self.lostSince = nil
	ply:SetNWEntity( "con_weldtarget", ent or NULL )
	ply:SetNWBool( "con_welding", state == "weld" )
	ply:SetNWBool( "con_weldcool", state == "cool" )
	ply:SetNWBool( "con_weldhot", state == "hot" )
	ply:SetNWBool( "con_weldfull", state == "full" )
	-- each cooldown line's own clock: hull rest end while "cool", tool
	-- rest end while "hot", 0 otherwise
	ply:SetNWFloat( "con_weldcoolend", state == "cool" and ( clockEnd or 0 ) or 0 )
	ply:SetNWFloat( "con_weldhotend", state == "hot" and ( clockEnd or 0 ) or 0 )
	if state == "weld" then
		dbg( "weld started on ", kind or "?", " (", IsValid( ent ) and ent:GetClass() or "?", ")" )
	elseif state == "cool" then
		dbg( "weld cooling: ", reason or "?" )
	elseif state == "hot" then
		dbg( "tool overheated: ", reason or "?" )
	elseif state == "full" then
		dbg( "target at full health (", IsValid( ent ) and ent:GetClass() or "?", ")" )
	else
		dbg( "weld stopped" )
	end
end

-- Continuous weld driver (SERVER): while LMB is held the beam target is
-- re-resolved every tick - walking out of range or onto another hull
-- moves the stream with you. HP climbs at REPAIR_RATE per second until
-- the hull is full (the ready tooltip replaces the stream) or you stop -
-- the post-repair cooldown rests the hull between sessions; it can never
-- interrupt a held weld.
--
-- The build-70 log caught the old think flow chopping a HELD weld into
-- "stopped/started" cycles every ~0.1-0.2s: the input edge or beam
-- misses for a single tick mid-hold and every miss re-entered the state
-- machine. A held weld now rides those out - only a loss persisting
-- past WELD_LATCH drops the stream, so the hold reads as one continuous
-- job instead of click bursts.
function SWEP:Think()
	if not SERVER then return end
	local ply = self:GetOwner()
	local carrying = IsValid( ply ) and ply:Alive() and ply:GetActiveWeapon() == self and ply:KeyDown( IN_ATTACK )

	local kind, ent
	if carrying then
		kind, ent = findRepairTarget( ply )
	end

	if not ent then
		-- held-weld smoothing: a single lost beam or input edge doesn't
		-- chop the stream; a loss sustained past the latch does
		self.lostSince = self.lostSince or CurTime()
		if CurTime() - self.lostSince >= WELD_LATCH and IsValid( ply ) then
			self.lostSince = nil
			self:SetWeldState( ply, "idle" )
		end
		return
	end
	self.lostSince = nil

	-- Full-target feedback BEFORE any machine state: the old flow
	-- engaged the weld state and THEN bailed on the hp pre-check, every
	-- tick - a hold on a full hull spamming "weld started"/"weld
	-- stopped" in the log with nothing on screen. Here a full hull or
	-- turret just shows its ready state. Handled before the cooldown
	-- gate so the just-filled hull's rest can never mask the tooltip.
	if kind == "vehicle" then
		if ent:GetNWFloat( "con_vhp", 0 ) >= ent:GetNWFloat( "con_vhpmax", 1 ) then
			self:SetWeldState( ply, "full", ent )
			return
		end
	elseif ( ent:Health() or 0 ) >= ent:GetMaxHealth() then
		self:SetWeldState( ply, "full", ent )
		return
	end

	-- The tool's own budget gate: an overheated tool welds NOTHING,
	-- whatever hull it is aimed at - so it sits ahead of the hull gate
	-- (the hull's own rest is irrelevant until the tool is back).
	local rested = useCoolUntil[ ply ] or 0
	if rested > CurTime() then
		self:SetWeldState( ply, "hot", ent, nil,
			string.format( "%.1fs left", rested - CurTime() ), rested )
		return
	end

	-- The anti-abuse gate, one rolling rule: a hull whose LAST weld
	-- session ended recently rests before the next session. There is
	-- NO "in combat" rule - a hull that was just damaged welds
	-- immediately, mid-fire included.
	local cooled = repairUntil[ ent ] or 0
	if cooled > CurTime() then
		self:SetWeldState( ply, "cool", ent, nil,
			string.format( "repair cooldown %.1fs left", cooled - CurTime() ), cooled )
		return
	end
	self:SetWeldState( ply, "weld", ent, kind )

	local dt = math.max( FrameTime(), 0.001 )
	local share = REPAIR_RATE * dt
	-- the same cached per-tick beam findRepairTarget used: the arc lands
	-- where the game actually hits the hull
	local origin = ply:GetEyeTrace().HitPos

	-- The budget only burns while a real weld is flowing. Crossing the
	-- budget mid-hold starts the rest immediately: the hull's session
	-- is stamped closed by the SetWeldState flip, and HUD+chat say so
	-- once. The budget then restarts from zero for the next cycle.
	useAcc[ ply ] = ( useAcc[ ply ] or 0 ) + dt
	if useAcc[ ply ] >= WELD_USE_BUDGET then
		useAcc[ ply ] = 0
		useCoolUntil[ ply ] = CurTime() + WELD_USE_COOLDOWN
		CON.Chat( ply, "Welding tool overheated!" )
		dbg( "tool overheated after ", WELD_USE_BUDGET, "s of welding - ", WELD_USE_COOLDOWN, "s rest" )
		self:SetWeldState( ply, "hot", ent, nil,
			string.format( "%.1fs left", WELD_USE_COOLDOWN ), useCoolUntil[ ply ] )
		return
	end

	-- The stream repairs as before; the cooldown is NOT stamped here -
	-- the per-tick refresh locked the stream out of its own repair
	-- (one welded tick, then "weld cooling 6.0s" on the next). The
	-- hull's stamp happens in SetWeldState when the session ends.
	if kind == "vehicle" then
		local max = ent:GetNWFloat( "con_vhpmax", 1 )
		CON.Vehicles.Repair( ent, share )
		local now = ent:GetNWFloat( "con_vhp", 0 )
		if now >= max then
			CON.Chat( ply, "Vehicle fully repaired!" )
			dbg( "hull restored to ", math.Round( now ) )
			self:SetWeldState( ply, "idle" )
			return
		end
	else
		local max = ent:GetMaxHealth()
		ent:SetHealth( math.min( max, ( ent:Health() or 0 ) + share ) )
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

		-- The weld arc itself: a short-lived beam from the tool muzzle to
		-- the hull point, re-fired every tick so it reads as one
		-- continuous stream. This replaces the periodic toolgun FIRE anim
		-- - its re-sends are exactly why the tool "felt like a weapon
		-- that shoots bullets" (fire anim + event noise on every cadence
		-- step). Everyone nearby sees the arc, not just the welder.
		local ang = ply:EyeAngles()
		local muzzle = ply:GetShootPos() + ang:Forward() * 24 + ang:Right() * 10 - ang:Up() * 6
		CON.FXBeam( muzzle, origin, WELD_ARC_COLOR, 0.5 )

		local current = kind == "vehicle" and ent:GetNWFloat( "con_vhp", 0 ) or ( ent:Health() or 0 )
		dbg( "repair -> hp=", math.Round( current ) )
	end

	self.humAcc = ( self.humAcc or 0 ) + dt
	if self.humAcc >= WELD_HUM then
		self.humAcc = 0
		ent:EmitSound( "Weapon_PhysCannon.Charge", 70 )
	end
end

end -- SERVER
