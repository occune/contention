AddCSLuaFile()

-- Combine Sniper primary. Right click cycles zoom, tight hipfire. The
-- world model is HL2's Combine sniper rifle; the Resistance Sniper carries
-- the stock crossbow instead (sh_classes.lua).

SWEP.Base = "contention_base"
SWEP.PrintName = "Contention Sniper"
SWEP.Slot = 0
SWEP.SlotPos = 1
-- The rifle is long and scoped, so it needs a shouldered carry pose. The
-- ar2 run pose keeps the right hand at hip height, which drags the stock
-- through the torso. HL2's RPG pose puts the right hand at chest height and
-- the stock against the right shoulder while idle and running; the sniper's
-- world-model transform below then lines the grip up with that hand.
SWEP.HoldType = "rpg"
-- HL2 ships no v_/c_ Combine sniper, so the world model doubles as the
-- first-person viewmodel. It has no hand bones, so the engine hands stay off
-- and the client draws c_ hands on a hidden donor rig instead (see
-- SWEP:DrawViewModelHands).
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
-- The scoped dot is drawn in screen space; 32 px keeps it readable without
-- turning the scope lens into a blue wash.
SWEP.LaserDotHudSize = 32

-- Widening the FOV takes up to 0.2 s. Re-drawing the world-space beam while
-- the lens is still narrow turns the additive beam into a full-screen flash,
-- so keep that beam hidden through a zoom-out, reload or deploy. The HUD dot
-- below covers the transition, so the laser never disappears.
local LASER_RESUME_DELAY = 0.25
local ZOOM_FOVS = { 0, 40, 18 }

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
	if CLIENT and IsValid( self.ContentionWorldModel ) then
		self.ContentionWorldModel:Remove()
		self.ContentionWorldModel = nil
	end
	if CLIENT and self.RemoveViewModelHands then self:RemoveViewModelHands() end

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

-- Third-person placement: anchor the rifle to the engine's right-hand weapon
-- attachment. Do not replace it with player aim or a hand-bone matrix.
--
-- Measured on a headless server (combine_soldier and prisonguard, idle and
-- run RPG poses): the anim_attachment_RH forward axis points about 12.5
-- degrees below the aim, and HL2's own w_rocket_launcher compensates by
-- running its tube 13 degrees above that axis (exhaust at -27.3/-0.5 and
-- muzzle at 15.6/9.4 in attachment forward/up). Following the bare
-- attachment axis left the sniper drooping nose-down against the pose, so the
-- rifle gets the same 13-degree lift.
--
-- WORLD_GRIP is the centre of the rifle's pistol grip in model space (the
-- mesh's grip column spans x 13..20, z -2..-7). It sits in the right palm;
-- with the lift, the butt lands on the right shoulder (about 13 units behind
-- the hand) and the fore-end rests on the left hand of the RPG pose.
local WORLD_PITCH_UP = 13
local WORLD_GRIP = { x = 17, y = 0, z = -4.5 }
local worldGripAdjust = CreateClientConVar(
	"con_sniper_grip_adjust", "0", true, false,
	"Extra vertical offset for the Combine sniper world model relative to the right hand.",
	-10, 10
)

local function getWorldGripAdjust()
	return worldGripAdjust and worldGripAdjust:GetFloat() or 0
end

-- Rifle axes from a hand frame. The model's local +X points from the muzzle
-- to the stock, so +X runs backwards along the lifted bore line.
local function rifleTransform( handPos, handAng )
	local rad = math.rad( WORLD_PITCH_UP )
	local c, s = math.cos( rad ), math.sin( rad )
	local f, u = handAng:Forward(), handAng:Up()
	local back = ( f * c + u * s ) * -1
	local up = u * c - f * s
	local left = handAng:Right() * -1
	-- Model +Y is the hand's right (the yaw-flipped left axis).
	local pos = handPos - back * WORLD_GRIP.x + left * WORLD_GRIP.y - up * WORLD_GRIP.z
		+ u * getWorldGripAdjust()
	return pos, back:AngleEx( up )
