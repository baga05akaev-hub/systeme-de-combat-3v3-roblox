--!strict
--[[ Géométrie de l'arène : limites (cercle ou rectangle) et obstacles cylindriques. ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Combat3v3.Types)

local Arena = {}

export type Arena = {
	Circle: boolean,
	Radius: number,
	HalfX: number,
	HalfZ: number,
	Obstacles: { { X: number, Z: number, Radius: number } },
}

function Arena.new(spec: Types.ArenaSpec): Arena
	local circle = spec.Shape ~= "Box"
	local radius = spec.Radius or 52
	return {
		Circle = circle,
		Radius = radius,
		HalfX = if circle then radius else (spec.HalfX or 50),
		HalfZ = if circle then radius else (spec.HalfZ or 50),
		Obstacles = spec.Obstacles or {},
	}
end

-- Distance au bord (positive à l'intérieur).
function Arena.EdgeDistance(arena: Arena, pos: vector): number
	if arena.Circle then
		return arena.Radius - math.sqrt(pos.x * pos.x + pos.z * pos.z)
	end
	return math.min(arena.HalfX - math.abs(pos.x), arena.HalfZ - math.abs(pos.z))
end

-- Ramène un point dans l'arène et hors des obstacles.
-- Renvoie aussi la normale de la paroi touchée (dirigée vers l'intérieur), ou nil.
function Arena.Clamp(arena: Arena, pos: vector, margin: number): (vector, vector?)
	local x, z = pos.x, pos.z
	local normal: vector? = nil
	for _, obstacle in arena.Obstacles do
		local dx, dz = x - obstacle.X, z - obstacle.Z
		local minimum = obstacle.Radius + margin
		local d2 = dx * dx + dz * dz
		if d2 < minimum * minimum then
			local d = math.sqrt(d2)
			if d < 1e-3 then
				dx, dz, d = 1, 0, 1
			end
			x = obstacle.X + dx / d * minimum
			z = obstacle.Z + dz / d * minimum
			normal = vector.create(dx / d, 0, dz / d)
		end
	end
	if arena.Circle then
		local limit = arena.Radius - margin
		local d = math.sqrt(x * x + z * z)
		if d > limit then
			normal = vector.create(-x / d, 0, -z / d)
			x, z = x / d * limit, z / d * limit
		end
	else
		local limitX, limitZ = arena.HalfX - margin, arena.HalfZ - margin
		if x > limitX then
			x, normal = limitX, vector.create(-1, 0, 0)
		elseif x < -limitX then
			x, normal = -limitX, vector.create(1, 0, 0)
		end
		if z > limitZ then
			z, normal = limitZ, vector.create(0, 0, -1)
		elseif z < -limitZ then
			z, normal = -limitZ, vector.create(0, 0, 1)
		end
	end
	if normal == nil then
		return pos, nil
	end
	return vector.create(x, pos.y, z), normal
end

-- Un segment traverse-t-il un obstacle ? (projectiles, lignes de tir)
function Arena.Blocked(arena: Arena, a: vector, b: vector, radius: number): boolean
	for _, obstacle in arena.Obstacles do
		local abx, abz = b.x - a.x, b.z - a.z
		local apx, apz = obstacle.X - a.x, obstacle.Z - a.z
		local len2 = abx * abx + abz * abz
		local t = if len2 > 1e-6 then math.clamp((apx * abx + apz * abz) / len2, 0, 1) else 0
		local dx, dz = apx - abx * t, apz - abz * t
		local limit = obstacle.Radius + radius
		if dx * dx + dz * dz < limit * limit then
			return true
		end
	end
	return false
end

return Arena
