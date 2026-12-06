-- Contention: mixed-build protection (assessment finding C-9).
-- A client and a server from different builds can connect and fail in
-- unexpected ways (the con_spawnlist field width changed between builds).
-- The client reports CON.PROTOCOL_VERSION once after initialization and the
-- server refuses a client whose version does not match. Bump the number
-- whenever a network message or networked variable format changes.
--
-- NOTE: clients older than this module never send a version. They are
-- accepted for one release so a server can host mixed clients during the
-- migration window; a later release may refuse silent clients.

<<<<<<< HEAD
CON.PROTOCOL_VERSION = 5
=======
CON.PROTOCOL_VERSION = 4
>>>>>>> main

if SERVER then
	util.AddNetworkString( "con_protocol" )

	net.Receive( "con_protocol", function( _, ply )
		if not IsValid( ply ) then return end
		local clientVersion = net.ReadUInt( 16 )
		ply.conProtocolVersion = clientVersion
		if clientVersion ~= CON.PROTOCOL_VERSION then
			ply:Kick( "Contention: protocol version mismatch (client "
				.. tostring( clientVersion ) .. ", server "
				.. tostring( CON.PROTOCOL_VERSION ) .. "). Update the gamemode build." )
		end
	end )
end

if CLIENT then
	hook.Add( "InitPostEntity", "contention_protocol_report", function()
		net.Start( "con_protocol" )
		net.WriteUInt( CON.PROTOCOL_VERSION, 16 )
		net.SendToServer()
	end )
end
