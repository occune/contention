AddCSLuaFile()

-- Combine Sniper primary. Right click cycles zoom, tight hipfire. The
-- world model is HL2's Combine sniper rifle; the Resistance Sniper carries
-- the stock crossbow instead (sh_classes.lua).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention Sniper"
SWEP.Slot = 0
SWEP.SlotPos = 1
SWEP.HoldType = "ar2"
-- HL2 ships no v_/c_ Combine sniper, so the world model doubles as the
-- first-person viewmodel. It has no hand bones, so GMod hands stay off.
SWEP.ViewModel = "models/weapons/w_combine_sniper.mdl"
SWEP.UseHands = false
SWEP.WorldModel = "models/weapons/w_combine_sniper.mdl"

-- The rifle model's origin is at its center, so it starts inside the
-- camera. Push it forward out of the near plane and shift the grip into
-- the lower-right corner like a normal held weapon. The model's local +X
-- points from the muzzle to the stock, so the viewmodel has to be flipped
-- around its own up axis. A yaw-only 180 would make the rifle swing through
-- the screen as the player looks up or down.
local VIEW_FORWARD = 38
local VIEW_RIGHT = 10
local VIEW_DOWN = 7

function SWEP:GetViewModelPosition( pos, ang )
	local viewAng = Angle( -ang.p, ang.y + 180, -ang.r )
	return pos + ang:Forward() * VIEW_FORWARD + ang:Right() * VIEW_RIGHT - ang:Up() * VIEW_DOWN, viewAng
end

SWEP.Primary = {
	Ammo = "357",
	ClipSize = 6,
	Delay = 1.5,
	Damage = 60,
	Spread = 0.4,
	-- No extra random direction: the scope reticle must match the shot.
	AimJitter = 0,
	NumShots = 1,
	Sound = "npc/sniper/sniper1.wav",
	ReloadSound = "npc/sniper/reload1.wav",
	ReloadTime = 2.2,
	Reserve = 36,
	Force = 600,
	TracerName = "Tracer",
	Recoil = 4.5,
}
SWEP.ContentionReserve = 36

SWEP.CanZoom = true

-- Half-Life 2's Overwatch sniper paints a thin blue laser from the rifle to
-- the target. npc_sniper uses effects/bluelaser1 with a 0 100 255 beam
-- colour; effects/blueblacklargebeam is the Strider's much wider cannon
-- beam, not the sniper's sight. The rifle has no muzzle attachment, so these
-- offsets are measured from the model's centred origin. Local +X points from
-- the muzzle to the stock.
SWEP.LaserBeamMaterial = "effects/bluelaser1"
SWEP.LaserDotMaterial = "effects/blueblackflash"
SWEP.LaserBeamColor = { r = 0, g = 100, b = 255 }
-- HL2's beam leaves the blue targeting lens on the front of the rifle
-- body, below the top scope (local x ~-2.4, z ~2.9). First person and the
-- visible world model share the same emitter.
SWEP.LaserMuzzle = { x = -2.55, y = 0, z = 2.92 }
SWEP.LaserRange = 8192
SWEP.LaserBeamWidth = 1
SWEP.LaserDotSize = 10

-- Widening the FOV takes up to 0.2 s. Re-drawing the world-space beam while
-- the lens is still narrow turns the additive beam into a full-screen flash,
-- so keep that beam hidden through a zoom-out, reload or deploy. The screen-
-- space beam below covers the transition, so the laser never disappears.
local LASER_RESUME_DELAY = 0.25
local ZOOM_FOVS = { 0, 40, 18 }
-- The scoped beam is drawn in screen space so the zoom cannot magnify it.
local HUD_BEAM_GLOW = 2
local HUD_DOT_SIZE = 12

