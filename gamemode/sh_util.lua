-- Shared utility helpers.

function CON.IsPlayer( e )
	return IsValid( e ) and e:IsPlayer()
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

	-- Vehicle low-health burn (quirk #6): light the hull when its health
	-- drops into the burn band (<= 25%, the HL2 APC's burn-before-death
	-- pattern) and extinguish when welded back above it. The engine's
	-- flames bleed damage back through the vehicle health hook, so a
	-- burning hull keeps losing con_vhp until death (normal Explode
	-- path) or repair - no new damage model. IsOnFire guards both edges:
	-- re-Igniting every tick would reset the fuel, re-Extinguishing is
	-- just redundant traffic. hp < 0 (missing seed) skips instead of
	-- burning a full-health hull.
	local BURN_FRACTION = 0.25
	function CON.VehicleBurn( body, hp, max )
		if not IsValid( body ) or ( hp or 0 ) < 0 then return end
		if ( hp / math.max( max or 1, 1 ) ) <= BURN_FRACTION then
			if not body:IsOnFire() then body:Ignite( 20, 0 ) end
		elseif body:IsOnFire() then
			body:Extinguish()
		end
	end
end

function CON.Clamp01( n )
	return math.Clamp( n, 0, 1 )
end
