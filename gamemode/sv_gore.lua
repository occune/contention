-- Combine sniper lethal headshots -------------------------------------------
-- Presentation only. A lethal headshot from the Combine sniper hides the
-- head on the death ragdoll, throws a blood burst, and spawns a head piece
-- plus a few body gibs. Damage, hit detection and scoring are untouched.

local SNIPER = "contention_sniper"
local HEAD_BONES = {
	"ValveBiped.Bip01_Head1",
	"ValveBiped.Bip01_Head",
	"ValveBiped.Head1",
}
-- HL2 ships these four human gib chunks. There is no human head model, so
-- the detached head is a second ragdoll of the victim model with every bone
-- except the head scaled away.
local GIB_MODELS = {
	"models/gibs/hgibs.mdl",
	"models/gibs/hgibs_rib.mdl",
	"models/gibs/hgibs_spine.mdl",
	"models/gibs/hgibs_scapula.mdl",
}
local MAX_GORE_ENTS = 32
local goreEnts = {}
local zero = Vector( 0, 0, 0 )

local function track( ent, lifetime )
	if not IsValid( ent ) then return end
	goreEnts[ #goreEnts + 1 ] = ent
	while #goreEnts > MAX_GORE_ENTS do
		local oldest = table.remove( goreEnts, 1 )
		if IsValid( oldest ) then oldest:Remove() end
	end
	timer.Simple( lifetime, function()
		for i = #goreEnts, 1, -1 do
			if goreEnts[ i ] == ent then table.remove( goreEnts, i ) end
		end
		if IsValid( ent ) then ent:Remove() end
	end )
end

local function findHeadBone( ent )
	if not ( IsValid( ent ) and ent.LookupBone and ent.GetBoneCount and ent.GetBoneName ) then
		return nil
	end
	for _, name in ipairs( HEAD_BONES ) do
		local bone = ent:LookupBone( name )
		if bone and bone >= 0 then return bone end
	end
	local count = ent:GetBoneCount() or 0
	for i = 0, count - 1 do
		local name = ent:GetBoneName( i )
		if name and string.find( string.lower( name ), "head", 1, true ) then
			return i
		end
	end
	return nil
end

local function bloodBurst( pos, dir )
	if not ( util and util.Effect and EffectData ) then return end
	for _ = 1, 4 do
		local fx = EffectData()
		fx:SetOrigin( pos + Vector( math.Rand( -6, 6 ), math.Rand( -6, 6 ), math.Rand( -6, 6 ) ) )
		fx:SetNormal( dir )
		fx:SetScale( math.Rand( 1.2, 2.6 ) )
		util.Effect( "BloodImpact", fx, true, true )
	end

	local spray = EffectData()
	spray:SetOrigin( pos )
	spray:SetNormal( dir * 3 )
	spray:SetMagnitude( 1 )
	spray:SetScale( 12 )
	spray:SetColor( 0 )
	spray:SetFlags( 3 )
	util.Effect( "bloodspray", spray, true, true )

	if util.TraceLine and util.Decal and MASK_SOLID then
		local tr = util.TraceLine( {
			start = pos,
			endpos = pos + dir * 180,
			mask = MASK_SOLID,
		} )
		if tr.Hit and tr.HitPos and tr.HitNormal then
			util.Decal( "Blood", tr.HitPos + tr.HitNormal, tr.HitPos - tr.HitNormal )
		end
	end
end

local function spawnGib( pos, dir )
	if not ( ents and ents.Create ) then return end
	local gib = ents.Create( "prop_physics" )
	if not IsValid( gib ) then return end
	gib:SetModel( GIB_MODELS[ math.random( #GIB_MODELS ) ] )
	gib:SetPos( pos + Vector( math.Rand( -8, 8 ), math.Rand( -8, 8 ), math.Rand( -4, 8 ) ) )
	gib:SetAngles( Angle( math.Rand( 0, 360 ), math.Rand( 0, 360 ), math.Rand( 0, 360 ) ) )
	gib:Spawn()
	if not IsValid( gib ) then return end
	gib:Activate()
	if gib.SetCollisionGroup and COLLISION_GROUP_DEBRIS then
		gib:SetCollisionGroup( COLLISION_GROUP_DEBRIS )
	end
	local phys = gib.GetPhysicsObject and gib:GetPhysicsObject() or nil
	if IsValid( phys ) then
		phys:Wake()
		phys:SetVelocity( dir * math.Rand( 120, 260 )
			+ Vector( math.Rand( -80, 80 ), math.Rand( -80, 80 ), math.Rand( 40, 150 ) ) )
		phys:AddAngleVelocity( Vector( math.Rand( -220, 220 ), math.Rand( -220, 220 ), math.Rand( -220, 220 ) ) )
	end
	track( gib, 22 )
end

-- A second ragdoll of the same model starts in the death pose position and
-- keeps only its head bone visible. Physics still carries the whole skeleton,
-- so the head tumbles away from the body instead of hanging in the air.
local function spawnHeadPiece( victim, ragdoll, dir, targetHeadPos )
	if not ( ents and ents.Create and victim.GetModel ) then return end
	local head = ents.Create( "prop_ragdoll" )
	if not IsValid( head ) then return end
	head:SetModel( victim:GetModel() )
	head:SetPos( ragdoll:GetPos() )
	head:SetAngles( ragdoll:GetAngles() )
	if victim.GetSkin and head.SetSkin then head:SetSkin( victim:GetSkin() ) end
	if victim.GetNumBodyGroups and victim.GetBodygroup and head.SetBodygroup then
		for i = 0, ( victim:GetNumBodyGroups() or 0 ) - 1 do
			head:SetBodygroup( i, victim:GetBodygroup( i ) )
		end
	end
	head:Spawn()
	if not IsValid( head ) then return end
	head:Activate()

	local headBone = findHeadBone( head )
	if not headBone then
		head:Remove()
		return
	end
	-- The fresh ragdoll stands in its bind pose, so its head is not where the
	-- death ragdoll's head was. Shift the whole piece until the visible head
	-- sits at the detached head position.
	local pieceHeadPos = head.GetBonePosition and head:GetBonePosition( headBone ) or nil
	if targetHeadPos and pieceHeadPos then
		head:SetPos( head:GetPos() + ( targetHeadPos - pieceHeadPos ) )
	end
	for i = 0, ( head:GetBoneCount() or 0 ) - 1 do
		if i ~= headBone then head:ManipulateBoneScale( i, zero ) end
	end

	if head.SetCollisionGroup and COLLISION_GROUP_DEBRIS then
		head:SetCollisionGroup( COLLISION_GROUP_DEBRIS )
	end
	local count = head.GetPhysicsObjectCount and head:GetPhysicsObjectCount() or 0
	for i = 0, count - 1 do
		local phys = head.GetPhysicsObjectNum and head:GetPhysicsObjectNum( i ) or nil
		if IsValid( phys ) then
			phys:Wake()
			phys:AddVelocity( dir * math.Rand( 80, 180 ) + Vector( 0, 0, math.Rand( 70, 150 ) ) )
			phys:AddAngleVelocity( Vector( math.Rand( -160, 160 ), math.Rand( -160, 160 ), math.Rand( -160, 160 ) ) )
		end
	end
	track( head, 18 )
end

local function applyGore( victim, ragdoll, dir )
	if not IsValid( victim ) or victim.conSniperGoreApplied then return false end
	ragdoll = ragdoll or ( victim.GetRagdollEntity and victim:GetRagdollEntity() ) or nil
	if not IsValid( ragdoll ) then
		local attempts = ( victim.conSniperGoreAttempts or 0 ) + 1
		victim.conSniperGoreAttempts = attempts
		if attempts <= 5 then
			timer.Simple( 0.1, function()
				if IsValid( victim ) then applyGore( victim, nil, dir ) end
			end )
		end
		return false
	end
	victim.conSniperGoreApplied = true

	local headBone = findHeadBone( ragdoll )
	local headPos = headBone and ragdoll:GetBonePosition( headBone ) or nil
	if not headPos or headPos:LengthSqr() < 1 then
		headPos = victim.GetPos and victim:GetPos() + Vector( 0, 0, 64 ) or ragdoll:GetPos()
	end

	bloodBurst( headPos, dir )
	if headBone then
		ragdoll:ManipulateBoneScale( headBone, zero )
		spawnHeadPiece( victim, ragdoll, dir, headPos )
	end
	for _ = 1, math.random( 3, 5 ) do spawnGib( headPos, dir ) end
	return true
end

local function isSniper( ent )
	return IsValid( ent ) and ent.GetClass and ent:GetClass() == SNIPER
end

local function sniperKill( inflictor, attacker )
	if isSniper( inflictor ) then return true end
	if IsValid( attacker ) and attacker.IsPlayer and attacker:IsPlayer() then
		local active = attacker.GetActiveWeapon and attacker:GetActiveWeapon() or nil
		if isSniper( active ) then return true end
	end
	return false
end

local function shotDirection( attacker, headPos )
	if IsValid( attacker ) then
		local source = attacker.GetShootPos and attacker:GetShootPos() or nil
		if not source and attacker.WorldSpaceCenter then source = attacker:WorldSpaceCenter() end
		if source and headPos then
			local dir = headPos - source
			if dir:LengthSqr() > 1 then return dir:GetNormalized() end
		end
	end
	return Vector( 0, 0, 1 )
end

-- DamageInfo has no hit-group accessor, and LastHitGroup can be left over
-- from an earlier wound. Record the hit group as the engine scales each
-- player hit, then prefer the fresh record at death.
local recentHitGroup = setmetatable( {}, { __mode = "k" } )
hook.Add( "ScalePlayerDamage", "contention_sniper_hitgroup_track", function( ply, hitgroup )
	if IsValid( ply ) and ply:IsPlayer() then
		recentHitGroup[ ply ] = { group = hitgroup, at = CurTime() }
	end
end )

local function killingHitGroup( victim )
	local recent = recentHitGroup[ victim ]
	if recent and CurTime() - recent.at < 0.25 then return recent.group end
	if victim.LastHitGroup then return victim:LastHitGroup() end
	return nil
end

hook.Add( "PlayerDeath", "contention_sniper_headshot_gore", function( victim, inflictor, attacker )
	if not IsValid( victim ) or not victim:IsPlayer() then return end
	if killingHitGroup( victim ) ~= HITGROUP_HEAD then return end
	if not sniperKill( inflictor, attacker ) then return end

	local headPos = victim:GetPos() + Vector( 0, 0, 64 )
	local dir = shotDirection( attacker, headPos )
	-- The ragdoll is created in DoPlayerDeath just before PlayerDeath. Defer
	-- one tick so the physics ragdoll and its bone scales are fully live.
	timer.Simple( 0, function()
		if not IsValid( victim ) then return end
		local ragdoll = victim.GetRagdollEntity and victim:GetRagdollEntity() or nil
		applyGore( victim, ragdoll, dir )
	end )
end )

CON.Gore = CON.Gore or {}
CON.Gore.Apply = applyGore
CON.Gore.FindHeadBone = findHeadBone
CON.Gore.IsSniperKill = sniperKill
