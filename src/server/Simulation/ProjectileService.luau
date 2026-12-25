--!strict
--[[ Projectiles : déplacement, guidage, impacts, rebonds, collisions et duels de puissance. ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Types = require(Shared.Types)
local Vec = require(Shared.Util.Vec)
local Perception = require(script.Parent.AI.Perception)
local Arena = require(script.Parent.Arena)
local DamageService = require(script.Parent.DamageService)
local Events = require(script.Parent.Events)
local Reactions = require(script.Parent.Reactions)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter
type Projectile = SimTypes.Projectile

local ProjectileService = {}
local CLASH = CombatConfig.Clash
local CHEST = 2.6

ProjectileService.EndReasons = { Expired = 0, Hit = 1, Blocked = 2, Clash = 3, Wall = 4 }

function ProjectileService.Spawn(
	sim: Sim, owner: Fighter, action: SimTypes.Action, step: Types.Step, stepIndex: number, dir: vector, targetId: number
): Projectile
	local origin = owner.Pos + dir * (owner.Radius + 1.2)
	local target = sim.Fighters[targetId]
	local speed = step.Speed or 70
	local power = (if step.Hit then step.Hit.Power else 0) + (if step.Explode then step.Explode.Hit.Power else 0)
	local projectile: Projectile = {
		Id = Events.NextId(sim),
		OwnerId = owner.Id,
		Team = owner.Team,
		Ability = action.Ability,
		Step = step,
		StepIndex = stepIndex,
		Pos = vector.create(origin.x, owner.Pos.y + CHEST * owner.Setup.Scale, origin.z),
		Dir = dir,
		Speed = speed,
		Radius = step.Radius or 1.4,
		Until = sim.Now + (step.Life or 1),
		Homing = step.Homing or 0,
		TargetId = targetId,
		HitSet = {},
		Power = 1,
		Jumps = step.Jumps or 0,
		ThreatId = 0,
		Frozen = false,
		Buffed = action.Buffed,
	}
	local known = sim.Threats[action.ThreatId]
	if target and known then
		-- L'incantation avait déjà été annoncée : on précise seulement l'instant d'impact.
		known.ImpactAt = sim.Now + Vec.distance2D(owner.Pos, target.Pos) / speed
		known.Expires = known.ImpactAt + 0.8
		projectile.ThreatId = known.Id
	elseif target then
		local travel = Vec.distance2D(owner.Pos, target.Pos) / speed
		projectile.ThreatId = Perception.Announce(sim, owner, {
			Kind = "Projectile", TargetId = targetId, Pos = target.Pos,
			Radius = if step.Explode then step.Explode.Radius else 0,
			ImpactAt = sim.Now + travel, Power = power, Life = 0.8,
		})
	end
	table.insert(sim.Projectiles, projectile)
	Events.Emit(sim, "Shot", {
		Id = projectile.Id, F = owner.Id, Slot = action.Ability.Slot, Step = stepIndex,
		X = projectile.Pos.x, Y = projectile.Pos.y, Z = projectile.Pos.z, Yaw = Vec.yawOf(dir), Target = targetId,
	})
	return projectile
end

local function strength(sim: Sim, p: Projectile): number
	local owner = sim.Fighters[p.OwnerId]
	local hit = p.Step.Hit
	local power = (if hit then hit.Power else 0) + (if p.Step.Explode then p.Step.Explode.Hit.Power else 0)
	return owner.Attack * owner.Mods.Attack * power * (p.Step.Clash or 1) * p.Power
end

local function explode(sim: Sim, p: Projectile)
	local spec = p.Step.Explode
	if not spec then
		return
	end
	local owner = sim.Fighters[p.OwnerId]
	Events.Emit(sim, "Blast", {
		F = p.OwnerId, Slot = p.Ability.Slot, Step = p.StepIndex, X = p.Pos.x, Y = p.Pos.y, Z = p.Pos.z, Radius = spec.Radius,
	})
	for _, enemy in sim.Teams[3 - p.Team].Members do
		if enemy.Alive then
			local distance = Vec.distance2D(enemy.Pos, p.Pos)
			if distance <= spec.Radius + enemy.Radius * 0.5 and enemy.Pos.y < spec.Radius then
				DamageService.ApplyHit(sim, owner, enemy, spec.Hit, {
					Ability = p.Ability, Dir = Vec.direction2D(p.Pos, enemy.Pos, p.Dir), Source = "Area",
					Scale = p.Power * (1 - 0.3 * math.clamp(distance / spec.Radius, 0, 1)), Buffed = p.Buffed,
				})
			end
		end
	end
end

function ProjectileService.End(sim: Sim, p: Projectile, reason: number)
	local index = table.find(sim.Projectiles, p)
	if not index then
		return
	end
	table.remove(sim.Projectiles, index)
	sim.Threats[p.ThreatId] = nil
	Events.Emit(sim, "ShotEnd", { Id = p.Id, X = p.Pos.x, Y = p.Pos.y, Z = p.Pos.z, Reason = reason })
	if reason ~= ProjectileService.EndReasons.Expired or p.Step.Explode then
		explode(sim, p)
	end
end

local function nextJumpTarget(sim: Sim, p: Projectile, from: Fighter): Fighter?
	local best, bestDistance = nil :: Fighter?, p.Step.JumpRange or 16
	for _, enemy in sim.Teams[3 - p.Team].Members do
		if enemy.Alive and not enemy.Untargetable and not p.HitSet[enemy.Id] then
			local distance = Vec.distance2D(enemy.Pos, from.Pos)
			if distance < bestDistance then
				best, bestDistance = enemy, distance
			end
		end
	end
	return best
end

local function updateFlight(sim: Sim, p: Projectile, dt: number)
	local owner = sim.Fighters[p.OwnerId]
	local target = sim.Fighters[p.TargetId]
	local height = CHEST
	if target and target.Alive and not target.Untargetable then
		height = target.Pos.y + CHEST
		if p.Homing > 0 then
			local wanted = Vec.yawOf(Vec.direction2D(p.Pos, target.Pos, p.Dir))
			p.Dir = Vec.forward(Vec.approachAngle(Vec.yawOf(p.Dir), wanted, p.Homing * dt))
		end
	end
	local previous = p.Pos
	local moved = p.Pos + p.Dir * (p.Speed * dt)
	p.Pos = vector.create(moved.x, p.Pos.y + (height - p.Pos.y) * math.min(1, dt * 6), moved.z)

	if Arena.Blocked(sim.Arena, previous, p.Pos, p.Radius * 0.4) then
		ProjectileService.End(sim, p, ProjectileService.EndReasons.Wall)
		return
	end
	if Arena.EdgeDistance(sim.Arena, p.Pos) < -6 or sim.Now >= p.Until then
		ProjectileService.End(sim, p, ProjectileService.EndReasons.Expired)
		return
	end

	-- Premier ennemi rencontré sur la trajectoire : un tank bien placé protège donc réellement.
	local hitFighter: Fighter?, hitT = nil, 2
	for _, enemy in sim.Teams[3 - p.Team].Members do
		if enemy.Alive and not enemy.Untargetable and not p.HitSet[enemy.Id] then
			local distance, t = Vec.segmentDistance2D(enemy.Pos, previous, p.Pos)
			local vertical = math.abs(p.Pos.y - (enemy.Pos.y + CHEST))
			if distance <= p.Radius + enemy.Radius * 0.8 and vertical < p.Radius + 3.2 and t < hitT then
				hitFighter, hitT = enemy, t
			end
		end
	end
	local victim = hitFighter
	local hit = p.Step.Hit
	if not victim or not hit then
		return
	end
	p.HitSet[victim.Id] = true
	local result = DamageService.ApplyHit(sim, owner, victim, hit, {
		Ability = p.Ability, Dir = p.Dir, Source = "Projectile", Single = p.Step.Explode == nil and not p.Step.Pierce,
		Scale = p.Power, Buffed = p.Buffed,
	})
	if result == "Evaded" or result == "Immune" or result == "None" then
		return
	end
	if p.Jumps > 0 then
		local nextTarget = nextJumpTarget(sim, p, victim)
		if nextTarget then
			p.Jumps -= 1
			p.Power *= 0.85
			p.TargetId = nextTarget.Id
			p.Dir = Vec.direction2D(victim.Pos, nextTarget.Pos, p.Dir)
			p.Until = sim.Now + 0.6
			p.Pos = vector.create(victim.Pos.x, victim.Pos.y + CHEST, victim.Pos.z)
			return
		end
	end
	if not p.Step.Pierce then
		ProjectileService.End(
			sim, p, if result == "Blocked" then ProjectileService.EndReasons.Blocked else ProjectileService.EndReasons.Hit)
	end
end

local function resolveCollision(sim: Sim, a: Projectile, b: Projectile)
	local powerA, powerB = strength(sim, a), strength(sim, b)
	local middle = (a.Pos + b.Pos) * 0.5
	-- Seuls les projectiles conçus pour s'affronter (champ Clash) peuvent entrer en duel.
	local major = (a.Step.Clash or 1) >= 1.1 and (b.Step.Clash or 1) >= 1.1
	local ratio = powerA / math.max(powerB, 1e-3)
	local ultimate = a.Ability.IsUltimate or b.Ability.IsUltimate
	local limit = if ultimate then 3.4 else 2.2
	if major and ratio < limit and ratio > 1 / limit then
		-- Duel de puissance : les deux lanceurs poussent, le plus fort (ou le moins dérangé) gagne.
		local id = Events.NextId(sim)
		a.Frozen, b.Frozen = true, true
		local duration = CLASH.StruggleDuration * (if ultimate then 1 else 0.55)
		table.insert(sim.Struggles, { Id = id, A = a, B = b, Pos = middle, Until = sim.Now + duration, Balance = 0 })
		for _, p in { a, b } do
			local owner = sim.Fighters[p.OwnerId]
			if owner.Action and owner.Action.Ability == p.Ability then
				owner.Action.Holding = true
			end
		end
		Events.Emit(sim, "Struggle", {
			Id = id, A = a.OwnerId, B = b.OwnerId, X = middle.x, Y = middle.y, Z = middle.z, Duration = duration,
			Power = if ultimate then 4 else 3,
		})
		return
	end
	local power = if major then 3 elseif a.Ability.Kind == "Basic" and b.Ability.Kind == "Basic" then 1 else 2
	local winner = 0
	if ratio > 1.6 then
		winner = a.OwnerId
		a.Power *= math.max(0.35, 1 - 0.7 / ratio)
	elseif ratio < 1 / 1.6 then
		winner = b.OwnerId
		b.Power *= math.max(0.35, 1 - 0.7 * ratio)
	end
	Events.Emit(sim, "Clash", {
		A = a.OwnerId, B = b.OwnerId, X = middle.x, Z = middle.z, Power = power, Winner = winner, Chain = 0,
	})
	if winner ~= a.OwnerId then
		ProjectileService.End(sim, a, ProjectileService.EndReasons.Clash)
	end
	if winner ~= b.OwnerId then
		ProjectileService.End(sim, b, ProjectileService.EndReasons.Clash)
	end
end

local function updateStruggles(sim: Sim, dt: number)
	for index = #sim.Struggles, 1, -1 do
		local struggle = sim.Struggles[index]
		local a, b = struggle.A, struggle.B
		local ownerA, ownerB = sim.Fighters[a.OwnerId], sim.Fighters[b.OwnerId]
		local powerA, powerB = strength(sim, a), strength(sim, b)
		struggle.Balance += ((powerA - powerB) / (powerA + powerB) * 1.6 + sim.Rng:Bell() * 0.9) * dt
		-- Un lanceur neutralisé par un tiers perd le duel : l'intervention d'un allié est décisive.
		local brokenA = not ownerA.Alive or StateMachine.IsDisabled(ownerA)
		local brokenB = not ownerB.Alive or StateMachine.IsDisabled(ownerB)
		if brokenA or brokenB or sim.Now >= struggle.Until or math.abs(struggle.Balance) >= 1 then
			table.remove(sim.Struggles, index)
			local aWins = if brokenA ~= brokenB then brokenB else struggle.Balance >= 0
			local winner, loser = if aWins then a else b, if aWins then b else a
			local loserOwner = sim.Fighters[loser.OwnerId]
			for _, owner in { ownerA, ownerB } do
				if owner.Action then
					owner.Action.Holding = false
				end
			end
			Events.Emit(sim, "StruggleEnd", { Id = struggle.Id, Winner = winner.OwnerId })
			local loserIndex = table.find(sim.Projectiles, loser)
			if loserIndex then
				table.remove(sim.Projectiles, loserIndex)
				Events.Emit(sim, "ShotEnd", {
					Id = loser.Id, X = loser.Pos.x, Y = loser.Pos.y, Z = loser.Pos.z, Reason = ProjectileService.EndReasons.Clash,
				})
			end
			winner.Frozen = false
			winner.Power *= 0.75
			winner.TargetId = loserOwner.Id
			winner.Homing = math.max(winner.Homing, 1.5)
			winner.Dir = Vec.direction2D(winner.Pos, loserOwner.Pos, winner.Dir)
			winner.Until = sim.Now + 1.4
			if loserOwner.Alive and not loserOwner.Mods.Unstoppable and loserOwner.State ~= "Launched" then
				Reactions.Apply(sim, loserOwner, "Stagger", winner.Dir, { Stun = 0.5, By = sim.Fighters[winner.OwnerId] })
			end
		end
	end
end

function ProjectileService.Update(sim: Sim, dt: number)
	updateStruggles(sim, dt)
	for _, p in table.clone(sim.Projectiles) do
		if not p.Frozen and table.find(sim.Projectiles, p) then
			updateFlight(sim, p, dt)
		end
	end
	-- Collisions entre projectiles adverses
	local list = sim.Projectiles
	for i = #list, 1, -1 do
		local a = list[i]
		if a and not a.Frozen then
			for j = i - 1, 1, -1 do
				local b = list[j]
				if b and b.Team ~= a.Team and not b.Frozen then
					-- Distance minimale atteinte pendant ce pas (deux projectiles rapides se croisent vite).
					local gap = a.Pos - b.Pos
					local relative = (a.Dir * a.Speed - b.Dir * b.Speed) * dt
					local length = vector.dot(relative, relative)
					local back = if length > 0 then math.clamp(vector.dot(gap, relative) / length, 0, 1) else 0
					local duel = (a.Step.Clash or 1) >= 1.1 and (b.Step.Clash or 1) >= 1.1
					local reach = (a.Radius + b.Radius) * 1.15 + (if duel then 2.5 else 0.5)
					if vector.magnitude(gap - relative * back) <= reach then
						resolveCollision(sim, a, b)
						break
					end
				end
			end
		end
	end
end

return ProjectileService
