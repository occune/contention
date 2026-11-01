AddCSLuaFile()

-- Class shotgun (Engineer secondary).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention Shotgun"
SWEP.Slot = 0
SWEP.SlotPos = 1
SWEP.HoldType = "shotgun"
-- GMod's own weapon_shotgun assets: the right-handed SPAS-12 the game
-- already ships; the old M3-name path drew without hands
SWEP.ViewModel = "models/weapons/v_shotgun.mdl"
SWEP.WorldModel = "models/weapons/w_shotgun.mdl"
SWEP.UseHands = true
SWEP.ViewModelFlip = false

SWEP.Primary = {
	Ammo = "Buckshot",
	ClipSize = 8,
	Delay = 0.9,
	Damage = 7,
	Spread = 5.2,
	NumShots = 9,
	Sound = "Weapon_Shotgun.Single",
	ReloadSound = "Weapon_Shotgun.Reload",
	ReloadTime = 2.4,
	Reserve = 48,
	Force = 90,
	TracerName = "Tracer",
	Recoil = 3.2,
}
SWEP.ContentionReserve = 48

-- SPAS-12 plumbing: HL2's own shotgun driver pumps after every shot and
-- reloads through shotgun-specific stages (per weapon_shotgun.cpp:
-- ACT_SHOTGUN_RELOAD_START / per-shell ACT_VM_RELOAD / ACT_SHOTGUN_RELOAD_
-- FINISH). The pump clack is the Special1 sound slot of the engine shotgun
-- (no Weapon_Shotgun.Pump exists in game_sounds_weapons).
SWEP.PumpDelay = 0.45

-- Weapon durations are read from the viewmodel at runtime (Entity:
-- SequenceDuration); this only backs the read when it fails (0.7 ~= the
-- HL2 pump cycle the engine uses when it cannot measure).
SWEP.PumpHoldFallback = 0.7

-- Diagnostics: set con_debug_shotgun 1 in either realm's console and the
-- reload path prints which stage resolved against which sequence (and
-- durations) - used to pin the "reload plays no anim" report if it ever
-- recurs after the ladder below.
local DBG = CreateConVar( "con_debug_shotgun", "0", { FCVAR_ARCHIVE } )
local function dbgPrint( ... )
	if DBG:GetBool() then
		print( "[contention:shotgun]", ... )
	end
end

-- Stage resolution ladder: v_shotgun drives the pump through its activity
-- table (proven in game), and HL2's own shotgun driver (weapon_shotgun.cpp)
-- drives the reload through ACT_SHOTGUN_RELOAD_START -> ACT_VM_RELOAD
-- (per shell) -> ACT_SHOTGUN_RELOAD_FINISH on the same model. If any of
-- those fail to resolve on whatever model ends up mounted, the ladder
-- falls through to the next engine-faithful activity and finally to the
-- sequence NAME (LookupSequence), so the anim cannot silently no-op again.
local START_TOKENS = { ACT_SHOTGUN_RELOAD_START, ACT_VM_RELOAD, "reload_start", "reload" }
local SHELL_TOKENS = { ACT_VM_RELOAD, ACT_SHOTGUN_RELOAD_START, "reload", "reload_start" }
local FINISH_TOKENS = { ACT_SHOTGUN_RELOAD_FINISH, ACT_SHOTGUN_PUMP, "reload_end", "reload_start" }

