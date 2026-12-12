-- Combine sniper headshot: hide the death ragdoll's head --------------------
-- The server's Player:GetRagdollEntity() is the hl2mp_ragdoll point entity,
-- not the visible clientside ragdoll, so server bone scaling never reaches
-- the corpse. The server only marks the victim with a NW2 flag; this module
-- applies the zero scale where the rendered ragdoll actually lives.

local FLAG = "con_sniper_headless"
local HEAD_BONES = {
	"ValveBiped.Bip01_Head1",
	"ValveBiped.Bip01_Head",
	"ValveBiped.Head1",
}
local zero = Vector( 0, 0, 0 )
-- The flag and the ragdoll arrive in either order. Retry briefly after the
-- flag so a ragdoll that is still being networked is caught too.
local RETRY_DELAYS = { 0, 0.05, 0.2 }

local function findHeadBone( ent )
	if not ( IsValid( ent ) and ent.LookupBone and ent.GetBoneCount and ent.GetBoneName ) then
		return nil
	end
	for _, name in ipairs( HEAD_BONES ) do
		local bone = ent:LookupBone( name )
		if bone and bone >= 0 then return bone end
	end
	for i = 0, ( ent:GetBoneCount() or 0 ) - 1 do
		local name = ent:GetBoneName( i )
		if name and string.find( string.lower( name ), "head", 1, true ) then
			return i
		end
	end
	return nil
end

local function hideHead( ragdoll )
	if not IsValid( ragdoll ) then return false end
	local bone = findHeadBone( ragdoll )
	if not bone then return false end
	ragdoll:ManipulateBoneScale( bone, zero )
	return true
end

local function isPlayer( ent )
	return IsValid( ent ) and ent.IsPlayer and ent:IsPlayer()
end

local function hidePlayerRagdoll( ply )
	if not isPlayer( ply ) or not ply.GetRagdollEntity then return false end
	return hideHead( ply:GetRagdollEntity() )
end

local function hasFlag( ply )
	return isPlayer( ply ) and ply.GetNW2Bool and ply:GetNW2Bool( FLAG ) == true
end

hook.Add( "CreateClientsideRagdoll", "contention_sniper_headless", function( entity, ragdoll )
	if hasFlag( entity ) then hideHead( ragdoll ) end
end )

-- EntityNetworkedVarChanged fires before the client value changes, so read
-- the new value from the hook argument instead of GetNW2Bool.
hook.Add( "EntityNetworkedVarChanged", "contention_sniper_headless", function( ent, name, _, newValue )
	if name ~= FLAG or newValue ~= true or not isPlayer( ent ) then return end
	for _, delay in ipairs( RETRY_DELAYS ) do
		timer.Simple( delay, function()
			if IsValid( ent ) then hidePlayerRagdoll( ent ) end
		end )
	end
end )

CON.Gore = CON.Gore or {}
CON.Gore.FindHeadBone = findHeadBone
CON.Gore.HideHead = hideHead
