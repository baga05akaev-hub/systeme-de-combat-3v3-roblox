--!strict
--[[
	Déplacements : locomotion avec inertie, contournements, ruées, bonds, projections, chutes,
	séparation des corps et limites de l'arène.

	L'IA ne fixe jamais une position : elle remplit f.Move (une intention), et ce module la
	transforme en mouvement physiquement plausible.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Vec = require(Shared.Util.Vec)
local Arena = require(script.Parent.Arena)
local ClashService = require(script.Parent.ClashService)
local DamageService = require(script.Parent.DamageService)
local Events = require(script.Parent.Events)
local Reactions = require(script.Parent.Reactions)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local MovementController = {}
local PHYSICS = CombatConfig.Physics
local REACTIONS = CombatConfig.Reactions

---------------------------------------------------------------------------------------------------
-- Intentions de déplacement (écrites par l'IA)
---------------------------------------------------------------------------------------------------
function MovementController.Hold(f: Fighter)
	f.Move.Mode = "Hold"
end

function MovementController.ToPoint(f: Fighter, point: vector, speed: number)
	local move = f.Move
	move.Mode, move.Point, move.Speed = "Point", point, speed
end

function MovementController.ToFighter(f: Fighter, id: number, distance: number, speed: number, side: number, curve: number)
	local move = f.Move
	move.Mode, move.Id, move.Distance, move.Speed, move.Side, move.Curve = "Fighter", id, distance, speed, side, curve
end

function MovementController.Behind(f: Fighter, id: number, distance: number, speed: number, side: number)
	local move = f.Move
	move.Mode, move.Id, move.Distance, move.Speed, move.Side = "Behind", id, distance, speed, side
end

function MovementController.Orbit(f: Fighter, id: number, radius: number, speed: number, side: number)
	local move = f.Move
	move.Mode, move.Id, move.Distance, move.Speed, move.Side = "Orbit", id, radius, speed, side
end

function MovementController.Interpose(f: Fighter, threatId: number, allyId: number, distance: number, speed: number)
	local move = f.Move
	move.Mode, move.Id, move.AllyId, move.Distance, move.Speed = "Interpose", threatId, allyId, distance, speed
end

---------------------------------------------------------------------------------------------------
-- Mouvements scriptés courts : ruée, bond, esquive
---------------------------------------------------------------------------------------------------
function MovementController.StartMotion(f: Fighter, options: { [string]: any }): SimTypes.Motion
	local motion: SimTypes.Motion = {
		Kind = options.Kind or "Dash",
		From = f.Pos,
		To = options.To or f.Pos,
		Dir = options.Dir or Vec.forward(f.Yaw),
		Distance = options.Distance or 12,
		Speed = options.Speed or 80,
		Traveled = 0,
		Elapsed = 0,
		Duration = options.Duration or ((options.Distance or 12) / (options.Speed or 80)),
		Height = options.Height or 0,
		TargetId = options.TargetId or 0,
		StopAt = options.StopAt or 4.4,
		Homing = options.Homing == true,
		Air = options.Air == true,
		Through = options.Through == true,
		Width = options.Width or 3,
		Hit = options.Hit,
		HitSet = {},
		Clash = options.Clash or 1,
		ActionId = options.ActionId or 0,
	}
	f.Motion = motion
	f.Vel = vector.zero
	return motion
end

--[[
	Direction la plus sûre pour s'éloigner : on échantillonne plusieurs directions et on garde
	celle qui mène loin des ennemis, loin du bord et hors des zones dangereuses.
]]
function MovementController.SafestDirection(sim: Sim, f: Fighter, distance: number, away: vector?, spread: number?): vector
	local best, bestScore = Vec.forward(f.Yaw) * -1, -math.huge
	local base = if away then Vec.yawOf(away) else sim.Rng:Range(-math.pi, math.pi)
	local width = spread or math.pi
	for index = 0, 10 do
		local offset = (index / 10 - 0.5) * 2 * width
		local dir = Vec.forward(base + offset)
		local point = f.Pos + dir * distance
		local edge = Arena.EdgeDistance(sim.Arena, point)
		local score = math.min(edge, 8) * 1.4 + sim.Rng:Range(0, 2.5)
		if edge < 1 then
			score -= 30
		end
		for _, enemy in sim.Teams[3 - f.Team].Members do
			if enemy.Alive then
				score += math.min(Vec.distance2D(point, enemy.Pos), 26) * 0.75
				local off = Vec.segmentDistance2D(enemy.Pos, f.Pos, point)
				if off < enemy.Radius + f.Radius then
					score -= 9 -- éviter de foncer à travers un ennemi
				end
			end
		end
		for _, zone in sim.Zones do
			if zone.Team ~= f.Team and zone.Step.Enemy and Vec.distance2D(point, zone.Pos) < zone.Radius + 1 then
				score -= 8
			end
		end
		for _, area in sim.Pending do
			if area.Team ~= f.Team and Vec.distance2D(point, area.Pos) < area.Radius + 1.5 then
				score -= 14
			end
		end
		if away then
			score -= math.abs(offset) * 2
		end
		if score > bestScore then
			best, bestScore = dir, score
		end
	end
	return best
end

local function endMotion(sim: Sim, f: Fighter, motion: SimTypes.Motion)
	if f.Motion ~= motion then
		return
	end
	f.Motion = nil
	if motion.Kind == "Leap" and not motion.Air then
		f.Pos = Vec.flat(f.Pos)
		Events.Emit(sim, "Land", { F = f.Id, Power = 2 })
	end
	-- Conserve un peu d'élan : la fin d'une ruée n'est pas un arrêt net.
	if motion.Kind ~= "Leap" and motion.Speed > 0 then
		f.Vel = motion.Dir * math.min(motion.Speed * 0.22, f.BaseSpeed * 0.9)
	end
end
MovementController.EndMotion = endMotion

local function dashContacts(sim: Sim, f: Fighter, motion: SimTypes.Motion, previous: vector)
	local hit = motion.Hit
	local action = f.Action
	if not hit or not action then
		return
	end
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive and not enemy.Untargetable and not motion.HitSet[enemy.Id] and enemy.Pos.y < 4 then
			local distance = Vec.segmentDistance2D(enemy.Pos, previous, f.Pos)
			if distance <= motion.Width * 0.5 + enemy.Radius + 0.9 then
				motion.HitSet[enemy.Id] = true
				if ClashService.TryMelee(sim, f, enemy, hit, motion.Clash) then
					return
				end
				local dir = Vec.direction2D(previous, enemy.Pos, motion.Dir)
				local result = DamageService.ApplyHit(sim, f, enemy, hit, {
					Ability = action.Ability, Dir = Vec.unit2D(motion.Dir + dir * 0.4, motion.Dir), Source = "Dash",
					Single = not motion.Through, Counter = action.Counter, Buffed = action.Buffed,
				})
				if result == "Parried" or f.Motion ~= motion then
					return
				end
				if result == "Hit" or result == "Blocked" then
					action.Connected = true
					action.Hits += 1
				end
				if not motion.Through and result ~= "Evaded" and result ~= "Immune" then
					endMotion(sim, f, motion)
					return
				end
			end
		end
	end
end

local function updateMotion(sim: Sim, f: Fighter, motion: SimTypes.Motion, dt: number)
	motion.Elapsed += dt
	local previous = f.Pos
	local target = if motion.TargetId ~= 0 then sim.Fighters[motion.TargetId] else nil

	if motion.Kind == "Leap" then
		local alpha = math.min(1, motion.Elapsed / motion.Duration)
		if target and target.Alive and alpha < 0.7 then
			-- Le point de chute suit la cible au début du bond, puis se verrouille.
			local dir = Vec.direction2D(target.Pos, motion.From, motion.Dir)
			local spot = target.Pos + dir * motion.StopAt
			local reach = Vec.distance2D(motion.From, spot)
			if reach > motion.Distance then
				spot = motion.From + Vec.direction2D(motion.From, spot, motion.Dir) * motion.Distance
			end
			spot = if motion.Air then vector.create(spot.x, math.max(0, target.Pos.y), spot.z) else Vec.flat(spot)
			local shift = spot - motion.To
			local length = vector.magnitude(shift)
			local allowed = 50 * dt / math.max(alpha, 0.2)
			motion.To = if length <= allowed then spot else motion.To + shift * (allowed / length)
		end
		local eased = if motion.Air then 1 - (1 - alpha) ^ 2 else alpha
		local ground = motion.From + (motion.To - motion.From) * eased
		local height = ground.y + 4 * motion.Height * alpha * (1 - alpha)
		f.Pos = Arena.Clamp(sim.Arena, vector.create(ground.x, height, ground.z), f.Radius * 0.6)
		if alpha >= 1 then
			endMotion(sim, f, motion)
		end
		return
	end

	if motion.Homing and target and target.Alive and motion.Elapsed < motion.Duration * 0.75 then
		local wanted = Vec.yawOf(Vec.direction2D(f.Pos, target.Pos, motion.Dir))
		motion.Dir = Vec.forward(Vec.approachAngle(Vec.yawOf(motion.Dir), wanted, 4.2 * dt))
		f.Yaw = Vec.yawOf(motion.Dir)
	end
	-- Départ explosif, fin amortie
	local progress = motion.Traveled / math.max(motion.Distance, 0.01)
	local ease = if progress < 0.65 then 1.12 else 1.12 - 0.62 * (progress - 0.65) / 0.35
	local step = math.min(motion.Speed * ease * dt, motion.Distance - motion.Traveled)
	local stop = false
	if target and target.Alive and not motion.Through then
		local gap = Vec.distance2D(f.Pos, target.Pos) - motion.StopAt
		if gap <= step then
			step = math.max(0, gap)
			stop = true
		end
	end
	local nextPos, normal = Arena.Clamp(sim.Arena, f.Pos + motion.Dir * step, f.Radius * 0.6)
	motion.Traveled += step
	local height = 0
	if motion.Height > 0 then
		local alpha = math.min(1, motion.Traveled / math.max(motion.Distance, 0.01))
		height = 4 * motion.Height * alpha * (1 - alpha)
	end
	f.Pos = vector.create(nextPos.x, height, nextPos.z)
	dashContacts(sim, f, motion, previous)
	if f.Motion == motion and (stop or normal ~= nil or motion.Traveled >= motion.Distance - 0.05) then
		f.Pos = Vec.flat(f.Pos)
		endMotion(sim, f, motion)
	end
end

---------------------------------------------------------------------------------------------------
-- Projections, chutes et glissades
---------------------------------------------------------------------------------------------------
local function wallSlam(sim: Sim, f: Fighter, normal: vector, speed: number)
	f.WallSlammed = true
	f.Knock = normal * math.min(16, speed * 0.25)
	Events.Emit(sim, "WallSlam", { F = f.Id, X = f.Pos.x, Z = f.Pos.z, Power = if speed > 62 then 3 else 2 })
	local source = sim.Fighters[f.KnockBy]
	if source and source.Team ~= f.Team and not f.PendingDeath and f.Alive then
		DamageService.Periodic(sim, source, f, CombatConfig.Damage.WallSlamPower * math.clamp(speed / 60, 0.6, 1.2))
	end
end

local function bodyCollision(sim: Sim, f: Fighter, speed: number)
	-- Un combattant projeté bouscule ses propres alliés sur son passage.
	if speed < 40 or f.Pos.y > 5 then
		return
	end
	for _, other in sim.Teams[f.Team].Members do
		if other ~= f and other.Alive and not other.Untargetable and other.State ~= "Launched" and other.State ~= "Stunned"
			and not other.Mods.Unstoppable then
			if Vec.distance2D(other.Pos, f.Pos) < f.Radius + other.Radius + 0.5 then
				local source = sim.Fighters[f.KnockBy]
				local action = other.Action
				if not (action and action.Ability.ArmorLevel >= 1) then
					Reactions.Apply(sim, other, "Flinch", Vec.unit2D(f.Knock), { Force = 18, By = source })
				end
				f.Knock *= 0.45
				Events.Emit(sim, "Collide", { A = f.Id, B = other.Id })
				return
			end
		end
	end
end

local function updateBallistic(sim: Sim, f: Fighter, dt: number)
	local speed = Vec.length2D(f.Knock)
	local pos = f.Pos + f.Knock * dt
	if f.Airborne then
		if f.Float > 0 then
			f.Float -= dt
			f.Vy = f.Vy + (0 - f.Vy) * math.min(1, dt * 7) -- suspendu un instant
		else
			f.Vy -= PHYSICS.Gravity * dt
		end
		f.Knock *= math.exp(-PHYSICS.AirDrag * dt)
		local y = f.Pos.y + f.Vy * dt
		if y <= 0 and f.Vy <= 0 then
			-- Contact avec le sol
			y = 0
			local impact = -f.Vy
			local slammed = f.Slamming
			f.Airborne, f.Slamming, f.Float, f.Vy = false, false, 0, 0
			Events.Emit(sim, "Land", { F = f.Id, Power = if slammed then 3 elseif impact > 34 then 2 else 1 })
			if f.State == "Launched" then
				local agility = f.Traits.Dodge
				if slammed then
					StateMachine.Set(sim, f, "Downed", REACTIONS.Downed)
					f.Knock *= 0.3
				elseif impact > 30 and not sim.Rng:Chance(REACTIONS.TechChance * (0.4 + agility)) then
					StateMachine.Set(sim, f, "Downed", REACTIONS.Downed * 0.8)
					f.Knock *= 0.5
				else
					-- Rattrapage : le mob retombe sur ses pieds
					f.StateUntil = sim.Now + REACTIONS.Launch.Recovery
					f.Knock *= 0.55
				end
			end
		end
		pos = vector.create(pos.x, y, pos.z)
	else
		local newSpeed = math.max(0, speed - PHYSICS.Friction * dt)
		f.Knock = if speed > 1e-3 then f.Knock * (newSpeed / speed) else vector.zero
		pos = vector.create(pos.x, 0, pos.z)
	end

	local clamped, normal = Arena.Clamp(sim.Arena, pos, f.Radius * 0.6)
	f.Pos = clamped
	if normal then
		if speed > CombatConfig.Damage.WallSlamSpeed and not f.WallSlammed and vector.dot(f.Knock, normal) < 0 then
			wallSlam(sim, f, normal, speed)
			if f.State == "Launched" and not f.Airborne then
				StateMachine.Release(sim, f, "Observe")
				StateMachine.Set(sim, f, "Stunned", 0.5)
			end
		else
			f.Knock = Vec.flat(f.Knock - normal * math.min(0, vector.dot(f.Knock, normal)))
		end
	end
	bodyCollision(sim, f, speed)

	if f.State == "Launched" and not f.Airborne and f.Alive then
		local elapsed = sim.Now - f.StateSince
		if f.StateUntil == math.huge and Vec.length2D(f.Knock) < 9 and elapsed > REACTIONS.Knockback.MinDuration then
			f.StateUntil = sim.Now + REACTIONS.Knockback.Recovery
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Locomotion volontaire
---------------------------------------------------------------------------------------------------
local function desiredVelocity(sim: Sim, f: Fighter): vector
	local move = f.Move
	local mode = move.Mode
	if mode == "Hold" then
		return vector.zero
	end
	local topSpeed = f.BaseSpeed * f.Mods.Speed * move.Speed
	local pos = f.Pos

	if mode == "Point" then
		local distance = Vec.distance2D(pos, move.Point)
		if distance < 0.8 then
			return vector.zero
		end
		return Vec.direction2D(pos, move.Point) * math.min(topSpeed, distance * 5)
	end

	local other = sim.Fighters[move.Id]
	if not other or not other.Alive then
		return vector.zero
	end
	local toOther = Vec.direction2D(pos, other.Pos, Vec.forward(f.Yaw))
	local distance = Vec.distance2D(pos, other.Pos)

	if mode == "Fighter" then
		local gap = distance - move.Distance
		if gap < 0.3 then
			return vector.zero
		end
		-- Approche courbe : l'angle se resserre à mesure que la distance diminue.
		local bend = move.Side * move.Curve * math.clamp((distance - 7) / 18, 0, 1)
		return Vec.rotateY(toOther, bend) * math.min(topSpeed, gap * 9)
	elseif mode == "Behind" then
		-- Contournement : viser le dos de la cible en passant par le côté choisi.
		local back = other.Pos - Vec.forward(other.Yaw) * move.Distance
		local frontal = math.pi - Vec.facingError(other.Pos, other.Yaw, pos) -- π = pile en face
		if frontal > math.rad(70) and distance < 34 then
			local lateral = Vec.rotateY(toOther, move.Side * math.rad(if distance < 15 then 88 else 58))
			return lateral * topSpeed
		end
		local gap = Vec.distance2D(pos, back)
		if gap < 0.8 then
			return vector.zero
		end
		return Vec.direction2D(pos, back) * math.min(topSpeed, gap * 8)
	elseif mode == "Orbit" then
		local radial = distance - move.Distance
		local tangent = Vec.rotateY(toOther, move.Side * math.pi / 2)
		local correction = toOther * math.clamp(radial * 1.4, -topSpeed, topSpeed)
		local velocity = tangent * (topSpeed * 0.8 * math.clamp(1 - math.abs(radial) / 14, 0.15, 1)) + correction
		local length = Vec.length2D(velocity)
		return if length > topSpeed then velocity * (topSpeed / length) else velocity
	elseif mode == "Interpose" then
		local ally = sim.Fighters[move.AllyId]
		if not ally or not ally.Alive then
			return vector.zero
		end
		-- Se placer sur la ligne qui relie l'agresseur à l'allié, au plus près de l'allié.
		local spot = ally.Pos + Vec.direction2D(ally.Pos, other.Pos) * move.Distance
		local gap = Vec.distance2D(pos, spot)
		if gap < 0.7 then
			return vector.zero
		end
		return Vec.direction2D(pos, spot) * math.min(topSpeed, gap * 8)
	end
	return vector.zero
end

-- Dévie la trajectoire pour contourner corps, obstacles et bord de l'arène.
local function avoid(sim: Sim, f: Fighter, velocity: vector): vector
	local speed = Vec.length2D(velocity)
	if speed < 2 then
		return velocity
	end
	local dir = velocity / speed
	local side = 0
	local ignoreId = if f.Move.Mode == "Fighter" or f.Move.Mode == "Orbit" then f.Move.Id else 0
	for _, other in sim.Fighters do
		if other ~= f and other.Alive and other.Id ~= ignoreId and other.Pos.y < 4 then
			local offset = Vec.flat(other.Pos - f.Pos)
			local distance = Vec.length2D(offset)
			local clearance = f.Radius + other.Radius + (if other.Team == f.Team then 3.5 else 2)
			if distance < clearance + 6 and distance > 0.1 then
				local ahead = vector.dot(offset, dir) / distance
				if ahead > 0.25 then
					local cross = dir.x * offset.z - dir.z * offset.x
					local urgency = (1 - math.clamp((distance - clearance) / 6, 0, 1)) * ahead
					side += (if cross > 0 then 1 else -1) * urgency * 0.9
				end
			end
		end
	end
	for _, obstacle in (sim.Arena :: Arena.Arena).Obstacles do
		local offset = vector.create(obstacle.X - f.Pos.x, 0, obstacle.Z - f.Pos.z)
		local distance = Vec.length2D(offset)
		local clearance = f.Radius + obstacle.Radius + 1.5
		if distance < clearance + 8 and distance > 0.1 then
			local ahead = vector.dot(offset, dir) / distance
			if ahead > 0.15 then
				local cross = dir.x * offset.z - dir.z * offset.x
				side += (if cross > 0 then 1 else -1) * (1 - math.clamp((distance - clearance) / 8, 0, 1)) * ahead * 1.6
			end
		end
	end
	if side ~= 0 then
		dir = Vec.rotateY(dir, math.clamp(side, -1.25, 1.25))
	end
	local edge = Arena.EdgeDistance(sim.Arena, f.Pos)
	if edge < 7 then
		local inward = Vec.direction2D(f.Pos, vector.zero, dir)
		if vector.dot(dir, inward) < 0 then
			dir = Vec.unit2D(dir + inward * ((7 - edge) / 7 * 1.4), inward)
		end
	end
	return dir * speed
end

local function updateLocomotion(sim: Sim, f: Fighter, dt: number)
	local action = f.Action
	local desired = vector.zero
	local acceleration = PHYSICS.Acceleration
	if action then
		-- Pendant une attaque au contact, le mob colle à sa cible (fenêtre Track).
		local track = action.Ability.Def.Track
		local target = sim.Fighters[action.TargetId]
		if track and target and target.Alive and action.Clock >= track.From and action.Clock <= track.To and not f.Mods.CannotMove then
			local gap = Vec.distance2D(f.Pos, target.Pos) - (track.StopAt or 4.6) - (target.Radius - 2)
			if gap > 0.15 then
				local speed = math.min(track.Speed * f.Mods.Speed, gap / dt * 0.6)
				desired = Vec.direction2D(f.Pos, target.Pos, Vec.forward(f.Yaw)) * speed
			end
			acceleration = 900
		end
	elseif not StateMachine.IsDisabled(f) and not f.Mods.CannotMove and f.State ~= "Guard" then
		desired = avoid(sim, f, desiredVelocity(sim, f))
	end

	local delta = desired - f.Vel
	local change = Vec.length2D(delta)
	local rate = if Vec.length2D(desired) < Vec.length2D(f.Vel) then math.max(PHYSICS.Deceleration, acceleration) else acceleration
	local maxChange = rate * dt
	f.Vel = if change <= maxChange then desired else f.Vel + delta * (maxChange / change)

	-- Recul encaissé (petits coups, garde, collisions d'attaques)
	local knockSpeed = Vec.length2D(f.Knock)
	if knockSpeed > 0 then
		local remaining = math.max(0, knockSpeed - PHYSICS.Friction * dt)
		f.Knock = f.Knock * (remaining / knockSpeed)
	end
	local clamped = Arena.Clamp(sim.Arena, Vec.flat(f.Pos + (f.Vel + f.Knock) * dt), f.Radius * 0.6)
	f.Pos = clamped
end

local function updateFacing(sim: Sim, f: Fighter, dt: number)
	if StateMachine.Involuntary[f.State] or f.Untargetable then
		return
	end
	local turn = math.rad(PHYSICS.TurnSpeed)
	local action = f.Action
	local wanted: number? = nil
	if action then
		local def = action.Ability.Def
		if action.Clock > (def.LockAim or math.huge) then
			return
		end
		if def.Turn then
			turn = math.rad(def.Turn)
		end
		local target = sim.Fighters[action.TargetId]
		if target and target ~= f and target.Alive then
			wanted = Vec.yawOf(Vec.direction2D(f.Pos, target.Pos, Vec.forward(f.Yaw)))
		end
	elseif f.Motion then
		local motion = f.Motion :: SimTypes.Motion
		if motion.Kind == "Dodge" and f.FaceId ~= 0 then
			local face = sim.Fighters[f.FaceId]
			wanted = Vec.yawOf(Vec.direction2D(f.Pos, face.Pos, Vec.forward(f.Yaw)))
		else
			wanted = Vec.yawOf(motion.Dir)
		end
	else
		local face = if f.FaceId ~= 0 then sim.Fighters[f.FaceId] else nil
		local speed = Vec.length2D(f.Vel)
		if face and face.Alive then
			local toFace = Vec.yawOf(Vec.direction2D(f.Pos, face.Pos, Vec.forward(f.Yaw)))
			wanted = toFace
			-- En pleine course loin de la cible, on regarde où l'on court.
			if speed > f.BaseSpeed * 0.8 and Vec.distance2D(f.Pos, face.Pos) > 13 then
				wanted = Vec.yawOf(f.Vel)
			end
		elseif f.FacePoint then
			wanted = Vec.yawOf(Vec.direction2D(f.Pos, f.FacePoint, Vec.forward(f.Yaw)))
		elseif speed > 3 then
			wanted = Vec.yawOf(f.Vel)
		end
	end
	if wanted then
		f.Yaw = Vec.approachAngle(f.Yaw, wanted, turn * dt)
	end
end

---------------------------------------------------------------------------------------------------
-- Boucle
---------------------------------------------------------------------------------------------------
function MovementController.Update(sim: Sim, f: Fighter, dt: number)
	local motion = f.Motion
	if motion and f.Alive then
		updateMotion(sim, f, motion, dt)
		f.Knock = vector.zero
	elseif f.State == "Launched" or f.Airborne or not f.Alive then
		updateBallistic(sim, f, dt)
	else
		updateLocomotion(sim, f, dt)
	end
	if f.Alive then
		updateFacing(sim, f, dt)
	end
end

-- Séparation des corps : personne ne se traverse, les plus lourds cèdent moins de terrain.
function MovementController.Separate(sim: Sim, dt: number)
	local fighters = sim.Fighters
	for i = 1, #fighters - 1 do
		local a = fighters[i]
		if a.Alive and not a.Untargetable then
			for j = i + 1, #fighters do
				local b = fighters[j]
				if b.Alive and not b.Untargetable and math.abs(a.Pos.y - b.Pos.y) < 4 then
					local motionA, motionB = a.Motion, b.Motion
					local passing = (motionA ~= nil and motionA.Through) or (motionB ~= nil and motionB.Through)
					if not passing then
						local minimum = a.Radius + b.Radius + PHYSICS.BodyMargin
						local distance = Vec.distance2D(a.Pos, b.Pos)
						if distance < minimum then
							local dir = Vec.direction2D(a.Pos, b.Pos, Vec.right(a.Yaw))
							local overlap = minimum - distance
							-- Correction franche si les corps se touchent vraiment, douce sinon.
							local hard = math.max(0, overlap - PHYSICS.BodyMargin)
							local correction = hard + math.min(overlap - hard, 9 * dt)
							local total = a.Weight + b.Weight
							a.Pos = Arena.Clamp(sim.Arena, a.Pos - dir * (correction * b.Weight / total), a.Radius * 0.6)
							b.Pos = Arena.Clamp(sim.Arena, b.Pos + dir * (correction * a.Weight / total), b.Radius * 0.6)
						end
					end
				end
			end
		end
	end
end

--[[
	Déplacement rapide commun à tous les mobs (esquive, entrée ou sortie de mêlée).
	Le style vient de la fiche du mob : ruée classique ou clignement instantané.
]]
function MovementController.Mobility(sim: Sim, f: Fighter, dir: vector, distance: number, kind: string, iframes: number)
	local mobility = f.Mobility
	f.MobilityReadyAt = sim.Now + mobility.Cooldown
	local duration = mobility.Duration * math.clamp(distance / mobility.Distance, 0.6, 1.25)
	if iframes > 0 then
		f.InvulnerableUntil = math.max(f.InvulnerableUntil, sim.Now + iframes)
		f.DodgeAt = sim.Now
	end
	MovementController.StartMotion(f, {
		Kind = if kind == "Dodge" then "Dodge" else "Dash",
		Dir = dir, Distance = distance, Speed = distance / duration, Duration = duration, Through = kind == "Dodge",
	})
	Events.Emit(sim, "Dash", { F = f.Id, Yaw = Vec.yawOf(dir), Duration = duration, Kind = kind })
end

-- Pas de côté : court, sans consommer la capacité de déplacement.
function MovementController.Step(sim: Sim, f: Fighter, dir: vector)
	local step = CombatConfig.Step
	f.StepReadyAt = sim.Now + step.Cooldown * (1 - 0.5 * math.min(1, f.Traits.Dodge))
	f.InvulnerableUntil = math.max(f.InvulnerableUntil, sim.Now + step.Invulnerable)
	f.DodgeAt = sim.Now
	MovementController.StartMotion(f, {
		Kind = "Dodge", Dir = dir, Distance = step.Distance, Speed = step.Distance / step.Duration, Duration = step.Duration,
	})
	Events.Emit(sim, "Dash", { F = f.Id, Yaw = Vec.yawOf(dir), Duration = step.Duration, Kind = "Step" })
end

function MovementController.CanUseMobility(sim: Sim, f: Fighter): boolean
	return sim.Now >= f.MobilityReadyAt and not f.Mods.CannotMove and not StateMachine.IsDisabled(f) and f.Motion == nil
end

return MovementController