-- Draw the scope mask directly instead of relying on the stock scope
-- texture, whose texture ID and elliptical lens do not render consistently.
-- The lens is a circle that spans the smaller screen dimension.
local SCOPE_SEGMENTS = 128
local scopeRing = {}
for i = 0, SCOPE_SEGMENTS - 1 do
	local a1 = ( i / SCOPE_SEGMENTS ) * math.pi * 2
	local a2 = ( ( i + 1 ) / SCOPE_SEGMENTS ) * math.pi * 2
	scopeRing[ i + 1 ] = { math.cos( a1 ), math.sin( a1 ), math.cos( a2 ), math.sin( a2 ) }
end

function SWEP:Deploy()
	local base = self.BaseClass
	if isfunction( base and base.Deploy ) then
		base.Deploy( self )
	end
	self.zoomLevel = 0
	self.laserResumeAt = CurTime() + LASER_RESUME_DELAY
	return true
end

function SWEP:OnRemove()
	local ply = self:GetOwner()
	if IsValid( ply ) then
		ply:SetFOV( 0, 0.1 )
		ply:EmitSound( "buttons/button9.wav", 60 )
	end
end

function SWEP:Reload()
	local ply = self:GetOwner()
	local wasZoomed = ( self.zoomLevel or 0 ) > 0
	self.zoomLevel = 0
	if wasZoomed then self.laserResumeAt = CurTime() + LASER_RESUME_DELAY end
	if IsValid( ply ) then ply:SetFOV( 0, 0.2 ) end
	self.BaseClass.Reload( self )
end

function SWEP:SecondaryAttack()
	if not self.CanZoom then return end
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local oldZoom = self.zoomLevel or 0
	self.zoomLevel = ( oldZoom + 1 ) % 3
	-- Narrowing into the scope keeps the beam visible. Widening it sweeps
	-- the viewmodel past the lens, so wait for that transition to finish.
	if self.zoomLevel < oldZoom then
		self.laserResumeAt = CurTime() + LASER_RESUME_DELAY
	end
	ply:SetFOV( ZOOM_FOVS[ self.zoomLevel + 1 ], 0.18 )
	local zoomSound = ( self.zoomLevel == 0 or self.zoomLevel < oldZoom )
		and "weapons/sniper/sniper_zoomout.wav"
		or "weapons/sniper/sniper_zoomin.wav"
	ply:EmitSound( zoomSound, 60 )
	self.BaseClass.SecondaryAttack( self )
end

function SWEP:SpreadVec()
	local spread = self.BaseClass.SpreadVec( self )
	if ( self.zoomLevel or 0 ) > 0 then
		return Vector( spread.x * 0.08, spread.y * 0.08, 0 )
	end
	return Vector( spread.x * 3.2, spread.y * 3.2, 0 )
end

if CLIENT then

-- In third person the engine draws this world model at the rifle's center,
-- which leaves most of it buried in the player. Hold the grip at the right
-- hand instead and aim the barrel along the player's view.
local WORLD_GRIP_FORWARD = 16
local WORLD_GRIP_UP = 4

-- The world model and its laser share this transform so the beam always
-- starts at the visible blue targeting lens, including on other clients.
function SWEP:GetWorldModelTransform( owner )
	local aim = owner:EyeAngles()
	local gripPos
	local attachment = owner:LookupAttachment( "anim_attachment_RH" )
	if attachment and attachment > 0 then
		local data = owner:GetAttachment( attachment )
		if data then gripPos = data.Pos end
	end
	if not gripPos then
		gripPos = owner:EyePos() + aim:Right() * 6 - aim:Up() * 6
	end

	local pos = gripPos + aim:Forward() * WORLD_GRIP_FORWARD + aim:Up() * WORLD_GRIP_UP
	return pos, Angle( -aim.p, aim.y + 180, -aim.r )
end

function SWEP:DrawWorldModel( flags )
	local owner = self:GetOwner()
	if not IsValid( owner ) then
		self:DrawModel( flags )
		return
	end

	local pos, ang = self:GetWorldModelTransform( owner )
	self:SetRenderOrigin( pos )
	self:SetRenderAngles( ang )
	self:DrawModel( flags )
	self:SetRenderOrigin( nil )
	self:SetRenderAngles( nil )
end

