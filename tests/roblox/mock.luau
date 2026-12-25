--!nolint
--[[
	Petit Roblox de test, exécuté par Lune (https://lune-org.github.io).

	Les types (CFrame, Vector3, UDim2, Enum…) sont ceux de Lune. Les instances sont simulées, mais chaque
	accès est vérifié avec l'API officielle (api.json) : une propriété inexistante, en lecture seule ou
	du mauvais type provoque la même erreur que dans Roblox. Cela permet d'exécuter le vrai code serveur
	et client sans Roblox Studio.
]]
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")

local Vector3, CFrame, Color3, UDim2, UDim, Vector2 = roblox.Vector3, roblox.CFrame, roblox.Color3, roblox.UDim2, roblox.UDim, roblox.Vector2
local Enum = roblox.Enum
local nativeType, nativeTypeof = type, typeof

local Mock = { Errors = {}, Warnings = {}, Deprecated = {}, Sounds = {}, Quiet = false, Unknown = {} }

local api = serde.decode("json", fs.readFile("tests/roblox/api.json"))

---------------------------------------------------------------------------------------------------
-- Informations de classe
---------------------------------------------------------------------------------------------------
local classCache = {}
local function classInfo(name)
	local info = classCache[name]
	if info then
		return info
	end
	if not api[name] then
		return nil
	end
	info = { Name = name, Props = {}, Methods = {}, Events = {}, Is = {} }
	local cursor = name
	while cursor and api[cursor] do
		local raw = api[cursor]
		info.Is[cursor] = true
		for prop, spec in raw.P do
			if not info.Props[prop] then
				info.Props[prop] = { Type = spec[1], ReadOnly = string.find(spec[2], "r") ~= nil, Hidden = string.find(spec[2], "h") ~= nil, Deprecated = string.find(spec[2], "d") ~= nil }
			end
		end
		for method, flag in raw.M do
			info.Methods[method] = info.Methods[method] or flag
		end
		for _, event in raw.E do
			info.Events[event] = true
		end
		cursor = raw.S
	end
	info.Creatable = not api[name].N
	info.Service = api[name].V
	classCache[name] = info
	return info
end
Mock.ClassInfo = classInfo

local TYPE_DEFAULTS = {
	float = 0, double = 0, int = 0, int64 = 0, bool = false, string = "", ContentId = "",
	Vector3 = Vector3.zero, Vector2 = Vector2.zero, CFrame = CFrame.identity, Color3 = Color3.new(0, 0, 0),
	UDim2 = UDim2.new(), UDim = UDim.new(), NumberSequence = roblox.NumberSequence.new(1), NumberRange = roblox.NumberRange.new(0),
	ColorSequence = roblox.ColorSequence.new(Color3.new(1, 1, 1)),
}
local GREY = Color3.fromRGB(163, 162, 165)
local DEFAULTS = {
	BasePart = { Size = Vector3.new(4, 1.2, 2), Color = GREY, CanCollide = true, CanQuery = true, CanTouch = true, CastShadow = true, Material = Enum.Material.Plastic },
	Part = { Shape = Enum.PartType.Block },
	GuiObject = { Visible = true, BackgroundColor3 = GREY, Size = UDim2.new(0, 100, 0, 100), BorderSizePixel = 1, ZIndex = 1 },
	TextLabel = { TextColor3 = Color3.new(0, 0, 0), TextSize = 14, MaxVisibleGraphemes = -1, TextStrokeTransparency = 1 },
	TextButton = { TextColor3 = Color3.new(0, 0, 0), TextSize = 14, MaxVisibleGraphemes = -1, TextStrokeTransparency = 1, Active = true },
	ImageLabel = { ImageColor3 = Color3.new(1, 1, 1) },
	LayerCollector = { Enabled = true },
	ScreenGui = { ResetOnSpawn = true },
	SurfaceGui = { Brightness = 1, LightInfluence = 1, PixelsPerStud = 50 },
	BillboardGui = { Brightness = 1, LightInfluence = 1 },
	UIStroke = { Enabled = true, Thickness = 1 },
	UIGradient = { Enabled = true },
	UIScale = { Scale = 1 },
	CanvasGroup = { GroupColor3 = Color3.new(1, 1, 1) },
	ParticleEmitter = { Enabled = true, Rate = 20, TimeScale = 1, Lifetime = roblox.NumberRange.new(5, 10), Speed = roblox.NumberRange.new(5), Texture = "rbxasset://textures/particles/sparkles_main.dds" },
	Trail = { Enabled = true, Lifetime = 2 },
	Beam = { Enabled = true, Width0 = 1, Width1 = 1, Segments = 10 },
	Highlight = { Enabled = true, FillColor = Color3.new(1, 0, 0), FillTransparency = 0.5, OutlineColor = Color3.new(1, 1, 1) },
	Light = { Enabled = true, Brightness = 1, Color = Color3.new(1, 1, 1) },
	PointLight = { Range = 8 },
	SpotLight = { Range = 16, Angle = 90 },
	Sound = { Volume = 0.5, PlaybackSpeed = 1, RollOffMinDistance = 10, RollOffMaxDistance = 10000 },
	SoundGroup = { Volume = 0.5 },
	Camera = { FieldOfView = 70, ViewportSize = Vector2.new(1280, 720), CameraType = Enum.CameraType.Custom },
	Humanoid = { MaxHealth = 100, Health = 100, WalkSpeed = 16, HipHeight = 2 },
	Lighting = { Brightness = 2, ClockTime = 14, Ambient = Color3.fromRGB(70, 70, 70), OutdoorAmbient = Color3.fromRGB(127, 127, 127), GlobalShadows = true, FogEnd = 100000, EnvironmentDiffuseScale = 1, EnvironmentSpecularScale = 1 },
	ColorCorrectionEffect = { TintColor = Color3.new(1, 1, 1) },
	PostEffect = { Enabled = true },
	Player = { },
	Instance = { Archivable = true },
	Attachment = { Visible = false },
	Constraint = { Enabled = true },
	SpecialMesh = { Scale = Vector3.one },
	AnimationTrack = { Length = 1, Speed = 1, WeightTarget = 1, WeightCurrent = 1 },
}
local defaultCache = {}
local function defaultValue(class, prop)
	local key = class .. "." .. prop
	local cached = defaultCache[key]
	if cached ~= nil then
		return cached
	end
	local cursor = class
	while cursor and api[cursor] do
		local set = DEFAULTS[cursor]
		if set and set[prop] ~= nil then
			defaultCache[key] = set[prop]
			return set[prop]
		end
		cursor = api[cursor].S
	end
	local kind = classInfo(class).Props[prop].Type
	local value = TYPE_DEFAULTS[kind]
	if value == nil and string.sub(kind, 1, 2) == "E:" then
		local ok, items = pcall(function()
			return Enum[string.sub(kind, 3)]:GetEnumItems()
		end)
		value = if ok then items[1] else nil
	end
	defaultCache[key] = value
	return value
end

local NUMERIC = { float = true, double = true, int = true, int64 = true }
local function valueMatches(kind, value)
	local got = Mock.typeof(value)
	if NUMERIC[kind] then
		return got == "number" and value == value, got
	elseif kind == "bool" then
		return got == "boolean", got
	elseif kind == "string" or kind == "ContentId" then
		return got == "string" or got == "number", got
	elseif kind == "Content" then
		return got == "Content", got
	elseif string.sub(kind, 1, 2) == "E:" then
		if got == "EnumItem" then
			return tostring(value.EnumType) == string.sub(kind, 3) or tostring(value):find("Enum%." .. string.sub(kind, 3) .. "%.") ~= nil, tostring(value)
		elseif got == "string" then
			return pcall(function()
				return Enum[string.sub(kind, 3)][value]
			end)
		end
		return false, got
	elseif string.sub(kind, 1, 2) == "C:" then
		if value == nil then
			return true
		end
		return got == "Instance" and value:IsA(string.sub(kind, 3)), if got == "Instance" then value.ClassName else got
	end
	return got == kind, got
end

local function finite(value)
	local kind = nativeTypeof(value)
	if kind == "number" then
		return value == value and math.abs(value) < 1e30
	elseif kind == "Vector3" then
		return finite(value.X) and finite(value.Y) and finite(value.Z)
	elseif kind == "CFrame" then
		for _, component in { value:GetComponents() } do
			if not finite(component) then
				return false
			end
		end
	end
	return true
end

---------------------------------------------------------------------------------------------------
-- Temps virtuel et tâches
---------------------------------------------------------------------------------------------------
Mock.Now = 0
local delayed, deferred, cancelled = {}, {}, setmetatable({}, { __mode = "k" })

function Mock.Report(message)
	table.insert(Mock.Errors, message)
	if not Mock.Quiet then
		print("[ERREUR]", message)
	end
end

local function resume(thread, ...)
	if cancelled[thread] or coroutine.status(thread) ~= "suspended" then
		return
	end
	local ok, message = coroutine.resume(thread, ...)
	if not ok then
		Mock.Report(debug.traceback(thread, tostring(message)))
	end
end

local task = {}
function task.spawn(target, ...)
	local thread = if nativeType(target) == "thread" then target else coroutine.create(target)
	resume(thread, ...)
	return thread
end
function task.defer(target, ...)
	local thread = if nativeType(target) == "thread" then target else coroutine.create(target)
	table.insert(deferred, { Thread = thread, Args = table.pack(...) })
	return thread
end
function task.delay(seconds, target, ...)
	local thread = if nativeType(target) == "thread" then target else coroutine.create(target)
	table.insert(delayed, { At = Mock.Now + (seconds or 0), Thread = thread, Args = table.pack(...) })
	return thread
end
function task.wait(seconds)
	local from = Mock.Now
	table.insert(delayed, { At = Mock.Now + (seconds or 0), Thread = coroutine.running(), Args = table.pack() })
	coroutine.yield()
	return Mock.Now - from
end
function task.cancel(thread)
	if coroutine.status(thread) == "normal" then
		error("cannot cancel thread", 2)
	end
	cancelled[thread] = true
end
Mock.task = task

local function runTasks()
	local list = deferred
	deferred = {}
	for _, item in list do
		resume(item.Thread, table.unpack(item.Args, 1, item.Args.n))
	end
	local due, rest = {}, {}
	for _, item in delayed do
		table.insert(if item.At <= Mock.Now + 1e-9 then due else rest, item)
	end
	delayed = rest
	table.sort(due, function(a, b)
		return a.At < b.At
	end)
	for _, item in due do
		resume(item.Thread, table.unpack(item.Args, 1, item.Args.n))
	end
end

---------------------------------------------------------------------------------------------------
-- Signaux
---------------------------------------------------------------------------------------------------
local Signal, Connection = {}, {}
Signal.__index, Connection.__index = Signal, Connection
Mock.LiveConnections = 0

local function newSignal(name)
	return setmetatable({ Name = name, Handlers = {} }, Signal)
end
Mock.NewSignal = newSignal

function Signal:Connect(handler)
	assert(nativeType(handler) == "function", "Connect attend une fonction")
	local connection = setmetatable({ Connected = true, Signal = self, Handler = handler }, Connection)
	table.insert(self.Handlers, connection)
	Mock.LiveConnections += 1
	return connection
end
function Signal:Once(handler)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		handler(...)
	end)
	return connection