end

-- The world model and its laser share this transform so the beam always
-- starts at the visible blue targeting lens, including on other clients.
function SWEP:GetWorldModelTransform( owner )
	local attachment
	if owner.LookupAttachment and owner.GetAttachment then
		attachment = owner:LookupAttachment( "anim_attachment_RH" )
	end
	local hand = attachment and attachment > 0 and owner:GetAttachment( attachment )
	if hand then
		return rifleTransform( hand.Pos, hand.Ang )
	end

	-- Models without a right-hand weapon attachment use the familiar eye
	-- anchor. This is only a missing-attachment fallback, not an animation
	-- heuristic: never override a valid hand attachment with a guessed pose.
	-- Pre-tilt the virtual hand down so the lifted rifle lies along the aim.
	local aim = owner:EyeAngles()
	local gripPos = owner:EyePos() + aim:Right() * 6 - aim:Up() * 6
	return rifleTransform( gripPos, Angle( aim.p + WORLD_PITCH_UP, aim.y, aim.r ) )
end

-- Draw a dedicated clientside model. The SWEP entity itself stays at
-- its networked weapon position; changing its render-origin override has
-- proved unreliable for this weapon's third-person model. Explicitly moving
-- a no-draw ClientsideModel makes the rendered transform unambiguous.
function SWEP:DrawWorldModel( flags )
	local worldModel = self.ContentionWorldModel
	if not IsValid( worldModel ) then
		worldModel = ClientsideModel( self.WorldModel, RENDERGROUP_OPAQUE )
		if not IsValid( worldModel ) then return end
		worldModel:SetNoDraw( true )
		self.ContentionWorldModel = worldModel
	end

	local owner = self:GetOwner()
	local pos, ang
	if IsValid( owner ) then
		pos, ang = self:GetWorldModelTransform( owner )
	else
		pos, ang = self:GetPos(), self:GetAngles()
	end

	worldModel:SetPos( pos )
	worldModel:SetAngles( ang )
	worldModel:SetupBones()
	worldModel:DrawModel( flags )
end

-- The Combine sniper model is opaque; drawing the same clientside model in
-- both render passes would make it appear doubled.
function SWEP:DrawWorldModelTranslucent()
end

