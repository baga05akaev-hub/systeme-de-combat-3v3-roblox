--!strict
--[[
	Protocole réseau du combat (serveur → client), en binaire compact.

	Un paquet contient plusieurs pas de simulation : la position de chaque combattant à chaque pas,
	ses jauges une fois par paquet, et les évènements survenus. Environ 3 Ko/s par spectateur.

	Le client ne renvoie jamais de données de combat : il ne fait qu'afficher ce qu'il reçoit.
]]
local Shared = script.Parent.Parent
local PassiveDefinitions = require(Shared.Config.PassiveDefinitions)
local StatusDefinitions = require(Shared.Config.StatusDefinitions)
local SynergyDefinitions = require(Shared.Config.SynergyDefinitions)

local Protocol = {}

Protocol.TickRate = 30

-- États visibles d'un combattant (même ordre que StateMachine.Order côté serveur, vérifié par les tests).
Protocol.States = {
	"Observe", "Move", "Approach", "Attack", "Combo", "Guard", "Dodge", "Protect", "Heal", "Reposition",
	"Retreat", "Charge", "Counter", "Stunned", "Launched", "Downed", "Eliminated", "Intro", "Victory", "Defeat",
}

Protocol.Flags = {
	Alive = 1, Airborne = 2, Hidden = 4, Stealth = 8, Invulnerable = 16, Shielded = 32, Dashing = 64, Acting = 128,
}

Protocol.HitFlags = {
	Crit = 1, Blocked = 2, Parried = 4, Killing = 8, Backstab = 16, Shielded = 32, Synergy = 64, Final = 128,
	Airborne = 256, Armored = 512, Counter = 1024, Periodic = 2048,
}

local function sortedKeys(map: { [string]: any }): { string }
	local keys = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

Protocol.Enums = {
	Status = sortedKeys(StatusDefinitions),
	Synergy = sortedKeys(SynergyDefinitions),
	Passive = sortedKeys(PassiveDefinitions),
	Dash = { "Dodge", "Step", "Approach", "Retreat", "Protect", "Attack", "Ability", "Leap" },
	Phase = { "Intro", "Fight", "Overtime", "Outro" },
	Moment = {
		"FirstImpact", "LastStand", "Duel", "ClutchSave", "HealerDown", "DoubleKill", "DoubleKO",
		"TankWall", "DesperateUltimate", "Comeback", "TeamCombo", "UltimateDenied", "FinalBlow",
	},
} :: { [string]: { string } }

local enumIndex: { [string]: { [string]: number } } = {}
for enum, names in Protocol.Enums do
	enumIndex[enum] = {}
	for index, name in names do
		enumIndex[enum][name] = index
	end
end

