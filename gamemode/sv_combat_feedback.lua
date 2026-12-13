-- Server-authoritative kill feed and hit confirmations. This is presentation
-- only: it does not award points or alter the gamemode's damage rules.
util.AddNetworkString( "con_combat_death" )
util.AddNetworkString( "con_combat_hit" )

CON.CombatFeedback = {}
local feedback = CON.CombatFeedback
local nextHit = setmetatable( {}, { __mode = "k" } )
local lastPlayerDamage = setmetatable( {}, { __mode = "k" } )

-- Remember the current damage type before a lethal hit invokes PlayerDeath.
-- The engine can report the victim as their own attacker for falls, which is
-- not a deliberate suicide. This hook observes only and never changes damage.
hook.Add( "EntityTakeDamage", "contention_combat_damage_cause", function( target, dmginfo )
	if IsValid( target ) and target:IsPlayer() then
		lastPlayerDamage[ target ] = { flags = dmginfo:GetDamageType(), time = CurTime() }
	end
end )

local function playerAttacker( attacker, inflictor )
	local function resolve( ent )
		if not IsValid( ent ) then return nil end
		if ent:IsPlayer() then return ent end
		if IsValid( ent.conContention ) and ent.conContention.IsPlayer and ent.conContention:IsPlayer() then
			return ent.conContention
		end
		if ent.GetNWEntity and ( not ent.GetNWInt or ent:GetNWInt( "con_owner", -1 ) ~= 0 ) then
			local caller = ent:GetNWEntity( "con_caller" )
			if IsValid( caller ) and caller.IsPlayer and caller:IsPlayer() then return caller end
		end
		-- Only follow the actual damaging entity's owner (e.g. an RPG missile).
		-- Do not substitute someone's currently held weapon or an unrelated owner.
		if ent.GetOwner then
			local owner = ent:GetOwner()
			if IsValid( owner ) and owner:IsPlayer() then return owner end
		end
		return nil
	end
	local credited = resolve( attacker )
	if credited then return credited end
	if IsValid( inflictor ) and ( not IsValid( attacker ) or attacker == game.GetWorld() or attacker == inflictor ) then
		return resolve( inflictor )
	end
	return nil
end

local function hostile( target, attacker )
	if not IsValid( target ) or not IsValid( attacker ) or target == attacker or not CON.IsCombatTeam( attacker:Team() ) then return false end
	if target:IsPlayer() then
		return CON.IsCombatTeam( target:Team() ) and attacker:Team() ~= target:Team()
	end
	if not target:IsNPC() then return false end
	local owner = target:GetNWInt( "con_owner", 0 )
	if CON.IsCombatTeam( owner ) then return owner ~= attacker:Team() end
	return target:Disposition( attacker ) == D_HT
end

local function sendHit( attacker, killed )
	if not IsValid( attacker ) or not attacker:IsPlayer() or attacker:IsBot() then return end
	local now = CurTime()
	-- Collapse shotgun pellets and rapid repeated damage; kills always pass.
	if not killed and now < ( nextHit[ attacker ] or 0 ) then return end
	nextHit[ attacker ] = now + 0.06
	net.Start( "con_combat_hit" )
	net.WriteBool( killed )
	net.Send( attacker )
end

local names = {
	contention_smg = "SMG", contention_ar2 = "AR2", contention_shotgun = "Shotgun",
	contention_sniper = "Sniper", contention_rpg = "RPG", weapon_rpg = "Laser RPG", weapon_pistol = "Pistol",
	weapon_crossbow = "Crossbow", crossbow_bolt = "Crossbow", weapon_frag = "Grenade",
	npc_grenade_frag = "Grenade", rpg_missile = "RPG",
	weapon_slam = "SLAM", npc_tripmine = "SLAM", npc_satchel = "SLAM",
	contention_veh_apc = "APC", prop_vehicle_apc = "APC", contention_veh_heli = "Helicopter",
	prop_vehicle_jeep = "Jeep", npc_turret_floor = "Turret", npc_combinegunship = "Gunship",
	npc_antlion = "Antlion", npc_headcrab = "Headcrab", npc_headcrab_fast = "Fast Headcrab",
	npc_headcrab_black = "Poison Headcrab",
	grenade_helicopter = "Bomb", trigger_hurt = "Environment", worldspawn = "World",
}

local function entityName( ent )
	if not IsValid( ent ) or ent == game.GetWorld() then return "World", 0 end
	if ent:IsPlayer() then return ent:Nick(), ent:Team() end
	local class = ent:GetClass()
	return names[ class ] or string.gsub( class, "_", " " ), ent:GetNWInt( "con_owner", 0 )
end