-- Temporary client-side diagnostic for third-person placement. Run
-- "con_sniper_debug" in the client console while a player has the Combine
-- sniper equipped. This avoids requiring lua_run_cl / sv_allowcslua.
if concommand and concommand.Add then
	concommand.Add( "con_sniper_debug", function()
		local prefix = "[Contention sniper debug] "
		local found = 0
	
		local function value( v )
			if v == nil then return "unavailable" end
			return tostring( v )
		end
	
		local function read( ent, method, ... )
			if not IsValid( ent ) or not ent[ method ] then return nil, "unsupported" end
			local ok, a, b = pcall( ent[ method ], ent, ... )
			if not ok then return nil, "error: " .. tostring( a ) end
			return a, b
		end
	
		print( prefix .. "build " .. value( CON and CON.BUILD ) .. "; scanning active weapons..." )
		for _, ply in ipairs( player.GetAll() ) do
			if IsValid( ply ) then
				local wep = ply:GetActiveWeapon()
				if IsValid( wep ) and wep:GetClass() == "contention_sniper" then
					found = found + 1
					if ply.SetupBones then ply:SetupBones() end
	
					local model = read( ply, "GetModel" )
					local hold = read( wep, "GetHoldType" )
					local sequence = read( ply, "GetSequence" )
					local sequenceName = sequence and read( ply, "GetSequenceName", sequence )
					local activity = sequence and read( ply, "GetSequenceActivity", sequence )
					local cycle = read( ply, "GetCycle" )
					local playback = read( ply, "GetPlaybackRate" )
					local aim = read( ply, "GetAimVector" )
					local eyeAngles = read( ply, "EyeAngles" )
					local eyePos = read( ply, "EyePos" )
	
					local attachmentID = read( ply, "LookupAttachment", "anim_attachment_RH" )
					local attachment = attachmentID and attachmentID > 0
						and read( ply, "GetAttachment", attachmentID ) or nil
					local boneID = read( ply, "LookupBone", "ValveBiped.Bip01_R_Hand" )
					local boneMatrix = boneID and boneID >= 0
						and read( ply, "GetBoneMatrix", boneID ) or nil
					local bonePos = boneMatrix and boneMatrix:GetTranslation() or nil
					local boneAng = boneMatrix and boneMatrix:GetAngles() or nil
	
					local worldPos, worldAng
					if wep.GetWorldModelTransform then
						local ok, pos, ang = pcall( wep.GetWorldModelTransform, wep, ply )
						if ok then worldPos, worldAng = pos, ang
						else worldPos = "ERROR: " .. tostring( pos ) end
					end
	
					print( prefix .. "----- player " .. found .. " -----" )
					print( prefix .. "name/model: " .. value( ply:Nick() ) .. " / " .. value( model ) )
					print( prefix .. "weapon/hold: " .. value( wep:GetClass() ) .. " / " .. value( hold ) )
					print( prefix .. "sequence/activity/cycle/rate: " .. value( sequence ) .. " / "
						.. value( sequenceName ) .. " / " .. value( activity ) .. " / "
						.. value( cycle ) .. " / " .. value( playback ) )
					print( prefix .. "eye pos/angles: " .. value( eyePos ) .. " / " .. value( eyeAngles ) )
					print( prefix .. "aim vector: " .. value( aim ) )
					print( prefix .. "RH attachment id/pos/ang: " .. value( attachmentID ) .. " / "
						.. value( attachment and attachment.Pos ) .. " / "
						.. value( attachment and attachment.Ang ) )
					print( prefix .. "R hand bone id/pos/ang: " .. value( boneID ) .. " / "
						.. value( bonePos ) .. " / " .. value( boneAng ) )
					print( prefix .. "scripted rifle pos/ang: " .. value( worldPos ) .. " / " .. value( worldAng ) )
					print( prefix .. "client grip adjust: " .. value( getWorldGripAdjust() ) .. " (set with con_sniper_grip_adjust)" )
	
					if attachment and attachment.Pos and worldPos and isvector( worldPos ) then
						print( prefix .. "attachment-to-model-origin distance: "
							.. value( attachment.Pos:Distance( worldPos ) ) )
					end
				end
			end
		end
	
		if found == 0 then
			local lp = LocalPlayer()
			local active = IsValid( lp ) and lp:GetActiveWeapon() or nil
			print( prefix .. "No active contention_sniper found. Local active weapon: "
				.. value( IsValid( active ) and active:GetClass() or nil ) )
		else
			print( prefix .. "Found " .. found .. " active Combine sniper(s)." )
		end
		print( prefix .. "end; copy all [Contention sniper debug] lines from this client console." )
	end )
end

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

-- The blueblackflash dot sprite ignores the depth buffer, so a dot on the far
-- side of a wall shows through it. Trace from the current view to a point
-- lifted just off the hit surface; any map brush in between hides the dot.
local DOT_VIS_LIFT = 2

function SWEP:IsLaserDotVisible( trace )
	if not EyePos then return true end
	local eye = EyePos()
	local hitPos = trace.HitPos
	local lift = trace.HitNormal
	if not lift or ( lift.x == 0 and lift.y == 0 and lift.z == 0 ) then
		local toEye = eye - hitPos
		local len = toEye:Length()
		if len <= DOT_VIS_LIFT then return true end
		lift = toEye * ( 1 / len )
	end
	local vis = util.TraceLine( {
		start = eye,
		endpos = hitPos + lift * DOT_VIS_LIFT,
		mask = MASK_SOLID_BRUSHONLY,
	} )
	return not vis or not vis.Hit
end

