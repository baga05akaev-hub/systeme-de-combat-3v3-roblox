--!strict
--[[
	Petites fonctions de géométrie sur le type natif "vector".
	Le moteur travaille dans le repère local de l'arène : centre = origine, sol = y 0.
	Convention d'orientation identique à Roblox : yaw 0 regarde vers -Z.
]]
local Vec = {}

local sqrt, sin, cos, atan2, abs = math.sqrt, math.sin, math.cos, math.atan2, math.abs
local PI, TAU = math.pi, math.pi * 2

function Vec.flat(v: vector): vector
	return vector.create(v.x, 0, v.z)
end

function Vec.distance2D(a: vector, b: vector): number
	local dx, dz = a.x - b.x, a.z - b.z
	return sqrt(dx * dx + dz * dz)
end

function Vec.length2D(v: vector): number
	return sqrt(v.x * v.x + v.z * v.z)
end

-- Direction horizontale unitaire de a vers b (fallback si les points sont confondus).
function Vec.direction2D(a: vector, b: vector, fallback: vector?): vector
	local dx, dz = b.x - a.x, b.z - a.z
	local len = sqrt(dx * dx + dz * dz)
	if len < 1e-4 then
		return fallback or vector.create(0, 0, -1)
	end
	return vector.create(dx / len, 0, dz / len)
end

function Vec.unit2D(v: vector, fallback: vector?): vector
	local len = sqrt(v.x * v.x + v.z * v.z)
	if len < 1e-4 then
		return fallback or vector.create(0, 0, -1)
	end
	return vector.create(v.x / len, 0, v.z / len)
end

function Vec.forward(yaw: number): vector
	return vector.create(-sin(yaw), 0, -cos(yaw))
end

function Vec.right(yaw: number): vector
	return vector.create(cos(yaw), 0, -sin(yaw))
end

function Vec.yawOf(dir: vector): number
	return atan2(-dir.x, -dir.z)
end

function Vec.wrapAngle(a: number): number
	a = (a + PI) % TAU
	return a - PI
end

function Vec.approachAngle(current: number, target: number, maxStep: number): number
	local diff = Vec.wrapAngle(target - current)
	if abs(diff) <= maxStep then
		return Vec.wrapAngle(target)
	end
	return Vec.wrapAngle(current + (if diff > 0 then maxStep else -maxStep))
end

function Vec.rotateY(v: vector, angle: number): vector
	local c, s = cos(angle), sin(angle)
	return vector.create(v.x * c + v.z * s, v.y, -v.x * s + v.z * c)
end

function Vec.withY(v: vector, y: number): vector
	return vector.create(v.x, y, v.z)
end

-- Angle non signé (radians) entre l'orientation d'un combattant et la direction d'un point.
function Vec.facingError(pos: vector, yaw: number, point: vector): number
	local dir = Vec.direction2D(pos, point, Vec.forward(yaw))
	return abs(Vec.wrapAngle(Vec.yawOf(dir) - yaw))
end

-- Distance 2D d'un point au segment [a, b], et position relative (0..1) sur ce segment.
function Vec.segmentDistance2D(p: vector, a: vector, b: vector): (number, number)
	local abx, abz = b.x - a.x, b.z - a.z
	local apx, apz = p.x - a.x, p.z - a.z
	local len2 = abx * abx + abz * abz
	local t = 0
	if len2 > 1e-6 then
		t = math.clamp((apx * abx + apz * abz) / len2, 0, 1)
	end
	local dx, dz = apx - abx * t, apz - abz * t
	return sqrt(dx * dx + dz * dz), t
end

function Vec.isFinite(v: vector): boolean
	return v.x == v.x
		and v.y == v.y
		and v.z == v.z
		and abs(v.x) < 1e6
		and abs(v.y) < 1e6
		and abs(v.z) < 1e6
end

return Vec