-- Champs : id = u8, u16, f32, pos = ±163 studs, size = 0..127 studs, time = 0..65 s, angle, rate, bool, enum:X
local SCHEMA: { { string | { string } } } = {
	{ "Action", { "F", "id" }, { "Slot", "id" }, { "Target", "id" }, { "Rate", "rate" }, { "X", "pos" }, { "Z", "pos" }, { "Mode", "id" } },
	{ "ActionEnd", { "F", "id" }, { "Reason", "id" } },
	{ "Interrupt", { "F", "id" }, { "By", "id" }, { "Slot", "id" } },
	{ "Hit", { "A", "id" }, { "V", "id" }, { "Amount", "f32" }, { "Flags", "u16" }, { "Weight", "id" }, { "Slot", "id" }, { "Count", "id" }, { "Yaw", "angle" }, { "Reaction", "id" } },
	{ "Evade", { "F", "id" }, { "By", "id" }, { "Perfect", "bool" } },
	{ "Intercept", { "F", "id" }, { "V", "id" }, { "By", "id" } },
	{ "GuardBreak", { "V", "id" }, { "By", "id" } },
	{ "Synergy", { "A", "id" }, { "V", "id" }, { "Id", "enum:Synergy" } },
	{ "Heal", { "S", "id" }, { "V", "id" }, { "Amount", "f32" }, { "Clutch", "bool" } },
	{ "Shield", { "S", "id" }, { "V", "id" }, { "Amount", "f32" }, { "Duration", "time" } },
	{ "ShieldBreak", { "V", "id" } },
	{ "ShieldEnd", { "V", "id" } },
	{ "Status", { "V", "id" }, { "S", "id" }, { "Id", "enum:Status" }, { "Duration", "time" }, { "Stacks", "id" } },
	{ "StatusEnd", { "V", "id" }, { "Id", "enum:Status" } },
	{ "ComboEnd", { "V", "id" }, { "Count", "id" }, { "Allies", "id" }, { "Amount", "f32" } },
	{ "Burst", { "F", "id" }, { "Strong", "bool" } },
	{ "Passive", { "F", "id" }, { "Id", "enum:Passive" } },
	{ "Clash", { "A", "id" }, { "B", "id" }, { "X", "pos" }, { "Z", "pos" }, { "Power", "id" }, { "Winner", "id" }, { "Chain", "id" } },
	{ "Struggle", { "Id", "u16" }, { "A", "id" }, { "B", "id" }, { "X", "pos" }, { "Y", "pos" }, { "Z", "pos" }, { "Duration", "time" }, { "Power", "id" } },
	{ "StruggleEnd", { "Id", "u16" }, { "Winner", "id" } },
	{ "Shot", { "Id", "u16" }, { "F", "id" }, { "Slot", "id" }, { "Step", "id" }, { "X", "pos" }, { "Y", "pos" }, { "Z", "pos" }, { "Yaw", "angle" }, { "Target", "id" } },
	{ "ShotEnd", { "Id", "u16" }, { "X", "pos" }, { "Y", "pos" }, { "Z", "pos" }, { "Reason", "id" } },
	{ "Blast", { "F", "id" }, { "Slot", "id" }, { "Step", "id" }, { "X", "pos" }, { "Y", "pos" }, { "Z", "pos" }, { "Radius", "size" } },
	{ "Area", { "F", "id" }, { "Slot", "id" }, { "Step", "id" }, { "X", "pos" }, { "Z", "pos" }, { "Radius", "size" }, { "Delay", "time" } },
	{ "Zone", { "Id", "u16" }, { "F", "id" }, { "Slot", "id" }, { "Step", "id" }, { "X", "pos" }, { "Z", "pos" }, { "Radius", "size" }, { "Duration", "time" } },
	{ "Beam", { "F", "id" }, { "Slot", "id" }, { "Step", "id" }, { "X", "pos" }, { "Z", "pos" }, { "Yaw", "angle" }, { "Length", "size" }, { "Width", "size" } },
	{ "Chain", { "F", "id" }, { "Slot", "id" }, { "From", "id" }, { "To", "id" } },
	{ "Dash", { "F", "id" }, { "Yaw", "angle" }, { "Duration", "time" }, { "Kind", "enum:Dash" } },
	{ "Blink", { "F", "id" }, { "X", "pos" }, { "Y", "pos" }, { "Z", "pos" }, { "ToX", "pos" }, { "ToY", "pos" }, { "ToZ", "pos" } },
	{ "Land", { "F", "id" }, { "Power", "id" } },
	{ "WallSlam", { "F", "id" }, { "X", "pos" }, { "Z", "pos" }, { "Power", "id" } },
	{ "Collide", { "A", "id" }, { "B", "id" } },
	{ "Phase", { "Name", "enum:Phase" }, { "Winner", "id" } },
	{ "Death", { "F", "id" }, { "By", "id" } },
	{ "Moment", { "Kind", "enum:Moment" }, { "F", "id" }, { "O", "id" } },
}

type Codec = {
	Size: number,
	Write: (b: buffer, at: number, value: any) -> (),
	Read: (b: buffer, at: number) -> any,
}

local TAU = math.pi * 2
local POSITION_SCALE = 200

local function clampByte(value: number): number
	return math.clamp(math.floor(value + 0.5), 0, 255)
end