SWEP.DrawWorldModelTranslucent = SWEP.DrawWorldModel

local laserBeamMat
local laserDotMat

-- The viewmodel render matrix is still active in ViewModelDrawn, so the
-- scope emitter and the world trace endpoint project together with the rifle.
function SWEP:GetLaserMuzzle( vm )
	if not IsValid( vm ) then return end
	local pos = vm:GetPos()
	local ang = vm:GetAngles()
	local muzzle = self.LaserMuzzle
	return pos + ang:Forward() * muzzle.x + ang:Right() * muzzle.y + ang:Up() * muzzle.z
end

function SWEP:GetWorldLaserMuzzle( owner )
	local pos, ang = self:GetWorldModelTransform( owner )
	local muzzle = self.LaserMuzzle
	return pos + ang:Forward() * muzzle.x + ang:Right() * muzzle.y + ang:Up() * muzzle.z
end

function SWEP:GetLaserTrace( aimDir )
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local start = ply:GetShootPos()
	return util.TraceLine( {
		start = start,
		endpos = start + ( aimDir or ply:GetAimVector() ) * self.LaserRange,
		filter = ply,
		mask = MASK_SHOT,
	} )
end

local function drawLaser( wep, muzzle, trace )
	laserBeamMat = laserBeamMat or Material( wep.LaserBeamMaterial )
	laserDotMat = laserDotMat or Material( wep.LaserDotMaterial )
	local beamColor = wep.LaserBeamColor
	render.SetMaterial( laserBeamMat )
	render.DrawBeam( muzzle, trace.HitPos, wep.LaserBeamWidth, 0, 1,
		Color( beamColor.r, beamColor.g, beamColor.b, 255 ) )
	if trace.Hit then
		render.SetMaterial( laserDotMat )
		render.DrawSprite( trace.HitPos, wep.LaserDotSize, wep.LaserDotSize, Color( 255, 255, 255, 255 ) )
	end
end

-- The scoped beam is a HUD overlay: fixed pixel width and dot size, so the
-- zoom cannot turn the laser into a blue wash across the lens.
local function drawHudBeam( x1, y1, x2, y2, color )
	local dx, dy = x2 - x1, y2 - y1
	local length = math.sqrt( dx * dx + dy * dy )
	if length < 1 then return end
	local nx, ny = -dy / length, dx / length
	for i = -HUD_BEAM_GLOW, HUD_BEAM_GLOW do
		surface.SetDrawColor( color.r, color.g, color.b, i == 0 and 255 or 60 )
		surface.DrawLine( x1 + nx * i, y1 + ny * i, x2 + nx * i, y2 + ny * i )
	end
end

local function drawHudDot( wep, x, y )
	laserDotMat = laserDotMat or Material( wep.LaserDotMaterial )
	surface.SetMaterial( laserDotMat )
	surface.SetDrawColor( 255, 255, 255, 255 )
	surface.DrawTexturedRect( x - HUD_DOT_SIZE / 2, y - HUD_DOT_SIZE / 2, HUD_DOT_SIZE, HUD_DOT_SIZE )
end

-- Other clients draw the beam from the visible world-model muzzle. The
-- owning client uses ViewModelDrawn in first person, so this skips the
-- local player unless they are in third person.
function SWEP:DrawThirdPersonLaser()
	local ply = self:GetOwner()
	if not IsValid( ply ) then return end
	local muzzle = self:GetWorldLaserMuzzle( ply )
	local trace = self:GetLaserTrace()
	if not muzzle or not trace then return end
	drawLaser( self, muzzle, trace )
end

