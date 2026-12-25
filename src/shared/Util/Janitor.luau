--!strict
--[[
	Registre de nettoyage : tout ce qu'un combat crée (instances, connexions, tâches)
	y est ajouté, puis libéré en une fois à la fin du combat.
]]
local Janitor = {}
Janitor.__index = Janitor

export type Janitor = typeof(setmetatable({} :: { _items: { any }, _destroyed: boolean }, Janitor))

local function release(item: any)
	local kind = typeof(item)
	if kind == "Instance" then
		item:Destroy()
	elseif kind == "RBXScriptConnection" then
		item:Disconnect()
	elseif kind == "function" then
		item()
	elseif kind == "thread" then
		pcall(task.cancel, item)
	elseif kind == "table" then
		local method = item.Destroy or item.Disconnect
		if method then
			(method :: any)(item)
		end
	end
end

function Janitor.new(): Janitor
	return setmetatable({ _items = {}, _destroyed = false }, Janitor)
end

function Janitor.Add(self: Janitor, item: any): any
	if self._destroyed then
		-- Le combat est déjà terminé : on libère immédiatement au lieu de fuir.
		release(item)
		return item
	end
	table.insert(self._items, item)
	return item
end

function Janitor.Count(self: Janitor): number
	return #self._items
end

function Janitor.Destroy(self: Janitor)
	if self._destroyed then
		return
	end
	self._destroyed = true
	local items = self._items
	self._items = {}
	for index = #items, 1, -1 do
		local ok, message = (pcall :: any)(release, items[index])
		if not ok then
			warn("[Combat3v3] Nettoyage :", message)
		end
	end
end

return Janitor
