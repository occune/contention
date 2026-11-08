-- Vehicle system: defs, spawning, scripted health, explosions, jeep Tau cannon.
--
-- The Tau-cannon carrier is the HL2 JEEP (buggy), not the EP2 jalopy
-- (live-tester correction): prop_vehicle_jeep + a Jeep vehicle script
-- (canonical jeep.txt where Half-Life 2's content is mounted, GMod's own
-- jeep_test.txt calibration otherwise - see the resolver below).
-- The def key stays backwards-compatible with old saved markers via the
-- jalopy alias line below.

CON.Vehicles = {}

CON.Vehicles.Defs = {
	jeep = {
		key = "jeep",
		name = "Jeep",
		cls = "prop_vehicle_jeep",
		model = "models/buggy.mdl",
		script = "scripts/vehicles/jeep.txt",
		team = CON.TEAM_RESISTANCE,
		health = 700,
		tau = true,
	},
	apc = {
		key = "apc",
		name = "Combine APC",
		cls = "contention_veh_apc",
		team = CON.TEAM_COMBINE,
		health = 1500,
	},
	heli = {
		key = "heli",
		name = "Combat Helicopter",
		cls = "contention_veh_heli",
		team = 0, -- set per spawn point (both sides get helis)
		health = 1000,
	},
}

CON.Vehicles.Live = {}  -- vehicle ent -> { hp, max, spawner }
CON.Vehicles.Tau = {}   -- jeep ent -> tau cannon state

local DEF_LOOKUP = CON.Vehicles.Defs
-- v-me-saved markers from before the jeep rename still say "jalopy"
DEF_LOOKUP.jalopy = DEF_LOOKUP.jeep

