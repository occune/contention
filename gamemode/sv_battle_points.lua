-- Battle Points: a per-round currency for one-life elite classes.
-- The server awards points from the same confirmed actions as session score.
-- A player selects an elite class in the deploy menu. The server checks the
-- team and the cost again on the next respawn.

CON.BattlePoints = {
	Maximum = 9999,
	HealPerPoint = 50,
	Awards = { kill = 1, beacon = 1 },
}

util.AddNetworkString( "con_elite" )

local function isCombatPlayer( playerEntity )
	return IsValid( playerEntity ) and playerEntity:IsPlayer()
		and CON.IsCombatTeam( playerEntity:Team() )
end

local function clearEliteSelection( playerEntity )
	playerEntity.conElite = nil
	playerEntity:SetNWString( "con_elite_choice", "" )
end

function CON.AwardBattlePoints( recipient, pointAward )
	if not CON.Round or CON.Round.state ~= 1 or not isCombatPlayer( recipient ) then
		return false
	end
	if type( pointAward ) ~= "number" or pointAward ~= pointAward then return false end
	pointAward = math.floor( pointAward )
	if pointAward <= 0 then return false end

	local previousPoints = math.max( recipient:GetNWInt( "con_battle_points", 0 ), 0 )
	local newTotal = math.min( previousPoints + pointAward, CON.BattlePoints.Maximum )
	if newTotal <= previousPoints then return false end
	recipient:SetNWInt( "con_battle_points", newTotal )

	if not recipient:IsBot() and ( not CON.AreEliteClassesEnabled or CON.AreEliteClassesEnabled() ) then
		for _, classId in ipairs( CON.EliteOrder ) do
			local eliteClass = CON.GetEliteClass( classId )
			if eliteClass and eliteClass.team == recipient:Team()
				and previousPoints < eliteClass.cost and newTotal >= eliteClass.cost then
				CON.Chat( recipient, "Battle Points: " .. newTotal .. ". " .. eliteClass.name
					.. " is available in the deploy menu." )
			end
		end
	end
	return true
end

hook.Add( "ContentionScoreAwarded", "contention_battle_points_score", function( recipient, awardKind, amount )
	if awardKind == "heal" then
		local healCarry = ( recipient.conBattlePointHealCarry or 0 ) + amount
		local earnedPoints = math.floor( healCarry / CON.BattlePoints.HealPerPoint )
		recipient.conBattlePointHealCarry = healCarry - earnedPoints * CON.BattlePoints.HealPerPoint
		if earnedPoints > 0 then CON.AwardBattlePoints( recipient, earnedPoints ) end
		return
	end
	local earnedPoints = CON.BattlePoints.Awards[ awardKind ]
	if earnedPoints then CON.AwardBattlePoints( recipient, earnedPoints ) end
end )

function CON.ClearEliteChoice( playerEntity )
	if not IsValid( playerEntity ) then return false end
	local hadSelection = playerEntity.conElite ~= nil
	clearEliteSelection( playerEntity )
	return hadSelection
end

function CON.ClearEliteActive( playerEntity )
	if not IsValid( playerEntity ) then return end
	playerEntity.conEliteActive = nil
	playerEntity:SetNWString( "con_elite", "" )
end

function CON.ClearEliteState( playerEntity, clearBattlePoints )
	if not IsValid( playerEntity ) then return end
	playerEntity.conElite = nil
	playerEntity.conEliteActive = nil
	playerEntity.conBattlePointHealCarry = nil
	playerEntity:SetNWString( "con_elite", "" )
	playerEntity:SetNWString( "con_elite_choice", "" )
	if clearBattlePoints then playerEntity:SetNWInt( "con_battle_points", 0 ) end
end

-- Consume the selected elite class for one life. The cost is paid here, so a
-- selection that became invalid cannot grant a free class.
function CON.TakeEliteForSpawn( playerEntity )
	if not IsValid( playerEntity ) then return nil end
	local classId = playerEntity.conElite
	if not classId then return nil end
	if CON.AreEliteClassesEnabled and not CON.AreEliteClassesEnabled() then
		clearEliteSelection( playerEntity )
		return nil
	end

	local eliteClass = CON.GetEliteClass( classId )
	if not eliteClass or eliteClass.team ~= playerEntity:Team()
		or playerEntity:GetNWInt( "con_battle_points", 0 ) < eliteClass.cost then
		clearEliteSelection( playerEntity )
		return nil
	end

	playerEntity:SetNWInt( "con_battle_points",
		playerEntity:GetNWInt( "con_battle_points", 0 ) - eliteClass.cost )
	clearEliteSelection( playerEntity )
	return eliteClass.id
end

net.Receive( "con_elite", function( _, sender )
	if not IsValid( sender ) then return end
	local classId = net.ReadString()
	if classId == "" then
		clearEliteSelection( sender )
		CON.Chat( sender, "Elite class cleared. The next respawn uses your standard class." )
		return
	end
	if CON.AreEliteClassesEnabled and not CON.AreEliteClassesEnabled() then
		clearEliteSelection( sender )
		CON.Chat( sender, "Elite classes are currently disabled." )
		return
	end

	local eliteClass = CON.GetEliteClass( classId )
	if not eliteClass then return end
	if eliteClass.team ~= sender:Team() then
		CON.Chat( sender, "That elite class is not available to your team." )
		return
	end

	local points = sender:GetNWInt( "con_battle_points", 0 )
	if points < eliteClass.cost then
		CON.Chat( sender, "You need " .. eliteClass.cost .. " Battle Points for " .. eliteClass.name
			.. ". You have " .. points .. "." )
		return
	end

	sender.conElite = classId
	sender:SetNWString( "con_elite_choice", classId )
	CON.Chat( sender, eliteClass.name .. " will deploy on your next respawn. Cost: " .. eliteClass.cost
		.. " Battle Points." )
end )
