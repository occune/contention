-- Vehicle system: definitions, spawning, scripted health, explosions, and the
-- jeep Tau Cannon.
--
-- The Tau Cannon carrier is the HL2 jeep (`prop_vehicle_jeep`), not the EP2
-- vehicle (live-tester correction). The code uses the canonical `jeep.txt`
-- when Half-Life 2 content is mounted. Otherwise it uses GMod's
-- `jeep_test.txt` calibration (see the resolver below). The definition key
-- stays compatible with old saved markers through the legacy alias below.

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
CON.Vehicles.Tau = {}   -- retained empty for compatibility (native engine tau is active)

local DEF_LOOKUP = CON.Vehicles.Defs
-- Saved markers from before the jeep rename still use the legacy alias.
DEF_LOOKUP.jalopy = DEF_LOOKUP.jeep

-- Calibration resolution. GMod does not ship HL2's
-- `scripts/vehicles/jeep.txt`. This installation has no Half-Life 2 mount.
-- Live report: "Vehicle () unable to properly initialize due to script error
-- in (scripts/vehicles/jeep.txt)!". On such an installation, the vehicle
-- spawns as a seat-less hull. The jeep model is in GMod's `hl2_misc_dir.vpk`,
-- but the script was not reachable. That condition caused the "vehicles
-- spawn but i can't enter them" report. GMod's content includes the jeep
-- calibration as `scripts/vehicles/jeep_test.txt` (extracted and verified:
-- full body, engine, steering, and axle sections for the jeep tires). The
-- code falls back to that file when the canonical file is absent. The
-- resolver runs once at load. The legacy alias uses this table entry and the
-- same calibration.
if file.Exists( "scripts/vehicles/jeep.txt", "GAME" ) then
	print( "[Contention] Jeep calibration: canonical scripts/vehicles/jeep.txt." )
else
	CON.Vehicles.Defs.jeep.script = "scripts/vehicles/jeep_test.txt"
	print( "[Contention] Jeep calibration: scripts/vehicles/jeep.txt is absent on this install (no Half-Life 2 mount) - using GMod's shipped jeep_test.txt." )
end
local LIVE = CON.Vehicles.Live
local GIB_LIFETIME = 18
local MAX_ACTIVE_GIBS = 36
local activeGibs = {}

local VEHICLE_GIBS = {
	apc = {
		{ model = "models/combine_apc_destroyed_gib01.mdl", offset = Vector( 0, 0, 0 ), burst = 120, main = true },
		{ model = "models/combine_apc_destroyed_gib02.mdl", offset = Vector( 0, 40, 50 ), burst = 260 },
		{ model = "models/combine_apc_destroyed_gib03.mdl", offset = Vector( -35, -10, 40 ), burst = 280 },
		{ model = "models/combine_apc_destroyed_gib04.mdl", offset = Vector( 35, -10, 40 ), burst = 280 },
		{ model = "models/combine_apc_destroyed_gib05.mdl", offset = Vector( 0, -50, 35 ), burst = 300 },
		{ model = "models/combine_apc_destroyed_gib06.mdl", offset = Vector( 0, 10, 75 ), burst = 320 },
	},
	heli = {
		{ model = "models/gibs/helicopter_brokenpiece_06_body.mdl", offset = Vector( 0, 0, 0 ), burst = 160, main = true },
		{ model = "models/gibs/helicopter_brokenpiece_04_cockpit.mdl", offset = Vector( 60, 0, 10 ), burst = 280 },
		{ model = "models/gibs/helicopter_brokenpiece_05_tailfan.mdl", offset = Vector( -90, 0, 20 ), burst = 320 },
		{ model = "models/gibs/helicopter_brokenpiece_01.mdl", offset = Vector( -20, 45, 25 ), burst = 340 },
		{ model = "models/gibs/helicopter_brokenpiece_02.mdl", offset = Vector( 20, -45, 25 ), burst = 340 },
		{ model = "models/gibs/helicopter_brokenpiece_03.mdl", offset = Vector( 0, 0, 55 ), burst = 360 },
	},
}

local function cleanupGibs()
	for i = #activeGibs, 1, -1 do
		local gib = activeGibs[ i ]
		if IsValid( gib ) then gib:Remove() end
		activeGibs[ i ] = nil
	end
end