local function weaponName( attacker, inflictor, credited )
	local source = inflictor
	-- For direct player fire only, the engine sometimes reports the player as
	-- inflictor; use the active weapon in that specific case.
	if IsValid( source ) and source == attacker and source:IsPlayer() then
		local active = source:GetActiveWeapon()
		if IsValid( active ) then source = active end
	end
	if ( not IsValid( source ) or source == game.GetWorld() ) and IsValid( attacker ) then
		source = attacker
	end
	if not IsValid( source ) or source == game.GetWorld() then return "World" end
	local class = source:GetClass()
	if names[ class ] then return names[ class ] end
	if source:IsWeapon() then
		local stored = weapons.GetStored( class )
		if stored and stored.PrintName and stored.PrintName ~= "" then return stored.PrintName end
	end
	if source == credited then return "Combat" end
	return string.gsub( class, "_", " " )
end

local function broadcastDeath( killer, killerTeam, weapon, victim, victimTeam )
	net.Start( "con_combat_death" )
	net.WriteString( killer )
	net.WriteUInt( CON.IsCombatTeam( killerTeam ) and killerTeam or 0, 2 )
	net.WriteString( weapon )
	net.WriteString( victim )
	net.WriteUInt( CON.IsCombatTeam( victimTeam ) and victimTeam or 0, 2 )
	net.Broadcast()
end

hook.Add( "PlayerDeath", "contention_combat_feed", function( victim, inflictor, attacker )
	local last = lastPlayerDamage[ victim ]
	lastPlayerDamage[ victim ] = nil
	-- The kill cam reads this value. Clear it first so a suicide, an
	-- environmental death, or a redeploy cannot show an old killer.
	victim:SetNWEntity( "con_killer", NULL )
	-- These are administrative/deploy transitions, not combat eliminations.
	if victim.conRedeploy or victim.conTeamSwitch then return end
	local credited = playerAttacker( attacker, inflictor )
	local victimName, victimTeam = entityName( victim )
	local environmental = attacker == victim or not IsValid( attacker ) or attacker == game.GetWorld()
	if environmental and last and CurTime() - last.time <= 0.25 and bit.band( last.flags, DMG_FALL ) ~= 0 then
		broadcastDeath( "", 0, "Fall", victimName, victimTeam )
		return
	end
	if attacker == victim or credited == victim then
		broadcastDeath( "", 0, "Suicide", victimName, victimTeam )
		return
	end
	local killerName, killerTeam = entityName( credited or attacker )
	broadcastDeath( killerName, killerTeam, weaponName( attacker, inflictor, credited ), victimName, victimTeam )
	if credited and hostile( victim, credited ) then
		victim:SetNWEntity( "con_killer", credited )
		sendHit( credited, true )
	end
end )

hook.Add( "OnNPCKilled", "contention_combat_npc_feed", function( victim, attacker, inflictor )
	local credited = playerAttacker( attacker, inflictor )
	if not credited or not hostile( victim, credited ) then return end
	local victimName, victimTeam = entityName( victim )
	broadcastDeath( credited:Nick(), credited:Team(), weaponName( attacker, inflictor, credited ), victimName, victimTeam )
	sendHit( credited, true )
end )

hook.Add( "PostEntityTakeDamage", "contention_combat_hit", function( target, dmginfo, tookDamage )
	if not tookDamage or dmginfo:GetDamage() <= 0 then return end
	local credited = playerAttacker( dmginfo:GetAttacker(), dmginfo:GetInflictor() )
	if not credited or not hostile( target, credited ) then return end
	-- The death hooks own lethal confirmations, so a later normal packet does
	-- not downgrade the kill marker. This also excludes damage to dead bodies.
	if target:Health() <= 0 then return end
	sendHit( credited, false )
end )

-- Scripted vehicle HP bypasses PostEntityTakeDamage; called only after HP is
-- actually reduced, never on grace/zero damage. Neutral/friendly hulls are
-- deliberately not reported as enemy hits.
function feedback.VehicleDamaged( veh, dmginfo, destroyed )
	local credited = playerAttacker( dmginfo:GetAttacker(), dmginfo:GetInflictor() )
	if not credited or not CON.IsCombatTeam( credited:Team() ) then return end
	local owner = veh:GetNWInt( "con_owner", 0 )
	if not CON.IsCombatTeam( owner ) or owner == credited:Team() then return end
	-- A player can occupy an enemy-owned vehicle; damaging that very hull is
	-- still self-damage, not an enemy hit.
	if credited:InVehicle() then
		local seat = credited:GetVehicle()
		if IsValid( seat ) and ( seat == veh or seat:GetNWEntity( "con_vehicle" ) == veh ) then return end
	end
	sendHit( credited, destroyed )
end