-- Numbers = activities (SendWeaponAnim resolves them on the viewmodel),
-- strings = sequence names (SendViewModelMatchingSequence with the id
-- resolved fresh at send time; server-side so prediction can't stomp it).
local function SendStage( self, ply, token )
	if type( token ) == "number" then
		self:SendWeaponAnim( token )
		return
	end
	local vm = IsValid( ply ) and ply:GetViewModel() or nil
	if not IsValid( vm ) then return end
	local seq = vm:LookupSequence( token )
	if seq and seq > 0 then
		vm:SendViewModelMatchingSequence( seq )
	end
end

local function PickStage( self, ply, tokens )
	local vm = IsValid( ply ) and ply:GetViewModel() or nil
	if not IsValid( vm ) then return nil, 0 end
	for _, token in ipairs( tokens ) do
		if type( token ) == "number" then
			local seq = vm:SelectWeightedSequence( token )
			if seq and seq >= 0 then
				dbgPrint( "stage act=", token, "seq=", seq, "dur=", string.format( "%.2f", vm:SequenceDuration( seq ) ) )
				return token, vm:SequenceDuration( seq )
			end
		else
			local seq = vm:LookupSequence( token )
			if seq and seq > 0 then
				dbgPrint( "stage name=", token, "seq=", seq, "dur=", string.format( "%.2f", vm:SequenceDuration( seq ) ) )
				return token, vm:SequenceDuration( seq )
			end
		end
	end
	dbgPrint( "NO STAGE RESOLVED for ladder" )
	return nil, 0
end

local function VMSeqDuration( ply, act, fallback )
	local vm = IsValid( ply ) and ply:GetViewModel() or nil
	if IsValid( vm ) then
		local seq = vm:SelectWeightedSequence( act )
		if seq and seq >= 0 then
			local dur = vm:SequenceDuration( seq )
			if dur and dur > 0 then return dur end
		end
	end
	return fallback
end

function SWEP:PrimaryAttack()
	-- Shell-by-shell reloads are interruptible: with at least one shell in
	-- the tube, a click snaps the tube shut and fires right away (BF4 and
	-- the engine ItemPostFrame semantics). An empty tube keeps feeding.
	if self.reloading then
		local ply = self:GetOwner()
		if IsValid( ply ) and self:Clip1() > 0 then
			self:InterruptReload()
		end
		return
	end

	local before = self:Clip1()
	self.BaseClass.PrimaryAttack( self )
	-- the base also auto-reloads on a dry click; only a ROUND actually
	-- spent out of the tube earns a pump
	if before - self:Clip1() <= 0 then return end
	-- fire gate must cover the pump: the old flat Delay let the next shot
	-- land mid-pump and cut the animation ("shoot before the pump ends")
	local pumpHold = VMSeqDuration( self:GetOwner(), ACT_SHOTGUN_PUMP, self.PumpHoldFallback )
	self:SetNextPrimaryFire( math.max( self:GetNextPrimaryFire(), CurTime() + self.PumpDelay + pumpHold + 0.05 ) )
	timer.Simple( self.PumpDelay, function()
		if not IsValid( self ) or not IsValid( self:GetOwner() ) or not self:GetOwner():Alive() then return end
		if self:GetOwner():GetActiveWeapon() ~= self then return end
		if self.reloading then return end
		self:SendWeaponAnim( ACT_SHOTGUN_PUMP )
		self:EmitSound( "Weapon_Shotgun.Special1", 75 )
	end )
end

-- Mid-reload interrupt: cancel the feeding loop (reloading false stops the
-- timers and the finish guard), snap the tube shut with the pump motion,
-- and let the click that called us fire immediately.
function SWEP:InterruptReload()
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	self.reloading = false
	dbgPrint( "interrupt at clip=", self:Clip1() )
	SendStage( self, ply, ACT_SHOTGUN_PUMP )
	self:EmitSound( "Weapon_Shotgun.Special1", 75 )
	self:SetNextPrimaryFire( CurTime() + 0.3 )
	-- the engine's delayed fire: the click that interrupted keeps firing
	-- the tube as soon as the snap-shut settles (weapon_shotgun.cpp
	-- m_bDelayedFire1)
	local snap = self
	timer.Simple( 0.3, function()
		if not IsValid( snap ) or not IsValid( snap:GetOwner() ) or not snap:GetOwner():Alive() then return end
		if snap:GetOwner():GetActiveWeapon() ~= snap then return end
		if snap.reloading or snap:Clip1() <= 0 then return end
		if snap:GetOwner():KeyDown( IN_ATTACK ) then
			snap:SetNextPrimaryFire( 0 )
			snap:PrimaryAttack()
		end
	end )
end

-- Refill WITHOUT the base's idle anim: the reload paths below own the
-- shotgun's anim stages (and must not drive an ineligible VM).
function SWEP:FinishReload()
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local reserve = ply:GetAmmoCount( self.Primary.Ammo )
	local need = self.Primary.ClipSize - self:Clip1()
	local take = math.min( need, reserve )
	if take > 0 then
		ply:RemoveAmmo( take, self.Primary.Ammo )
		self:SetClip1( self:Clip1() + take )
	end
end

function SWEP:Reload()
	if self.reloading then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	if self:Clip1() >= self.Primary.ClipSize then return end
	if ply:GetAmmoCount( self.Primary.Ammo ) <= 0 then return end

	self.reloading = true
	local stim = ply:GetNWBool( "con_stim", false ) and 0.68 or 1

	-- Engine-faithful stages (weapon_shotgun.cpp): START dips the tube and
	-- opens the shell door, then each shell is its own ACT_VM_RELOAD cycle
	-- and fills the clip by ONE as its anim starts filling (the engine's
	-- FillClip ticks before every insert anim too), FINISH snaps the tube
	-- shut once the tube is full or the reserve runs dry. Durations are
	-- measured from the viewmodel and clamped so a bogus model read can
	-- never stretch the reload; stim compresses every stage.
	local startToken, startDur = PickStage( self, ply, START_TOKENS )
	local shellToken, shellDur = PickStage( self, ply, SHELL_TOKENS )
	local finishToken, finishDur = PickStage( self, ply, FINISH_TOKENS )

	startDur = math.Clamp( ( startDur > 0 and startDur or 0.5 ) * stim, 0.25, 1.0 )
	shellDur = math.Clamp( ( shellDur > 0 and shellDur or 0.5 ) * stim, 0.3, 0.9 )
	finishDur = math.max( ( finishDur > 0 and finishDur or 0.6 ) * stim, 0.4 )
	dbgPrint( "reload start=", string.format( "%.2f", startDur ),
		"step=", string.format( "%.2f", shellDur ),
		"finish=", string.format( "%.2f", finishDur ) )

	-- reload length derives from the shell count now, so the fire gate
	-- follows the same math
	local total = startDur + ( self.Primary.ClipSize - self:Clip1() ) * shellDur + finishDur
	self:SetNextPrimaryFire( CurTime() + total )

	if startToken then
		SendStage( self, ply, startToken )
	end
	-- Lua SWEPs get no anim events, so the reload clatter is emitted
	-- manually: one at the door drop, one per shell as it lands (the
	-- engine WeaponSound(RELOAD) inside its per-shell Reload step)
	self:EmitSound( self.Primary.ReloadSound or self.Primary.Sound, 68 )

	local function feedShell()
		if not IsValid( self ) then return end
		if not self.reloading then return end -- interrupted or already finished
		local owner = self:GetOwner()
		if not IsValid( owner ) or not owner:Alive() or owner:GetActiveWeapon() ~= self then
			-- switched away or died mid-feed: silent full completion, no
			-- anims on a holstered weapon (the bad-sequence family)
			self.reloading = false
			self:FinishReload()
			return
		end

		-- land ONE shell: the counter ticks as the insert anim begins,
		-- matching the engine's FillClip-before-anim order
		if self:Clip1() < self.Primary.ClipSize and owner:GetAmmoCount( self.Primary.Ammo ) > 0 then
			owner:RemoveAmmo( 1, self.Primary.Ammo )
			self:SetClip1( self:Clip1() + 1 )
			dbgPrint( "shell land=", self:Clip1(), "/", self.Primary.ClipSize )
			if shellToken then
				SendStage( self, ply, shellToken )
			end
			self:EmitSound( self.Primary.ReloadSound or self.Primary.Sound, 68 )
			timer.Simple( shellDur, feedShell )
			return
		end

		-- tube full (or reserve dry): snap shut with the FINISH stage
		self.reloading = false
		self:SetNextPrimaryFire( CurTime() + finishDur + 0.05 )
		if finishToken then
			SendStage( self, ply, finishToken )
		end
		timer.Simple( finishDur + 0.05, function()
			if not IsValid( self ) or not IsValid( self:GetOwner() ) or self:GetOwner():GetActiveWeapon() ~= self then return end
			if self.reloading then return end
			self:SendWeaponAnim( ACT_VM_IDLE )
		end )
	end

	timer.Simple( startDur, feedShell )
end
