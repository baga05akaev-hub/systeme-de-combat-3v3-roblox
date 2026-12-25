--!strict
--[[
	Gestionnaires des étapes de capacité (champ "Do" d'AbilityDefinitions).
	Pour créer un nouveau type d'étape : ajoute une fonction à la table Handlers.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Types = require(Shared.Types)
local Vec = require(Shared.Util.Vec)
local ActionControl = require(script.Parent.ActionControl)
local Arena = require(script.Parent.Arena)
local ClashService = require(script.Parent.ClashService)
local DamageService = require(script.Parent.DamageService)
local Events = require(script.Parent.Events)
local MovementController = require(script.Parent.MovementController)
local ProjectileService = require(script.Parent.ProjectileService)
local Scheduler = require(script.Parent.Scheduler)
local SimTypes = require(script.Parent.SimTypes)
local StatusEffectService = require(script.Parent.StatusEffectService)
local ZoneService = require(script.Parent.ZoneService)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter
type Action = SimTypes.Action
type Handler = (sim: Sim, f: Fighter, action: Action, step: Types.Step, index: number) -> ()

local AbilityEffects = {}
local Handlers: { [string]: Handler } = {}
AbilityEffects.Handlers = Handlers

local function targetOf(sim: Sim, action: Action): Fighter?
	local target = sim.Fighters[action.TargetId]
	return if target and target.Alive then target else nil
end

local function enemiesOf(sim: Sim, f: Fighter): { Fighter }
	local list = {}
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive and not enemy.Untargetable then
			table.insert(list, enemy)
		end
	end
	return list
end

local function centerOf(sim: Sim, f: Fighter, action: Action, step: Types.Step): vector
	if step.Center == "Self" then
		return f.Pos
	elseif step.Center == "Target" then
		local target = targetOf(sim, action)
		return if target then target.Pos else action.Aim
	end
	return action.Aim
end

local function recipients(sim: Sim, f: Fighter, action: Action, step: Types.Step): { Fighter }
	local who = step.Who or "Target"
	if who == "Self" then
		return { f }
	elseif who == "Target" then
		local target = targetOf(sim, action)
		return if target then { target } else {}
	end
	local list = {}
	local teamId = if who == "Enemies" then 3 - f.Team else f.Team
	local center = if step.Center == "Target" then centerOf(sim, f, action, step) else f.Pos
	for _, member in sim.Teams[teamId].Members do
		if member.Alive and not (who == "Enemies" and member.Untargetable)
			and Vec.distance2D(member.Pos, center) <= (step.Radius or 60) then
			table.insert(list, member)
		end
	end
	return list
end

-- Coup au contact dans un arc devant l'attaquant.
function Handlers.Strike(sim, f, action, step, index)
	local hit = step.Hit
	if not hit then
		return
	end
	local range = (step.Range or 7) * (0.75 + 0.25 * f.Setup.Scale)
	local halfArc = math.rad((step.Arc or 120) / 2)
	type Candidate = { Enemy: Fighter, Distance: number }
	local candidates: { Candidate } = {}
	for _, enemy in enemiesOf(sim, f) do
		local distance = Vec.distance2D(f.Pos, enemy.Pos) - (enemy.Radius - 1)
		local vertical = math.abs(enemy.Pos.y - f.Pos.y)
		if distance <= range and vertical < (if step.Air then 11 else 5.5) then
			if halfArc >= math.pi or Vec.facingError(f.Pos, f.Yaw, enemy.Pos) <= halfArc then
				local priority = if enemy.Id == action.TargetId then distance - 4 else distance
				table.insert(candidates, { Enemy = enemy, Distance = priority })
			end
		end
	end
	table.sort(candidates, function(a: Candidate, b: Candidate)
		return a.Distance < b.Distance
	end)
	local limit = step.MaxTargets or 1
	for order, candidate in candidates do
		if order > limit or f.Action ~= action then
			break
		end
		local enemy = candidate.Enemy
		if order == 1 and ClashService.TryMelee(sim, f, enemy, hit, step.Clash or 1) then
			return
		end
		local result = DamageService.ApplyHit(sim, f, enemy, hit, {
			Ability = action.Ability, Dir = Vec.direction2D(f.Pos, enemy.Pos, Vec.forward(f.Yaw)), Source = "Strike",
			Single = true, Counter = action.Counter, Buffed = action.Buffed,
		})
		if result == "Hit" or result == "Blocked" then
			action.Connected = true
			action.Hits += 1
		elseif result == "Parried" then
			return
		end
	end
	-- Enchaînement dans le vide : inutile de le terminer si la cible est partie.
	if not action.Connected and index >= 2 and f.Action == action then
		local target = targetOf(sim, action)
		if not target or Vec.distance2D(f.Pos, target.Pos) > range + 5 then
			action.Clock = math.max(action.Clock, action.Ability.Def.Duration - 0.22)
			action.NextStep = #action.Ability.Def.Steps + 1
		end
	end
end

function Handlers.Dash(sim, f, action, step, _)
	local mode = step.Mode or "ToTarget"
	local target = targetOf(sim, action)
	local distance = step.Distance or 20
	local dir = Vec.forward(f.Yaw)
	local options: { [string]: any } = {
		Kind = "Dash", Speed = step.Speed, ActionId = action.Id, Hit = step.Hit, Width = step.Width,
		Clash = step.Clash, Height = step.Height,
	}
	if mode == "Away" then
		local threat: Fighter? = nil
		local nearest = math.huge
		for _, enemy in enemiesOf(sim, f) do
			local d = Vec.distance2D(enemy.Pos, f.Pos)
			if d < nearest then
				threat, nearest = enemy, d
			end
		end
		local away = if threat then Vec.direction2D(threat.Pos, f.Pos, dir) else nil
		dir = MovementController.SafestDirection(sim, f, distance, away, math.rad(110))
		options.Through = true
	elseif mode == "Through" then
		if target then
			dir = Vec.direction2D(f.Pos, target.Pos, dir)
			distance = math.min(distance, Vec.distance2D(f.Pos, target.Pos) + 9)
		end
		f.Yaw = Vec.yawOf(dir)
		options.Through = true
	else -- ToTarget, ToAlly
		if target then
			dir = Vec.direction2D(f.Pos, target.Pos, dir)
			options.TargetId = target.Id
			options.StopAt = (step.StopAt or 4.4) + (target.Radius - 2)
			options.Homing = true
		end
		f.Yaw = Vec.yawOf(dir)
	end
	options.Dir, options.Distance = dir, distance
	if step.IFrames then
		f.InvulnerableUntil = math.max(f.InvulnerableUntil, sim.Now + step.IFrames)
		if mode == "Away" then
			f.DodgeAt = sim.Now
		end
	end
	local motion = MovementController.StartMotion(f, options)
	Events.Emit(sim, "Dash", {
		F = f.Id, Yaw = Vec.yawOf(dir), Duration = motion.Duration, Kind = if step.Hit then "Attack" else "Ability",
	})
end

function Handlers.Leap(sim, f, action, step, _)
	local target = targetOf(sim, action)
	local air = step.Mode == "ToTargetAir"
	local duration = step.Duration or 0.5
	local aim = if target then target.Pos else action.Aim
	local dir = Vec.direction2D(f.Pos, aim, Vec.forward(f.Yaw))
	local gap = math.max(0, Vec.distance2D(f.Pos, aim) - (step.StopAt or 3.5))
	local distance = math.min(gap, action.Ability.MaxRange + 6)
	f.Yaw = Vec.yawOf(dir)
	local landing = f.Pos + dir * distance
	MovementController.StartMotion(f, {
		Kind = "Leap", Dir = dir, Distance = action.Ability.MaxRange + 8, Duration = duration, Height = step.Height or 0,
		TargetId = if target then target.Id else 0, StopAt = step.StopAt or 3.5, Air = air, ActionId = action.Id,
		To = if air and target then vector.create(landing.x, target.Pos.y, landing.z) else Vec.flat(landing), Speed = 0,
	})
	Events.Emit(sim, "Dash", { F = f.Id, Yaw = Vec.yawOf(dir), Duration = duration, Kind = "Leap" })
end

local function blinkTo(sim: Sim, f: Fighter, point: vector, faceYaw: number?)
	local from = f.Pos
	local clamped = Arena.Clamp(sim.Arena, point, f.Radius * 0.6)
	f.Pos = clamped
	f.Vel, f.Knock = vector.zero, vector.zero
	if faceYaw then
		f.Yaw = faceYaw
	end
	Events.Emit(sim, "Blink", { F = f.Id, X = from.x, Y = from.y, Z = from.z, ToX = clamped.x, ToY = clamped.y, ToZ = clamped.z })
end

function Handlers.Blink(sim, f, action, step, _)
	local distance = step.Distance or 5
	if step.Mode == "Away" then
		local dir = MovementController.SafestDirection(sim, f, distance)
		f.InvulnerableUntil = math.max(f.InvulnerableUntil, sim.Now + 0.15)
		blinkTo(sim, f, f.Pos + dir * distance)
		return
	end
	local target = targetOf(sim, action)
	if not target or target.Untargetable then
		return
	end
	local behind = target.Pos - Vec.forward(target.Yaw) * (distance + target.Radius - 2)
	if Arena.EdgeDistance(sim.Arena, behind) < 1.5 then
		behind = target.Pos + Vec.right(target.Yaw) * (distance * sim.Rng:Sign())
	end
	behind = Vec.flat(behind)
	blinkTo(sim, f, behind, Vec.yawOf(Vec.direction2D(behind, target.Pos)))
end

function Handlers.Projectile(sim, f, action, step, index)
	local target = targetOf(sim, action)
	local count, interval, spread = step.Count or 1, step.Interval or 0, math.rad(step.Spread or 0)
	local function fire(order: number)
		local aim = action.Aim
		local current = targetOf(sim, action)
		if current then
			-- Anticipation imparfaite du déplacement de la cible, selon l'adresse du mob.
			local travel = Vec.distance2D(f.Pos, current.Pos) / (step.Speed or 70)
			local lead = travel * (0.35 + 0.6 * f.Skill) * sim.Rng:Range(0.6, 1.15)
			aim = current.Pos + current.Vel * lead
		end
		local dir = Vec.direction2D(f.Pos, aim, Vec.forward(f.Yaw))
		local offset = 0
		if spread > 0 and count > 1 then
			offset = ((order - 1) / (count - 1) - 0.5) * spread
		else
			offset = sim.Rng:Bell() * math.rad(5) * (1.2 - f.Skill)
		end
		ProjectileService.Spawn(sim, f, action, step, index, Vec.rotateY(dir, offset), if target then target.Id else 0)
	end
	for order = 1, count do
		if interval > 0 and order > 1 then
			Scheduler.After(sim, interval * (order - 1) / action.Rate, function()
				if f.Action == action then
					fire(order)
				end
			end)
		else
			fire(order)
		end
	end
	action.Connected = true
end

function Handlers.Area(sim, f, action, step, index)
	local count, interval = step.Count or 1, step.Interval or 0
	local function drop(order: number)
		local pos: vector
		if step.Center == "EachEnemy" then
			local enemies = enemiesOf(sim, f)
			if #enemies == 0 then
				return
			end
			local enemy = enemies[(order - 1) % #enemies + 1]
			pos = enemy.Pos + enemy.Vel * ((step.Delay or 0) * sim.Rng:Range(0.1, 0.8))
		else
			pos = centerOf(sim, f, action, step)
			if step.Scatter and order > 1 then
				local angle = sim.Rng:Range(0, math.pi * 2)
				pos += vector.create(math.cos(angle), 0, math.sin(angle)) * (step.Scatter * sim.Rng:Range(0.45, 1))
			end
		end
		ZoneService.CreateArea(sim, f, action, step, index, pos, step.Delay or 0)
	end
	for order = 1, count do
		if interval > 0 and order > 1 then
			-- Les impacts suivants tombent même si le lanceur a terminé son geste.
			Scheduler.After(sim, interval * (order - 1), function()
				if f.Alive and sim.Phase == "Fight" then
					drop(order)
				end
			end)
		else
			drop(order)
		end
	end
end

function Handlers.Zone(sim, f, action, step, index)
	ZoneService.CreateZone(sim, f, action.Ability, step, index, centerOf(sim, f, action, step))
	action.Connected = true
end

function Handlers.Beam(sim, f, action, step, index)
	local hit = step.Hit
	if not hit then
		return
	end
	local length, width = step.Length or 40, step.Width or 3
	local dir = Vec.forward(f.Yaw)
	local from = f.Pos + dir * 1.5
	local to = f.Pos + dir * length
	Events.Emit(sim, "Beam", {
		F = f.Id, Slot = action.Ability.Slot, Step = index, X = from.x, Z = from.z, Yaw = f.Yaw, Length = length, Width = width,
	})
	for _, enemy in enemiesOf(sim, f) do
		local off = Vec.segmentDistance2D(enemy.Pos, from, to)
		if off <= width * 0.5 + enemy.Radius * 0.7 and enemy.Pos.y < 6 then
			local result = DamageService.ApplyHit(sim, f, enemy, hit, {
				Ability = action.Ability, Dir = dir, Source = "Beam", Buffed = action.Buffed,
			})
			if result == "Hit" or result == "Blocked" then
				action.Connected = true
				action.Hits += 1
			end
		end
	end
end

function Handlers.Chain(sim, f, action, step, _)
	local hit = step.Hit
	local first = targetOf(sim, action)
	if not hit or not first then
		return
	end
	local struck: { [number]: boolean } = {}
	local function strike(from: Fighter, victim: Fighter, order: number, scale: number)
		if not victim.Alive then
			return
		end
		struck[victim.Id] = true
		Events.Emit(sim, "Chain", { F = f.Id, Slot = action.Ability.Slot, From = from.Id, To = victim.Id })
		local result = DamageService.ApplyHit(sim, f, victim, hit, {
			Ability = action.Ability, Dir = Vec.direction2D(from.Pos, victim.Pos, Vec.forward(f.Yaw)), Source = "Chain",
			Scale = scale, Buffed = action.Buffed,
		})
		if result == "Hit" then
			action.Connected = true
		end
		if order > (step.Jumps or 2) then
			return
		end
		local best, bestDistance = nil :: Fighter?, step.JumpRange or 15
		for _, enemy in enemiesOf(sim, f) do
			if not struck[enemy.Id] then
				local distance = Vec.distance2D(enemy.Pos, victim.Pos)
				if distance < bestDistance then
					best, bestDistance = enemy, distance
				end
			end
		end
		local nextVictim = best
		if nextVictim then
			Scheduler.After(sim, step.Interval or 0.1, function()
				strike(victim, nextVictim, order + 1, scale * (step.Falloff or 0.8))
			end)
		end
	end
	strike(f, first, 1, 1)
end

-- Enchaînement de frappes téléportées autour d'une cible, ou d'un ennemi à l'autre.
function Handlers.Barrage(sim, f, action, step, _)
	local hit, final = step.Hit, step.Final
	if not hit or not final then
		return
	end
	local count, interval, radius = step.Count or 6, step.Interval or 0.15, step.Radius or 5
	local each = step.Mode == "EachEnemy"
	f.Untargetable = true

	local function pick(order: number): Fighter?
		local enemies = enemiesOf(sim, f)
		if #enemies == 0 then
			return nil
		end
		if each then
			return enemies[(order - 1) % #enemies + 1]
		end
		local target = targetOf(sim, action)
		if target and not target.Untargetable then
			return target
		end
		table.sort(enemies, function(a, b)
			return Vec.distance2D(a.Pos, f.Pos) < Vec.distance2D(b.Pos, f.Pos)
		end)
		if Vec.distance2D(enemies[1].Pos, f.Pos) < 24 then
			action.TargetId = enemies[1].Id
			return enemies[1]
		end
		return nil
	end

	local angle = sim.Rng:Range(0, math.pi * 2)
	local function cut(order: number, isFinal: boolean)
		if f.Action ~= action or not f.Alive then
			return
		end
		local victim = pick(order)
		if isFinal and each then
			-- Le coup final vise l'ennemi le plus affaibli.
			for _, enemy in enemiesOf(sim, f) do
				if not victim or enemy.Health / enemy.MaxHealth < victim.Health / victim.MaxHealth then
					victim = enemy
				end
			end
		end
		if isFinal then
			f.Untargetable = false
		end
		if not victim then
			return
		end
		angle += math.pi * sim.Rng:Range(0.55, 0.95)
		local offset = vector.create(math.cos(angle), 0, math.sin(angle))
		local spot = vector.create(victim.Pos.x, victim.Pos.y, victim.Pos.z) + offset * (radius + victim.Radius - 2)
		spot = vector.create(spot.x, math.max(0, victim.Pos.y), spot.z)
		blinkTo(sim, f, spot, Vec.yawOf(Vec.direction2D(spot, victim.Pos)))
		if isFinal then
			f.Pos = Vec.flat(f.Pos)
		end
		local result = DamageService.ApplyHit(sim, f, victim, if isFinal then final else hit, {
			Ability = action.Ability, Dir = Vec.direction2D(spot, victim.Pos), Source = "Barrage", Buffed = action.Buffed,
		})
		if result == "Hit" or result == "Blocked" then
			action.Connected = true
			action.Hits += 1
		end
	end
	for order = 1, count do
		Scheduler.After(sim, (order - 1) * interval / action.Rate, function()
			cut(order, false)
		end)
	end
	Scheduler.After(sim, (count * interval + 0.2) / action.Rate, function()
		cut(count + 1, true)
	end)
end

function Handlers.Heal(sim, f, action, step, _)
	for _, ally in recipients(sim, f, action, step) do
		if step.Cleanse then
			StatusEffectService.Cleanse(sim, ally)
		end
		DamageService.Heal(sim, f, ally, step.Power or 1)
	end
	action.Connected = true
end

function Handlers.Shield(sim, f, action, step, _)
	for _, ally in recipients(sim, f, action, step) do
		local amount = (step.Power or 1) * f.Attack * f.Mods.Attack * sim.Scale + (step.MaxHealthRatio or 0) * ally.MaxHealth
		DamageService.Shield(sim, f, ally, amount, step.Duration or 4)
	end
	action.Connected = true
end

function Handlers.Status(sim, f, action, step, _)
	local affected = 0
	for _, fighter in recipients(sim, f, action, step) do
		for _, spec in (step.Statuses or {}) :: { Types.StatusSpec } do
			if StatusEffectService.Apply(sim, fighter, f, spec) then
				affected += 1
				if fighter ~= f then
					DamageService.GainUltimate(f, CombatConfig.Ultimate.PerAssist * 0.4)
				end
			end
		end
		if step.Who == "Enemies" and fighter.Brain then
			fighter.Brain.NextThink = math.min(fighter.Brain.NextThink, sim.Now + 0.2)
		end
	end
	action.Connected = affected > 0
end

function Handlers.Energy(sim, f, action, step, _)
	for _, ally in recipients(sim, f, action, step) do
		ally.Energy = math.min(CombatConfig.Energy.Max, ally.Energy + (step.Energy or 10))
	end
end

function AbilityEffects.Run(sim: Sim, f: Fighter, action: Action, step: Types.Step, index: number)
	local handler = Handlers[step.Do]
	if handler then
		handler(sim, f, action, step, index)
	else
		warn(`[Combat3v3] Étape inconnue "{step.Do}" dans la capacité {action.Ability.Id}`)
	end
end

AbilityEffects.EndReasons = ActionControl.Reasons

return AbilityEffects