local function drawLaser( wep, muzzle, trace )
	laserBeamMat = laserBeamMat or Material( wep.LaserBeamMaterial )
	laserDotMat = laserDotMat or Material( wep.LaserDotMaterial )
	local beamColor = wep.LaserBeamColor
	render.SetMaterial( laserBeamMat )
	render.DrawBeam( muzzle, trace.HitPos, wep.LaserBeamWidth, 0, 1,
		Color( beamColor.r, beamColor.g, beamColor.b, 255 ) )
	if trace.Hit and wep:IsLaserDotVisible( trace ) then
		render.SetMaterial( laserDotMat )
		render.DrawSprite( trace.HitPos, wep.LaserDotSize, wep.LaserDotSize, Color( 255, 255, 255, 255 ) )
	end
end

local function drawHudDot( wep, x, y )
	laserDotMat = laserDotMat or Material( wep.LaserDotMaterial )
	local size = wep.LaserDotHudSize
	surface.SetMaterial( laserDotMat )
	surface.SetDrawColor( 255, 255, 255, 255 )
	surface.DrawTexturedRect( x - size / 2, y - size / 2, size, size )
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

-- First-person c_ hands. The rifle viewmodel has a single bone, so the
-- player's hands entity has nothing to bonemerge onto. A hidden c_irifle
-- (HL2's AR2 viewmodel, a two-handed shouldered rifle pose) supplies the arm
-- skeleton: a clientside copy of the player's hands model bonemerges onto it,
-- and only the hands are drawn. The rig is shifted so the AR2's grip (its
-- "Base" bone, measured on a headless server at forward 13.6, right 5.85,
-- down 4.17 in view space) lands on the sniper's pistol grip.
local HANDS_RIG_MODEL = "models/weapons/c_irifle.mdl"
local RIG_GRIP = { forward = 13.64, right = 5.85, up = -4.17 }
local RIFLE_GRIP_MODEL = { x = 17, y = 0, z = -4.5 }
-- Sniper grip in view space: model +X runs backwards along the view.
local RIG_SHIFT = {
	forward = ( VIEW_FORWARD - RIFLE_GRIP_MODEL.x ) - RIG_GRIP.forward,
	right = ( VIEW_RIGHT + RIFLE_GRIP_MODEL.y ) - RIG_GRIP.right,
	up = ( -VIEW_DOWN + RIFLE_GRIP_MODEL.z ) - RIG_GRIP.up,
}
SWEP.HandsRigShift = RIG_SHIFT

local function handsModelFor( ply )
	local hands = ply.GetHands and ply:GetHands()
	if IsValid( hands ) and hands.GetModel then
		local model = hands:GetModel()
		if model and model ~= "" then return model, hands end
	end
	if CON and ply:Team() == CON.TEAM_COMBINE then return "models/weapons/c_arms_combine.mdl" end
	return "models/weapons/c_arms_citizen.mdl"
end

function SWEP:RemoveViewModelHands()
	if IsValid( self.HandsModel ) then self.HandsModel:Remove() end
	if IsValid( self.HandsRig ) then self.HandsRig:Remove() end
	self.HandsModel, self.HandsRig = nil, nil
end

function SWEP:Holster()
	if CLIENT then self:RemoveViewModelHands() end
	return true
end