local CODECS: { [string]: Codec } = {
	id = {
		Size = 1,
		Write = function(b, at, value) buffer.writeu8(b, at, clampByte(value or 0)) end,
		Read = function(b, at) return buffer.readu8(b, at) end,
	},
	u16 = {
		Size = 2,
		Write = function(b, at, value) buffer.writeu16(b, at, math.clamp(value or 0, 0, 65535)) end,
		Read = function(b, at) return buffer.readu16(b, at) end,
	},
	f32 = {
		Size = 4,
		Write = function(b, at, value) buffer.writef32(b, at, value or 0) end,
		Read = function(b, at) return buffer.readf32(b, at) end,
	},
	pos = {
		Size = 2,
		Write = function(b, at, value)
			buffer.writei16(b, at, math.clamp(math.floor((value or 0) * POSITION_SCALE + 0.5), -32768, 32767))
		end,
		Read = function(b, at) return buffer.readi16(b, at) / POSITION_SCALE end,
	},
	size = {
		Size = 1,
		Write = function(b, at, value) buffer.writeu8(b, at, clampByte((value or 0) * 2)) end,
		Read = function(b, at) return buffer.readu8(b, at) / 2 end,
	},
	time = {
		Size = 2,
		Write = function(b, at, value) buffer.writeu16(b, at, math.clamp(math.floor((value or 0) * 1000 + 0.5), 0, 65535)) end,
		Read = function(b, at) return buffer.readu16(b, at) / 1000 end,
	},
	angle = {
		Size = 1,
		Write = function(b, at, value) buffer.writeu8(b, at, math.floor(((value or 0) % TAU) / TAU * 256 + 0.5) % 256) end,
		Read = function(b, at) return buffer.readu8(b, at) / 256 * TAU end,
	},
	rate = {
		Size = 1,
		Write = function(b, at, value) buffer.writeu8(b, at, clampByte((value or 1) * 100)) end,
		Read = function(b, at) return buffer.readu8(b, at) / 100 end,
	},
	bool = {
		Size = 1,
		Write = function(b, at, value) buffer.writeu8(b, at, if value then 1 else 0) end,
		Read = function(b, at) return buffer.readu8(b, at) == 1 end,
	},
}

type Field = { Name: string, Codec: Codec }
type Kind = { Name: string, Fields: { Field }, Size: number }

local kinds: { Kind } = {}
local kindIndex: { [string]: number } = {}
for index, entry in SCHEMA do
	local kind: Kind = { Name = entry[1] :: string, Fields = {}, Size = 2 }
	for position = 2, #entry do
		local spec = entry[position] :: { string }
		local codec = CODECS[spec[2]]
		if not codec then
			local enum = string.match(spec[2], "^enum:(.+)$") :: string
			codec = {
				Size = 1,
				Write = function(b, at, value) buffer.writeu8(b, at, enumIndex[enum][value] or 0) end,
				Read = function(b, at) return Protocol.Enums[enum][buffer.readu8(b, at)] or "" end,
			}
		end
		table.insert(kind.Fields, { Name = spec[1], Codec = codec })
		kind.Size += codec.Size
	end
	kinds[index] = kind
	kindIndex[kind.Name] = index
end
Protocol.EventKinds = kindIndex

local HEADER = 11 -- combat u32, premier pas u32, nombre de pas u8, combattants u8, réservé u8
local POSE = 10 -- x, y, z, orientation, état, indicateurs
local VITALS = 5 -- PV u16, bouclier u8, énergie u8, ultime u8

---------------------------------------------------------------------------------------------------
-- Écriture (serveur)
---------------------------------------------------------------------------------------------------
export type Pose = { X: number, Y: number, Z: number, Yaw: number, State: number, Flags: number }
export type Vitals = { Health: number, Shield: number, Energy: number, Ultimate: number }

local Writer = {}
Writer.__index = Writer
export type Writer = typeof(setmetatable(
	{} :: { Battle: number, Count: number, _buffer: buffer, _at: number, _first: number, _ticks: number },
	Writer
))

function Protocol.NewWriter(battleId: number, fighterCount: number): Writer
	local self = setmetatable({
		Battle = battleId, Count = fighterCount, _buffer = buffer.create(2048), _at = HEADER, _first = 0, _ticks = 0,
	}, Writer)
	return self
end

function Writer._reserve(self: Writer, size: number)
	local needed = self._at + size
	if needed > buffer.len(self._buffer) then
		local bigger = buffer.create(math.max(needed, buffer.len(self._buffer) * 2))
		buffer.copy(bigger, 0, self._buffer, 0, self._at)
		self._buffer = bigger
	end
end

function Writer.Ticks(self: Writer): number
	return self._ticks
end

-- Ajoute la pose de tous les combattants pour un pas de simulation.
function Writer.WriteTick(self: Writer, tick: number, poses: { Pose })
	if self._ticks == 0 then
		self._first = tick
	end
	self:_reserve(POSE * self.Count)
	local b, at = self._buffer, self._at
	for index = 1, self.Count do
		local pose = poses[index]
		CODECS.pos.Write(b, at, pose.X)
		CODECS.pos.Write(b, at + 2, pose.Y)
		CODECS.pos.Write(b, at + 4, pose.Z)
		buffer.writeu16(b, at + 6, math.floor((pose.Yaw % TAU) / TAU * 65536) % 65536)
		buffer.writeu8(b, at + 8, pose.State)
		buffer.writeu8(b, at + 9, pose.Flags)
		at += POSE
	end
	self._at = at
	self._ticks += 1
