--!strict
--[[
	Générateur pseudo-aléatoire déterministe (sfc32).
	Chaque combat possède le sien : même graine + mêmes équipes = même combat,
	ce qui permet de rejouer un combat ou de reproduire un bug.
]]
local Rng = {}
Rng.__index = Rng

export type Rng = typeof(setmetatable({} :: { a: number, b: number, c: number, d: number }, Rng))

local band, bxor, lshift, rshift, lrotate = bit32.band, bit32.bxor, bit32.lshift, bit32.rshift, bit32.lrotate

function Rng.new(seed: number): Rng
	local s = math.floor(math.abs(seed)) % 4294967296
	local self = setmetatable({
		a = bxor(s, 0x9E3779B9),
		b = bxor(lrotate(s, 13), 0x243F6A88),
		c = bxor(lrotate(s, 23), 0xB7E15162),
		d = 1,
	}, Rng)
	for _ = 1, 16 do
		self:Next()
	end
	return self
end

-- Réel uniforme dans [0, 1[
function Rng.Next(self: Rng): number
	local t = band(self.a + self.b + self.d, 0xFFFFFFFF)
	self.d = band(self.d + 1, 0xFFFFFFFF)
	self.a = bxor(self.b, rshift(self.b, 9))
	self.b = band(self.c + lshift(self.c, 3), 0xFFFFFFFF)
	self.c = band(lrotate(self.c, 21) + t, 0xFFFFFFFF)
	return t / 4294967296
end

function Rng.Range(self: Rng, min: number, max: number): number
	return min + (max - min) * self:Next()
end

function Rng.Int(self: Rng, min: number, max: number): number
	return min + math.floor((max - min + 1) * self:Next())
end

function Rng.Chance(self: Rng, probability: number): boolean
	return self:Next() < probability
end

function Rng.Sign(self: Rng): number
	return if self:Next() < 0.5 then -1 else 1
end

-- Bruit en cloche centré sur 0, borné à ±1 : les extrêmes restent rares.
function Rng.Bell(self: Rng): number
	return (self:Next() + self:Next() + self:Next()) / 1.5 - 1
end

function Rng.Pick<T>(self: Rng, list: { T }): T
	return list[1 + math.floor(#list * self:Next())]
end

return Rng
