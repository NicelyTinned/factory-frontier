--!strict
-- Friendly wrapper over the native `net.*` API. Nothing here blocks: HTTP
-- callbacks run on a later frame, sockets are polled.
--
-- Needs `network = true` under [permissions] in game/project.toml (it also adds
-- the INTERNET permission to the Android build).
--
--   local Net = require("@engine/net")
--   Net.get_json("https://example.com/scores.json", function(data, res)
--       if data then ... else log.warn(res.error or res.status) end
--   end)
--
--   local sock = Net.tcp("127.0.0.1", 7777)
--   -- later, every frame:
--   if sock:is_open() then sock:send("hello\n") end
--   for _, line in sock:lines() do ... end

local Json = require("@engine/json")

local Net = {}

export type Response = { ok: boolean, status: number, body: string, headers: { [string]: string }, error: string? }
export type Headers = { [string]: string }

function Net.available(): boolean
	return net.enabled()
end

-- opts: { url, method?, headers?, body?, timeout? } -> request id
function Net.request(opts: { url: string, method: string?, headers: Headers?, body: string?, timeout: number? }, callback: (Response) -> ()): number
	return net.http(opts, callback)
end

function Net.get(url: string, callback: (Response) -> (), headers: Headers?): number
	return net.http({ url = url, headers = headers }, callback)
end

function Net.post(url: string, body: string, callback: (Response) -> (), headers: Headers?): number
	return net.http({ url = url, method = "POST", body = body, headers = headers }, callback)
end

-- The callback gets the decoded value (nil on failure) and the raw response.
-- On a bad status or malformed JSON `res.error` explains why.
local function json_callback(callback: (any, Response) -> ()): (Response) -> ()
	return function(res: Response)
		if not res.ok then
			if res.error == nil then
				res.error = `HTTP {res.status}`
			end
			callback(nil, res)
			return
		end
		local ok, value = pcall(Json.decode, res.body)
		if not ok then
			res.error = "invalid JSON: " .. tostring(value)
			callback(nil, res)
			return
		end
		callback(value, res)
	end
end

function Net.get_json(url: string, callback: (any, Response) -> (), headers: Headers?): number
	local h: Headers = { Accept = "application/json" }
	if headers then
		for k, v in headers do
			h[k] = v
		end
	end
	return net.http({ url = url, headers = h }, json_callback(callback))
end

function Net.post_json(url: string, value: any, callback: (any, Response) -> (), headers: Headers?): number
	local h: Headers = { ["Content-Type"] = "application/json", Accept = "application/json" }
	if headers then
		for k, v in headers do
			h[k] = v
		end
	end
	return net.http({ url = url, method = "POST", body = Json.encode(value), headers = h }, json_callback(callback))
end

-- The request still completes, but its callback will not run.
function Net.cancel(id: number)
	net.cancel(id)
end

-- ---- TCP ---------------------------------------------------------------------

local Tcp = {}
Tcp.__index = Tcp
export type Tcp = typeof(setmetatable({} :: { _id: number, _buf: string }, Tcp))

function Net.tcp(host: string, port: number): Tcp
	return setmetatable({ _id = net.tcp_connect(host, port), _buf = "" }, Tcp)
end

-- "connecting" | "open" | "closed"
function Tcp.state(self: Tcp): string
	local state = net.tcp_state(self._id)
	return state or "closed"
end

function Tcp.is_open(self: Tcp): boolean
	return self:state() == "open"
end

-- Why the socket closed, if it closed because of an error.
function Tcp.error(self: Tcp): string?
	local _, err = net.tcp_state(self._id)
	return err
end

function Tcp.send(self: Tcp, data: string)
	net.tcp_send(self._id, data)
end

-- Everything received since the last call (or nil).
function Tcp.recv(self: Tcp): string?
	return net.tcp_recv(self._id)
end

-- Iterates complete lines (without the newline); partial lines are kept for later.
function Tcp.lines(self: Tcp): () -> (number?, string?)
	local chunk = net.tcp_recv(self._id)
	if chunk then
		self._buf ..= chunk
	end
	local n = 0
	return function(): (number?, string?)
		local e = string.find(self._buf, "\n", 1, true)
		if e == nil then
			return nil, nil
		end
		local line = string.sub(self._buf, 1, e - 1)
		self._buf = string.sub(self._buf, e + 1)
		n += 1
		return n, (string.gsub(line, "\r$", ""))
	end
end

function Tcp.close(self: Tcp)
	net.close(self._id)
end

-- ---- UDP ---------------------------------------------------------------------

local Udp = {}
Udp.__index = Udp
export type Udp = typeof(setmetatable({} :: { _id: number, port: number }, Udp))

-- port omitted/0: the OS picks one (see `.port`).
function Net.udp(port: number?): Udp
	local id, local_port = net.udp_bind(port)
	return setmetatable({ _id = id, port = local_port }, Udp)
end

function Udp.send(self: Udp, host: string, port: number, data: string)
	net.udp_send(self._id, host, port, data)
end

-- One datagram per call: data, sender host, sender port (nil when none waiting).
function Udp.recv(self: Udp): (string?, string?, number?)
	return net.udp_recv(self._id)
end

function Udp.close(self: Udp)
	net.close(self._id)
end

return Net
