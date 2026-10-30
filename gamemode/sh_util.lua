-- Shared utility helpers.

function CON.IsPlayer( e )
	return IsValid( e ) and e:IsPlayer()
end

function CON.EnemiesOf( teamId )
	if teamId == CON.TEAM_COMBINE then return { CON.TEAM_RESISTANCE } end
	if teamId == CON.TEAM_RESISTANCE then return { CON.TEAM_COMBINE } end
	return {}
end

function CON.TeamPosList( teamId )
	local out = {}
	for _, ply in ipairs( player.GetAll() ) do
		if ply:Alive() and ply:Team() == teamId then
			table.insert( out, ply:GetPos() )
		end
	end
	return out
end

function CON.TraceEye( ply, maxDist, filter )
	local src = IsValid( ply ) and ply:GetShootPos() or EyePos()
	local dir = IsValid( ply ) and ply:GetAimVector() or EyeAngles():Forward()
	local tr = util.TraceLine( {
		start = src,
		endpos = src + dir * ( maxDist or 2000 ),
		filter = filter or ply,
		mask = MASK_SOLID,
	} )
	return tr
end

-- Applies damage with a DamageInfo so attacker/inflictor credit works.
function CON.Damage( target, amount, attacker, inflictor, dmgType )
	if not IsValid( target ) or amount <= 0 then return end
	local dmg = DamageInfo()
	dmg:SetDamage( amount )
	dmg:SetAttacker( IsValid( attacker ) and attacker or entity( 1 ) )
	dmg:SetInflictor( IsValid( inflictor ) and inflictor or ( IsValid( attacker ) and attacker or entity( 1 ) ) )
	dmg:SetDamageType( dmgType or DMG_BULLET )
	target:TakeDamageInfo( dmg )
end

-- Radius explosion: visual + damage everyone with falloff. Friendly-fire is
-- filtered later by GM:PlayerShouldTakeDamage.
function CON.Explosion( pos, radius, dmgMax, attacker, inflictor )
	local fx = EffectData()
	fx:SetOrigin( pos )
	fx:SetNormal( Vector( 0, 0, 1 ) )
	fx:SetRadius( radius )
	util.Effect( "Explosion", fx )

	util.ScreenShake( pos, 8, 3, 0.6, radius * 2 )

	for _, ply in ipairs( player.GetAll() ) do
		if ply:Alive() then
			local d = pos:Distance( ply:WorldSpaceCenter() )
			if d < radius then
				local scale = 1 - ( d / radius )
				CON.Damage( ply, dmgMax * scale * scale, attacker, inflictor, DMG_BLAST )
			end
		end
	end

	local physComp = ents.FindInSphere( pos, radius )
	for _, e in ipairs( physComp ) do
		local phys = ( not e:IsWorld() ) and ( not CON.IsPlayer( e ) ) and e:GetPhysicsObject()
		if IsValid( phys ) then
			local dir = ( e:GetPos() - pos ):GetNormalized()
			local dist = pos:Distance( e:GetPos() )
			local power = 1200 * ( 1 - math.min( dist / radius, 1 ) )
			phys:ApplyForceCenter( dir * power * math.min( phys:GetMass(), 300 ) )
		end
	end
end

-- pushes a colorized beam to clients (used for tau cannon / tracer lines)
if SERVER then
	-- registered later in sv_gamemode via util.AddNetworkString
	function CON.FXBeam( start, endpos, color, life )
		net.Start( "con_fx_beam" )
		net.WriteVector( start )
		net.WriteVector( endpos )
		net.WriteColor( color )
		net.WriteFloat( life or 1 )
		net.Broadcast()
	end
end

function CON.Clamp01( n )
	return math.Clamp( n, 0, 1 )
end

function CON.Scanner( classnames )
	local out = {}
	for _, c in ipairs( classnames ) do
		for _, e in ipairs( ents.FindByClass( c ) ) do
			table.insert( out, e )
		end
	end
	return out
end

-- Map default spawn points (engine info_player_* ents) ----------------------
-- Deployment fallback when no Contention spawn point is available for a team:
-- team-specific classes are preferred, shared classes after.
CON.MapSpawnPriority = {
	[ CON.TEAM_COMBINE ] = { "info_player_combine", "info_player_start", "info_player_deathmatch" },
	[ CON.TEAM_RESISTANCE ] = { "info_player_rebel", "info_player_start", "info_player_deathmatch" },
}
CON.MapSpawnAny = { "info_player_deathmatch", "info_player_start", "info_player_rebel", "info_player_combine" }

function CON.GetMapSpawns( teamId )
	local order = CON.MapSpawnPriority[ teamId ] or CON.MapSpawnAny
	local out = {}
	for _, cls in ipairs( order ) do
		for _, e in ipairs( ents.FindByClass( cls ) ) do
			table.insert( out, e )
		end
	end
	if #out == 0 then
		for _, cls in ipairs( CON.MapSpawnAny ) do
			for _, e in ipairs( ents.FindByClass( cls ) ) do
				table.insert( out, e )
			end
		end
	end
	return out
end

function CON.IsMapSpawn( ent )
	if not IsValid( ent ) then return false end
	return string.find( ent:GetClass(), "^info_player_", 1, false ) ~= nil
end
