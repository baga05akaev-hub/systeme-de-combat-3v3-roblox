--!strict
--[[ Signal minimal en pur Luau (évite de créer des BindableEvents). ]]
local Signal = {}
Signal.__index = Signal

export type Connection = { Disconnect: (self: Connection) -> (), Connected: boolean }
export type Signal = typeof(setmetatable({} :: { _handlers: { [any]: (...any) -> () } }, Signal))

function Signal.new(): Signal
	return setmetatable({ _handlers = {} }, Signal)
end

function Signal.Connect(self: Signal, handler: (...any) -> ()): Connection
	local connection: any = { Connected = true }
	local handlers = self._handlers
	handlers[connection] = handler
	function connection.Disconnect(_)
		connection.Connected = false
		handlers[connection] = nil
	end
	return connection
end

function Signal.Once(self: Signal, handler: (...any) -> ()): Connection
	local connection: Connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		handler(...)
	end)
	return connection
end

function Signal.Fire(self: Signal, ...: any)
	-- Copie : un gestionnaire peut se déconnecter pendant l'émission.
	local copy = {}
	for connection, handler in self._handlers do
		copy[connection] = handler
	end
	for _, handler in copy do
		task.spawn(handler, ...)
	end
end

function Signal.Destroy(self: Signal)
	table.clear(self._handlers)
end

return Signal
