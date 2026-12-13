-- Context-sensitive faction dialogue for human players and player.NextBots.
-- Actual gameplay events own the callouts; no bot inputs or damage are changed.
local enabled = CreateConVar( "con_voice_enabled", "1", FCVAR_ARCHIVE, "Enable contextual faction dialogue", 0, 1 )
local frequency = CreateConVar( "con_voice_frequency", "1", FCVAR_ARCHIVE, "Contextual voice frequency multiplier", 0, 2 )
local volume = CreateConVar( "con_voice_volume", "0.8", FCVAR_ARCHIVE, "Contextual voice volume", 0, 1 )
local debug = CreateConVar( "con_voice_debug", "0", FCVAR_ARCHIVE, "Verbose voice attribution debug prints", 0, 1 )

CON.Voice = {}
local Voice = CON.Voice
local states = setmetatable( {}, { __mode = "k" } )
local assetCache, warned = {}, {}
local speaking = {}

-- These are shipped HL2 sound files, not invented sentence names. Choose only
-- speech that makes sense without assuming a particular map or named NPC.
local profiles = {
	combine = {
		pain = { "npc/combine_soldier/pain1.wav", "npc/combine_soldier/pain2.wav", "npc/combine_soldier/pain3.wav" },
		wounded = { "npc/combine_soldier/vo/requestmedical.wav", "npc/combine_soldier/vo/coverhurt.wav" },
		kill = { "npc/combine_soldier/vo/onedown.wav", "npc/combine_soldier/vo/onecontained.wav" },
		capture = { "npc/combine_soldier/vo/secure.wav" },
		heal = { "npc/combine_soldier/vo/affirmative.wav" },
		enemy = { "npc/combine_soldier/vo/contact.wav", "npc/combine_soldier/vo/contactconfim.wav" },
		grenade = { "npc/combine_soldier/vo/inbound.wav" },
		-- Overwatch has no literal grenade-out line in the shipped bank.
		-- The lines "flushing them out" and "prosecuting" carry the grenade
		-- meaning; the extractor calls add an equipment-call flavor to the
		-- same throw event. All four are in hl2_sound_misc_dir.vpk.
		throw = {
			"npc/combine_soldier/vo/flush.wav",
			"npc/combine_soldier/vo/prosecuting.wav",
			"npc/combine_soldier/vo/extractoraway.wav",
			"npc/combine_soldier/vo/extractorislive.wav",
		},
		reload = { "npc/combine_soldier/vo/coverme.wav" },
		turret = { "npc/combine_soldier/vo/teamdeployedandscanning.wav" },
		-- Round-start rally: the chosen Combine soldier orders the push.
		matchstart = {
			"npc/combine_soldier/vo/movein.wav",
			"npc/combine_soldier/vo/prepforcontact.wav",
			"npc/combine_soldier/vo/weaponsoffsafeprepforcontact.wav",
			"npc/combine_soldier/vo/goactiveintercept.wav",
			"npc/combine_soldier/vo/readyweapons.wav",
			"npc/combine_soldier/vo/fixsightlinesmovein.wav",
		},
		advance = {
			-- HL2 ships no "flank" line; sweeping in is the closest
			-- shipped order for a push that works around the objective.
			"npc/combine_soldier/vo/sweepingin.wav",
			"npc/combine_soldier/vo/goactiveintercept.wav",
			"npc/combine_soldier/vo/fixsightlinesmovein.wav",
			"npc/combine_soldier/vo/movein.wav",
		},
		needmedic = {
			"npc/combine_soldier/vo/requestmedical.wav",
			"npc/combine_soldier/vo/coverhurt.wav",
		},
		needammo = {
			"npc/combine_soldier/vo/coverme.wav",
			"npc/combine_soldier/vo/prepforcontact.wav",
		},
		pod = {
			"npc/combine_soldier/vo/unitisinbound.wav",
			"npc/combine_soldier/vo/inbound.wav",
			"npc/combine_soldier/vo/prepforcontact.wav",
		},
	},
	male = {
		pain = { "vo/npc/male01/pain01.wav", "vo/npc/male01/pain02.wav", "vo/npc/male01/pain03.wav" },
		wounded = { "vo/npc/male01/imhurt01.wav", "vo/npc/male01/imhurt02.wav" },
		kill = { "vo/npc/male01/gotone01.wav", "vo/npc/male01/gotone02.wav" },
		capture = { "vo/npc/male01/ok01.wav", "vo/npc/male01/ok02.wav" },
		heal = { "vo/npc/male01/heretohelp01.wav", "vo/npc/male01/heretohelp02.wav" },
		enemy = { "vo/npc/male01/combine01.wav", "vo/npc/male01/combine02.wav" },
		grenade = { "vo/npc/male01/incoming02.wav", "vo/npc/male01/watchout.wav" },
		-- Thrower side: HL2 shipped no "fire in the hole" line for citizens.
		-- Barney's ba_grenade01 and ba_grenade02 exist, but the voice does
		-- not match the rebel profiles. The lines "heads up" and "get down"
		-- give teammates the warning instead. Use getdown02 only: the bank
		-- ships no getdown01 (VPK table of contents record).
		throw = { "vo/npc/male01/headsup01.wav", "vo/npc/male01/headsup02.wav", "vo/npc/male01/getdown02.wav" },
		reload = { "vo/npc/male01/gottareload01.wav", "vo/npc/male01/coverwhilereload01.wav", "vo/npc/male01/coverwhilereload02.wav" },
		turret = { "vo/npc/male01/holddownspot01.wav", "vo/npc/male01/holddownspot02.wav" },
		-- Round-start rally: the chosen Resistance fighter calls the advance.
		matchstart = {
			"vo/npc/male01/letsgo01.wav",
			"vo/npc/male01/letsgo02.wav",
			"vo/npc/male01/leadon01.wav",
			"vo/npc/male01/leadon02.wav",
			"vo/npc/male01/leadtheway01.wav",
			"vo/npc/male01/leadtheway02.wav",
			"vo/npc/male01/okimready01.wav",
			"vo/npc/male01/okimready02.wav",
			"vo/npc/male01/readywhenyouare01.wav",
			"vo/npc/male01/readywhenyouare02.wav",
		},
		advance = {
			"vo/npc/male01/letsgo02.wav",
			"vo/npc/male01/leadon01.wav",
			"vo/npc/male01/leadtheway01.wav",
		},
		needmedic = {
			"vo/npc/male01/imhurt01.wav",
			"vo/npc/male01/imhurt02.wav",
		},
		needammo = {
			"vo/npc/male01/ammo03.wav",
			"vo/npc/male01/ammo04.wav",
			"vo/npc/male01/ammo05.wav",
		},
	},
	female = {
		pain = { "vo/npc/female01/pain01.wav", "vo/npc/female01/pain02.wav", "vo/npc/female01/pain03.wav" },
		wounded = { "vo/npc/female01/imhurt01.wav", "vo/npc/female01/imhurt02.wav" },
		kill = { "vo/npc/female01/gotone01.wav", "vo/npc/female01/gotone02.wav" },
		capture = { "vo/npc/female01/ok01.wav", "vo/npc/female01/ok02.wav" },
		heal = { "vo/npc/female01/heretohelp01.wav", "vo/npc/female01/heretohelp02.wav" },
		enemy = { "vo/npc/female01/combine01.wav", "vo/npc/female01/combine02.wav" },
		grenade = { "vo/npc/female01/incoming02.wav", "vo/npc/female01/watchout.wav" },
		throw = { "vo/npc/female01/headsup01.wav", "vo/npc/female01/headsup02.wav", "vo/npc/female01/getdown02.wav" },
		reload = { "vo/npc/female01/gottareload01.wav", "vo/npc/female01/coverwhilereload01.wav", "vo/npc/female01/coverwhilereload02.wav" },
		turret = { "vo/npc/female01/holddownspot01.wav", "vo/npc/female01/holddownspot02.wav" },
		-- Round-start rally: the chosen Resistance fighter calls the advance.
		matchstart = {
			"vo/npc/female01/letsgo01.wav",
			"vo/npc/female01/letsgo02.wav",
			"vo/npc/female01/leadon01.wav",
			"vo/npc/female01/leadon02.wav",
			"vo/npc/female01/leadtheway01.wav",
			"vo/npc/female01/leadtheway02.wav",
			"vo/npc/female01/okimready01.wav",
			"vo/npc/female01/okimready02.wav",
			"vo/npc/female01/readywhenyouare01.wav",
			"vo/npc/female01/readywhenyouare02.wav",
		},
		advance = {
			"vo/npc/female01/letsgo02.wav",
			"vo/npc/female01/leadon01.wav",
			"vo/npc/female01/leadtheway01.wav",
		},
		needmedic = {
			"vo/npc/female01/imhurt01.wav",
			"vo/npc/female01/imhurt02.wav",
		},
		needammo = {
			"vo/npc/female01/ammo03.wav",
			"vo/npc/female01/ammo04.wav",
			"vo/npc/female01/ammo05.wav",
		},
	},
}
local rules = {
	-- Warmup has live fire by design (players can roam, fight, heal and use
	-- support gear while the population threshold fills). Event-driven lines
	-- therefore speak there too; only the postgame hold stays silent.
	pain = { chance = 0.35, cooldown = 8, warmup = true },
	wounded = { chance = 1, cooldown = 25, warmup = true },
	kill = { chance = 0.45, cooldown = 12, warmup = true },
	capture = { chance = 0.7, cooldown = 20 },
	heal = { chance = 0.45, cooldown = 18, warmup = true },
	-- Automatic enemy sighting runs for bots only; humans use manual spotting.
	enemy = { chance = 0.45, cooldown = 18, warmup = true },
	advance = { chance = 0.85, cooldown = 16, warmup = true },
	needmedic = { chance = 0.9, cooldown = 18, warmup = true },
	needammo = { chance = 0.85, cooldown = 20, warmup = true },
	grenade = { chance = 1, cooldown = 15, warmup = true },
	-- warmup = true: this context also speaks during the WAITING FOR PLAYERS
	-- hold. Warmup has live fire by design. The old `validSpeaker` check
	-- required round state 1. It muted every context there (tester record:
	-- grenade spawns resolved, there was no audio, and the round never
	-- opened). Only throw opts in.
	-- failWindow: `Try` stores `rule.cooldown` after a failed roll, so a
	-- scan cannot bypass the cooldown. Throw events arrive in bursts (a
	-- 3-grenade volley), and a full 12-second refusal store would mute the
	-- whole burst after one failed roll. Real events retry after the short
	-- window. Every context that the scan polls keeps the full cooldown.
	-- chance = 1: the thrower warning is guaranteed when the conditions
	-- pass. The 0.55 roll in 963f2e5 confused the tester ("audio doesn't
	-- play when REFUSED" with no visible reason). The sighting callout
	-- above already uses chance 1. The 12-second per-speaker cooldown stays
	-- the rate limit: the first throw of a volley calls, and the rest
	-- refuse with a visible countdown. failWindow is inactive at chance 1
	-- (there are no failed rolls), but it keeps burst retries if the chance
	-- value changes.
	throw = { chance = 1, cooldown = 12, warmup = true, failWindow = 1.5 },
	-- Reload chatter is predictable rather than rolled: the long per-speaker
	-- cooldown is the rate limit. `con_voice_frequency` can lower the chance
	-- for servers that want sparser ambient lines.
	reload = { chance = 1, cooldown = 20, warmup = true, failWindow = 3 },
	-- Deliberate, one-shot support actions get a guaranteed line. They also
	-- speak during the warmup hold, where the gear is already usable.
	turret = { chance = 1, cooldown = 8, warmup = true },
	pod = { chance = 1, cooldown = 10, warmup = true },
	-- Round-start rally: one random fighter per team calls the advance while
	-- the countdown runs. The countdown arms it once, so the cooldown only
	-- guards against a duplicate call in the same hold.
	matchstart = { chance = 1, cooldown = 30, warmup = true },
}

-- The round condition lives in each rule inside `Voice.Try` below; this
-- predicate only answers "is this a live speaker".
local function validSpeaker( ply )
	return enabled:GetBool() and volume:GetFloat() > 0
		and IsValid( ply ) and ply:IsPlayer() and ply:Alive() and CON.IsCombatTeam( ply:Team() )
		and not ply:GetNWBool( "con_editing", false )
end

local function stateFor( ply )
	local st = states[ ply ]
	if st then return st end
	local profile = ply:Team() == CON.TEAM_COMBINE and "combine" or
		( string.find( string.lower( ply:GetModel() or "" ), "female", 1, true ) and "female" or "male" )
	st = { profile = profile, team = ply:Team(), nextContext = {}, lastClip = {}, targetCooldown = {} }
	states[ ply ] = st
	return st
end

local function isAvailable( path )
	if assetCache[ path ] == nil then
		assetCache[ path ] = file.Exists( "sound/" .. path, "GAME" )
		if not assetCache[ path ] and not warned[ path ] then
			warned[ path ] = true
			print( "[Contention] Voice asset unavailable: " .. path )
		end
	end
	return assetCache[ path ]
end

-- Set `con_voice_debug 1` to see why a context stayed silent. The live
-- tester record for the first voice pass had no way to distinguish an empty
-- pool from a cooldown or an inactive round.
local function refuse( ply, context, reason )
	if debug:GetBool() then
		local who = IsValid( ply ) and ply.Nick and ply:Nick() or "unknown"
		print( string.format( "[Contention] Voice debug: %s refused %s (%s)", who, tostring( context ), reason ) )
	end
	return false
end

function Voice.Try( ply, context )
	if not validSpeaker( ply ) then return refuse( ply, context, "speaker disabled or invalid" ) end
	local rule = rules[ context ]
	if not rule then return refuse( ply, context, "unknown context" ) end
	-- The round condition lives in each rule. Active rounds (state == 1)
	-- speak every context. The postgame hold (state == 2) stays silent. A
	-- rule with `warmup` also speaks during the waiting-for-players hold
	-- (state == 0), where support gear and reloads are already usable.
	local roundState = CON.Round and CON.Round.state or 0
	if roundState == 2 or ( roundState ~= 1 and not rule.warmup ) then
		return refuse( ply, context, "round state " .. tostring( roundState ) )
	end
	local st, now = stateFor( ply ), CurTime()
	if st.team ~= ply:Team() then states[ ply ] = nil; st = stateFor( ply ) end
	if now < ( st.untilTime or 0 ) or now < ( st.nextContext[ context ] or 0 ) then
		return refuse( ply, context, string.format( "cooldown %.1fs", math.max( st.untilTime or 0, st.nextContext[ context ] or 0 ) - now ) )
	end
	local multiplier = math.Clamp( frequency:GetFloat(), 0, 2 )
	if multiplier <= 0 then return refuse( ply, context, "frequency multiplier 0" ) end
	local pos = ply:GetPos()
	for i = #speaking, 1, -1 do
		local item = speaking[ i ]
		if item.untilTime <= now or not IsValid( item.ply ) then
			table.remove( speaking, i )
		elseif item.team == ply:Team() and item.ply:GetPos():DistToSqr( pos ) < 700 * 700 then
			return refuse( ply, context, "teammate line already playing nearby" )
		end
	end
	-- Two-phase cooldown store: every attempt stores the short failWindow
	-- first. This step stops failed rolls from bypassing the chance, and a
	-- burst retries after the window instead of stopping after one failed
	-- roll. A played attempt then stores the full cooldown below. A rule
	-- without a failWindow stores the full cooldown either way (unchanged).
	st.nextContext[ context ] = now + ( rule.failWindow or rule.cooldown )
	local chance = rule.chance
	if context == "enemy" and not ( ply.IsBot and ply:IsBot() ) then chance = 1 end
	if math.Rand( 0, 1 ) >= math.min( 1, chance * multiplier ) then
		return refuse( ply, context, "chance roll" )
	end
	local pool = profiles[ st.profile ][ context ] or {}
	local choices = {}
	for _, path in ipairs( pool ) do
		if isAvailable( path ) and ( #pool == 1 or path ~= st.lastClip[ context ] ) then choices[ #choices + 1 ] = path end
	end
	-- A profile may have only one mounted asset even when the pool has more.
	if #choices == 0 then
		for _, path in ipairs( pool ) do if isAvailable( path ) then choices[ #choices + 1 ] = path end end
	end
	if #choices == 0 then return refuse( ply, context, "no mounted asset for profile " .. st.profile ) end
	local path = choices[ math.random( #choices ) ]
	local duration = SoundDuration( path )
	if not duration or duration <= 0 then duration = 1.5 end
	duration = math.Clamp( duration, 0.5, 5 )
	st.lastClip[ context ], st.untilTime = path, now + duration + 0.5
	speaking[ #speaking + 1 ] = { ply = ply, team = ply:Team(), untilTime = now + duration + 0.5 }
	ply:EmitSound( path, 75, 100, math.Clamp( volume:GetFloat(), 0, 1 ), CHAN_AUTO )
	-- The play outranks the pre-roll window: real audio needs the full
	-- per-speaker cooldown. Build 149 record: throw callouts played
	-- back-to-back about 1 second apart because a successful play carried
	-- only the failWindow cooldown.
	st.nextContext[ context ] = now + rule.cooldown
	return true
end

hook.Add( "ContentionPlayerSpawned", "contention_voice_spawn", function( ply )
	states[ ply ] = nil
end )
hook.Add( "PlayerDisconnected", "contention_voice_cleanup", function( ply )
	states[ ply ] = nil
end )

hook.Add( "PostEntityTakeDamage", "contention_voice_wounded", function( victim, dmg, took )
	if not took or not validSpeaker( victim ) or dmg:GetDamage() <= 0 then return end
	local attacker = dmg:GetAttacker()
	if not IsValid( attacker ) or not attacker:IsPlayer() or attacker == victim or attacker:Team() == victim:Team() or not CON.IsCombatTeam( attacker:Team() ) then return end
	if victim:Health() <= 0 then return end
	local st = stateFor( victim )
	if victim:Health() <= victim:GetMaxHealth() * 0.3 and not st.lowHealth then
		st.lowHealth = true
		Voice.Try( victim, "wounded" )
	else
		Voice.Try( victim, "pain" )
	end
end )

hook.Add( "PlayerDeath", "contention_voice_kill", function( victim, _, attacker )
	if victim.conRedeploy or victim.conTeamSwitch then return end
	if not IsValid( attacker ) or not attacker:IsPlayer() or attacker == victim or not CON.IsCombatTeam( victim:Team() ) or attacker:Team() == victim:Team() then return end
	Voice.Try( attacker, "kill" )
end )

hook.Add( "OnNPCKilled", "contention_voice_npc_kill", function( victim, attacker )
	if not validSpeaker( attacker ) or not IsValid( victim ) or not victim:IsNPC() then return end
	local owner = victim:GetNWInt( "con_owner", 0 )
	if ( CON.IsCombatTeam( owner ) and owner ~= attacker:Team() )
		or ( not CON.IsCombatTeam( owner ) and victim:Disposition( attacker ) == D_HT ) then
		Voice.Try( attacker, "kill" )
	end
end )

hook.Add( "ContentionObjectiveCaptured", "contention_voice_capture", function( cp, teamId )
	if not IsValid( cp ) then return end
	local candidates = {}
	local radius = cp:GetNWFloat( "con_radius", 300 )
	for _, ply in ipairs( player.GetAll() ) do
		local offset = ply:GetPos() - cp:GetPos()
		if validSpeaker( ply ) and ply:Team() == teamId and offset.x * offset.x + offset.y * offset.y <= radius * radius then
			candidates[ #candidates + 1 ] = ply
		end
	end
	-- Rotate the first candidate to avoid always selecting the first bot.
	if #candidates == 0 then return end
	local first = math.random( #candidates )
	for i = 0, #candidates - 1 do
		if Voice.Try( candidates[ ( ( first + i - 1 ) % #candidates ) + 1 ], "capture" ) then break end
	end
end )

hook.Add( "ContentionPlayerHealed", "contention_voice_heal", function( healer, target )
	if validSpeaker( healer ) and healer ~= target and IsValid( target ) and target:IsPlayer() and healer:Team() == target:Team() then
		Voice.Try( healer, "heal" )
	end
end )

local grenadeClasses = { npc_grenade_frag = true, grenade_ar2 = true } -- ar2: no in-repo launcher today (loadouts ship contention_smg, not stock smg1); kept so map-pickup stock weapons stay covered
local throwPoseWeapons = { weapon_frag = true, weapon_smg1 = true } -- stock classes; per sh_classes.lua every loadout grants weapon_frag, still no stock smg1
local attributed = {} -- [entity] = { ply, team, src, expire }, stamped once per grenade spawn
local scanCursor = 0
local function visible( ply, target )
	local trace = util.TraceLine( { start = ply:EyePos(), endpos = target:WorldSpaceCenter(), filter = { ply }, mask = MASK_SHOT } )
	return not trace.Hit or trace.Entity == target
end
-- Thrower attribution, shared by both grenade callout paths (the thrower
-- warning below and the sighting scan above). The order follows the
-- available evidence:
-- 1. `GetOwner()`, in case the engine attributes a player grenade. The SDK
--    source of `weapon_frag` (developer.valvesoftware.com/wiki/Weapon_frag)
--    contains this warning: "Don't set the owner here, or the player can't
--    shoot a frag grenade he just threw". The owner is therefore
--    deliberately unset on the usual path. server.so ships no `GetThrower`
--    binding (string table record), although it stores the thrower
--    internally as `m_hThrower`. The sighting side used this check alone.
--    Every player-thrown grenade therefore had no attribution, and the
--    "incoming" sighting callout
--    could not play. This is the same engine limitation that the thrower
--    warning was built around.
-- 2. Throw-pose fallback: the nearest live player with a grenade-capable
--    weapon (grenade or the SMG secondary) within 180 units of the spawn
--    point. Grenades spawn at arm range, so that player is the thrower (or
--    a player who holds the grenade). Dead players drop a grenade on the
--    classic HL2 path. `Alive()` keeps dead players silent.
-- The result is stored once per spawn for the 0.25-second scan. The scan
-- must not repeat the proximity search for every nearby grenade. The cache
-- repairs itself on entity reuse because a new spawn overwrites the slot
-- and expiry clears it.
local function attributeThrower( ent )
	local stamp = attributed[ ent ]
	if stamp and CurTime() < stamp.expire then return stamp end
	local src = "owner"
	local owner = ent:GetOwner()
	if not ( IsValid( owner ) and owner:IsPlayer() ) then owner, src = nil, "pose" end
	if not owner then
		local pos = ent:GetPos()
		local bestDist = 180 * 180
		for _, ply in ipairs( player.GetAll() ) do
			if ply:Alive() and throwPoseWeapons[ IsValid( ply:GetActiveWeapon() ) and ply:GetActiveWeapon():GetClass() or "" ] then
				local dist = ply:GetPos():DistToSqr( pos )
				if dist < bestDist then owner, bestDist = ply, dist end
			end
		end
	end
	attributed[ ent ] = { ply = owner, team = owner and owner:Team() or 0, src = owner and src or "none", expire = CurTime() + 30 }
	return attributed[ ent ]
end

local function isEnemyGrenade( ent, ply )
	if not grenadeClasses[ ent:GetClass() ] then return false end
	local stamp = attributeThrower( ent )
	-- Ignore unattributed and friendly grenades, same as the owner check did here before.
	return CON.IsCombatTeam( stamp.team ) and stamp.team ~= ply:Team()
end

local function isVisibleEnemy( ent, ply )
	if not ent:IsPlayer() or not ent:Alive() or not CON.IsCombatTeam( ent:Team() ) or ent:Team() == ply:Team() or ent:GetNWBool( "con_editing", false ) then return false end
	local direction = ent:WorldSpaceCenter() - ply:EyePos()
	return direction:LengthSqr() > 1 and ply:EyeAngles():Forward():Dot( direction:GetNormalized() ) > 0.25
end

-- Four actors per tick; each examines nearby grenades (and visible enemies
-- for bots only). Human "enemy" callouts stay manual-only. A grenade callout
-- takes precedence over enemy sighting.
timer.Create( "contention_voice_scan", 0.25, 0, function()
	if not enabled:GetBool() or not CON.Round or CON.Round.state == 2 then return end
	local players = player.GetAll()
	if #players == 0 then return end
	for _ = 1, math.min( 4, #players ) do
		scanCursor = scanCursor % #players + 1
		local ply = players[ scanCursor ]
		if validSpeaker( ply ) then
			local st = stateFor( ply )
			if ply:Health() > ply:GetMaxHealth() * 0.4 then st.lowHealth = nil end
			local isBot = ply.IsBot and ply:IsBot()
			local enemy, grenade
			local traces = 0
			for _, ent in ipairs( ents.FindInSphere( ply:GetPos(), 900 ) ) do
				if traces >= 6 then break end
				if IsValid( ent ) and ent ~= ply and ( st.targetCooldown[ ent ] or 0 ) <= CurTime() then
					local grenadeCandidate = not grenade and isEnemyGrenade( ent, ply )
					local enemyCandidate = isBot and not enemy and isVisibleEnemy( ent, ply )
					if grenadeCandidate or enemyCandidate then
						traces = traces + 1
						if visible( ply, ent ) then
							if grenadeCandidate then grenade = ent else enemy = ent end
						end
					end
				end
			end
			for _, pair in ipairs( { { grenade, "grenade" }, { enemy, "enemy" } } ) do
				local target, context = pair[ 1 ], pair[ 2 ]
				if IsValid( target ) and Voice.Try( ply, context ) then
					st.targetCooldown[ target ] = CurTime() + 20
					break
				end
			end
			for ent, untilTime in pairs( st.targetCooldown ) do
				if not IsValid( ent ) or untilTime <= CurTime() then st.targetCooldown[ ent ] = nil end
			end
		end
	end
end )

-- Throw callouts --------------------------------------------------------------
-- The sighting callout ("grenade", above) fires at an enemy grenade in
-- flight. Nothing spoke when a player launched a grenade. The thrower calls
-- the throw through a rule, so teammates receive the warning to duck. See
-- the source records for the throw pools in the profile banks.
-- `grenadeClasses` is the same set that the sighting scan uses: player
-- grenades and SMG secondary rounds. Thrower resolution lives in
-- `attributeThrower`, shared with the scan.
-- Round-start broadcast ------------------------------------------------------
-- The Combine Overwatch dispatcher addresses both sides when the countdown
-- arms. These are the shipped radio-voice order lines that fit a match start;
-- the line goes through the client 2D sound path so every player hears the
-- same broadcast even when the selected announcer is far away. One random
-- fighter per team follows with a positional rally line after the dispatcher
-- has had time to speak.
local overwatchCountdown = {
	"npc/overwatch/radiovoice/allunitsapplyforwardpressure.wav",
	"npc/overwatch/radiovoice/allteamsrespondcode3.wav",
	"npc/overwatch/radiovoice/reinforcementteamscode3.wav",
	"npc/overwatch/radiovoice/teamsreportstatus.wav",
	"npc/overwatch/radiovoice/beginscanning10-0.wav",
	"npc/overwatch/radiovoice/attention.wav",
}

if util and util.AddNetworkString then
	util.AddNetworkString( "con_overwatch_vo" )
end

local function broadcastOverwatch( path )
	if not ( net and net.Start and net.WriteString and net.Broadcast ) then return false end
	net.Start( "con_overwatch_vo" )
	net.WriteString( path )
	net.Broadcast()
	return true
end

local function teamSpeakers( teamId )
	local candidates = {}
	for _, ply in ipairs( player.GetAll() ) do
		if ply:Team() == teamId and ply:Alive() and not ply:GetNWBool( "con_editing", false ) then
			candidates[ #candidates + 1 ] = ply
		end
	end
	return candidates
end

local function randomTeamSpeaker( teamId )
	local candidates = teamSpeakers( teamId )
	if #candidates == 0 then return nil end
	return candidates[ math.random( #candidates ) ]
end

function Voice.Countdown()
	if not enabled:GetBool() or volume:GetFloat() <= 0 then return end
	local path = overwatchCountdown[ math.random( #overwatchCountdown ) ]
	-- Broadcast to both teams instead of emitting from a nearby speaker:
	-- positional playback only reached players close to the announcer. The
	-- client receiver verifies the file, so a dedicated server that cannot
	-- mount the Half-Life 2 sound archive still reaches clients that can.
	if not broadcastOverwatch( path ) then
		local choices = {}
		for _, candidate in ipairs( overwatchCountdown ) do
			if isAvailable( candidate ) then choices[ #choices + 1 ] = candidate end
		end
		local announcer = randomTeamSpeaker( CON.TEAM_COMBINE ) or randomTeamSpeaker( CON.TEAM_RESISTANCE )
		if announcer and #choices > 0 then
			announcer:EmitSound( choices[ math.random( #choices ) ], 0, 100, volume:GetFloat(), CHAN_AUTO )
		end
	end
	-- Give the dispatch broadcast a clear head start, then let one random
	-- fighter on each side answer. Cancelled countdowns stay silent.
	timer.Simple( 2, function()
		if not enabled:GetBool() or volume:GetFloat() <= 0 then return end
		if CON.Round.state ~= 0 or ( CON.Round.countdownEnd or 0 ) <= CurTime() then return end
		for _, teamId in ipairs( { CON.TEAM_COMBINE, CON.TEAM_RESISTANCE } ) do
			local candidates = teamSpeakers( teamId )
			local first = math.random( math.max( #candidates, 1 ) )
			for i = 0, #candidates - 1 do
				if Voice.Try( candidates[ ( ( first + i - 1 ) % #candidates ) + 1 ], "matchstart" ) then break end
			end
		end
	end )
end

-- Low tickets (build 247): when a team drops to the warning line, City 17
-- Overwatch addresses the losing side for everyone, then one fighter of the
-- winning side near the enemy jeers.
local overwatchLowTickets = {
	-- "mission failure will result in permanent off-world assignment"
	[CON.TEAM_COMBINE] = { "npc/overwatch/cityvoice/fprison_missionfailurereminder.wav" },
	-- the rebels are sentenced: capital malcompliance, citizenship revoked
	[CON.TEAM_RESISTANCE] = {
		"npc/overwatch/cityvoice/f_capitalmalcompliance_spkr.wav",
		"npc/overwatch/cityvoice/f_citizenshiprevoked_6_spkr.wav",
	},
}
local jeers = {
	combine = {
		"npc/combine_soldier/vo/thatsitwrapitup.wav",
		"npc/combine_soldier/vo/stabilizationteamhassector.wav",
		"npc/combine_soldier/vo/overwatchtarget1sterilized.wav",
		"npc/combine_soldier/vo/cleaned.wav",
	},
	male = {
		"vo/npc/male01/likethat.wav",
		"vo/npc/male01/yeah02.wav",
		"vo/npc/male01/fantastic01.wav",
		"vo/npc/male01/fantastic02.wav",
		"vo/npc/male01/nice.wav",
	},
	female = {
		"vo/npc/female01/likethat.wav",
		"vo/npc/female01/yeah02.wav",
		"vo/npc/female01/fantastic01.wav",
		"vo/npc/female01/fantastic02.wav",
		"vo/npc/female01/nice01.wav",
	},
}
Voice.LowTicketLines = overwatchLowTickets
Voice.JeerLines = jeers
local JEER_VICINITY = 2000

-- The jeering fighter: a random living winner, preferring one with a living
-- enemy within JEER_VICINITY units so the taunt lands near the losers.
function Voice.PickJeerer( winningTeam )
	local candidates = teamSpeakers( winningTeam )
	if #candidates == 0 then return nil end
	local near = {}
	for _, ply in ipairs( candidates ) do
		local pos = ply:GetPos()
		for _, other in ipairs( player.GetAll() ) do
			if other ~= ply and other:Alive() and CON.IsCombatTeam( other:Team() )
				and other:Team() ~= winningTeam
				and other:GetPos():DistToSqr( pos ) < JEER_VICINITY * JEER_VICINITY then
				near[ #near + 1 ] = ply
				break
			end
		end
	end
	local pool = #near > 0 and near or candidates
	return pool[ math.random( #pool ) ]
end

function Voice.TicketsLow( losingTeam )
	if not enabled:GetBool() or volume:GetFloat() <= 0 then return false end
	local lines = overwatchLowTickets[ losingTeam ]
	if not lines then return false end
	broadcastOverwatch( lines[ math.random( #lines ) ] )
	local winningTeam = losingTeam == CON.TEAM_COMBINE and CON.TEAM_RESISTANCE or CON.TEAM_COMBINE
	timer.Simple( 4, function()
		if not CON.Round or CON.Round.state ~= 1 then return end
		local jeerer = Voice.PickJeerer( winningTeam )
		if not IsValid( jeerer ) then return end
		local profile = stateFor( jeerer ).profile
		local choices = {}
		for _, path in ipairs( jeers[ profile ] or {} ) do
			if isAvailable( path ) then choices[ #choices + 1 ] = path end
		end
		if #choices == 0 then return end
		jeerer:EmitSound( choices[ math.random( #choices ) ], 85, 100, math.Clamp( volume:GetFloat(), 0, 1 ), CHAN_VOICE )
	end )
	return true
end

hook.Add( "ContentionTicketsLow", "contention_voice_low_tickets", function( teamId )
	Voice.TicketsLow( teamId )
end )

-- The countdown presentation runs after the primary-in-hand and cosmetic
-- reload beat, so the dispatch broadcast follows the reload animation.
hook.Add( "ContentionRoundStartPresentation", "contention_voice_countdown", function()
	Voice.Countdown()
end )

hook.Add( "OnEntityCreated", "contention_voice_fragthrow", function( ent )
	if not IsValid( ent ) or not grenadeClasses[ ent:GetClass() ] then return end
	timer.Simple( 0, function()
		-- Lightweight cleanup on each grenade spawn: expired slots and slots
		-- that hold removed entities (exploded grenades) drop out.
		for cached, stamp in pairs( attributed ) do
			if CurTime() >= stamp.expire or not IsValid( cached ) then attributed[ cached ] = nil end
		end
		if not IsValid( ent ) then return end
		local stamp = attributeThrower( ent )
		local played = false
		if stamp.ply then played = Voice.Try( stamp.ply, "throw" ) end
		if debug:GetBool() then
			local st = stamp.ply and states[ stamp.ply ] or nil
			print( string.format(
				"[Contention] Voice debug: %s spawned, thrower %s (%s), try: %s | enabled %s freq %.2f vol %.2f team %d alive %s round %s throwCD %.1f speakingCD %.1f",
				ent:GetClass(), stamp.ply and stamp.ply:Nick() or "NONE", stamp.src, played and "PLAYED" or "REFUSED",
				tostring( enabled:GetBool() ), frequency:GetFloat(), volume:GetFloat(),
				stamp.ply and stamp.ply:Team() or 0, stamp.ply and tostring( stamp.ply:Alive() ) or "-",
				CON.Round and CON.Round.state or "-",
				st and ( ( st.nextContext[ "throw" ] or 0 ) - CurTime() ) or -1,
				st and ( ( st.untilTime or 0 ) - CurTime() ) or -1 ) )
		end
	end )
end )