function SWEP:ViewModelDrawn( vm )
	local muzzle = self:GetLaserMuzzle( vm )
	if not muzzle then return end
	-- The HUD beam follows the same lens and recoil direction as the world
	-- beam. Project the lens now, while the viewmodel transform is active.
	self.laserLensScreen = muzzle:ToScreen()
	-- The viewmodel transform includes the recoil view punch, while the
	-- player's raw aim vector does not. Trace along the punched rifle so the
	-- beam stays on it instead of swinging below the crosshair.
	self.laserAimDir = vm:GetAngles():Forward() * -1

	-- While scoped, a world-space beam is magnified by the narrow FOV and
	-- fills the lens. DrawHUD draws a screen-space beam instead.
	if ( self.zoomLevel or 0 ) > 0 then return end
	-- Widening the FOV after a zoom-out, reload or deploy sweeps the
	-- viewmodel past the lens. The HUD beam covers this gap.
	if ( self.laserResumeAt or 0 ) > CurTime() then return end

	local trace = self:GetLaserTrace( self.laserAimDir )
	if not trace then return end
	drawLaser( self, muzzle, trace )
end

-- The owning client draws the first-person beam in screen space while the
-- scope is up, and while the world beam waits for a widening FOV.
function SWEP:DrawFirstPersonLaserHUD()
	local ply = self:GetOwner()
	local lp = LocalPlayer()
	if not IsValid( ply ) or not IsValid( lp ) then return end
	if ply ~= lp or lp:ShouldDrawLocalPlayer() then return end

	local lens = self.laserLensScreen
	local aimDir = self.laserAimDir
	if not lens or not lens.x or not lens.y or not aimDir then return end
	local trace = self:GetLaserTrace( aimDir )
	if not trace then return end
	local target = trace.HitPos:ToScreen()
	if not target or not target.x or not target.y then return end

	drawHudBeam( lens.x, lens.y, target.x, target.y, self.LaserBeamColor )
	if trace.Hit then drawHudDot( self, target.x, target.y ) end
end

hook.Add( "PostDrawTranslucentRenderables", "contention_sniper_lasers", function( bDepth, bSkybox )
	if bDepth or bSkybox then return end
	local lp = LocalPlayer()
	local localThirdPerson = IsValid( lp ) and lp:ShouldDrawLocalPlayer()
	for _, ply in ipairs( player.GetAll() ) do
		if IsValid( ply ) and ply:Alive() and ( ply ~= lp or localThirdPerson ) then
			local wep = ply:GetActiveWeapon()
			if IsValid( wep ) and wep.DrawThirdPersonLaser then
				wep:DrawThirdPersonLaser()
			end
		end
	end
end )

function SWEP:DrawHUD()
	local scoped = ( self.zoomLevel or 0 ) > 0
	-- Draw before the scope mask so the black ring clips the beam, and keep
	-- it up while the world beam waits for a widening FOV.
	if scoped or ( self.laserResumeAt or 0 ) > CurTime() then
		self:DrawFirstPersonLaserHUD()
	end
	if not scoped then return end

	local w, h = ScrW(), ScrH()
	local cx, cy = w / 2, h / 2
	local radius = math.min( w, h ) / 2
	local outer = math.max( w, h ) * 1.5

	-- A ring of black quads leaves only the circular lens visible.
	surface.SetDrawColor( 0, 0, 0, 255 )
	draw.NoTexture()
	for _, seg in ipairs( scopeRing ) do
		surface.DrawPoly( {
			{ x = cx + seg[ 1 ] * radius, y = cy + seg[ 2 ] * radius },
			{ x = cx + seg[ 1 ] * outer, y = cy + seg[ 2 ] * outer },
			{ x = cx + seg[ 3 ] * outer, y = cy + seg[ 4 ] * outer },
			{ x = cx + seg[ 3 ] * radius, y = cy + seg[ 4 ] * radius },
		} )
	end

	surface.SetDrawColor( 8, 8, 8, 230 )
	surface.DrawCircle( cx, cy, radius, 8, 8, 8, 230 )
	surface.DrawLine( cx - radius, cy, cx - 12, cy )
	surface.DrawLine( cx + 12, cy, cx + radius, cy )
	surface.DrawLine( cx, cy - radius, cx, cy - 12 )
	surface.DrawLine( cx, cy + 12, cx, cy + radius )
	surface.DrawRect( cx - 1, cy - 1, 2, 2 )
end

end -- CLIENT