-- Calibration resolution. GMod does NOT ship HL2's scripts/vehicles/jeep.txt:
-- installs without a Half-Life 2 mount (this one, live report "Vehicle ()
-- unable to properly initialize due to script error in
-- (scripts/vehicles/jeep.txt)!") spawn a seat-less husk - the buggy model
-- exists in GMod's own hl2_misc_dir.vpk, but the script never did anywhere
-- reachable, which is what the whole "vehicles spawn but i can't enter them"
-- thread actually was. garrysmod's own content ships the buggy calibration
-- as scripts/vehicles/jeep_test.txt (extracted and verified: full
-- body/engine/steering/axle sections for the jeeptire buggy), so fall back
-- to it when the canonical file is absent. Resolved once at load; the
-- jalopy alias shares this table entry and inherits the same calibration.
if file.Exists( "scripts/vehicles/jeep.txt", "GAME" ) then
	print( "[Contention] Jeep calibration: canonical scripts/vehicles/jeep.txt." )
else
	CON.Vehicles.Defs.jeep.script = "scripts/vehicles/jeep_test.txt"
	print( "[Contention] Jeep calibration: scripts/vehicles/jeep.txt is absent on this install (no Half-Life 2 mount) - using GMod's shipped jeep_test.txt." )
end
local LIVE = CON.Vehicles.Live
local TAU = CON.Vehicles.Tau

-- The hidden pods' client-side GetDriver() is not reliable. Publish both
-- seat existence and occupancy on the registered hull, including the APC's
-- engine seat (Pods[1] is deliberately empty). Polling also covers delayed
-- pod creation, engine-driven exits, death and seat swaps.
local nextSeatBook = 0
hook.Add( "Think", "contention_vehicle_seat_book", function()
	if CurTime() < nextSeatBook then return end
	nextSeatBook = CurTime() + 0.1
	for veh, st in pairs( LIVE ) do
		if IsValid( veh ) then
			local available, occupied = 0, 0
			local kind = st.def.key
			local count = kind == "apc" and 5 or ( kind == "heli" and 2 or 1 )
			for i = 1, count do
				local seat
				if kind == "jeep" then
					seat = veh
				elseif kind == "apc" and i == 1 then
					seat = veh.engine
				else
					seat = veh.Pods and veh.Pods[ i ]
				end
				if IsValid( seat ) then
					local flag = 2 ^ ( i - 1 )
					available = available + flag
					if IsValid( seat:GetDriver() ) then occupied = occupied + flag end
				end
			end
			if st.seatAvailable ~= available then
				st.seatAvailable = available
				veh:SetNWInt( "con_seats_available", available )
			end
			if st.seatOccupied ~= occupied then
				st.seatOccupied = occupied
				veh:SetNWInt( "con_seats_occupied", occupied )
			end
		end
	end
end )

-- Spawn clearance above the placement point: physics hulls start overlapping
-- the world right at ground level and settle poorly (live-tester report:
-- vehicles exploding seconds after spawn).
local SPAWN_CLEARANCE = { jeep = 10, apc = 12, heli = 12 }

local function classOf( e )
	if IsValid( e ) then return e:GetClass() end
	if e == game.GetWorld() then return "worldspawn" end
	return "?"
end

function CON.Vehicles.GetDef( key )
	return DEF_LOOKUP[ key ]
end

-- Playability check for a vehicle spawn position: solid ground below AND,
-- when a nav mesh exists, the spot must sit near the mesh - i.e. inside the
-- actual playfield. Placements traced off the Zeus flycam can land on distant
-- 3D-skybox geometry or the sealed map void (every Lua trace treats those as
-- solid; live test: editor-placed heli/jalopy spawns dropped their vehicles
-- far below the world instantly). A marker outside the playfield must never
-- raise a vehicle.
function CON.Vehicles.CanSpawnAt( pos )
	-- SHORT probe + strict nav test (live log: a marker over the sealed map
	-- void passed the old gate via 2048u any-height finds and its vehicle
	-- died at z -11122): legit vehicle ground sits close underfoot, and the
	-- nav check must find a directly-scannable area in a bounded radius.
	local tr = util.TraceLine( {
		start = pos + Vector( 0, 0, 16 ),
		endpos = pos - Vector( 0, 0, 300 ),
		mask = MASK_SOLID,
	} )
	if not tr.Hit then return false, "no solid ground under the marker" end
	if navmesh.IsLoaded() and not navmesh.GetNearestNavArea( pos, false, 800 ) then
		return false, "spot is far outside the nav mesh playfield"
	end
	return true
end

-- Registered BEFORE ent:Spawn(): contact / crush damage can fire during the
-- spawn's own physics wake. Without a LIVE entry at that moment such damage
-- bypasses the vehicle-health hook (its "return true" suppression) and lands
-- on the engine's own vehicle health, which can blow a freshly spawned
-- vehicle apart instantly (live test: jalopy explodes immediately after the
-- Zeus editor placed its spawn point). The grace window covers the settle.
local function registerUnspawned( ent, def, spawner, vehKey )
	LIVE[ ent ] = {
		hp = def.health,
		max = def.health,
		def = def,
		spawner = spawner,
		type = vehKey,
		graceUntil = CurTime() + 2,
	}
end

function CON.Vehicles.SpawnVehicle( vehKey, spawner )
	local def = DEF_LOOKUP[ vehKey ]
	if not def then return nil end

	local pos = IsValid( spawner ) and spawner:GetPos() or Vector( 0, 0, 0 )
	local ang = IsValid( spawner ) and spawner:GetAngles() or angle_zero

	local ent
	if def.cls == "prop_vehicle_jeep" then
		ent = ents.Create( "prop_vehicle_jeep" )
		if not IsValid( ent ) then return nil end
		ent:SetKeyValue( "vehiclescript", def.script )
		ent:SetKeyValue( "VehicleLocked", "0" )
		-- the mounted tau (quirk 8): "enablegun" is CPropVehicleDriveable's
		-- DEFINE_INPUT( m_bHasGun, FIELD_BOOLEAN, "EnableGun" ) from the SDK
		-- (vehicle_base.cpp). KeyValues are parsed BEFORE the Spawn body
		-- runs, so CPropJeep::Spawn sees m_bHasGun = true: it sets bodygroup 1
		-- itself (the cannon mesh) and the native branch arms - Think aims
		-- via AimGunAt, DriveVehicle fires (LMB = FireCannon at 0.2s
		-- cadence, RMB hold = charge, release = FireChargedCannon).
		-- Every post-spawn write is inert on this install (probe: nil - the
		-- field is not in the save table), so the keyvalue must land here,
		-- pre-Spawn. Approved as a one-line exception to this file's
		-- read-only rule; sv_vehicles_tau_mount keeps the rest post-spawn.
		ent:SetKeyValue( "enablegun", "1" )
		ent:SetModel( def.model )
		ent:SetPos( pos + Vector( 0, 0, SPAWN_CLEARANCE[ def.key ] or 10 ) )
		ent:SetAngles( ang )
		registerUnspawned( ent, def, spawner, vehKey )
		ent:Spawn()
		ent:Activate()
		-- Lua-spawned engine vehicles can come up LOCKED on this engine even
		-- with the VehicleLocked keyvalue at 0 (live report: "vehicles do
		-- spawn but i can't seem to enter them"): fire the Unlock input too.
		ent:Fire( "Unlock", "", 0 )
		-- fallback health for anything that bypasses Lua entirely: with the
		-- authored HP the engine's own damage system can no longer insta-kill
		ent:SetMaxHealth( def.health )
		ent:SetHealth( def.health )
	else
		ent = ents.Create( def.cls )
		if not IsValid( ent ) then return nil end
		ent:SetPos( pos + Vector( 0, 0, SPAWN_CLEARANCE[ vehKey ] or 10 ) )
		ent:SetAngles( ang )
		registerUnspawned( ent, def, spawner, vehKey )
		ent:Spawn()
		ent:Activate()
		ent:SetMaxHealth( def.health )
		ent:SetHealth( def.health )
	end

	if not IsValid( ent ) then return nil end

	local team = 0
	if IsValid( spawner ) and spawner.GetNWInt then
		team = spawner:GetNWInt( "con_team", 0 )
	end
	-- an UNCLAIMED marker raises a genuinely NEUTRAL vehicle (owner 0): the
	-- old silent def-team promotion read "unteammed marker" as "Resistance
	-- jeep" / "Combine APC" with nothing on screen to tell ownership apart,
	-- which read to the tester as "the neutral jeep" - while the bots were
	-- legitimately hunting an enemy-owned body (live report). Neutral owns
	-- to nobody: both teams may take it, nothing deliberately shoots it.

	ent:SetNWString( "con_vehtype", vehKey )
	ent:SetNWInt( "con_owner", team )
	ent:SetNWFloat( "con_vhp", def.health )
	ent:SetNWFloat( "con_vhpmax", def.health )
	if IsValid( spawner ) then
		ent:SetNWEntity( "con_spawner", spawner )
	end

	if def.tau then CON.Vehicles.RegisterTau( ent ) end

	hook.Run( "ContentionVehicleSpawned", ent, vehKey )
	return ent
end

function CON.Vehicles.ApplyDamage( veh, dmginfo )
	local st = LIVE[ veh ]
	if not st then return end

	-- fresh-spawn grace window: the hull overlaps geometry right at spawn and
	-- takes a moment to settle; contact damage in that window is skipped
	if st.graceUntil and CurTime() < st.graceUntil then return end

	local dmg = dmginfo:GetDamage()
	if dmg <= 0 then return end

	-- fatal and unusually large hits are logged with their source so
	-- spawnkiller damage channels can be identified from the server console
	if st.hp - dmg <= 0 then
		print( string.format(
			"[Contention] Vehicle %s destroyed (%.0f dmg from %s, inflictor %s, type %s)",
			tostring( st.type ), dmg, classOf( dmginfo:GetAttacker() ),
			classOf( dmginfo:GetInflictor() ), tostring( dmginfo:GetDamageType() ) ) )
	elseif dmg >= st.max * 0.25 then
		print( string.format(
			"[Contention] Vehicle %s took a heavy hit (%.0f dmg from %s, inflictor %s, type %s)",
			tostring( st.type ), dmg, classOf( dmginfo:GetAttacker() ),
			classOf( dmginfo:GetInflictor() ), tostring( dmginfo:GetDamageType() ) ) )
	end

	st.hp = st.hp - dmg
	veh:SetNWFloat( "con_vhp", math.max( st.hp, 0 ) )
	CON.CombatFeedback.VehicleDamaged( veh, dmginfo, st.hp <= 0 )

	if st.hp <= 0 then
		CON.Vehicles.Explode( veh, "damage" )
		return
	end

	local fx = EffectData()
	fx:SetOrigin( veh:WorldSpaceCenter() )
	fx:SetNormal( Vector( 0, 0, 1 ) )
	fx:SetScale( 0.6 )
	util.Effect( "MuzzleFlash", fx )
end

function CON.Vehicles.Explode( veh, reason )
	local st = LIVE[ veh ]
	if not st and not IsValid( veh ) then
		hook.Run( "ContentionVehicleDestroyed", veh )
		return
	end

	-- clear the registry FIRST: every later step is best-effort and must never
	-- leave a live entry behind. (A live entry that survived the explode made
	-- the out-of-world Think re-explode the same vehicle every tick - the
	-- console spam wall.) st is captured above so the spawner cooldown still
	-- arms, and the EntityRemoved death watch stays quiet: this IS a
	-- vehicle-system kill.
	LIVE[ veh ] = nil
	TAU[ veh ] = nil

	if IsValid( veh ) then
		print( string.format( "[Contention] Vehicle %s destroyed via %s at (%.0f %.0f %.0f)",
			st and st.type or "?",
			tostring( reason or "damage" ),
			veh:GetPos().x, veh:GetPos().y, veh:GetPos().z ) )

		-- kill occupants
		for _, ply in ipairs( player.GetAll() ) do
			if ply:Alive() and ply:InVehicle() then
				local seat = ply:GetVehicle()
				if seat == veh or ( IsValid( seat ) and seat:GetNWEntity( "con_vehicle" ) == veh ) then
					CON.Damage( ply, 10000, veh, veh, DMG_BLAST )
				end
			end
		end

		local pos = veh:WorldSpaceCenter()
		-- pcall so a rogue error inside the effect call can never abort the
		-- teardown halfway and leave the wreck behind (the removal is the part
		-- that stops the repeat-kills)
		pcall( CON.Explosion, pos, 380, 130, veh, veh )

		if st and IsValid( st.spawner ) then
			st.spawner:SetNWFloat( "con_cooldown", CurTime() + CON.GetConfig( "VehicleRespawnTime", 40 ) )
		end

		veh:Remove()
	end
	hook.Run( "ContentionVehicleDestroyed", veh )
end

function CON.Vehicles.Cleanup()
	for veh in pairs( LIVE ) do
		-- clear the entry first, so the removal watchdog stays quiet during
		-- deliberate round cleanup
		LIVE[ veh ] = nil
		if IsValid( veh ) then veh:Remove() end
	end
	LIVE = {}
	CON.Vehicles.Live = LIVE
	TAU = {}
	CON.Vehicles.Tau = TAU
end

function CON.Vehicles.IsLive( veh )
	return LIVE[ veh ] ~= nil
end

function CON.Vehicles.Repair( veh, amount )
	local st = LIVE[ veh ]
	if not st or not IsValid( veh ) then return false end
	st.hp = math.min( st.max, st.hp + amount )
	veh:SetNWFloat( "con_vhp", st.hp )
	return true
end

-- Engine takes over for prop_vehicle_jeep damage; we author all vehicle HP here.
hook.Add( "EntityTakeDamage", "contention_vehiclehealth", function( target, dmginfo )
	if not IsValid( target ) then return end
	local st = LIVE[ target ]
	if st then
		local attacker = dmginfo:GetAttacker()
		if CON.IsPlayer( attacker ) and attacker:Team() == target:GetNWInt( "con_owner", 0 ) then
			return true -- block friendly-fire on vehicles
		end
		CON.Vehicles.ApplyDamage( target, dmginfo )
		return true -- suppress engine damage handling
	end
	-- passenger seats channel their vehicle's health
	local parent = target.GetNWEntity and target:GetNWEntity( "con_vehicle" )
	if IsValid( parent ) and LIVE[ parent ] then
		CON.Vehicles.ApplyDamage( parent, dmginfo )
		return true
	end
end )

-- Death watch: a LIVE vehicle removed outside our own Explode/Cleanup path
-- (engine-side destruction, other addons, etc.) is a damage or death channel
-- our hook never saw - surface it loudly and still arm the respawn cooldown.
hook.Add( "EntityRemoved", "contention_vehicle_deathwatch", function( veh )
	local st = LIVE[ veh ]
	if not st then return end
	LIVE[ veh ] = nil
	TAU[ veh ] = nil
	print( string.format(
		"[Contention] Vehicle %s was removed without a vehicle-system kill (engine-side destruction).",
		tostring( st.type ) ) )
	if IsValid( st.spawner ) then
		st.spawner:SetNWFloat( "con_cooldown", CurTime() + CON.GetConfig( "VehicleRespawnTime", 40 ) )
	end
end )

-- Jeep Tau cannon ------------------------------------------------------------
local function tauFire( veh, driver, charge01 )
	local phys = veh:GetPhysicsObject()
	local def = DEF_LOOKUP.jeep
	local dir = driver:GetAimVector()
	local src = veh:GetPos() + Vector( 0, 0, 52 ) + dir * 70

	local dist = 1200 + 3000 * charge01
	local tr = util.TraceLine( {
		start = src,
		endpos = src + dir * dist,
		filter = { veh, driver },
		mask = MASK_SHOT,
	} )

	local endpos = tr.HitPos
	CON.FXBeam( src, endpos, Color( 130, 210, 255 ), 0.8 )

	veh:EmitSound( "Weapon_IRifle.Single", 110, math.random( 95, 110 ) )

	-- recoil impulse
	if IsValid( phys ) then
		phys:ApplyForceCenter( dir * -phys:GetMass() * ( 90 + 220 * charge01 ) )
		phys:Wake()
	end

	local hitEnt = tr.Entity
	if IsValid( hitEnt ) and not tr.HitWorld then
		local base = 45 + 200 * charge01
		if LIVE[ hitEnt ] or ( IsValid( hitEnt ) and hitEnt:IsPlayer() ) then
			CON.Damage( hitEnt, base, driver, veh, DMG_SHOCK )
		else
			CON.Damage( hitEnt, base, driver, veh, DMG_BLAST )
		end

		-- shove phys ents / vehicles
		local hphys = hitEnt:GetPhysicsObject()
		if IsValid( hphys ) then
			hphys:ApplyForceOffset( dir * 70000 * charge01, tr.HitPos )
			hphys:Wake()
		end

		if charge01 > 0.8 then
			local fx = EffectData()
			fx:SetOrigin( tr.HitPos + tr.HitNormal * 4 )
			fx:SetNormal( tr.HitNormal )
			fx:SetScale( 1.2 )
			util.Effect( "Explosion", fx )
		end
	end
end

hook.Add( "Think", "contention_tau", function()
	local dt = FrameTime()
	if dt == 0 then return end

	-- out-of-world safety: a vehicle in a deep dead zone is scrapped. The
	-- line derives from the navmesh (see CON.OutOfWorld) - gm_bigcity's
	-- street level sits near z -11100, so the old fixed z<-6000 line was
	-- ABOVE the playfield and scrapped every freshly spawned vehicle
	-- instantly (live report: "vehicles exploding seconds after spawn")
	for veh, st in pairs( LIVE ) do
		if IsValid( veh ) and CON.OutOfWorld( veh:GetPos() ) then
			CON.Vehicles.Explode( veh, "fell out of the world" )
		end
	end

	for veh in pairs( TAU ) do
		if not IsValid( veh ) then
			TAU[ veh ] = nil
		else
			CON.Vehicles.TauThink( veh, dt )
		end
	end
end )

function CON.Vehicles.RegisterTau( veh )
	if not TAU[ veh ] then
		TAU[ veh ] = {
			mode = false,
			charge = 0,
			prevReload = false,
			prevAttack2 = false,
			nextFire = 0,
			nextBlip = 0,
		}
	end
end

function CON.Vehicles.TauThink( veh, dt )
	local state = TAU[ veh ]
	if not state then return end
	local driver = veh:GetDriver()

	if not IsValid( driver ) then
		if state.mode or state.charge > 0 then
			state.mode = false
			state.charge = 0
			veh:SetNWBool( "con_tau", false )
			veh:SetNWFloat( "con_taucharge", 0 )
		end
		return
	end

	local reloadDown = driver:KeyDown( IN_RELOAD )
	if reloadDown and not state.prevReload then
		state.mode = not state.mode
		state.charge = 0
		veh:SetNWBool( "con_tau", state.mode )
		veh:EmitSound( "buttons/button18.wav", 60 )
	end
	state.prevReload = reloadDown

	if not state.mode then
		veh:SetNWFloat( "con_taucharge", 0 )
		return
	end

	local attack2Down = driver:KeyDown( IN_ATTACK2 )
	if attack2Down then
		state.charge = math.min( state.charge + dt, 1.75 )
		veh:SetNWFloat( "con_taucharge", state.charge / 1.75 )
		if state.charge > 0.2 and CurTime() >= state.nextBlip then
			state.nextBlip = CurTime() + 0.3
			veh:EmitSound( "buttons/blip1.wav", 60, 100 + math.floor( state.charge * 60 ) )
			local fx = EffectData()
			fx:SetOrigin( veh:GetPos() + Vector( 0, 0, 58 ) )
			fx:SetScale( 0.4 )
			util.Effect( "MuzzleFlash", fx )
		end
	elseif state.charge > 0.05 and not state.prevAttack2 then
		if CurTime() >= state.nextFire then
			state.nextFire = CurTime() + 0.35 + state.charge * 0.6
			tauFire( veh, driver, CON.Clamp01( state.charge / 1.75 ) )
			state.charge = 0
			veh:SetNWFloat( "con_taucharge", 0 )
		end
	else
		-- quick tap fire with the left mouse when not charging
		if driver:KeyDown( IN_ATTACK ) and CurTime() >= state.nextFire then
			state.nextFire = CurTime() + 0.5
			tauFire( veh, driver, 0.12 )
		end
		veh:SetNWFloat( "con_taucharge", 0 )
	end
	state.prevAttack2 = attack2Down
end

-- Mount chauffeur --------------------------------------------------------------
-- Engine mount gating kept silently refusing entry we could not influence
-- (the whole "can't enter vehicles" thread - live report persisted through
-- the Unlock fix), so ALL mounts on our vehicles are now Lua-routed: press E
-- on a live body or on one of its buried pods and the server seats you.
--   * jeep body            -> driver seat
--   * apc / heli hull      -> free pod (ordered seat scan on multi-seat SENTs)
--   * any parented pod     -> that seat, or the other one when it is taken
-- The engine's own paths still run - guards below make the two attempts
-- idempotent, so whoever wins, you end up seated. Exiting stays engine-side.
hook.Add( "PlayerUse", "contention_veh_mount", function( ply, ent )
	if not IsValid( ent ) then return end
	if not ply:Alive() or ply:InVehicle() then return end -- seated: engine handles the exit
	if ply:GetNWBool( "con_editing", false ) then return end -- despawned Zeus body

	local function mount( seatEnt, note )
		if not IsValid( seatEnt ) then return end
		ply:EnterVehicle( seatEnt )
		if note then CON.Chat( ply, note ) end
		-- deterministic confirmation channel: PlayerEnteredVehicle may or may
		-- not fire for a Lua mount depending on build, this print never lies
		print( string.format( "[Contention] %s mounted %s.", ply:Nick(), seatEnt:GetClass() ) )
	end

	local function freePod( body )
		if not IsValid( body ) then return nil end
		-- multi-seat SENTs expose an ordered first-free-pod scan (seats 1..N);
		-- the legacy pilot->gunner role chain below stays as the fallback for
		-- anything that predates GetFreeSeat
		if body.GetFreeSeat then return body:GetFreeSeat() end
		if not body.seats then return nil end
		local pilot = body:GetSeat( "pilot" )
		if IsValid( pilot ) and not IsValid( pilot:GetDriver() ) then return pilot end
		local gunner = body:GetSeat( "gunner" )
		if IsValid( gunner ) and not IsValid( gunner:GetDriver() ) then return gunner end
		return nil
	end

	-- a POD pressed directly: reach its owning body through the NW reference
	local podBody = ent.GetNWEntity and ent:GetNWEntity( "con_vehicle" ) or nil
	if IsValid( podBody ) and CON.Vehicles.IsLive( podBody ) then
		if not IsValid( ent:GetDriver() ) then
			mount( ent )
		else
			local other = freePod( podBody )
			if other then
				mount( other, "That seat was taken - taking the next free one." )
			else
				CON.Chat( ply, "Vehicle full - every seat is taken." )
			end
		end
		return
	end

	-- one of OUR live bodies (jeep hull, APC hull, heli hull)
	if not CON.Vehicles.IsLive( ent ) then return end
	if ( ply.conLastUseLog or 0 ) <= CurTime() then
		ply.conLastUseLog = CurTime() + 1
		print( string.format( "[Contention] %s pressed USE on %s (owner team %d).",
			ply:Nick(), ent:GetClass(), ent:GetNWInt( "con_owner", 0 ) ) )
	end

	if ent:GetClass() == "prop_vehicle_jeep" then
		mount( ent )
		return
	end

	local pod = freePod( ent )
	if pod then
		mount( pod )
	elseif not ent.seats or #ent.seats == 0 then
		CON.Chat( ply, "Seats still building - try again in a second." )
	else
		CON.Chat( ply, "Vehicle full - every seat is taken." )
	end
end )

hook.Add( "PlayerEnteredVehicle", "contention_veh_entered", function( ply, vehicle )
	print( string.format( "[Contention] %s entered %s.",
		ply:Nick(), IsValid( vehicle ) and vehicle:GetClass() or "?" ) )
end )