local function spawnDestructionGibs( veh, vehType )
	local pieces = VEHICLE_GIBS[ vehType ]
	if not pieces or not ( ents and ents.Create ) then return end

	local hull = IsValid( veh.engine ) and veh.engine or veh
	local origin = hull:GetPos()
	local ang = hull.GetAngles and hull:GetAngles() or angle_zero
	local baseVel = hull.GetVelocity and hull:GetVelocity() or Vector( 0, 0, 0 )

	for _, piece in ipairs( pieces ) do
		local modelOk = not ( file and file.Exists ) or file.Exists( piece.model, "GAME" )
		if modelOk then
			local gib = ents.Create( "prop_physics" )
			if IsValid( gib ) then
				local spawnPos = hull.LocalToWorld and hull:LocalToWorld( piece.offset ) or ( origin + piece.offset )
				gib:SetModel( piece.model )
				gib:SetPos( spawnPos )
				gib:SetAngles( ang )
				gib:Spawn()
				gib:Activate()
				if gib.SetCollisionGroup and COLLISION_GROUP_DEBRIS then
					gib:SetCollisionGroup( COLLISION_GROUP_DEBRIS )
				end
				if piece.main and gib.Ignite then
					gib:Ignite( 6, 0 )
				end
				if gib.GetPhysicsObject then
					local phys = gib:GetPhysicsObject()
					if IsValid( phys ) then
						local outward = Vector( spawnPos.x - origin.x, spawnPos.y - origin.y, 0 )
						if outward:LengthSqr() < 1 then
							local yaw = math.rad( math.random( 0, 359 ) )
							outward = Vector( math.cos( yaw ), math.sin( yaw ), 0 )
						else
							outward:Normalize()
						end
						local impulse = baseVel + outward * piece.burst + Vector( 0, 0, math.random( 100, 220 ) )
						phys:SetVelocity( impulse )
						if phys.AddAngleVelocity then
							phys:AddAngleVelocity( Vector( math.random( -140, 140 ), math.random( -140, 140 ), math.random( -140, 140 ) ) )
						end
					end
				end

				activeGibs[ #activeGibs + 1 ] = gib
				while #activeGibs > MAX_ACTIVE_GIBS do
					local oldest = table.remove( activeGibs, 1 )
					if IsValid( oldest ) then oldest:Remove() end
				end

				if timer and timer.Simple then
					timer.Simple( GIB_LIFETIME, function()
						if IsValid( gib ) then gib:Remove() end
					end )
				end
			end
		end
	end
end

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
			local count = kind == "apc" and 5 or ( ( kind == "heli" or kind == "jeep" ) and 2 or 1 )
			for i = 1, count do
				local seat
				if kind == "jeep" and i == 1 then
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

-- Spawn clearance above the placement point. Physics hulls start
-- overlapping the world at ground level and settle poorly (live-tester
-- report: vehicles exploding seconds after spawn).
local SPAWN_CLEARANCE = { jeep = 10, apc = 12, heli = 12 }

local function classOf( e )
	if IsValid( e ) then return e:GetClass() end
	if e == game.GetWorld() then return "worldspawn" end
	return "?"
end

function CON.Vehicles.GetDef( key )
	return DEF_LOOKUP[ key ]
end

-- Playability check for a vehicle spawn position. Solid ground must be
-- below. When a navigation mesh exists, the position must be near the mesh
-- (inside the actual playfield). Placements traced from the editor free
-- camera can land on distant 3D-skybox geometry or the sealed map void.
-- Every Lua trace treats those as solid (live test: editor-placed helicopter
-- and jeep spawns dropped their vehicles far below the world immediately). A
-- marker outside the playfield must never create a vehicle.
function CON.Vehicles.CanSpawnAt( pos )
	-- Short probe and strict navigation test. Live log: a marker over the
	-- sealed map void passed the old check through 2048-unit any-height
	-- finds. Its vehicle died at z -11122. Valid vehicle ground is close
	-- underfoot. The navigation check must find a directly scannable area in
	-- a bounded radius.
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

-- Footprint kept clear of living players before a vehicle appears (build 247:
-- bots got stuck inside vehicles that spawned on top of them). The spawner
-- waits until nobody stands on the marker.
local SPAWN_BLOCK_RADIUS = { jeep = 150, apc = 190, heli = 260 }

function CON.Vehicles.SpawnBlocked( pos, vehKey )
	local radius = SPAWN_BLOCK_RADIUS[ vehKey ] or 190
	for _, ply in ipairs( player.GetAll() ) do
		if IsValid( ply ) and ply:Alive() and not ( ply.InVehicle and ply:InVehicle() ) then
			local p = ply:GetPos()
			local dx, dy = p.x - pos.x, p.y - pos.y
			if dx * dx + dy * dy < radius * radius and math.abs( p.z - pos.z ) < 160 then
				return true
			end
		end
	end
	return false
end

-- Vehicles belong to the live round (build 247 request: "vehicles should
-- spawn right after the round timer reaches 0"). The round reset removes the
-- old hulls, and the spawners stay empty through the warmup and the start
-- countdown. When the round opens, every spawner drops its respawn cooldown
-- and spawns on its next check.
function CON.Vehicles.ResetSpawners()
	for _, spawner in ipairs( CON.Register and CON.Register.vehicle or {} ) do
		if IsValid( spawner ) then
			spawner.spawned = nil
			spawner.nextSpawnCheck = 0
			spawner.warnedSpawn = nil
			spawner:SetNWFloat( "con_cooldown", 0 )
		end
	end
end

hook.Add( "ContentionRoundStart", "contention_vehicles_round_spawn", function()
	CON.Vehicles.ResetSpawners()
end )

-- Register before `ent:Spawn()`. Contact or crush damage can occur during
-- the spawn physics wake. Without a live entry at that moment, such damage
-- bypasses the vehicle health hook (its `return true` suppression) and lands
-- on the engine vehicle health. That damage can destroy a new vehicle
-- immediately (live test: the jeep exploded immediately after the editor
-- placed its spawn point). The grace window covers the settle.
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
		-- The mounted Tau Cannon (known issue 8). "enablegun" is
		-- `CPropVehicleDriveable`'s `DEFINE_INPUT( m_bHasGun, FIELD_BOOLEAN,
		-- "EnableGun" )` from the SDK (`vehicle_base.cpp`). The engine parses
		-- KeyValues before the `Spawn` body runs, so `CPropJeep::Spawn` sees
		-- `m_bHasGun = true`. It sets bodygroup 1 (the cannon mesh) and
		-- enables the native branch. `Think` aims with `AimGunAt`.
		-- `DriveVehicle` fires: left click calls `FireCannon` at a
		-- 0.2-second interval, right click holds a charge, and the release
		-- calls `FireChargedCannon`. Every post-spawn write has no effect on
		-- this installation (probe: nil; the field is not in the save table).
		-- The keyvalue must therefore be set here, before `Spawn`. The
		-- project approved this one-line exception to the file read-only
		-- rule. `sv_vehicles_tau_mount.lua` does the rest after spawn.
		ent:SetKeyValue( "enablegun", "1" )
		ent:SetModel( def.model )
		ent:SetPos( pos + Vector( 0, 0, SPAWN_CLEARANCE[ def.key ] or 10 ) )
		ent:SetAngles( ang )
		registerUnspawned( ent, def, spawner, vehKey )
		ent:Spawn()
		ent:Activate()
		-- Lua-spawned engine vehicles can come up locked on this engine even
		-- with the `VehicleLocked` keyvalue at 0. Live report: "vehicles do
		-- spawn but i can't seem to enter them". Fire the `Unlock` input
		-- too.
		ent:Fire( "Unlock", "", 0 )
		-- fallback health for anything that bypasses Lua entirely: with the
		-- authored HP the engine's own damage system can no longer insta-kill
		ent:SetMaxHealth( def.health )
		ent:SetHealth( def.health )

		-- Mount a passenger seat on the right side of the buggy cab.
		ent.Pods = {}
		ent.seats = ent.Pods
		local pod = ents.Create( "prop_vehicle_prisoner_pod" )
		if IsValid( pod ) then
			local seatModel = ( file and file.Exists and file.Exists( "models/nova/jeep_seat.mdl", "GAME" ) )
				and "models/nova/jeep_seat.mdl" or "models/vehicles/prisoner_pod_inner.mdl"
			local seatPos, seatAng
			local attId = ent.LookupAttachment and ent:LookupAttachment( "vehicle_feet_passenger0" ) or 0
			local att = ( attId and attId > 0 and ent.GetAttachment ) and ent:GetAttachment( attId ) or nil
			if att and att.Pos and att.Ang then
				seatPos = att.Pos + att.Ang:Right() * 23 + att.Ang:Up() * -2
				seatAng = Angle( att.Ang.p, att.Ang.y, att.Ang.r )
				if seatAng.RotateAroundAxis then
					seatAng:RotateAroundAxis( seatAng:Up(), -90 )
				end
			else
				seatPos = ent:LocalToWorld( Vector( 16, -24, 22 ) )
				seatAng = ent:LocalToWorldAngles( Angle( 0, 0, 0 ) )
			end
			pod:SetKeyValue( "vehiclescript", "scripts/vehicles/prisoner_pod.txt" )
			pod:SetKeyValue( "limitview", "0" )
			pod:SetModel( seatModel )
			pod:SetPos( seatPos )
			pod:SetAngles( seatAng )
			pod:Spawn()
			pod:Activate()
			pod:Fire( "Unlock", "", 0 )
			pod:SetParent( ent )
			if COLLISION_GROUP_IN_VEHICLE then pod:SetCollisionGroup( COLLISION_GROUP_IN_VEHICLE ) end
			if seatModel ~= "models/nova/jeep_seat.mdl" then pod:SetNoDraw( true ) end
			pod.HandleAnimation = function( _, occupant )
				if IsValid( occupant ) and occupant.SelectWeightedSequence and ACT_GMOD_SIT_ROLLERCOASTER then
					return occupant:SelectWeightedSequence( ACT_GMOD_SIT_ROLLERCOASTER )
				end
			end
			pod:SetNWEntity( "CombineVehicleParent", ent )
			pod:SetNWEntity( "con_vehicle", ent )
			pod:SetNWString( "con_role", "passenger" )
			pod:SetNWFloat( "con_seatnum", 2 )
			if pod.SetNWBool then pod:SetNWBool( "con_allow_weapons", true ) end
			ent:DeleteOnRemove( pod )
			ent.Pods[ 2 ] = pod
		end
		ent.GetFreeSeat = function( self )
			if not IsValid( self:GetDriver() ) then return self end
			local passenger = self.Pods and self.Pods[ 2 ]
			if IsValid( passenger ) and not IsValid( passenger:GetDriver() ) then return passenger end
			return nil
		end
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
	-- An unclaimed marker creates a neutral vehicle (owner 0). The old silent
	-- team promotion read "unteamed marker" as "Resistance jeep" or "Combine
	-- APC" with nothing on screen to show ownership. The tester read that as
	-- "the neutral jeep", while the bots were hunting an enemy-owned body
	-- (live report). A neutral vehicle belongs to nobody. Both teams may take
	-- it, and nothing deliberately shoots it.

	ent:SetNWString( "con_vehtype", vehKey )
	ent:SetNWInt( "con_owner", team )
	ent:SetNWFloat( "con_vhp", def.health )
	ent:SetNWFloat( "con_vhpmax", def.health )
	if IsValid( spawner ) then
		ent:SetNWEntity( "con_spawner", spawner )
	end

	hook.Run( "ContentionVehicleSpawned", ent, vehKey )
	return ent
end

function CON.Vehicles.ApplyDamage( veh, dmginfo )
	local st = LIVE[ veh ]
	if not st then return end

	-- fresh-spawn grace window: skip only world/crush settle contacts so
	-- real combat hits still register on newly spawned hulls
	if st.graceUntil and CurTime() < st.graceUntil then
		local attacker = dmginfo:GetAttacker()
		local isWorld = attacker == game.GetWorld() or ( attacker and attacker.IsWorld and attacker:IsWorld() )
		if isWorld or dmginfo:IsDamageType( DMG_CRUSH ) then return end
	end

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

	-- Clear the registry first. Every later step is best-effort and must never
	-- leave a live entry. A live entry that survived the explosion made the
	-- out-of-world `Think` explode the same vehicle every tick (repeated
	-- console output).
	-- The state table is captured above so the spawner cooldown still starts,
	-- and the `EntityRemoved` death watch stays quiet: this is a vehicle-system
	-- kill.
	LIVE[ veh ] = nil

	if IsValid( veh ) then
		print( string.format( "[Contention] Vehicle %s destroyed via %s at (%.0f %.0f %.0f)",
			st and st.type or "?",
			tostring( reason or "damage" ),
			veh:GetPos().x, veh:GetPos().y, veh:GetPos().z ) )

		-- Unseat before killing so engine vehicle damage-forwarding cannot
		-- swallow the fatal hit into the hull being torn down.
		for _, ply in ipairs( player.GetAll() ) do
			if ply:Alive() and ply:InVehicle() then
				local seat = ply:GetVehicle()
				if seat == veh or ( IsValid( seat ) and seat:GetNWEntity( "con_vehicle" ) == veh ) then
					ply:ExitVehicle()
					CON.Damage( ply, 10000, veh, veh, DMG_BLAST )
					if IsValid( ply ) and ply:Alive() then ply:Kill() end
				end
			end
		end

		local pos = veh:WorldSpaceCenter()
		-- `pcall` keeps a rogue error inside the effect call from aborting
		-- the teardown halfway and leaving the wreck behind. The removal is
		-- the part that stops the repeat kills.
		pcall( CON.Explosion, pos, 380, 130, veh, veh )

		if reason ~= "fell out of the world" and not ( CON.OutOfWorld and CON.OutOfWorld( pos ) ) then
			spawnDestructionGibs( veh, st and st.type )
		end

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
	cleanupGibs()
	LIVE = {}
	CON.Vehicles.Live = LIVE
end

function CON.Vehicles.IsLive( veh )
	return LIVE[ veh ] ~= nil
end

-- Resolve a registered hull, an engine body, or a rider pod back to the
-- vehicle entry that owns it.
function CON.Vehicles.BodyOf( ent )
	if not IsValid( ent ) then return nil end
	if CON.Vehicles.Live[ ent ] then return ent end
	if ent.GetNWEntity then
		local parent = ent:GetNWEntity( "con_vehicle" )
		if IsValid( parent ) and CON.Vehicles.Live[ parent ] then return parent end
	end
	return nil
end

-- The occupant who controls movement. Passengers are deliberately excluded:
-- a stolen enemy vehicle must count as its driver's team.
function CON.Vehicles.DriverOf( body )
	if not IsValid( body ) then return nil end
	local kind = body.GetNWString and body:GetNWString( "con_vehtype", "" ) or ""
	if kind == "heli" then
		local pilot = body.Pods and body.Pods[ 1 ]
		if IsValid( pilot ) and pilot.GetDriver then return pilot:GetDriver() end
		return nil
	end
	if kind == "apc" and IsValid( body.engine ) then
		local driver = body.engine.GetDriver and body.engine:GetDriver()
		if IsValid( driver ) then return driver end
	end
	if body.GetDriver then
		local driver = body:GetDriver()
		if IsValid( driver ) then return driver end
	end
	if body.Pods then
		for _, pod in ipairs( body.Pods ) do
			if IsValid( pod ) and pod.GetDriver then
				local driver = pod:GetDriver()
				if IsValid( driver ) then return driver end
			end
		end
	end
	return nil
end

-- Contact damage from a friendly vehicle. The engine can report the hull as
-- the attacker instead of its driver, so the player-vs-player gate misses a
-- run-over. Blasts and mounted guns are excluded: the rider-death blast must
-- still kill its own crew, and gun damage keeps its own team rules.
function CON.Vehicles.IsFriendlyCrush( target, dmginfo )
	if not IsValid( target ) or not target:IsPlayer() then return false end
	if not dmginfo or not dmginfo.IsDamageType then return false end
	if not ( dmginfo:IsDamageType( DMG_VEHICLE ) or dmginfo:IsDamageType( DMG_CRUSH ) ) then
		return false
	end
	local body = CON.Vehicles.BodyOf( dmginfo:GetAttacker() )
		or CON.Vehicles.BodyOf( dmginfo:GetInflictor() )
	if not body then return false end
	local driver = CON.Vehicles.DriverOf( body )
	local team = IsValid( driver ) and driver.Team and driver:Team()
		or body:GetNWInt( "con_owner", 0 )
	return CON.IsCombatTeam( team ) and team == target:Team()
end

hook.Add( "EntityTakeDamage", "contention_vehicle_friendly_crush", function( target, dmginfo )
	if CON.Vehicles.IsFriendlyCrush( target, dmginfo ) then return true end
end )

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
	local veh = LIVE[ target ] and target or nil
	if not veh and target.GetNWEntity then
		local parent = target:GetNWEntity( "con_vehicle" )
		if IsValid( parent ) and LIVE[ parent ] then veh = parent end
	end
	if not veh then return end

	local function resolveShooter( ent )
		if not IsValid( ent ) then return nil end
		if CON.IsPlayer( ent ) then return ent end
		if ent.GetOwner then
			local owner = ent:GetOwner()
			if IsValid( owner ) and CON.IsPlayer( owner ) then return owner end
		end
		return nil
	end
	local attacker = resolveShooter( dmginfo:GetAttacker() ) or resolveShooter( dmginfo.GetInflictor and dmginfo:GetInflictor() )
	if IsValid( attacker ) then
		if attacker.InVehicle and attacker:InVehicle() and attacker.GetVehicle then
			local seat = attacker:GetVehicle()
			if IsValid( seat ) and ( seat == veh or ( seat.GetNWEntity and seat:GetNWEntity( "con_vehicle" ) == veh ) ) then
				return true -- riders cannot damage the vehicle they occupy
			end
		end
		local owner = veh:GetNWInt( "con_owner", 0 )
		if owner ~= 0 and attacker:Team() == owner then
			return true -- block friendly-fire on hulls and child seats/engine bodies
		end
	end
	CON.Vehicles.ApplyDamage( veh, dmginfo )
	return true -- suppress engine damage handling
end )

-- Death watch: the engine or another addon can remove a live vehicle
-- outside our own `Explode`/`Cleanup` path. That is a damage or death
-- channel that our hook never saw. Surface it in the log and still arm the
-- respawn cooldown.
hook.Add( "EntityRemoved", "contention_vehicle_deathwatch", function( veh )
	local st = LIVE[ veh ]
	if not st then return end
	LIVE[ veh ] = nil
	print( string.format(
		"[Contention] Vehicle %s was removed without a vehicle-system kill (engine-side destruction).",
		tostring( st.type ) ) )
	if IsValid( st.spawner ) then
		st.spawner:SetNWFloat( "con_cooldown", CurTime() + CON.GetConfig( "VehicleRespawnTime", 40 ) )
	end
end )

-- Out-of-world safety: a vehicle in a deep dead zone is scrapped.
hook.Add( "Think", "contention_tau", function()
	for veh in pairs( LIVE ) do
		if IsValid( veh ) and CON.OutOfWorld( veh:GetPos() ) then
			CON.Vehicles.Explode( veh, "fell out of the world" )
		end
	end
end )

-- Mount routing ----------------------------------------------------------------
-- The engine mount check kept refusing entry without a visible reason. The
-- "can't enter vehicles" report persisted after the `Unlock` fix. All
-- mounts on project vehicles therefore use Lua. Press E on a live body or
-- on one of its buried pods, and the server seats the player.
--   * jeep body -> driver seat
--   * APC or helicopter hull -> free pod (ordered seat scan on multi-seat
--     SENTs)
--   * any parented pod -> that seat, or the other one when it is taken
-- The engine paths still run. The checks below make the two attempts
-- idempotent, so the player ends up seated whichever path wins. Exiting stays
-- engine-side.
hook.Add( "PlayerUse", "contention_veh_mount", function( ply, ent )
	if not IsValid( ent ) then return end
	if not ply:Alive() or ply:InVehicle() then return end -- seated: engine handles the exit
	if ply:GetNWBool( "con_editing", false ) then return end -- despawned editor body
	if ply.conExitLock and CurTime() < ply.conExitLock then return end
	-- APC engine body and helicopter hull own their own PlayerUse/Use paths
	-- (APC requires deferred driver entry and honors conExitLock).
	local cls = ent:GetClass()
	if cls == "prop_vehicle_apc" or cls == "contention_veh_heli" then return end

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
		-- Multi-seat SENTs expose an ordered first-free-pod scan (seats 1..N).
		-- The legacy pilot-to-gunner role chain below stays as the fallback
		-- for anything that predates `GetFreeSeat`.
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

	-- One of the project live bodies (jeep hull, APC hull, helicopter hull).
	if not CON.Vehicles.IsLive( ent ) then return end
	if ( ply.conLastUseLog or 0 ) <= CurTime() then
		ply.conLastUseLog = CurTime() + 1
		print( string.format( "[Contention] %s pressed USE on %s (owner team %d).",
			ply:Nick(), ent:GetClass(), ent:GetNWInt( "con_owner", 0 ) ) )
	end

	if ent:GetClass() == "prop_vehicle_jeep" then
		if not IsValid( ent:GetDriver() ) then
			mount( ent )
		else
			local passenger = ent.Pods and ent.Pods[ 2 ]
			if IsValid( passenger ) and not IsValid( passenger:GetDriver() ) then
				mount( passenger )
			else
				CON.Chat( ply, "Vehicle full - every seat is taken." )
			end
		end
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
	local allowWeapons = IsValid( vehicle )
		and vehicle.GetNWBool
		and vehicle:GetNWBool( "con_allow_weapons", false )
	if IsValid( ply ) and ply.SetAllowWeaponsInVehicle then
		ply:SetAllowWeaponsInVehicle( allowWeapons and true or false )
	end
	print( string.format( "[Contention] %s entered %s.",
		ply:Nick(), IsValid( vehicle ) and vehicle:GetClass() or "?" ) )
end )

-- Seat switching (1 = driver, 2 = passenger) and deterministic E exit for the
-- two-seat jeep rig.
hook.Add( "PlayerButtonDown", "contention_jeep_seatkeys", function( ply, button )
	if not IsValid( ply ) or not ply:Alive() or not ply:InVehicle() then return end
	local seat = ply:GetVehicle()
	if not IsValid( seat ) then return end
	local body = seat:GetClass() == "prop_vehicle_jeep" and seat
		or ( seat.GetNWEntity and seat:GetNWEntity( "CombineVehicleParent" ) or nil )
	if not IsValid( body ) or body:GetClass() ~= "prop_vehicle_jeep" then return end

	if KEY_E and button == KEY_E then
		ply:ExitVehicle()
		return
	end

	local idx = ( KEY_1 and button == KEY_1 and 1 ) or ( KEY_2 and button == KEY_2 and 2 ) or nil
	if not idx then return end

	local target = ( idx == 1 ) and body or ( body.Pods and body.Pods[ 2 ] or nil )
	if not IsValid( target ) or target == seat then return end
	if IsValid( target:GetDriver() ) then
		ply:ChatPrint( "Seat " .. idx .. " is taken." )
		return
	end

	ply.conSeatSwapping = true
	ply:ExitVehicle()
	timer.Simple( 0, function()
		if IsValid( ply ) then ply.conSeatSwapping = nil end
		if not IsValid( ply ) or not ply:Alive() or ply:InVehicle() then return end
		if not IsValid( target ) or IsValid( target:GetDriver() ) then return end
		ply:EnterVehicle( target )
	end )
end )

hook.Add( "PlayerLeaveVehicle", "contention_jeep_exit", function( ply, vehicle )
	if not IsValid( ply ) or not IsValid( vehicle ) then return end
	if ply.SetAllowWeaponsInVehicle then ply:SetAllowWeaponsInVehicle( false ) end
	if vehicle:GetClass() == "prop_vehicle_jeep" then
		ply.conExitLock = CurTime() + 0.5
		return
	end
	local body = vehicle.GetNWEntity and vehicle:GetNWEntity( "CombineVehicleParent" ) or nil
	if not IsValid( body ) or body:GetClass() ~= "prop_vehicle_jeep" then return end

	local seatPos = vehicle:GetPos()
	local desired
	local attId = body.LookupAttachment and body:LookupAttachment( "vehicle_feet_passenger0" ) or 0
	local att = ( attId and attId > 0 and body.GetAttachment ) and body:GetAttachment( attId ) or nil
	if att and att.Pos and att.Ang then
		desired = att.Pos + att.Ang:Right() * 75
	else
		desired = body:LocalToWorld( Vector( 75, -10, 18 ) )
	end
	local pos = desired
	if util and util.TraceLine and MASK_SOLID then
		local tr = util.TraceLine( { start = seatPos, endpos = desired, filter = { body, vehicle }, mask = MASK_SOLID } )
		if tr.Hit then pos = tr.HitPos - tr.Normal * 18 end
	end
	timer.Simple( 0, function()
		if not IsValid( ply ) or ply:InVehicle() or ply.conSeatSwapping then return end
		ply:SetPos( pos )
	end )
end )
