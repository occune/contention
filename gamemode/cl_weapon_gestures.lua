-- Third-person weapon gestures (reload and firing). Gesture slots are
-- client-local: Player:AnimRestartGesture only affects the caller's copy of
-- the player, so the server broadcasts the hold-type activity and every
-- client restarts it here. This is what makes the animation visible to
-- observers as well as the player who is reloading or shooting.
local function restartGesture()
	local ply = net.ReadEntity()
	local act = net.ReadUInt( 16 )
	if not IsValid( ply ) or act <= 0 then return end
	ply:AnimRestartGesture( GESTURE_SLOT_ATTACK_AND_RELOAD, act, true )
end

net.Receive( "con_reload_gesture", restartGesture )
net.Receive( "con_shoot_gesture", restartGesture )
