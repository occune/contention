-- Contention: shared editor operation numbers (assessment finding C-8).
-- The con_editor wire format carries one operation number per request. The
-- server used to define these numbers in a private table while the client
-- sent hard-coded values, so a change to one side silently invoked the
-- wrong operation on the other. Both realms now read this one table.
--
-- WARNING: these values are the wire format. Renumbering an entry breaks
-- every running client; add new operations at the end and keep existing
-- numbers stable.

CON.EditorOperation = {
	PLACE_CAPTURE = 1,
	PLACE_SPAWN = 2,
	PLACE_VEHICLE = 3,
	DELETE = 4,
	MOVE = 5,
	ADJ_RADIUS = 6,
	ADJ_TIME = 7,
	SAVE = 8,
	LOAD = 9,
	WIPE = 10,
	RENUMBER = 11,
	SESSION = 12, -- free-camera session start/stop (freezes the editor body)
	SPAWN_BOTS = 13, -- queue bots (count + one combat team, no split)
	DELETE_BOTS = 14, -- remove every bot on the server
}
