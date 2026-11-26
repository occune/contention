-- Regression for assessment finding C-9: no protocol version existed, so a
-- client and a server from different builds could connect and fail in
-- unexpected ways. The client must report CON.PROTOCOL_VERSION once, and
-- the server must refuse a mismatched client.
CON = {}
util = { AddNetworkString = function(name, fn) end }
local receivers, sent, hooks, kicks = {}, {}, {}, {}
net = {
	Receive = function(name, fn) receivers[name] = fn end,
	Start = function(name) sent.name = name end,
	WriteUInt = function(value, bits) sent.value, sent.bits = value, bits end,
	SendToServer = function() sent.toServer = true end,
	ReadUInt = function() return sent.clientVersion end,
}
hook = { Add = function(event, name, fn) hooks[event .. '/' .. name] = fn end }
timer = { Simple = function() end, Create = function() end }
function IsValid(e) return e ~= nil end

-- Server realm: registers the net string and refuses a mismatched client.
SERVER = true
dofile('gamemode/sh_protocol.lua')
assert(type(CON.PROTOCOL_VERSION) == 'number', 'CON.PROTOCOL_VERSION must be a number')
assert(receivers['con_protocol'], 'server must register the con_protocol receiver')

local function client(version)
	return { version = version, Kick = function(self, reason) kicks[self] = reason end }
end
sent.clientVersion = CON.PROTOCOL_VERSION
receivers['con_protocol'](nil, client(CON.PROTOCOL_VERSION))
assert(next(kicks) == nil, 'a matching version must be accepted')

sent.clientVersion = CON.PROTOCOL_VERSION + 1
receivers['con_protocol'](nil, client(CON.PROTOCOL_VERSION + 1))
assert(next(kicks) ~= nil, 'a mismatched version must be refused')

-- Client realm: reports the shared version once initialization finished.
SERVER = nil
CLIENT = true
dofile('gamemode/sh_protocol.lua')
sent.name, sent.value, sent.toServer = nil, nil, nil
local report = hooks['InitPostEntity/contention_protocol_report']
assert(report, 'client must report its protocol version on InitPostEntity')
report()
assert(sent.toServer and sent.value == CON.PROTOCOL_VERSION and sent.bits == 16,
	'client must send the shared protocol version as a 16-bit integer')

print('Protocol version handshake contract passed')