end

-- Termine le paquet et repart à vide.
function Writer.Finish(self: Writer, vitals: { Vitals }, events: { { [string]: any } }): buffer
	self:_reserve(VITALS * self.Count + 2)
	for index = 1, self.Count do
		local v = vitals[index]
		local b, at = self._buffer, self._at
		-- Un combattant vivant n'est jamais affiché à 0 PV.
		local health = math.clamp(math.floor(v.Health * 65535 + 0.5), if v.Health > 0 then 1 else 0, 65535)
		buffer.writeu16(b, at, health)
		buffer.writeu8(b, at + 2, clampByte(v.Shield * 255))
		buffer.writeu8(b, at + 3, clampByte(v.Energy * 255))
		buffer.writeu8(b, at + 4, math.clamp(math.floor(v.Ultimate * 255), 0, 255))
		self._at += VITALS
	end
	local countAt = self._at
	self._at += 2
	local count = 0
	for _, event in events do
		local index = kindIndex[event.K]
		if index then
			local kind = kinds[index]
			self:_reserve(kind.Size)
			local b, at = self._buffer, self._at
			local tick = math.floor(event.T * Protocol.TickRate + 0.5)
			buffer.writeu8(b, at, index)
			buffer.writeu8(b, at + 1, math.clamp(tick - self._first, 0, 255))
			at += 2
			for _, field in kind.Fields do
				field.Codec.Write(b, at, event[field.Name])
				at += field.Codec.Size
			end
			self._at = at
			count += 1
		end
	end
	local b = self._buffer
	buffer.writeu16(b, countAt, count)
	buffer.writeu32(b, 0, self.Battle)
	buffer.writeu32(b, 4, self._first)
	buffer.writeu8(b, 8, self._ticks)
	buffer.writeu8(b, 9, self.Count)
	local packet = buffer.create(self._at)
	buffer.copy(packet, 0, b, 0, self._at)
	self._at, self._ticks = HEADER, 0
	return packet
end

---------------------------------------------------------------------------------------------------
-- Lecture (client)
---------------------------------------------------------------------------------------------------
export type Event = { K: string, T: number, [string]: any }
export type Packet = {
	Battle: number,
	FirstTick: number,
	Ticks: number,
	Poses: { { Pose } }, -- [pas][combattant]
	Vitals: { Vitals },
	Events: { Event },
}

function Protocol.BattleOf(packet: buffer): number
	return buffer.readu32(packet, 0)
end

function Protocol.Decode(b: buffer): Packet
	local first, ticks, count = buffer.readu32(b, 4), buffer.readu8(b, 8), buffer.readu8(b, 9)
	local at = HEADER
	local poses = (table.create(ticks) :: any) :: { { Pose } }
	for tick = 1, ticks do
		local row = (table.create(count) :: any) :: { Pose }
		for index = 1, count do
			row[index] = {
				X = buffer.readi16(b, at) / POSITION_SCALE,
				Y = buffer.readi16(b, at + 2) / POSITION_SCALE,
				Z = buffer.readi16(b, at + 4) / POSITION_SCALE,
				Yaw = buffer.readu16(b, at + 6) / 65536 * TAU,
				State = buffer.readu8(b, at + 8),
				Flags = buffer.readu8(b, at + 9),
			}
			at += POSE
		end
		poses[tick] = row
	end
	local vitals = (table.create(count) :: any) :: { Vitals }
	for index = 1, count do
		vitals[index] = {
			Health = buffer.readu16(b, at) / 65535,
			Shield = buffer.readu8(b, at + 2) / 255,
			Energy = buffer.readu8(b, at + 3) / 255,
			Ultimate = buffer.readu8(b, at + 4) / 255,
		}
		at += VITALS
	end
	local total = buffer.readu16(b, at)
	at += 2
	local events = (table.create(total) :: any) :: { Event }
	for index = 1, total do
		local kind = kinds[buffer.readu8(b, at)]
		local event: Event = { K = kind.Name, T = (first + buffer.readu8(b, at + 1)) / Protocol.TickRate }
		at += 2
		for _, field in kind.Fields do
			event[field.Name] = field.Codec.Read(b, at)
			at += field.Codec.Size
		end
		events[index] = event
	end
	return {
		Battle = buffer.readu32(b, 0), FirstTick = first, Ticks = ticks, Poses = poses, Vitals = vitals, Events = events,
	}
end

return Protocol
