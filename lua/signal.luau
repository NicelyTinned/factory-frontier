-- Lightweight event signals used by the Instance tree.
local Signal = {}
Signal.__index = Signal

local Connection = {}
Connection.__index = Connection

function Signal.new()
	return setmetatable({ _listeners = {}, _firing = 0, _pending_remove = {} }, Signal)
end

function Connection:Disconnect()
	if not self.Connected then return end
	self.Connected = false
	local signal = self._signal
	if signal._firing > 0 then
		signal._pending_remove[self] = true
	else
		for i = #signal._listeners, 1, -1 do
			if signal._listeners[i] == self then table.remove(signal._listeners, i); break end
		end
	end
end

function Signal:Connect(callback)
	assert(type(callback) == "function", "Signal:Connect expects a function")
	local connection = setmetatable({ Connected = true, _signal = self, _callback = callback, _once = false }, Connection)
	self._listeners[#self._listeners + 1] = connection
	return connection
end

function Signal:Once(callback)
	local connection = self:Connect(callback)
	connection._once = true
	return connection
end

function Signal:Fire(...)
	self._firing += 1
	local count = #self._listeners
	for i = 1, count do
		local connection = self._listeners[i]
		if connection and connection.Connected then
			if connection._once then connection:Disconnect() end
			local ok, err = pcall(connection._callback, ...)
			if not ok then warn(`Signal callback error: {tostring(err)}`) end
		end
	end
	self._firing -= 1
	if self._firing == 0 then
		local remove = self._pending_remove
		if next(remove) ~= nil then
			local write = 0
			for read = 1, #self._listeners do
				local connection = self._listeners[read]
				if connection.Connected and not remove[connection] then
					write += 1
					self._listeners[write] = connection
				end
			end
			for i = write + 1, #self._listeners do self._listeners[i] = nil end
			table.clear(remove)
		end
	end
end

function Signal:DisconnectAll()
	for _, connection in self._listeners do connection.Connected = false end
	table.clear(self._listeners)
	table.clear(self._pending_remove)
end

return Signal