end
function Signal:Wait()
	local thread = coroutine.running()
	self:Once(function(...)
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end
function Signal:Fire(...)
	for _, connection in table.clone(self.Handlers) do
		if connection.Connected then
			task.spawn(connection.Handler, ...)
		end
	end
end
function Connection:Disconnect()
	if self.Connected then
		self.Connected = false
		Mock.LiveConnections -= 1
		local index = table.find(self.Signal.Handlers, self)
		if index then
			table.remove(self.Signal.Handlers, index)
		end
	end
end
Signal.__tostring = function(self) return "Signal " .. self.Name end

---------------------------------------------------------------------------------------------------
-- Instances
---------------------------------------------------------------------------------------------------
local data = setmetatable({}, { __mode = "k" }) -- instance -> données
Mock.Data = data
Mock.Live = 0
local Methods = {}
Mock.Methods = Methods
local Getters = {} -- [classe][propriété] = fonction calculée
local Setters = {}
Mock.Getters, Mock.Setters = Getters, Setters

local meta = {}
local create

local function lookup(map, class, key)
	local cursor = class
	while cursor and api[cursor] do
		if map[cursor] and map[cursor][key] then
			return map[cursor][key]
		end
		cursor = api[cursor].S
	end
	return nil
end

local function childNamed(instance, name)
	for _, child in data[instance].Children do
		if data[child].Props.Name == name then
			return child
		end
	end
	return nil
end

local function signalOf(instance, name)
	local d = data[instance]
	local signal = d.Signals[name]
	if not signal then
		signal = newSignal(name)
		d.Signals[name] = signal
	end
	return signal
end
Mock.SignalOf = signalOf

local function fireIf(instance, name, ...)
	local signal = data[instance].Signals[name]
	if signal then
		signal:Fire(...)
	end
end

function meta.__index(self, key)
	local d = data[self]
	if key == "ClassName" then
		return d.Class
	elseif key == "Parent" then
		return d.Parent
	end
	local info = d.Info
	local prop = info.Props[key]
	if prop then
		if prop.Hidden then
			error(`{key} is not scriptable on {d.Class}`, 2)
		end
		if prop.Deprecated then
			Mock.Deprecated[d.Class .. "." .. key] = true
		end
		local getter = lookup(Getters, d.Class, key)
		if getter then
			return getter(self, d)
		end
		local value = d.Props[key]
		if value == nil and string.sub(prop.Type, 1, 2) ~= "C:" then
			value = defaultValue(d.Class, key)
		end
		return value
	end
	if info.Methods[key] then
		local method = lookup(Methods, d.Class, key)
		if not method then
			Mock.Unknown[d.Class .. ":" .. key] = true
			error(`méthode {d.Class}:{key} non simulée`, 2)
		end
		if info.Methods[key] == "d" then
			Mock.Deprecated[d.Class .. ":" .. key] = true
		end
		return method
	end
	if info.Events[key] then
		return signalOf(self, key)
	end
	local child = childNamed(self, key)
	if child then
		return child
	end
	error(`{key} is not a valid member of {d.Class} "{self:GetFullName()}"`, 2)
end

local function setParent(self, parent)
	local d = data[self]
	if d.Destroyed and parent ~= nil then
		error(`The Parent property of {d.Props.Name} is locked`, 3)
	end
	if parent == d.Parent then
		return
	end
	if parent ~= nil and (parent == self or parent:IsDescendantOf(self)) then
		error("Attempt to set parent to a descendant", 3)
	end
	local old = d.Parent
	if old then
		local siblings = data[old].Children
		table.remove(siblings, table.find(siblings, self))
		fireIf(old, "ChildRemoved", self)
	end
	d.Parent = parent
	if parent then
		if data[parent].Destroyed then
			error("parent détruit", 3)
		end
		table.insert(data[parent].Children, self)
		fireIf(parent, "ChildAdded", self)
		local cursor = parent
		while cursor do
			fireIf(cursor, "DescendantAdded", self)
			cursor = data[cursor].Parent
		end
	end
	fireIf(self, "AncestryChanged", self, parent)
end

function meta.__newindex(self, key, value)
	local d = data[self]
	if key == "Parent" then
		if value ~= nil and not data[value] then
			error(`invalid argument for Parent ({nativeTypeof(value)})`, 2)
		end
		setParent(self, value)
		return
	end
	local prop = d.Info.Props[key]
	if not prop then
		error(`{key} is not a valid member of {d.Class} "{self:GetFullName()}"`, 2)
	end
	if prop.ReadOnly or prop.Hidden then
		error(`Unable to assign property {key}. Property is read only`, 2)
	end
	if prop.Deprecated then
		Mock.Deprecated[d.Class .. "." .. key] = true
	end
	local ok, got = valueMatches(prop.Type, value)
	if not ok then
		error(`Unable to assign property {d.Class}.{key}. {prop.Type} expected, got {got} ({tostring(value)})`, 2)
	end
	if not finite(value) then
		error(`valeur non finie pour {d.Class}.{key} : {tostring(value)}`, 2)
	end
	if nativeType(value) == "string" and string.sub(prop.Type, 1, 2) == "E:" then
		value = Enum[string.sub(prop.Type, 3)][value]
	end
	local setter = lookup(Setters, d.Class, key)
	if setter then
		setter(self, d, value)
	else
		d.Props[key] = value
	end
	local changed = d.Signals["$" .. key]
	if changed then
		changed:Fire()
	end
end

function meta.__tostring(self)
	return data[self].Props.Name
end

function create(class, bypass)
	local info = classInfo(class)
	if not info then
		error(`Unable to create an Instance of type "{class}"`, 3)
	end
	if not info.Creatable and not bypass then
		error(`Unable to create an Instance of type "{class}"`, 3)
	end
	local instance = setmetatable({}, meta)
	data[instance] = { Class = class, Info = info, Props = { Name = class }, Children = {}, Parent = nil, Attributes = {}, Signals = {}, Tags = {} }
	Mock.Live += 1
	return instance
end
Mock.Create = function(class, parent, props)
	local instance = create(class, true)
	for key, value in props or {} do
		data[instance].Props[key] = value
	end
	if parent then
		setParent(instance, parent)
	end
	return instance
end

local Instance = {}
function Instance.new(class, parent)
	local instance = create(class)
	if parent then
		setParent(instance, parent)
	end
	return instance
end
function Instance.fromExisting(existing)
	return Methods.Instance.Clone(existing)
end
Mock.Instance = Instance

function Mock.typeof(value)
	if nativeType(value) == "table" then
		local mt = getmetatable(value)
		if data[value] then
			return "Instance"
		elseif mt == Signal then
			return "RBXScriptSignal"
		elseif mt == Connection then
			return "RBXScriptConnection"
		elseif mt and mt.__type then
			return mt.__type
		end
	end
	local kind = nativeTypeof(value)
	return if kind == "vector" then "Vector3" else kind
end
function Mock.type(value)
	if nativeType(value) == "table" and Mock.typeof(value) ~= "table" then
		return "userdata"
	end
	return nativeType(value)
end

---------------------------------------------------------------------------------------------------
-- Méthodes communes
---------------------------------------------------------------------------------------------------
local I = {}
Methods.Instance = I
function I:IsA(class)
	return data[self].Info.Is[class] == true
end
function I:GetChildren()
	return table.clone(data[self].Children)
end
function I:GetDescendants()
	local list = {}
	local function visit(node)
		for _, child in data[node].Children do
			table.insert(list, child)
			visit(child)
		end
	end
	visit(self)
	return list
end
function I:FindFirstChild(name, recursive)
	assert(nativeType(name) == "string", "FindFirstChild attend un nom")
	local direct = childNamed(self, name)
	if direct or not recursive then
		return direct
	end
	for _, item in I.GetDescendants(self) do
		if data[item].Props.Name == name then
			return item
		end
	end
	return nil
end
function I:FindFirstChildOfClass(class)
	for _, child in data[self].Children do
		if data[child].Class == class then
			return child
		end
	end
	return nil
end
function I:FindFirstChildWhichIsA(class, recursive)
	for _, child in if recursive then I.GetDescendants(self) else data[self].Children do
		if data[child].Info.Is[class] then
			return child
		end
	end
	return nil
end
function I:FindFirstAncestor(name)
	local cursor = data[self].Parent
	while cursor and data[cursor].Props.Name ~= name do
		cursor = data[cursor].Parent
	end
	return cursor
end
function I:FindFirstAncestorOfClass(class)
	local cursor = data[self].Parent
	while cursor and data[cursor].Class ~= class do
		cursor = data[cursor].Parent
	end
	return cursor
end
I.FindFirstAncestorWhichIsA = function(self, class)
	local cursor = data[self].Parent
	while cursor and not data[cursor].Info.Is[class] do
		cursor = data[cursor].Parent
	end
	return cursor
end
function I:WaitForChild(name, timeout)
	local deadline = Mock.Now + (timeout or 30)
	while true do
		local child = childNamed(self, name)
		if child then
			return child
		end
		if Mock.Now >= deadline then
			if not timeout then
				error(`Infinite yield possible on {I.GetFullName(self)}:WaitForChild("{name}")`, 2)
			end
			return nil
		end
		task.wait(0)
	end
end
function I:IsDescendantOf(ancestor)
	local cursor = data[self].Parent
	while cursor do
		if cursor == ancestor then
			return true
		end
		cursor = data[cursor].Parent
	end
	return ancestor == nil and data[self].Parent == nil
end
function I:IsAncestorOf(other)
	return I.IsDescendantOf(other, self)
end
function I:GetFullName()
	local parts = { data[self].Props.Name }
	local cursor = data[self].Parent
	while cursor and data[cursor].Class ~= "DataModel" do
		table.insert(parts, 1, data[cursor].Props.Name)
		cursor = data[cursor].Parent
	end
	return table.concat(parts, ".")
end
function I:Destroy()
	local d = data[self]
	if d.Destroyed then
		return
	end
	fireIf(self, "Destroying")
	setParent(self, nil)
	d.Destroyed = true
	Mock.Live -= 1
	for _, child in table.clone(d.Children) do
		I.Destroy(child)
	end
	for _, signal in d.Signals do
		for _, connection in table.clone(signal.Handlers) do
			connection:Disconnect()
		end
	end
end
function I:ClearAllChildren()
	for _, child in table.clone(data[self].Children) do
		I.Destroy(child)
	end
end
function I:Clone()
	local map = {}
	local function copy(node)
		local d = data[node]
		if d.Props.Archivable == false then
			return nil
		end
		local clone = create(d.Class, true)
		local c = data[clone]
		c.Props = table.clone(d.Props)
		c.Attributes = table.clone(d.Attributes)
		c.Tags = table.clone(d.Tags)
		c.World = d.World
		map[node] = clone
		for _, child in d.Children do
			local childClone = copy(child)
			if childClone then
				data[childClone].Parent = clone
				table.insert(c.Children, childClone)
			end
		end
		return clone
	end
	local result = copy(self)
	for _, clone in map do
		local props = data[clone].Props
		for key, value in props do
			if map[value] then
				props[key] = map[value]
			end
		end
	end
	return result
end
function I:SetAttribute(name, value)
	assert(nativeType(name) == "string")
	local kind = Mock.typeof(value)
	if value ~= nil and not table.find({ "string", "number", "boolean", "Vector3", "Vector2", "Color3", "UDim2", "UDim", "CFrame", "NumberRange", "ColorSequence", "NumberSequence", "BrickColor", "Rect", "Font", "EnumItem" }, kind) then
		error(`{kind} is not a supported attribute type`, 2)
	end
	data[self].Attributes[name] = value
	fireIf(self, "@" .. name)
	fireIf(self, "AttributeChanged", name)
end
function I:GetAttribute(name)
	return data[self].Attributes[name]
end
function I:GetAttributes()
	return table.clone(data[self].Attributes)
end
function I:GetAttributeChangedSignal(name)
	return signalOf(self, "@" .. name)
end
function I:GetPropertyChangedSignal(name)
	if name ~= "Parent" and not data[self].Info.Props[name] then
		error(`{name} is not a valid property name.`, 2)
	end
	return signalOf(self, "$" .. name)
end
function I:AddTag(tag) data[self].Tags[tag] = true end
function I:RemoveTag(tag) data[self].Tags[tag] = nil end
function I:HasTag(tag) return data[self].Tags[tag] == true end
function I:GetTags()
	local list = {}
	for tag in data[self].Tags do table.insert(list, tag) end
	return list
end

---------------------------------------------------------------------------------------------------
-- Positions : assemblages rigides (Motor6D, Weld, WeldConstraint) résolus à la demande
---------------------------------------------------------------------------------------------------
Getters.BasePart = {
	CFrame = function(_, d) return d.World or CFrame.identity end,
	Position = function(_, d) return (d.World or CFrame.identity).Position end,
	Orientation = function(_, d)
		local x, y, z = (d.World or CFrame.identity):ToOrientation()
		return Vector3.new(math.deg(x), math.deg(y), math.deg(z))
	end,
	AssemblyRootPart = function(self) return self end,
	AssemblyMass = function() return 1 end,
	Mass = function(_, d) local s = d.Props.Size or Vector3.new(4, 1.2, 2) return s.X * s.Y * s.Z * 0.7 end,
}
Setters.BasePart = {
	CFrame = function(self, d, value)
		d.World = value
		d.Moved = true
	end,
	Position = function(self, d, value)
		d.World = CFrame.new(value) * (d.World or CFrame.identity).Rotation
		d.Moved = true
	end,
	Orientation = function(self, d, value)
		d.World = CFrame.new((d.World or CFrame.identity).Position) * CFrame.fromOrientation(math.rad(value.X), math.rad(value.Y), math.rad(value.Z))
	end,
	Size = function(_, d, value)
		if value.X < 0 or value.Y < 0 or value.Z < 0 then
			error(`taille négative : {tostring(value)}`, 3)
		end
		d.Props.Size = Vector3.new(math.max(0.001, value.X), math.max(0.001, value.Y), math.max(0.001, value.Z))
	end,
}
Setters.WeldConstraint = {}
Getters.Attachment = {
	WorldCFrame = function(self, d)
		local parent = d.Parent
		local base = if parent and data[parent].Info.Is.BasePart then data[parent].World or CFrame.identity
			elseif parent and data[parent].Info.Is.Attachment then parent.WorldCFrame else CFrame.identity
		return base * (d.Props.CFrame or CFrame.identity)
	end,
	WorldPosition = function(self) return self.WorldCFrame.Position end,
	Position = function(_, d) return (d.Props.CFrame or CFrame.identity).Position end,
}
Setters.Attachment = {
	WorldCFrame = function(self, d, value)
		local parent = d.Parent
		d.Props.CFrame = (data[parent].World or CFrame.identity):ToObjectSpace(value)
	end,
	WorldPosition = function(self, d, value)
		local world = self.WorldCFrame
		self.WorldCFrame = CFrame.new(value) * world.Rotation
	end,
	Position = function(_, d, value) d.Props.CFrame = CFrame.new(value) * (d.Props.CFrame or CFrame.identity).Rotation end,
}
Getters.Bone = { TransformedWorldCFrame = function(self, d) return self.WorldCFrame * (d.Props.Transform or CFrame.identity) end }

-- Déplace les pièces attachées à partir des racines ancrées (appelé avant chaque image).
function Mock.SolveJoints(root)
	local links = {}
	local function link(a, b, relative)
		if a and b then
			links[a] = links[a] or {}
			links[b] = links[b] or {}
			table.insert(links[a], { To = b, Relative = relative })
			table.insert(links[b], { To = a, Relative = function() return relative():Inverse() end })
		end
	end
	local parts = {}
	for _, item in I.GetDescendants(root) do
		local d = data[item]
		local p = d.Props
		if d.Info.Is.BasePart then
			table.insert(parts, item)
		elseif (d.Class == "Motor6D" or d.Class == "Weld" or d.Class == "Motor") then
			if p.Enabled ~= false then
				link(p.Part0, p.Part1, function()
					return (p.C0 or CFrame.identity) * (p.Transform or CFrame.identity) * (p.C1 or CFrame.identity):Inverse()
				end)
			end
		elseif d.Class == "AnimationConstraint" then
			local a, b = p.Attachment0, p.Attachment1
			if a and b then
				link(data[a].Parent, data[b].Parent, function()
					return (data[a].Props.CFrame or CFrame.identity) * (p.Transform or CFrame.identity) * (data[b].Props.CFrame or CFrame.identity):Inverse()
				end)
			end
		elseif d.Class == "WeldConstraint" and p.Enabled ~= false then
			local a, b = p.Part0, p.Part1
			if a and b then
				if not d.Offset then
					d.Offset = (data[a].World or CFrame.identity):ToObjectSpace(data[b].World or CFrame.identity)
				end
				local offset = d.Offset
				link(a, b, function() return offset end)
			end
		end
	end
	local seen = {}
	for _, part in parts do
		if data[part].Props.Anchored and not seen[part] then
			local queue = { part }
			seen[part] = true
			while #queue > 0 do
				local current = table.remove(queue)
				for _, edge in links[current] or {} do
					if not seen[edge.To] and not data[edge.To].Props.Anchored then
						seen[edge.To] = true
						data[edge.To].World = (data[current].World or CFrame.identity) * edge.Relative()
						table.insert(queue, edge.To)
					end
				end
			end
		end
	end
end

Methods.PVInstance = {}
function Methods.PVInstance:GetPivot()
	local d = data[self]
	if d.Info.Is.BasePart then
		return d.World or CFrame.identity
	end
	local primary = d.Props.PrimaryPart
	if primary then
		return data[primary].World or CFrame.identity
	end
	local cframe = Methods.Model.GetBoundingBox(self)
	return cframe
end
function Methods.PVInstance:PivotTo(target)
	assert(Mock.typeof(target) == "CFrame", "PivotTo attend un CFrame")
	local pivot = Methods.PVInstance.GetPivot(self)
	local shift = target * pivot:Inverse()
	if data[self].Info.Is.BasePart then
		data[self].World = target
	end
	for _, item in I.GetDescendants(self) do
		if data[item].Info.Is.BasePart then
			data[item].World = shift * (data[item].World or CFrame.identity)
		end
	end
end
Methods.Model = {}
function Methods.Model:GetBoundingBox()
	local low, high
	for _, item in I.GetDescendants(self) do
		if data[item].Info.Is.BasePart then
			local world = data[item].World or CFrame.identity
			local half = item.Size / 2
			for _, x in { -1, 1 } do for _, y in { -1, 1 } do for _, z in { -1, 1 } do
				local corner = world * Vector3.new(half.X * x, half.Y * y, half.Z * z)
				low = if low then Vector3.new(math.min(low.X, corner.X), math.min(low.Y, corner.Y), math.min(low.Z, corner.Z)) else corner
				high = if high then Vector3.new(math.max(high.X, corner.X), math.max(high.Y, corner.Y), math.max(high.Z, corner.Z)) else corner
			end end end
		end
	end
	if not low then
		return CFrame.identity, Vector3.zero
	end
	return CFrame.new((low + high) / 2), high - low
end
function Methods.Model:GetExtentsSize()
	local _, size = Methods.Model.GetBoundingBox(self)
	return size
end
function Methods.Model:GetScale() return data[self].Scale or 1 end
function Methods.Model:ScaleTo(scale)
	assert(scale > 0, "échelle invalide")
	local current = data[self].Scale or 1
	local ratio = scale / current
	local pivot = Methods.PVInstance.GetPivot(self)
	local function scaled(cf) return CFrame.new(cf.Position * ratio) * cf.Rotation end
	for _, item in I.GetDescendants(self) do
		local d = data[item]
		if d.Info.Is.BasePart then
			local relative = pivot:ToObjectSpace(d.World or CFrame.identity)
			d.World = pivot * scaled(relative)
			d.Props.Size = item.Size * ratio
		elseif d.Info.Is.JointInstance then
			d.Props.C0 = scaled(d.Props.C0 or CFrame.identity)
			d.Props.C1 = scaled(d.Props.C1 or CFrame.identity)
		elseif d.Info.Is.Attachment then
			d.Props.CFrame = scaled(d.Props.CFrame or CFrame.identity)
		end
		d.Offset = nil
	end
	data[self].Scale = scale
end

---------------------------------------------------------------------------------------------------
-- Classes utilisées par le système
---------------------------------------------------------------------------------------------------
Methods.ParticleEmitter = {
	Emit = function(self, count)
		assert(nativeType(count or 16) == "number", "Emit attend un nombre")
		if Mock.OnEmit then Mock.OnEmit(self, count or 16) end
	end,
	Clear = function() end,
}
Methods.Trail = { Clear = function(self) if Mock.OnTrailClear then Mock.OnTrailClear(self) end end }
Methods.Beam = { SetTextureOffset = function() end }
Methods.Sound = {
	Play = function(self)
		local d = data[self]
		d.PlayingUntil = Mock.Now + 1.5
		Mock.Sounds[d.Props.SoundId or ""] = (Mock.Sounds[d.Props.SoundId or ""] or 0) + 1
		if Mock.OnSound then Mock.OnSound(self) end
	end,
	Stop = function(self) data[self].PlayingUntil = 0 end,
	Pause = function(self) data[self].PlayingUntil = 0 end,
	Resume = function(self) data[self].PlayingUntil = math.huge end,
}
Getters.Sound = {
	IsPlaying = function(_, d) return (d.Props.Looped and (d.PlayingUntil or 0) > 0) or (d.PlayingUntil or 0) > Mock.Now end,
	Playing = function(_, d) return (d.PlayingUntil or 0) > Mock.Now end,
	IsLoaded = function() return true end,
	TimeLength = function() return 1.5 end,
}
Setters.Sound = { Playing = function(self, d, value) d.PlayingUntil = if value then math.huge else 0 end }

local function animationTrack(animation)
	local track = Mock.Create("AnimationTrack", nil, { Animation = animation })
	return track
end
Methods.Animator = { LoadAnimation = function(self, animation)
	assert(animation:IsA("Animation"), "LoadAnimation attend une Animation")
	return animationTrack(animation)
end, GetPlayingAnimationTracks = function() return {} end }
Methods.Humanoid = {
	ChangeState = function() end, SetStateEnabled = function() end, GetState = function() return Enum.HumanoidStateType.Running end,
	GetAppliedDescription = function() return Mock.Create("HumanoidDescription") end, BuildRigFromAttachments = function() end,
	LoadAnimation = Methods.Animator.LoadAnimation,
}
Methods.AnimationTrack = {
	Play = function(self, fade, weight, speed)
		local d = data[self]
		d.Props.IsPlaying = true
		d.Props.Speed = speed or 1
		if Mock.OnTrack then Mock.OnTrack(self, "Play") end
	end,
	Stop = function(self) data[self].Props.IsPlaying = false end,
	AdjustSpeed = function(self, speed) assert(speed == speed and math.abs(speed) < 100, "vitesse d'animation invalide") data[self].Props.Speed = speed end,
	AdjustWeight = function(self, weight) data[self].Props.WeightTarget = weight end,
	GetMarkerReachedSignal = function(self, name) return signalOf(self, "marker:" .. name) end,
	GetTimeOfKeyframe = function(self, name) error("Could not find a keyframe by that name!") end,
}
Methods.AnimationClipProvider = {
	GetAnimationClipAsync = function(self, id)
		local clip = Mock.AnimationClips and Mock.AnimationClips[id]
		if not clip then error("HTTP 404") end
		return clip
	end,
}
Methods.KeyframeSequence = { GetKeyframes = function(self) return data[self].Children end }
Methods.Keyframe = { GetMarkers = function(self) return data[self].Children end }

local function cameraBasis(camera)
	local size = camera.ViewportSize
	local tangent = math.tan(math.rad(camera.FieldOfView) / 2)
	return camera.CFrame, size, tangent
end
Methods.Camera = {
	WorldToViewportPoint = function(self, point)
		local cframe, size, tangent = cameraBasis(self)
		local v = cframe:PointToObjectSpace(point)
		local depth = -v.Z
		local d = if math.abs(depth) < 1e-4 then 1e-4 else depth
		local x = size.X / 2 + v.X / (d * tangent) * size.Y / 2
		local y = size.Y / 2 - v.Y / (d * tangent) * size.Y / 2
		return Vector3.new(x, y, depth), depth > 0 and x >= 0 and x <= size.X and y >= 0 and y <= size.Y
	end,
	ViewportPointToRay = function(self, x, y)
		local cframe, size, tangent = cameraBasis(self)
		local dx = (x - size.X / 2) / (size.Y / 2) * tangent
		local dy = -(y - size.Y / 2) / (size.Y / 2) * tangent
		return { Origin = cframe.Position, Direction = cframe:VectorToWorldSpace(Vector3.new(dx, dy, -1)).Unit }
	end,
}
Methods.Camera.WorldToScreenPoint = Methods.Camera.WorldToViewportPoint
Methods.Camera.ScreenPointToRay = Methods.Camera.ViewportPointToRay

Methods.WorldRoot = {
	Raycast = function(self, origin, direction, params)
		if Mock.OnRaycast then
			return Mock.OnRaycast(origin, direction, params)
		end
		return nil
	end,
	BulkMoveTo = function(self, parts, cframes, mode)
		assert(#parts == #cframes, "BulkMoveTo : listes de tailles différentes")
		for index, part in parts do
			assert(finite(cframes[index]), "CFrame non fini")
			data[part].World = cframes[index]
		end
	end,
}
Methods.Workspace = { GetServerTimeNow = function() return Mock.Now end }

---------------------------------------------------------------------------------------------------
-- Types absents de Lune
---------------------------------------------------------------------------------------------------
local TweenInfo = {}
function TweenInfo.new(duration, style, direction, repeatCount, reverses, delayTime)
	return setmetatable({
		Time = duration or 1, EasingStyle = style or Enum.EasingStyle.Quad, EasingDirection = direction or Enum.EasingDirection.Out,
		RepeatCount = repeatCount or 0, Reverses = reverses or false, DelayTime = delayTime or 0,
	}, { __type = "TweenInfo", __index = function(_, key) error(key .. " n'existe pas dans TweenInfo") end })
end
local RaycastParams = { new = function()
	return setmetatable({ FilterDescendantsInstances = {}, FilterType = Enum.RaycastFilterType.Exclude, RespectCanCollide = false, IgnoreWater = false }, { __type = "RaycastParams" })
end }
local Random = {}
function Random.new(seed)
	local state = (seed or 12345) % 4294967296
	local function nextValue()
		state = (state * 1664525 + 1013904223) % 4294967296
		return state / 4294967296
	end
	return {
		NextNumber = function(_, low, high) return if low then low + (high - low) * nextValue() else nextValue() end,
		NextInteger = function(_, low, high) return math.floor(low + (high - low + 1) * nextValue()) end,
		NextUnitVector = function() local a, z = nextValue() * math.pi * 2, nextValue() * 2 - 1 local r = math.sqrt(1 - z * z) return Vector3.new(math.cos(a) * r, z, math.sin(a) * r) end,
		Shuffle = function(_, list) for i = #list, 2, -1 do local j = math.floor(1 + i * nextValue()) list[i], list[j] = list[j], list[i] end end,
		Clone = function(self) return Random.new(state) end,
	}
end

---------------------------------------------------------------------------------------------------
-- Tweens
---------------------------------------------------------------------------------------------------
local EASE = {
	Linear = function(t) return t end,
	Quad = function(t) return t * t end,
	Cubic = function(t) return t ^ 3 end,
	Quart = function(t) return t ^ 4 end,
	Quint = function(t) return t ^ 5 end,
	Sine = function(t) return 1 - math.cos(t * math.pi / 2) end,
	Exponential = function(t) return if t <= 0 then 0 else 2 ^ (10 * (t - 1)) end,
	Circular = function(t) return 1 - math.sqrt(1 - t * t) end,
	Back = function(t) return t * t * (2.70158 * t - 1.70158) end,
	Elastic = function(t) return if t <= 0 then 0 elseif t >= 1 then 1 else -(2 ^ (10 * (t - 1))) * math.sin((t - 1.1) * 5 * math.pi) end,
	Bounce = function(t) local u = 1 - t if u < 1 / 2.75 then return 1 - 7.5625 * u * u elseif u < 2 / 2.75 then u -= 1.5 / 2.75 return 1 - (7.5625 * u * u + 0.75) elseif u < 2.5 / 2.75 then u -= 2.25 / 2.75 return 1 - (7.5625 * u * u + 0.9375) end u -= 2.625 / 2.75 return 1 - (7.5625 * u * u + 0.984375) end,
}
local function ease(alpha, style, direction)
	local f = EASE[style.Name]
	if direction == Enum.EasingDirection.In then
		return f(alpha)
	elseif direction == Enum.EasingDirection.Out then
		return 1 - f(1 - alpha)
	end
	return if alpha < 0.5 then f(alpha * 2) / 2 else 1 - f(2 - alpha * 2) / 2
end
Mock.Ease = ease
local function mix(a, b, t)
	local kind = nativeTypeof(a)
	if kind == "number" then
		return a + (b - a) * t
	elseif kind == "Color3" or kind == "CFrame" or kind == "Vector3" or kind == "Vector2" or kind == "UDim2" then
		return a:Lerp(b, t)
	elseif kind == "UDim" then
		return UDim.new(a.Scale + (b.Scale - a.Scale) * t, math.round(a.Offset + (b.Offset - a.Offset) * t))
	elseif kind == "boolean" then
		return if t >= 1 then b else a
	end
	error("type non animable : " .. kind)
end
local tweens = {}
Methods.TweenService = {
	Create = function(self, target, info, goals)
		assert(data[target], "TweenService:Create attend une instance")
		assert(Mock.typeof(info) == "TweenInfo", "TweenInfo attendu")
		for key, value in goals do
			local prop = data[target].Info.Props[key]
			assert(prop, `TweenService:Create no property named '{key}' for object '{target.Name}' ({target.ClassName})`)
			assert(valueMatches(prop.Type, value), `type incorrect pour {target.ClassName}.{key}`)
		end
		local tween = Mock.Create("Tween", nil, { Instance = target, TweenInfo = info })
		data[tween].Goals = goals
		return tween
	end,
	GetValue = function(self, alpha, style, direction) return ease(math.clamp(alpha, 0, 1), style, direction) end,
}
Methods.TweenBase = {
	Play = function(self)
		local d = data[self]
		d.From, d.StartAt = {}, Mock.Now + d.Props.TweenInfo.DelayTime
		for key in d.Goals do
			d.From[key] = d.Props.Instance[key]
		end
		-- Comme dans Roblox, un nouveau tween remplace celui qui animait la même propriété.
		for other in tweens do
			if other ~= self and data[other].Props.Instance == d.Props.Instance then
				for key in d.Goals do
					if data[other].Goals[key] ~= nil then tweens[other] = nil end
				end
			end
		end
		tweens[self] = true
	end,
	Cancel = function(self) if tweens[self] then tweens[self] = nil fireIf(self, "Completed", Enum.PlaybackState.Cancelled) end end,
	Pause = function(self) tweens[self] = nil end,
}
local function runTweens()
	for tween in table.clone(tweens) do
		local d = data[tween]
		local info, target = d.Props.TweenInfo, d.Props.Instance
		if data[target].Destroyed then
			tweens[tween] = nil
			continue
		end
		if Mock.Now >= d.StartAt then
			local elapsed = (Mock.Now - d.StartAt) / math.max(info.Time, 1e-4)
			local cycle = math.floor(elapsed)
			local total = if info.RepeatCount < 0 then math.huge else info.RepeatCount + 1
			local done = elapsed >= total
			local alpha = if done then 1 else elapsed - cycle
			if info.Reverses and not done and cycle % 2 == 1 then
				alpha = 1 - alpha
			end
			for key, goal in d.Goals do
				target[key] = mix(d.From[key], goal, ease(alpha, info.EasingStyle, info.EasingDirection))
			end
			if done then
				tweens[tween] = nil
				fireIf(tween, "Completed", Enum.PlaybackState.Completed)
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- DataModel : un par machine (serveur, clients)
---------------------------------------------------------------------------------------------------
Methods.ServiceProvider = {
	GetService = function(self, name)
		local d = data[self]
		local service = d.Services[name]
		if not service then
			local info = classInfo(name)
			if not info or not info.Service then
				error(`'{name}' is not a valid Service name`, 2)
			end
			service = Mock.Create(name, self)
			d.Services[name] = service
		end
		return service
	end,
	FindService = function(self, name) return data[self].Services[name] end,
}
Methods.DataModel = {
	BindToClose = function(self, callback) data[self].OnClose = callback end,
	IsLoaded = function() return true end,
}
Methods.RunService = {
	IsServer = function(self) return data[data[self].Parent].Side == "server" end,
	IsClient = function(self) return data[data[self].Parent].Side == "client" end,
	IsStudio = function() return false end,
	IsRunning = function() return true end,
	BindToRenderStep = function(self, name, priority, callback)
		local d = data[self]
		d.Bound = d.Bound or {}
		d.Bound[name] = { Priority = priority, Callback = callback }
	end,
	UnbindFromRenderStep = function(self, name)
		local d = data[self]
		if not d.Bound or not d.Bound[name] then
			error(`RunService:UnbindFromRenderStep removed no functions with name '{name}'`, 2)
		end
		d.Bound[name] = nil
	end,
}
Methods.Players = {
	GetPlayers = function(self)
		local list = {}
		for _, child in data[self].Children do
			if child:IsA("Player") then table.insert(list, child) end
		end
		return list
	end,
	GetPlayerFromCharacter = function() return nil end,
}
Methods.Player = {
	RequestStreamAroundAsync = function() end, Kick = function(self) self:Destroy() end, IsInGroup = function() return false end,
	GetMouse = function() return Mock.Create("PlayerMouse") end,
}
Methods.StarterGui = {
	SetCoreGuiEnabled = function(self, kind, enabled)
		local d = data[self]
		d.Core = d.Core or {}
		if kind == Enum.CoreGuiType.All then
			for _, item in Enum.CoreGuiType:GetEnumItems() do d.Core[item.Name] = enabled end
		else
			d.Core[kind.Name] = enabled
		end
	end,
	GetCoreGuiEnabled = function(self, kind) local core = data[self].Core return not core or core[kind.Name] ~= false end,
	SetCore = function() end,
}
Methods.CollectionService = {
	GetTagged = function(self, tag)
		local list = {}
		for _, item in I.GetDescendants(data[self].Parent) do
			if data[item].Tags[tag] then table.insert(list, item) end
		end
		return list
	end,
	HasTag = function(self, item, tag) return data[item].Tags[tag] == true end,
	AddTag = function(self, item, tag) data[item].Tags[tag] = true end,
}
Methods.ContextActionService = {
	BindActionAtPriority = function(self, name, callback, _, _, ...) local d = data[self] d.Actions = d.Actions or {} d.Actions[name] = callback end,
	BindAction = function(self, name, callback) local d = data[self] d.Actions = d.Actions or {} d.Actions[name] = callback end,
	UnbindAction = function(self, name) local d = data[self] if d.Actions then d.Actions[name] = nil end end,
}
Methods.UserInputService = {
	IsKeyDown = function() return false end, IsMouseButtonPressed = function() return false end, GetMouseLocation = function() return Vector2.new(640, 360) end,
	GetLastInputType = function() return Enum.UserInputType.MouseMovement end, GetMouseDelta = function() return Vector2.zero end,
}
Methods.GuiService = { GetGuiInset = function() return Vector2.new(0, 36), Vector2.zero end, IsTenFootInterface = function() return false end }
Methods.ContentProvider = { PreloadAsync = function(self, list, callback) for _, item in list do local kind = Mock.typeof(item) assert(kind == "Instance" or kind == "string", "PreloadAsync") end end }
Methods.Debris = { AddItem = function(self, item, lifetime) task.delay(lifetime or 10, function() item:Destroy() end) end }
Methods.TextService = { GetTextSize = function(self, text, size) return Vector2.new(utf8.len(text) * size * 0.5, size) end }
Methods.GuiObject = {
	TweenPosition = function() end,
}
-- Dimensions calculées (suffisant pour les scripts qui lisent la taille d'un cadre).
Getters.GuiBase2d = {
	AbsoluteSize = function(self, d)
		if d.Info.Is.LayerCollector then return Vector2.new(1280, 720) end
		local parent = d.Parent
		local base = if parent and data[parent].Info.Is.GuiBase2d then parent.AbsoluteSize else Vector2.new(1280, 720)
		local size = d.Props.Size or UDim2.new(0, 100, 0, 100)
		return Vector2.new(base.X * size.X.Scale + size.X.Offset, base.Y * size.Y.Scale + size.Y.Offset)
	end,
	AbsolutePosition = function(self, d)
		if d.Info.Is.LayerCollector then return Vector2.zero end
		local parent = d.Parent
		if not parent or not data[parent].Info.Is.GuiBase2d then return Vector2.zero end
		local base, origin = parent.AbsoluteSize, parent.AbsolutePosition
		local position, size, anchor = d.Props.Position or UDim2.new(), self.AbsoluteSize, d.Props.AnchorPoint or Vector2.zero
		return Vector2.new(origin.X + base.X * position.X.Scale + position.X.Offset - size.X * anchor.X, origin.Y + base.Y * position.Y.Scale + position.Y.Offset - size.Y * anchor.Y)
	end,
}

---------------------------------------------------------------------------------------------------
-- Réseau : copie des arguments, instances retrouvées par chemin
---------------------------------------------------------------------------------------------------
local function translate(value, from, to, depth)
	local kind = Mock.typeof(value)
	if kind == "Instance" then
		if data[value].Class == "Player" then
			local players = to:GetService("Players")
			return players:FindFirstChild(value.Name)
		end
		local path = {}
		local cursor = value
		while cursor and cursor ~= from do
			table.insert(path, 1, data[cursor].Props.Name)
			cursor = data[cursor].Parent
		end
		if cursor ~= from then
			return nil -- jamais répliquée
		end
		local node = to
		for index, name in path do
			local child = childNamed(node, name)
			if not child then
				if index == 1 then return nil end
				-- Réplique la branche manquante
				local source = from
				for step = 1, index do source = childNamed(source, path[step]) end
				child = I.Clone(source)
				setParent(child, node)
			end
			node = child
		end
		return node
	elseif kind == "table" then
		if (depth or 0) > 20 then error("table récursive envoyée sur le réseau") end
		assert(getmetatable(value) == nil, "table avec métatable envoyée sur le réseau")
		local copy, numeric, named = {}, 0, 0
		for key, item in value do
			local keyKind = nativeType(key)
			assert(keyKind == "number" or keyKind == "string", "clé réseau invalide : " .. keyKind)
			if keyKind == "number" then numeric += 1 else named += 1 end
			copy[key] = translate(item, from, to, (depth or 0) + 1)
		end
		assert(numeric == 0 or named == 0, "table mixte envoyée sur le réseau (clés numériques et textuelles)")
		assert(numeric == 0 or numeric == #value, "tableau à trous envoyé sur le réseau")
		return copy
	elseif kind == "function" or kind == "thread" then
		error("type non transmissible : " .. kind)
	elseif kind == "buffer" then
		local copy = buffer.create(buffer.len(value))
		buffer.copy(copy, 0, value)
		return copy
	end
	return value
end

Mock.Traffic = {}
local function sameRemote(remote, from, to)
	return translate(remote, from, to)
end
Methods.RemoteEvent = {
	FireClient = function(self, player, ...)
		local server = Mock.Server
		assert(data[player] and data[player].Class == "Player", "FireClient attend un joueur")
		local client = Mock.Clients[player.Name]
		if not client or data[player].Destroyed then
			return
		end
		local args = table.pack(...)
		for index = 1, args.n do
			local value = args[index]
			if Mock.typeof(value) == "buffer" then
				Mock.Traffic[player.Name] = (Mock.Traffic[player.Name] or 0) + buffer.len(value)
			end
			args[index] = translate(value, server, client)
		end
		local remote = sameRemote(self, server, client)
		task.delay(Mock.Latency or 0.05, function()
			if not data[client].Closed then
				signalOf(remote, "OnClientEvent"):Fire(table.unpack(args, 1, args.n))
			end
		end)
	end,
	FireServer = function(self, ...)
		local client = data[self].Parent
		while data[client].Class ~= "DataModel" do client = data[client].Parent end
		local player = Mock.Server:GetService("Players"):FindFirstChild(data[client].PlayerName)
		local args = table.pack(...)
		for index = 1, args.n do args[index] = translate(args[index], client, Mock.Server) end
		local remote = sameRemote(self, client, Mock.Server)
		task.delay(Mock.Latency or 0.05, function()
			if player and not data[player].Destroyed then
				signalOf(remote, "OnServerEvent"):Fire(player, table.unpack(args, 1, args.n))
			end
		end)
	end,
	FireAllClients = function(self, ...)
		for _, player in Mock.Server:GetService("Players"):GetPlayers() do
			Methods.RemoteEvent.FireClient(self, player, ...)
		end
	end,
}

---------------------------------------------------------------------------------------------------
-- Chargement du projet et exécution des scripts
---------------------------------------------------------------------------------------------------
local compiled = {}
-- La lecture d'un fichier suspend le fil dans Lune : tout est compilé au montage, jamais pendant un require.
local function compileFile(file)
	compiled[file] = compiled[file] or luau.compile(fs.readFile(file), { optimizationLevel = 1, debugLevel = 2 })
	return file
end
local function environment(dm)
	local env = {
		game = dm, workspace = dm:GetService("Workspace"), Instance = Instance, task = task, typeof = Mock.typeof, type = Mock.type,
		TweenInfo = TweenInfo, RaycastParams = RaycastParams, Random = Random, shared = {}, _G = {},
		UserSettings = function() return { GetService = function() return Mock.UserGameSettings end } end,
	}
	env.Enum = Enum
	for _, name in { "CFrame", "Vector3", "Vector2", "Color3", "UDim2", "UDim", "NumberSequence", "NumberSequenceKeypoint", "ColorSequence", "ColorSequenceKeypoint", "NumberRange", "Rect", "Font", "BrickColor", "PhysicalProperties", "Content", "Region3", "Ray" } do
		env[name] = roblox[name]
	end
	for _, name in { "math", "string", "table", "coroutine", "bit32", "utf8", "buffer", "vector", "debug", "print", "error", "assert", "pcall", "xpcall", "select", "tostring", "tonumber", "next", "pairs", "ipairs", "unpack", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal", "rawlen", "newproxy" } do
		env[name] = getfenv()[name]
	end
	env.os = setmetatable({ clock = function() return if Mock.RealClock then os.clock() else Mock.Now end }, { __index = os })
	env.tick = function() return Mock.Now end
	env.time = env.tick
	env.warn = function(...)
		local parts = table.pack(...)
		for index = 1, parts.n do parts[index] = tostring(parts[index]) end
		local message = table.concat(parts, " ")
		table.insert(Mock.Warnings, message)
		if not Mock.Quiet then print("[avertissement]", message) end
	end
	local cache, loading = {}, {}
	env.require = function(module)
		assert(data[module] and data[module].Class == "ModuleScript", "require attend un ModuleScript, reçu " .. tostring(module))
		if cache[module] then return cache[module].Value end
		assert(not loading[module], "dépendance circulaire : " .. module:GetFullName())
		loading[module] = true
		local result = Mock.Run(dm, module)
		assert(result ~= nil, module:GetFullName() .. " ne renvoie rien")
		cache[module] = { Value = result }
		loading[module] = nil
		return result
	end
	return env
end

function Mock.Run(dm, scriptInstance)
	local file = data[scriptInstance].File
	local code = compiled[file]
	local env = setmetatable({ script = scriptInstance }, { __index = data[dm].Env })
	local chunk = luau.load(code, { debugName = file, environment = env, injectGlobals = false, codegenEnabled = true })
	return chunk()
end

local function mountFolder(parent, path, name)
	local entries = fs.readDir(path)
	table.sort(entries)
	local node
	for _, entry in entries do
		local class = if entry == "init.luau" then "ModuleScript" elseif entry == "init.server.luau" then "Script" elseif entry == "init.client.luau" then "LocalScript" else nil
		if class then
			node = Mock.Create(class, nil, { Name = name })
			data[node].File = compileFile(path .. "/" .. entry)
		end
	end
	node = node or Mock.Create("Folder", nil, { Name = name })
	for _, entry in entries do
		local full = path .. "/" .. entry
		if fs.isDir(full) then
			mountFolder(node, full, entry)
		elseif string.match(entry, "%.luau$") and not string.match(entry, "^init%.") then
			local class, base = "ModuleScript", string.match(entry, "^(.-)%.luau$")
			if string.match(base, "%.server$") then
				class, base = "Script", string.match(base, "^(.-)%.server$")
			elseif string.match(base, "%.client$") then
				class, base = "LocalScript", string.match(base, "^(.-)%.client$")
			end
			local item = Mock.Create(class, node, { Name = base })
			data[item].File = compileFile(full)
		end
	end
	setParent(node, parent)
	return node
end
Mock.Mount = mountFolder

function Mock.NewDataModel(side, playerName)
	local dm = Mock.Create("DataModel", nil, { Name = "Game" })
	local d = data[dm]
	d.Services, d.Side, d.PlayerName = {}, side, playerName
	for _, name in { "Workspace", "Players", "Lighting", "ReplicatedStorage", "ServerStorage", "ServerScriptService", "StarterGui", "StarterPlayer", "SoundService", "RunService", "TweenService", "GuiService", "UserInputService", "ContextActionService", "CollectionService", "ContentProvider", "Debris" } do
		dm:GetService(name)
	end
	mountFolder(dm:GetService("ReplicatedStorage"), "src/shared", "Combat3v3")
	if side == "server" then
		mountFolder(dm:GetService("ServerScriptService"), "src/server", "Combat3v3Server")
	end
	d.Env = environment(dm)
	return dm
end

local function runScripts(dm, container, class)
	for _, item in I.GetDescendants(container) do
		if data[item].Class == class then
			task.spawn(function() Mock.Run(dm, item) end)
		end
	end
end

function Mock.StartServer()
	Mock.Clients = {}
	Mock.Server = Mock.NewDataModel("server")
	runScripts(Mock.Server, Mock.Server:GetService("ServerScriptService"), "Script")
	return Mock.Server
end

-- Ajoute un joueur : crée le Player côté serveur puis un client complet.
function Mock.Join(name, options)
	options = options or {}
	local player = Mock.Create("Player", nil, { Name = name, DisplayName = name, UserId = 100 + #name })
	local character = Mock.Create("Model", Mock.Server:GetService("Workspace"), { Name = name })
	local rootPart = Mock.Create("Part", character, { Name = "HumanoidRootPart", Size = Vector3.new(2, 2, 1) })
	data[rootPart].World = CFrame.new(options.Position or Vector3.zero)
	data[character].Props.PrimaryPart = rootPart
	data[player].Props.Character = character
	setParent(player, Mock.Server:GetService("Players"))
	fireIf(Mock.Server:GetService("Players"), "PlayerAdded", player)
	local client = Mock.NewDataModel("client", name)
	Mock.Clients[name] = client
	local workspaceService = client:GetService("Workspace")
	local camera = Mock.Create("Camera", workspaceService, { Name = "Camera", ViewportSize = options.Viewport or Vector2.new(1280, 720) })
	data[workspaceService].Props.CurrentCamera = camera
	local localPlayer = Mock.Create("Player", nil, { Name = name, DisplayName = name, UserId = 100 + #name })
	Mock.Create("PlayerGui", localPlayer, { Name = "PlayerGui" })
	local scripts = Mock.Create("PlayerScripts", localPlayer, { Name = "PlayerScripts" })
	setParent(localPlayer, client:GetService("Players"))
	data[client:GetService("Players")].Props.LocalPlayer = localPlayer
	if options.Setup then options.Setup(client) end
	-- Contenu déjà répliqué
	for _, item in Mock.Server:GetService("ReplicatedStorage"):GetChildren() do
		if not client:GetService("ReplicatedStorage"):FindFirstChild(item.Name) then
			local copy = item:Clone()
			setParent(copy, client:GetService("ReplicatedStorage"))
		end
	end
	if options.Scripts ~= false then
		local folder = mountFolder(scripts, "src/client", "Combat3v3Client")
		runScripts(client, folder, "LocalScript")
	end
	return player, client
end

function Mock.Leave(player)
	local name = player.Name
	fireIf(Mock.Server:GetService("Players"), "PlayerRemoving", player)
	player:Destroy()
	if Mock.Clients[name] then
		data[Mock.Clients[name]].Closed = true
		Mock.Clients[name] = nil
	end
end

function Mock.Shutdown()
	local callback = data[Mock.Server].OnClose
	if callback then task.spawn(callback) end
end

-- Avance le temps d'une image pour le serveur et tous les clients.
function Mock.Step(dt)
	Mock.Now += dt
	runTasks()
	runTweens()
	for _, client in Mock.Clients do
		local run = client:GetService("RunService")
		local bound = {}
		for _, item in data[run].Bound or {} do table.insert(bound, item) end
		table.sort(bound, function(a, b) return a.Priority < b.Priority end)
		for _, item in bound do task.spawn(item.Callback, dt) end
		fireIf(run, "RenderStepped", dt)
		fireIf(run, "PreRender", dt)
		fireIf(run, "PreAnimation", dt)
		fireIf(run, "Stepped", Mock.Now, dt)
		fireIf(run, "PreSimulation", dt)
		fireIf(run, "PostSimulation", dt)
		fireIf(run, "Heartbeat", dt)
	end
	local serverRun = Mock.Server:GetService("RunService")
	fireIf(serverRun, "Stepped", Mock.Now, dt)
	fireIf(serverRun, "Heartbeat", dt)
end

function Mock.Advance(seconds, dt)
	dt = dt or 1 / 60
	for _ = 1, math.floor(seconds / dt + 0.5) do
		Mock.Step(dt)
	end
end

function Mock.Require(dm, path)
	local node = dm
	for index, name in string.split(path, ".") do
		node = if index == 1 then dm:GetService(name) else node[name]
	end
	return data[dm].Env.require(node)
end

return Mock
