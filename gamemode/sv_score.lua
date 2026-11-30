-- Session points for combat and teamwork. The server owns both validation and
-- totals; clients only receive their own award notices and replicated totals.
CON.ScoreRewards = { kill = 100, healPerHP = 1, beaconSpawn = 50 }
util.AddNetworkString( "con_score_award" )

local awardKinds = { kill = 1, heal = 2, beacon = 3 }
local function combatPlayer( ply )
	return IsValid( ply ) and ply:IsPlayer() and CON.IsCombatTeam( ply:Team() )
end

function CON.AwardScore( ply, kind, amount )
	if not CON.Round or CON.Round.state ~= 1 or not combatPlayer( ply ) then return false end
	local code = awardKinds[ kind ]
	if not code or type( amount ) ~= "number" or amount ~= amount then return false end
	amount = math.min( math.floor( amount ), 65535 )
	if amount <= 0 then return false end
	local old = math.max( ply:GetNWInt( "con_score", 0 ), 0 )
	local total = math.min( old + amount, 2147483647 )
	amount = total - old
	if amount <= 0 then return false end
	ply:SetNWInt( "con_score", total )
	if not ply:IsBot() then
		net.Start( "con_score_award" )
		net.WriteUInt( code, 2 )
		net.WriteUInt( amount, 16 )
		net.Send( ply )
	end
	-- Battle Points listen on the same confirmed award. The hook keeps the
	-- currency rules separate from the session score rules.
	hook.Run( "ContentionScoreAwarded", ply, kind, amount )
	return true
end

hook.Add( "ContentionPlayerHealed", "contention_score_heal", function( healer, target, amount )
	if not combatPlayer( healer ) or not combatPlayer( target ) or healer == target
		or not healer:Alive() or not target:Alive()
		or healer:Team() ~= target:Team() or type( amount ) ~= "number" then return end
	CON.AwardScore( healer, "heal", amount * CON.ScoreRewards.healPerHP )
end )

function CON.ScoreBeaconSpawn( ply, beacon )
	if not combatPlayer( ply ) or not IsValid( beacon )
		or beacon:GetClass() ~= "contention_respawn_beacon"
		or beacon:GetNWInt( "con_owner", 0 ) ~= ply:Team() then return end
	local placer = beacon:GetNWEntity( "con_placer" )
	if not combatPlayer( placer ) or placer == ply or placer:Team() ~= ply:Team() then return end
	CON.AwardScore( placer, "beacon", CON.ScoreRewards.beaconSpawn )
end

-- The stock sandbox medical kit used by the assault loadout calls HealSuccess only
-- after applying the actual HP change. Wrap it once on the server, without
-- replacing its healing, effects, cooldowns or client-predicted behavior.
local medkit = weapons.GetStored( "weapon_medkit" )
if medkit and medkit.HealSuccess and not medkit.conHealEventWrapped then
	local original = medkit.HealSuccess
	medkit.HealSuccess = function( self, target, amount, ... )
		local result = original( self, target, amount, ... )
		local owner = self:GetOwner()
		if IsValid( owner ) and IsValid( target ) and target ~= owner and amount and amount > 0 then
			hook.Run( "ContentionPlayerHealed", owner, target, amount )
		end
		return result
	end
	medkit.conHealEventWrapped = true
end
