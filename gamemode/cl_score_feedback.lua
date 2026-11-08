-- Short, server-confirmed notices for the local player's teamwork score.
local labels = { [1] = "Enemy eliminated", [2] = "Teammate healed", [3] = "Beacon spawn" }
local notices = {}
local LIFE, MAX_NOTICES = 2.5, 4

net.Receive( "con_score_award", function()
	local kind, amount = net.ReadUInt( 2 ), net.ReadUInt( 16 )
	if not labels[ kind ] or amount <= 0 then return end
	local now = CurTime()
	local first = notices[ 1 ]
	if first and first.kind == kind and now - first.updated < 0.75 then
		first.amount = first.amount + amount
		first.updated, first.expires = now, now + LIFE
	else
		table.insert( notices, 1, { kind = kind, amount = amount, updated = now, expires = now + LIFE } )
		while #notices > MAX_NOTICES do table.remove( notices ) end
	end
end )

hook.Add( "HUDPaint", "contention_score_feedback", function()
	local now = CurTime()
	for i = #notices, 1, -1 do
		if now >= notices[ i ].expires then table.remove( notices, i ) end
	end
	local ply = LocalPlayer()
	if not IsValid( ply ) or ply:GetNWBool( "con_editing", false ) then return end
	for i, notice in ipairs( notices ) do
		local alpha = math.floor( 255 * math.Clamp( ( notice.expires - now ) / 0.5, 0, 1 ) )
		draw.SimpleTextOutlined( labels[ notice.kind ] .. "  +" .. notice.amount,
			"DermaDefaultBold", ScrW() / 2, ScrH() * 0.60 + ( i - 1 ) * 19,
			Color( 240, 235, 215, alpha ), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER,
			1, Color( 0, 0, 0, alpha ) )
	end
end )