function SWEP:DrawViewModelHands( vm )
	local ply = self:GetOwner()
	if not ( IsValid( ply ) and IsValid( vm ) and ClientsideModel ) then return end
	local model, source = handsModelFor( ply )

	local rig = self.HandsRig
	if not IsValid( rig ) then
		rig = ClientsideModel( HANDS_RIG_MODEL, RENDERGROUP_VIEWMODEL )
		if not IsValid( rig ) then return end
		rig:SetNoDraw( true )
		local idle = rig:SelectWeightedSequence( ACT_VM_IDLE )
		if idle and idle >= 0 then rig:ResetSequence( idle ) end
		self.HandsRig = rig
	end
	local hands = self.HandsModel
	if not IsValid( hands ) or hands:GetModel() ~= model then
		if IsValid( hands ) then hands:Remove() end
		hands = ClientsideModel( model, RENDERGROUP_VIEWMODEL )
		if not IsValid( hands ) then return end
		hands:SetNoDraw( true )
		hands:SetParent( rig )
		hands:AddEffects( EF_BONEMERGE )
		self.HandsModel = hands
	end
	if IsValid( source ) then
		hands:SetSkin( source:GetSkin() )
		for i = 0, ( source:GetNumBodyGroups() or 1 ) - 1 do
			hands:SetBodygroup( i, source:GetBodygroup( i ) )
		end
	end

	-- Undo the viewmodel's flip to recover the view frame it was placed in,
	-- so the hands follow the rifle through bob, sway and recoil.
	local vmAng = vm:GetAngles()
	local viewAng = Angle( -vmAng.p, vmAng.y - 180, -vmAng.r )
	local f, r, u = viewAng:Forward(), viewAng:Right(), viewAng:Up()
	local eye = vm:GetPos() - f * VIEW_FORWARD - r * VIEW_RIGHT + u * VIEW_DOWN
	rig:SetPos( eye + f * RIG_SHIFT.forward + r * RIG_SHIFT.right + u * RIG_SHIFT.up )
	rig:SetAngles( viewAng )
	rig:FrameAdvance()
	rig:SetupBones()
	hands:DrawModel()
end

function SWEP:ViewModelDrawn( vm )
	self:DrawViewModelHands( vm )
	local muzzle = self:GetLaserMuzzle( vm )
	if not muzzle then return end
	-- The viewmodel transform includes the recoil view punch, while the
	-- player's raw aim vector does not. Trace along the punched rifle so the
	-- laser stays on it instead of swinging below the crosshair.
	self.laserAimDir = vm:GetAngles():Forward() * -1

	-- While scoped, a world-space beam and dot are magnified by the narrow
	-- FOV. DrawHUD draws only a fixed-size dot instead.
	if ( self.zoomLevel or 0 ) > 0 then return end
	-- Widening the FOV after a zoom-out, reload or deploy sweeps the
	-- viewmodel past the lens. The HUD dot covers this gap.
	if ( self.laserResumeAt or 0 ) > CurTime() then return end

	local trace = self:GetLaserTrace( self.laserAimDir )
	if not trace then return end
	drawLaser( self, muzzle, trace )
end

-- While scoped, or while the world beam waits for a widening FOV, draw only
-- the impact dot. A beam would be magnified by the scope and cross the lens.
function SWEP:DrawFirstPersonLaserDotHUD()
	local ply = self:GetOwner()
	local lp = LocalPlayer()
	if not IsValid( ply ) or not IsValid( lp ) then return end
	if ply ~= lp or lp:ShouldDrawLocalPlayer() then return end

	local aimDir = self.laserAimDir
	if not aimDir then return end
	local trace = self:GetLaserTrace( aimDir )
	if not trace or not trace.Hit or not self:IsLaserDotVisible( trace ) then return end
	local target = trace.HitPos:ToScreen()
	if not target or not target.x or not target.y then return end

	drawHudDot( self, target.x, target.y )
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

-- SWEP:DrawHUD runs after every HUDPaint hook, so a scope mask drawn there
-- painted over the whole Contention HUD. The scope draws from
-- HUDPaintBackground instead, beneath the HUD. DrawHUD keeps only the
-- unscoped dot that covers a widening FOV.
function SWEP:DrawHUD()
	if ( self.zoomLevel or 0 ) > 0 then return end
	if ( self.laserResumeAt or 0 ) > CurTime() then
		self:DrawFirstPersonLaserDotHUD()
	end
end

function SWEP:DrawScopeOverlay()
	if ( self.zoomLevel or 0 ) <= 0 then return end
	-- Draw before the scope mask so the black ring clips the dot.
	self:DrawFirstPersonLaserDotHUD()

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

hook.Add( "HUDPaintBackground", "contention_sniper_scope", function()
	local lp = LocalPlayer()
	if not IsValid( lp ) or not lp:Alive() then return end
	local wep = lp:GetActiveWeapon()
	if IsValid( wep ) and wep.DrawScopeOverlay then
		wep:DrawScopeOverlay()
	end
end )

end -- CLIENT
