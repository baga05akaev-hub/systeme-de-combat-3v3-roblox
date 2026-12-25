--!strict
--[[
	Intelligence artificielle individuelle.

	Trois niveaux, du plus rapide au plus réfléchi :
	  1. Réflexes : réponses planifiées à une menace remarquée (esquive au dernier moment, garde,
	     collision volontaire, interception pour un allié).
	  2. Exécution : poursuivre l'objectif courant et frapper dès que la portée le permet.
	  3. Délibération (Utility AI) : chaque option reçoit une note ; le choix est aléatoire mais
	     pondéré, ce qui rend les combats variés sans être absurdes.

	Chaque mob réfléchit 4 à 7 fois par seconde, à des instants décalés : le coût est réparti.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Vec = require(Shared.Util.Vec)
local Simulation = script.Parent.Parent
local AbilityService = require(Simulation.AbilityService)
local ActionControl = require(Simulation.ActionControl)
local Arena = require(Simulation.Arena)
local DamageService = require(Simulation.DamageService)
local MovementController = require(Simulation.MovementController)
local SimTypes = require(Simulation.SimTypes)
local StateMachine = require(Simulation.StateMachine)
local StatusEffectService = require(Simulation.StatusEffectService)
local SynergyService = require(Simulation.SynergyService)
local ZoneService = require(Simulation.ZoneService)
local TargetingService = require(script.Parent.TargetingService)
local TeamCoordination = require(script.Parent.TeamCoordination)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter
type Ability = SimTypes.Ability

local MobAI = {}
local AI = CombatConfig.AI

local FATIGUE = { Basic = 0.17, Heavy = 0.22, Active = 0.2, Defensive = 0.05, Movement = 0.05, Ultimate = 0.35 }

type Context = {
	Targets: { TargetingService.Candidate },
	Health: number,
	Nearest: Fighter?,
	NearestDistance: number,
	Pressure: number, -- ennemis proches qui me visent
	Allies: { Fighter },
	Dangers: { [number]: number },
	EnemiesAlive: number,
	Outnumbered: number,
	Aggression: number,
	Caution: number,
	Impatience: number,
}

type Option = {
	Kind: string,
	Score: number,
	Ability: Ability?,
	Target: Fighter?,
	Ally: Fighter?,
	Aim: vector?,
	Point: vector?,
	Now: boolean?, -- la capacité est lançable immédiatement
	Style: string?,
}

function MobAI.NewBrain(sim: Sim, f: Fighter): SimTypes.Brain
	return {
		NextThink = 0,
		Goal = { Kind = "None", TargetId = 0, AllyId = 0, Ability = nil, Aim = nil, Since = 0, Until = 0, Score = 0, ThreatId = 0 },
		TargetId = 0,
		TargetSince = 0,
		Noticed = {},
		Handled = {},
		Planned = nil,
		Fatigue = 0,
		LastAttackAt = 0,
		LastSlot = 0,
		Uses = {},
		Side = sim.Rng:Sign(),
		SideUntil = 0,
		OrbitDrift = 0,
		UltReadyAt = 0,
		RetreatUntil = 0,
		GuardUntil = 0,
		LastPos = f.Pos,
		StuckFor = 0,
		Grudge = {},
		ChainCount = 0,
		OpeningStyle = "",
	}
end

---------------------------------------------------------------------------------------------------
-- Outils
---------------------------------------------------------------------------------------------------
local function setGoal(sim: Sim, f: Fighter, kind: string, duration: number, target: Fighter?, ally: Fighter?, ability: Ability?, aim: vector?)
	local goal = f.Brain.Goal
	goal.Kind = kind
	goal.TargetId = if target then target.Id else 0
	goal.AllyId = if ally then ally.Id else 0
	goal.Ability = ability
	goal.Aim = aim
	goal.Since = sim.Now
	goal.Until = sim.Now + duration
end

local function clearGoal(f: Fighter)
	local goal = f.Brain.Goal
	goal.Kind = "None"
	goal.TargetId = 0
	goal.Ability = nil
	goal.Until = 0
end

local function setTarget(sim: Sim, f: Fighter, target: Fighter)
	local brain = f.Brain
	if brain.TargetId ~= target.Id then
		if brain.TargetId ~= 0 then
			f.Record.TargetSwitches = (f.Record.TargetSwitches or 0) + 1
		end
		brain.TargetId = target.Id
		brain.TargetSince = sim.Now
	end
	f.FaceId = target.Id
end

-- Choisit de quel côté contourner : celui qui laisse le plus d'espace, avec un peu de hasard.
local function chooseSide(sim: Sim, f: Fighter, target: Fighter): number
	local toTarget = Vec.direction2D(f.Pos, target.Pos)
	local score = sim.Rng:Bell() * 6
	for _, side in { -1, 1 } do
		local point = f.Pos + Vec.rotateY(toTarget, side * math.pi / 2) * 12
		local value = math.min(Arena.EdgeDistance(sim.Arena, point), 14)
		for _, enemy in sim.Teams[3 - f.Team].Members do
			if enemy.Alive and enemy ~= target then
				value += math.min(Vec.distance2D(point, enemy.Pos), 20) * 0.5
			end
		end
		score += side * value
	end
	return if score >= 0 then 1 else -1
end

local function launch(sim: Sim, f: Fighter, ability: Ability, target: Fighter?, aim: vector?): boolean
	if not AbilityService.Start(sim, f, ability, target, aim) then
		return false
	end
	local brain = f.Brain
	brain.Fatigue = math.min(1, brain.Fatigue + ((FATIGUE :: { [string]: number })[ability.Kind] or 0.15))
	brain.LastSlot = ability.Slot
	brain.Uses[ability.Slot] = sim.Now
	brain.UltReadyAt = if ability.IsUltimate then 0 else brain.UltReadyAt
	if ability.Def.Target == "Enemy" then
		brain.LastAttackAt = sim.Now
		if target then
			setTarget(sim, f, target)
		end
		if f.Traits.Teamwork > 0.5 and ability.Tags.Setup and target then
			TeamCoordination.SetFocus(sim, f.Team, target.Id, 3)
		end
	elseif target and target ~= f then
		f.FaceId = target.Id
	end
	clearGoal(f)
	brain.Planned = nil
	return true
end

local function buildContext(sim: Sim, f: Fighter): Context
	local enemiesAlive, alliesAlive = 0, 0
	local nearest: Fighter?, nearestDistance, pressure = nil, math.huge, 0
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive then
			enemiesAlive += 1
			if not enemy.Untargetable and not enemy.Mods.Stealth then
				local distance = Vec.distance2D(enemy.Pos, f.Pos)
				if distance < nearestDistance then
					nearest, nearestDistance = enemy, distance
				end
				local action = enemy.Action
				if (action and action.TargetId == f.Id) or enemy.Brain.TargetId == f.Id then
					pressure += if distance < 13 then 1 elseif distance < 28 then 0.5 else 0.2
				end
			end
		end
	end
	local allies, dangers = {}, {}
	for _, ally in sim.Teams[f.Team].Members do
		if ally.Alive then
			alliesAlive += 1
			dangers[ally.Id] = TeamCoordination.Danger(sim, ally)
			if ally ~= f then
				table.insert(allies, ally)
			end
		end
	end
	local health = f.Health / f.MaxHealth
	local traits = f.Traits
	local outnumbered = enemiesAlive - alliesAlive
	-- Le début du combat est plus offensif ; la fin aussi (chacun cherche à conclure).
	local elapsed = sim.Now - sim.FightStart
	local tempo = if elapsed < 2.5 then 0.25 elseif elapsed > 55 then 0.12 else 0
	return {
		Targets = TargetingService.Rank(sim, f),
		Health = health,
		Nearest = nearest,
		NearestDistance = nearestDistance,
		Pressure = pressure,
		Allies = allies,
		Dangers = dangers,
		EnemiesAlive = enemiesAlive,
		Outnumbered = outnumbered,
		Aggression = math.clamp(traits.Aggression + f.LowHealthAggression * (1 - health) + tempo, 0.1, 1.4),
		Caution = math.clamp(traits.Caution + 0.18 * math.max(0, outnumbered) + (1 - health) * 0.22 - tempo, 0.05, 1.3),
		Impatience = math.min(6, sim.Now - math.max(f.Brain.LastAttackAt, sim.FightStart)),
	}
end

---------------------------------------------------------------------------------------------------
-- Notation des capacités offensives
---------------------------------------------------------------------------------------------------
local function remainingDisable(sim: Sim, target: Fighter): number
	local remaining = 0
	if target.State == "Stunned" or target.State == "Downed" then
		remaining = if target.StateUntil == math.huge then 0.3 else target.StateUntil - sim.Now
	elseif target.State == "Launched" then
		remaining = 0.5
	end
	for _, status in target.Statuses do
		if status.Category == "HardCC" or status.Id == "Root" then
			remaining = math.max(remaining, status.Until - sim.Now)
		end
	end
	return math.max(0, remaining)
end

local function ultimateScore(sim: Sim, f: Fighter, ctx: Context, ability: Ability, target: Fighter?, hits: number): number
	local brain = f.Brain
	if brain.UltReadyAt == 0 then
		brain.UltReadyAt = sim.Now
	end
	local waiting = sim.Now - brain.UltReadyAt
	local value = 0.35 + 0.35 * (1 - ctx.Health)
	if ability.Tags.GroupHeal then
		local missing, critical = 0, 0
		for _, ally in sim.Teams[f.Team].Members do
			if ally.Alive then
				local lost = 1 - ally.Health / ally.MaxHealth
				missing += lost
				critical += if lost > 0.68 then 1 else 0
			end
		end
		value = missing * 0.62 + critical * 0.35
	elseif ability.Tags.GroupShield then
		local danger = 0
		for _, amount in ctx.Dangers do
			danger += amount
		end
		value += danger * 0.45
	else
		if target then
			local expected = DamageService.Estimate(sim, f, target, ability.ExpectedPower * 0.8)
			if expected >= target.Health then
				value += 0.45
			else
				value += 0.3 * math.min(1, expected / target.MaxHealth / 0.3)
			end
			if remainingDisable(sim, target) > ability.ImpactAt * 0.7 then
				value += 0.35
			end
			if target.Mods.Unstoppable then
				value -= 0.1
			end
		end
		value += 0.24 * math.max(0, hits - 1)
		if ability.Tags.Buff then
			value += 0.16 * #ctx.Allies
		end
	end
	if SynergyService.IsBuffedByAlly(f) then
		value += 0.2
	end
	-- Plus l'ultime attend, plus le mob accepte une occasion moyenne.
	local threshold = 0.95 - math.min(0.55, waiting * 0.06)
	if value < threshold then
		return 0
	end
	return (0.9 + value) * ability.Weight * 0.8
end

local function considerOffense(sim: Sim, f: Fighter, ctx: Context, ability: Ability, options: { Option })
	local brain = f.Brain
	local limit = if ability.Def.Conditions and ability.Def.Conditions.TargetAirborne then 3 else 2
	for order, candidate in ctx.Targets do
		local target = candidate.Fighter
		if order > limit and TeamCoordination.GetOpening(sim, f.Team, target.Id) == nil then
			continue
		end
		if not AbilityService.MeetsConditions(sim, f, ability, target) then
			continue
		end
		local distance = candidate.Distance - (target.Radius - 2)
		local score = ability.Weight * (0.5 + 0.5 * math.min(candidate.Score, 2.2))
		local aim: vector? = nil
		local hits = 1

		-- Valeur : dégâts attendus, coup fatal
		local expected = DamageService.Estimate(sim, f, target, ability.ExpectedPower)
		score *= 0.82 + 0.4 * math.min(1, expected / (target.MaxHealth * 0.22))
		if expected * 0.9 >= target.Health then
			score *= 1.22
		end

		-- Attaques de zone : chercher les regroupements
		if ability.IsArea and ability.Radius > 0 and ability.Def.Target == "Enemy" then
			local origin = f.Pos
			local lead = if ability.IsMelee then 0 else math.min(0.8, ability.ImpactAt * 0.5) * f.Skill
			local center, count = TargetingService.BestCluster(sim, f, origin, ability.MaxRange, ability.Radius, lead)
			hits = math.max(1, count)
			if center and count > 0 then
				aim = center
			end
			score *= 0.82 + (0.26 + f.ClusterBonus * 0.4) * hits
		end

		-- Portée
		local inRange = distance <= ability.MaxRange and distance >= ability.MinRange - 0.5
		if distance > ability.MaxRange then
			score *= math.max(0.45, 1 - (distance - ability.MaxRange) / 62)
		elseif distance < ability.MinRange - 0.5 then
			score *= if ability.IsMelee then 0.25 else 0.55
		end

		-- Moment opportun
		local disabled = remainingDisable(sim, target)
		local arrival = ability.ImpactAt + math.max(0, distance - ability.MaxRange) / math.max(8, f.BaseSpeed * 1.2)
		if disabled > arrival * 0.85 then
			score *= 1.32
			local opening = TeamCoordination.GetOpening(sim, f.Team, target.Id)
			if opening and opening.SourceId ~= f.Id then
				score *= 1 + 0.25 * f.Traits.Teamwork
			end
		end
		local enemyAction = target.Action
		if enemyAction then
			local enemyAbility = enemyAction.Ability
			if enemyAction.Clock >= enemyAbility.LastStepAt then
				score *= 1.18 -- punir une récupération
			elseif enemyAction.Clock < enemyAbility.ImpactAt then
				-- Interrompre une préparation longue, si l'on peut arriver à temps
				local left = (enemyAbility.ImpactAt - enemyAction.Clock) / enemyAction.Rate
				if left > arrival and enemyAbility.Def.Windup >= 0.5 and (ability.Controls or ability.Reaction ~= "Flinch") then
					score *= if enemyAbility.IsUltimate then 1.45 else 1.25
				end
			end
		end
		if enemyAction and ability.ThreatKind == "Projectile" and ability.ExpectedPower > 0.9 and enemyAction.TargetId == f.Id
			and enemyAction.Ability.ThreatKind == "Projectile" and enemyAction.Ability.ExpectedPower > 0.9
			and enemyAction.Clock < enemyAction.Ability.ImpactAt then
			score *= 1.2 + 0.35 * f.Traits.Flair -- duel de puissance : répondre à la charge par la charge
		end
		if target.State == "Guard" then
			score *= if ability.Kind == "Heavy" or ability.IsArea then 1.05 else 0.7
		end
		if target.Mods.Invulnerable or target.InvulnerableUntil > sim.Now + arrival then
			score *= 0.35
		end
		if ability.Controls and target.Mods.Unstoppable then
			score *= 0.6
		end

		-- Sécurité : pas de longue incantation avec un ennemi au contact
		if ability.SafeDistance > 0 and ctx.NearestDistance < ability.SafeDistance then
			score *= math.max(0.3, ctx.NearestDistance / ability.SafeDistance)
		end

		-- Synergie disponible sur cette cible
		local _, synergy = SynergyService.Evaluate(sim, f, target, ability, nil)
		if synergy then
			score *= 1 + synergy.Bonus * (1.2 + f.Traits.Teamwork)
		end
		if f.CounterUntil > sim.Now and ability.IsMelee and inRange then
			score *= 1.4
		end

		if ability.IsUltimate then
			score = ultimateScore(sim, f, ctx, ability, target, hits)
			if score <= 0 then
				continue
			end
			if ability.SafeDistance > 0 and ctx.NearestDistance < ability.SafeDistance then
				score *= 0.55
			end
		else
			-- Rythme et variété
			score *= 0.72 + 0.38 * ctx.Aggression
			score *= 1 - 0.42 * brain.Fatigue
			if brain.LastSlot == ability.Slot then
				score *= 0.84
			end
			local last = brain.Uses[ability.Slot]
			if ability.Kind ~= "Basic" and (not last or sim.Now - last > 12) then
				score *= 1.1
			end
		end

		-- Mêlée trop encombrée
		if ability.IsMelee and not TeamCoordination.HasRoom(sim, f, target.Id) then
			score *= 0.4
		end
		if ability.IsMelee and f.PreferredRange < 12 then
			score *= f.Weights.Engage or 1
		end

		table.insert(options, {
			Kind = if inRange then "Cast" else "Engage",
			Score = score, Ability = ability, Target = target, Aim = aim, Now = inRange,
		})
	end
end

---------------------------------------------------------------------------------------------------
-- Notation des capacités de soutien et défensives
---------------------------------------------------------------------------------------------------
local function considerAlly(sim: Sim, f: Fighter, ctx: Context, ability: Ability, options: { Option })
	local weight = ability.Weight * (0.55 + 0.45 * f.Traits.Teamwork) * (f.Weights.Support or 1)
	for _, ally in sim.Teams[f.Team].Members do
		if not ally.Alive or ally.PendingDeath then
			continue
		end
		local distance = Vec.distance2D(f.Pos, ally.Pos)
		if distance < ability.MinRange then
			continue
		end
		local health = ally.Health / ally.MaxHealth
		local missing = 1 - health
		local danger = ctx.Dangers[ally.Id] or 0
		local score = 0
		if ability.HealPower > 0 then
			local amount = ability.HealPower * f.Attack * f.Mods.Attack * sim.Scale * (1 - ally.HealFatigue)
			if ability.Tags.ZoneHeal then
				-- Zone : compter tous les alliés blessés à proximité
				local total = 0
				for _, other in sim.Teams[f.Team].Members do
					if other.Alive and Vec.distance2D(other.Pos, ally.Pos) < 11 then
						total += 1 - other.Health / other.MaxHealth
					end
				end
				score = 0.25 + total * 0.75
				if missing < 0.15 then
					score *= 0.4
				end
			elseif missing > 0.12 then
				local useful = math.min(1, missing * ally.MaxHealth / math.max(1, amount))
				score = (0.3 + 1.15 * missing + 0.35 * danger) * (0.55 + 0.45 * useful)
				if health < 0.32 then
					score += 0.55
				end
			end
		elseif ability.ShieldPower > 0 then
			if DamageService.ShieldTotal(ally) < ally.MaxHealth * 0.08 then
				score = danger * 0.95 + (if health < 0.35 then 0.3 else 0)
				if ability.Tags.Protect and ally == f then
					score = 0
				end
			end
		elseif ability.Tags.Buff then
			if StatusEffectService.Get(ally, "AttackUp") == nil or ally.RoleSet.Attacker then
				local engaged = ally.Action ~= nil or ally.Brain.Goal.Kind == "Engage"
				score = 0.42 + (if engaged then 0.3 else 0) + 0.12 * #ctx.Allies
				if ally.Ultimate >= 95 then
					score += 0.3
				end
				score *= 0.6 + 0.4 * math.min(1.3, ally.Attack / 100)
				if ally == f then
					score *= 0.55
				end
			end
		end
		if score > 0 then
			score *= weight
			local inRange = distance <= ability.MaxRange
			if not inRange then
				score *= 0.8
			end
			table.insert(options, { Kind = if inRange then "Cast" else "Support", Score = score, Ability = ability, Target = ally, Ally = ally, Now = inRange })
		end
	end
end

local function considerSelf(sim: Sim, f: Fighter, ctx: Context, ability: Ability, options: { Option })
	if not AbilityService.MeetsConditions(sim, f, ability, nil) then
		return
	end
	local tags = ability.Tags
	local fragileDanger = 0
	for _, ally in ctx.Allies do
		if Vec.distance2D(ally.Pos, f.Pos) < 26 then
			fragileDanger = math.max(fragileDanger, (ctx.Dangers[ally.Id] or 0) * (0.5 + 0.5 * ally.Fragility))
		end
	end
	local own = ctx.Dangers[f.Id] or 0
	local score = 0
	if ability.IsUltimate then
		local hits = AbilityService.CountEnemiesWithin(sim, f, f.Pos, if ability.Radius > 0 then ability.Radius else 40)
		score = ultimateScore(sim, f, ctx, ability, nil, hits)
	elseif tags.Peel then
		local near = AbilityService.CountEnemiesWithin(sim, f, f.Pos, 9.5)
		score = (0.45 + 0.42 * near + 0.3 * ctx.Pressure) * (0.65 + 0.5 * f.Fragility)
	elseif tags.Escape then
		score = ctx.Caution * (0.35 + 0.38 * ctx.Pressure) + (1 - ctx.Health) * 0.55
		if f.RoleSet.Assassin then
			score += f.Brain.Fatigue * 0.45 -- frapper puis disparaître
		end
	elseif tags.Taunt then
		local near = AbilityService.CountEnemiesWithin(sim, f, f.Pos, 19)
		score = 0.25 + 0.75 * fragileDanger * f.Traits.Teamwork + 0.14 * near
	elseif tags.Protect or tags.Shield then
		score = 0.1 + fragileDanger * 0.8 * f.Traits.Teamwork + own * 0.4
	end
	if score > 0 then
		table.insert(options, { Kind = "Cast", Score = score * ability.Weight, Ability = ability, Now = true })
	end
end

---------------------------------------------------------------------------------------------------
-- Comportements de déplacement
---------------------------------------------------------------------------------------------------

--[[
	Position tactique : plusieurs points autour du mob sont comparés (distance de confort,
	éloignement des ennemis, proximité des alliés, bord de l'arène, zones dangereuses).
]]
local function tacticalPoint(sim: Sim, f: Fighter, ctx: Context, target: Fighter?): (vector, number)
	local best, bestScore = f.Pos, -math.huge
	local here = 0
	for index = 0, 14 do
		local point = f.Pos
		if index > 0 then
			local radius = if index % 2 == 0 then sim.Rng:Range(7, 11) else sim.Rng:Range(13, 19)
			point = f.Pos + Vec.forward(index / 14 * math.pi * 2 + sim.Rng:Range(-0.2, 0.2)) * radius
		end
		local edge = Arena.EdgeDistance(sim.Arena, point)
		if edge < 2 then
			continue
		end
		local score = math.min(edge, 9) * 0.05
		for _, enemy in sim.Teams[3 - f.Team].Members do
			if enemy.Alive and not enemy.Mods.Stealth then
				local distance = Vec.distance2D(point, enemy.Pos)
				if distance < f.SafeDistance then
					score -= (1 - distance / f.SafeDistance) * 1.5
				end
				local off = Vec.segmentDistance2D(enemy.Pos, f.Pos, point)
				if index > 0 and off < 5 then
					score -= 0.6
				end
			end
		end
		if target then
			local gap = math.abs(Vec.distance2D(point, target.Pos) - f.PreferredRange)
			score += 0.9 * (1 - math.min(1, gap / 22))
			if Arena.Blocked(sim.Arena, point, target.Pos, 1) then
				score -= 0.6
			end
		end
		for _, ally in ctx.Allies do
			local distance = Vec.distance2D(point, ally.Pos)
			if distance < 8 then
				score -= 0.45 * (1 - distance / 8) -- ne pas s'agglutiner
			elseif distance > 34 then
				score -= 0.3 * f.Traits.Teamwork
			end
			if ally.RoleSet.Tank and ctx.Nearest then
				-- Rester derrière le tank
				local off, t = Vec.segmentDistance2D(ally.Pos, ctx.Nearest.Pos, point)
				if off < 7 and t > 0.1 and t < 0.9 then
					score += 0.28
				end
			end
		end
		if ZoneService.HazardAt(sim, f.Team, point, 1.5) then
			score -= 1.1
		end
		for _, area in sim.Pending do
			if area.Team ~= f.Team and Vec.distance2D(point, area.Pos) < area.Radius + 2 then
				score -= 1.6
			end
		end
		for _, zone in sim.Zones do
			if zone.Team == f.Team and zone.Step.Ally and Vec.distance2D(point, zone.Pos) < zone.Radius then
				score += 0.7 * (1 - ctx.Health)
			end
		end
		score += sim.Rng:Range(0, 0.22)
		if index == 0 then
			here = score
		end
		if score > bestScore then
			best, bestScore = point, score
		end
	end
	return best, bestScore - here
end

local function considerMovement(sim: Sim, f: Fighter, ctx: Context, options: { Option })
	local brain = f.Brain
	local main = ctx.Targets[1]
	local ranged = f.PreferredRange > 12
	local target = if main then main.Fighter else nil

	-- Observation : tourner autour de l'adversaire, reprendre son souffle, guetter une ouverture
	if target then
		local score = 0.34 + 0.55 * brain.Fatigue + 0.2 * ctx.Caution - 0.14 * ctx.Aggression - 0.1 * ctx.Impatience
		if f.RoleSet.Tank then
			score += 0.04
		end
		table.insert(options, { Kind = "Observe", Score = score * (f.Weights.Observe or 1), Target = target })
	end

	-- Repositionnement (rôles à distance surtout)
	if ranged then
		local tooClose = math.clamp(1 - ctx.NearestDistance / math.max(1, f.SafeDistance), 0, 1)
		local offRange = if main then math.clamp(math.abs(main.Distance - f.PreferredRange) / 26, 0, 1) else 0
		local score = 0.3 + 0.85 * tooClose + 0.42 * offRange + 0.2 * brain.Fatigue
		if ZoneService.HazardAt(sim, f.Team, f.Pos, 0.5) then
			score += 0.55
		end
		table.insert(options, { Kind = "Reposition", Score = score * (f.Weights.Reposition or 1), Target = target })
	end

	-- Retraite temporaire : blessé et sous pression, ou après une attaque risquée (assassins)
	if ctx.Nearest and ctx.NearestDistance < 24 then
		local score = ctx.Caution * (0.55 * ctx.Pressure * (1 - ctx.Health) + 0.32 * (1 - ctx.Health))
		if f.RoleSet.Assassin and brain.Fatigue > 0.45 then
			score += 0.42 * ctx.Caution + 0.2 * brain.Fatigue
		end
		if sim.Now < brain.RetreatUntil then
			score *= 0.35 -- on ne fuit pas en boucle
		end
		if ctx.EnemiesAlive == 1 and #ctx.Allies == 0 then
			score *= 0.55 -- dernier duel : on va au bout
		end
		table.insert(options, { Kind = "Retreat", Score = score * (f.Weights.Retreat or 1), Target = ctx.Nearest })
	end

	-- Protection d'un allié menacé
	local protect = (f.Weights.Protect or 1) * f.Traits.Teamwork * (if f.RoleSet.Tank then 1 else 0.42)
	if protect > 0.25 then
		for _, ally in ctx.Allies do
			local danger = ctx.Dangers[ally.Id] or 0
			if danger > 0.45 and ally.Fragility > f.Fragility then
				-- L'agresseur le plus proche de l'allié
				local aggressor: Fighter?, aggressorDistance = nil, 30
				for _, enemy in sim.Teams[3 - f.Team].Members do
					if enemy.Alive and not enemy.Untargetable and not TeamCoordination.PeelTaken(sim, f, enemy.Id) then
						local distance = Vec.distance2D(enemy.Pos, ally.Pos)
						local aiming = enemy.Brain.TargetId == ally.Id
						if aiming and distance < aggressorDistance then
							aggressor, aggressorDistance = enemy, distance
						end
					end
				end
				local reach = Vec.distance2D(f.Pos, ally.Pos)
				if aggressor and reach < 40 then
					local score = protect * (0.25 + 0.8 * math.min(1.2, danger)) * (1 - reach / 75)
					table.insert(options, { Kind = "Protect", Score = score, Ally = ally, Target = aggressor })
				end
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Choix et engagement
---------------------------------------------------------------------------------------------------
local function choose(sim: Sim, options: { Option }): Option?
	table.sort(options, function(a: Option, b: Option)
		return a.Score > b.Score
	end)
	local best = options[1]
	if not best then
		return nil
	end
	local total = 0
	local weights = {}
	for index = 1, math.min(5, #options) do
		local weight = math.exp((options[index].Score - best.Score) / AI.Temperature)
		weights[index] = weight
		total += weight
	end
	local roll = sim.Rng:Next() * total
	for index, weight in weights do
		roll -= weight
		if roll <= 0 then
			return options[index]
		end
	end
	return best
end

local function beginEngage(sim: Sim, f: Fighter, target: Fighter, ability: Ability?)
	local brain = f.Brain
	local distance = Vec.distance2D(f.Pos, target.Pos)
	setTarget(sim, f, target)
	setGoal(sim, f, "Engage", 1.6, target, nil, ability)
	StateMachine.Set(sim, f, "Approach")
	if sim.Now >= brain.SideUntil then
		brain.Side = chooseSide(sim, f, target)
		brain.SideUntil = sim.Now + sim.Rng:Range(2, 4)
	end
	local stop = if ability then math.max(4.4, math.min(ability.MaxRange * 0.72, ability.MaxRange - 1)) else f.PreferredRange
	local flank = 0.12 * (f.Weights.Flank or 1) + (if f.RoleSet.Assassin then 0.5 else 0)
	if ability and ability.IsMelee and sim.Rng:Chance(flank) and target.Action == nil then
		MovementController.Behind(f, target.Id, 4.4, 1.28, brain.Side)
	else
		local curve = sim.Rng:Range(0, 0.35 + 0.55 * f.Traits.Flair)
		MovementController.ToFighter(f, target.Id, stop, 1.18, brain.Side, curve)
	end

	-- Entrée éclair : ruée vers la cible pour fermer la distance
	if ability and ability.IsMelee and MovementController.CanUseMobility(sim, f) then
		local reach = ability.MaxRange * 0.8
		local gap = distance - reach
		local opening = TeamCoordination.GetOpening(sim, f.Team, target.Id)
		local eager = (0.16 + 0.4 * f.Traits.Flair) * (if opening then 2 else 1)
		if gap > 4 and gap < f.Mobility.Distance * 1.3 and sim.Rng:Chance(eager) then
			local dir = Vec.direction2D(f.Pos, target.Pos)
			if f.Mobility.Style ~= "Blink" then
				dir = Vec.rotateY(dir, brain.Side * sim.Rng:Range(0, 0.3))
			end
			MovementController.Mobility(sim, f, dir, math.min(gap, f.Mobility.Distance), "Approach", 0)
		end
	end
end

local function beginObserve(sim: Sim, f: Fighter, target: Fighter)
	local brain = f.Brain
	setTarget(sim, f, target)
	local duration = sim.Rng:Range(0.45, 1.05)
	setGoal(sim, f, "Observe", duration, target)
	StateMachine.Set(sim, f, "Observe")
	-- Alterner pas de côté, pauses et changements de sens : jamais de ronde interminable.
	local radius = f.PreferredRange + sim.Rng:Range(6, 11)
	if f.PreferredRange > 12 then
		radius = f.PreferredRange
	end
	if sim.Now >= brain.SideUntil or math.abs(brain.OrbitDrift) > 1.7 then
		brain.Side = if math.abs(brain.OrbitDrift) > 1.7 then -brain.Side else chooseSide(sim, f, target)
		brain.OrbitDrift = 0
		brain.SideUntil = sim.Now + sim.Rng:Range(1.2, 2.6)
	end
	if sim.Rng:Chance(0.22) and math.abs(Vec.distance2D(f.Pos, target.Pos) - radius) < 5 then
		MovementController.Hold(f)
	else
		MovementController.Orbit(f, target.Id, radius, sim.Rng:Range(0.36, 0.62), brain.Side)
	end
	-- Prendre du champ après un échange : bond en arrière
	if brain.Fatigue > 0.5 and Vec.distance2D(f.Pos, target.Pos) < 9 and MovementController.CanUseMobility(sim, f)
		and sim.Rng:Chance(0.22 + 0.35 * f.Traits.Flair) then
		local away = Vec.direction2D(target.Pos, f.Pos)
		local dir = MovementController.SafestDirection(sim, f, f.Mobility.Distance, away, math.rad(55))
		MovementController.Mobility(sim, f, dir, f.Mobility.Distance * 0.85, "Retreat", 0)
	end
end

local function commit(sim: Sim, f: Fighter, ctx: Context, option: Option)
	local brain = f.Brain
	local kind = option.Kind
	local target = option.Target
	if kind == "Cast" and option.Ability then
		if launch(sim, f, option.Ability, target, option.Aim) then
			return
		end
		kind = if target and target.Team ~= f.Team then "Engage" else "Observe"
	end
	if kind == "Engage" and target then
		beginEngage(sim, f, target, option.Ability)
	elseif kind == "Support" and option.Ally then
		setGoal(sim, f, "Support", 1.2, nil, option.Ally, option.Ability)
		StateMachine.Set(sim, f, "Move")
		MovementController.ToFighter(f, option.Ally.Id, (option.Ability :: Ability).MaxRange * 0.8, 1.15, brain.Side, 0.2)
	elseif kind == "Observe" and target and target.Team ~= f.Team then
		beginObserve(sim, f, target)
	elseif kind == "Reposition" then
		if target then
			setTarget(sim, f, target)
		end
		local point, gain = tacticalPoint(sim, f, ctx, target)
		setGoal(sim, f, "Reposition", sim.Rng:Range(0.45, 0.9), target)
		StateMachine.Set(sim, f, "Reposition")
		if gain > 0.05 then
			MovementController.ToPoint(f, point, if ctx.NearestDistance < f.SafeDistance then 1.12 else 0.85)
			if ctx.NearestDistance < 11 and MovementController.CanUseMobility(sim, f) and sim.Rng:Chance(0.35 + 0.4 * f.Traits.Dodge) then
				MovementController.Mobility(sim, f, Vec.direction2D(f.Pos, point), f.Mobility.Distance, "Retreat", 0)
			end
		elseif target then
			MovementController.Orbit(f, target.Id, f.PreferredRange, 0.45, brain.Side)
		end
	elseif kind == "Retreat" and target then
		brain.RetreatUntil = sim.Now + 6
		local away = Vec.direction2D(target.Pos, f.Pos)
		local dir = MovementController.SafestDirection(sim, f, 18, away, math.rad(100))
		setGoal(sim, f, "Retreat", sim.Rng:Range(0.8, 1.4), target)
		StateMachine.Set(sim, f, "Retreat")
		f.FaceId = target.Id
		MovementController.ToPoint(f, f.Pos + dir * 20, 1.15)
		if MovementController.CanUseMobility(sim, f) and ctx.NearestDistance < 13 then
			MovementController.Mobility(sim, f, dir, f.Mobility.Distance, "Retreat", 0)
		end
	elseif kind == "Protect" and option.Ally and target then
		TeamCoordination.ClaimPeel(sim, f, target.Id, option.Ally.Id, 1.5)
		setTarget(sim, f, target)
		setGoal(sim, f, "Protect", sim.Rng:Range(0.7, 1.2), target, option.Ally)
		StateMachine.Set(sim, f, "Protect")
		MovementController.Interpose(f, target.Id, option.Ally.Id, 4.8, 1.3)
	end
end

local function deliberate(sim: Sim, f: Fighter)
	local ctx = buildContext(sim, f)
	if #ctx.Targets == 0 then
		StateMachine.Set(sim, f, "Observe")
		MovementController.Hold(f)
		return
	end
	local options: { Option } = {}
	for _, ability in f.Abilities do
		if AbilityService.IsReady(sim, f, ability) then
			local targetKind = ability.Def.Target
			if targetKind == "Enemy" then
				considerOffense(sim, f, ctx, ability, options)
			elseif targetKind == "Ally" then
				considerAlly(sim, f, ctx, ability, options)
			else
				considerSelf(sim, f, ctx, ability, options)
			end
		end
	end
	considerMovement(sim, f, ctx, options)

	-- Constance : l'objectif en cours garde un léger avantage.
	local goal = f.Brain.Goal
	for _, option in options do
		if option.Kind == goal.Kind and option.Target and option.Target.Id == goal.TargetId then
			option.Score += 0.07
		end
	end
	local choice = choose(sim, options)
	if choice then
		commit(sim, f, ctx, choice)
	end
end

---------------------------------------------------------------------------------------------------
-- Réflexes
---------------------------------------------------------------------------------------------------
local function pickWeighted(sim: Sim, weights: { { Kind: string, Weight: number, Ability: Ability? } }): (string, Ability?)
	local total = 0
	for _, entry in weights do
		total += entry.Weight
	end
	local roll = sim.Rng:Next() * total
	for _, entry in weights do
		roll -= entry.Weight
		if roll <= 0 then
			return entry.Kind, entry.Ability
		end
	end
	return "Ignore", nil
end

-- Attaque capable de rencontrer celle de l'adversaire au moment de l'impact.
local function clashAbility(sim: Sim, f: Fighter, source: Fighter, timeLeft: number): Ability?
	local distance = Vec.distance2D(f.Pos, source.Pos)
	local best: Ability?, bestPower = nil, 0
	for _, ability in f.Abilities do
		if ability.IsMelee and ability.Def.Target == "Enemy" and not ability.IsUltimate and AbilityService.IsReady(sim, f, ability)
			and AbilityService.MeetsConditions(sim, f, ability, source) then
			local fits = ability.ImpactAt <= timeLeft + 0.12
			local reach = distance <= math.max(ability.MaxRange, 13) + timeLeft * 20 and distance >= ability.MinRange * 0.6
			if fits and reach and ability.ExpectedPower > bestPower then
				best, bestPower = ability, ability.ExpectedPower
			end
		end
	end
	return best
end

-- Prochain coup d'un enchaînement déjà commencé (ou l'impact annoncé s'il n'a pas encore eu lieu).
local function nextImpact(sim: Sim, threat: SimTypes.Threat, source: Fighter): number
	local action = source.Action
	if threat.ImpactAt >= sim.Now or not action or action.ThreatId ~= threat.Id then
		return threat.ImpactAt
	end
	local steps = action.Ability.Def.Steps
	for index = action.NextStep, #steps do
		if steps[index].Hit then
			return sim.Now + (steps[index].At - action.Clock) / action.Rate
		end
	end
	return threat.ImpactAt
end

-- Projectile puissant capable d'intercepter celui de l'adversaire en plein vol.
local function counterFire(sim: Sim, f: Fighter, source: Fighter, timeLeft: number): Ability?
	for _, ability in f.Abilities do
		if ability.ThreatKind == "Projectile" and ability.Def.Target == "Enemy" and not ability.IsUltimate
			and ability.ImpactAt < timeLeft - 0.08 and AbilityService.IsReady(sim, f, ability) then
			for _, step in ability.Def.Steps do
				if (step.Clash or 1) >= 1.1 and Vec.distance2D(f.Pos, source.Pos) <= ability.MaxRange + 6 then
					return ability
				end
			end
		end
	end
	return nil
end

local function interceptFor(sim: Sim, f: Fighter, threat: SimTypes.Threat, ally: Fighter, timeLeft: number): boolean
	local source = sim.Fighters[threat.SourceId]
	local danger = TeamCoordination.Danger(sim, ally)
	local lethal = DamageService.Estimate(sim, source, ally, threat.Power) >= ally.Health * 0.9
	-- Capacité de sauvetage (bouclier express, ruée protectrice)
	for _, ability in f.Abilities do
		if ability.Tags.Save and AbilityService.IsReady(sim, f, ability) then
			local distance = Vec.distance2D(f.Pos, ally.Pos)
			local need = (if lethal then 0.75 else 0) + danger * 0.35 * f.Traits.Teamwork
			if distance >= ability.MinRange and distance <= ability.MaxRange and sim.Rng:Chance(need) then
				return launch(sim, f, ability, ally)
			end
		end
	end
	if threat.Kind == "Area" or threat.Kind == "Barrage" or not f.RoleSet.Tank then
		return false
	end
	-- Interposition physique
	local spot = ally.Pos + Vec.direction2D(ally.Pos, source.Pos) * 4.6
	local gap = Vec.distance2D(f.Pos, spot)
	local will = f.Traits.Teamwork * (0.35 + 0.5 * danger) * (f.Weights.Protect or 1)
	if gap < 26 and sim.Rng:Chance(will) then
		setGoal(sim, f, "Protect", 0.9, source, ally)
		StateMachine.Set(sim, f, "Protect")
		setTarget(sim, f, source)
		MovementController.Interpose(f, source.Id, ally.Id, 4.6, 1.35)
		if gap > 5 and MovementController.CanUseMobility(sim, f) and timeLeft < gap / (f.BaseSpeed * 1.2) then
			MovementController.Mobility(sim, f, Vec.direction2D(f.Pos, spot), math.min(gap, f.Mobility.Distance * 1.25), "Protect", 0)
		end
		return true
	end
	return false
end

local function react(sim: Sim, f: Fighter, threat: SimTypes.Threat): boolean
	local source = sim.Fighters[threat.SourceId]
	local brain, traits = f.Brain, f.Traits
	local impactAt = nextImpact(sim, threat, source)
	local timeLeft = impactAt - sim.Now
	local lasting = threat.Kind == "Barrage" or threat.Kind == "Projectile"
	if timeLeft < 0 and not lasting then
		return false -- le coup est déjà passé
	end
	local inArea = threat.Radius > 0 and Vec.distance2D(f.Pos, threat.Pos) < threat.Radius + f.Radius * 0.6
	local mine = threat.TargetId == f.Id or inArea
	if not mine then
		local ally = sim.Fighters[threat.TargetId]
		if ally and ally.Team == f.Team and ally.Alive and f.Action == nil then
			return interceptFor(sim, f, threat, ally, timeLeft)
		end
		return false
	end

	local power = math.min(threat.Power, 2.5)
	local health = f.Health / f.MaxHealth
	local weights: { { Kind: string, Weight: number, Ability: Ability? } } = {}
	local function add(kind: string, weight: number, ability: Ability?)
		if weight > 0 then
			table.insert(weights, { Kind = kind, Weight = weight, Ability = ability })
		end
	end

	local action = f.Action
	local casting = action ~= nil and action.Clock < action.Ability.LastStepAt
	add("Ignore", 0.3 + (if power < 0.7 then 0.35 else 0) + (if f.MaxPoise >= 55 then 0.15 else 0) + (if casting then 0.5 else 0))

	if casting then
		-- Abandonner sa propre préparation pour survivre (jamais un ultime déjà lancé)
		local current = action :: SimTypes.Action
		local abort = current.Clock < current.Ability.ImpactAt and current.Ability.ArmorLevel == 0 and not current.Ability.IsUltimate
		if not abort or power < 0.75 then
			return false
		end
	end

	local canDash = sim.Now >= f.MobilityReadyAt and not f.Mods.CannotMove and f.Motion == nil
	if threat.Kind == "Area" then
		local escape = threat.Radius + f.Radius - Vec.distance2D(f.Pos, threat.Pos)
		if escape / (f.BaseSpeed * f.Mods.Speed) < timeLeft - 0.1 and not f.Mods.CannotMove then
			add("Evade", 1.15)
		elseif canDash and escape < f.Mobility.Distance then
			add("DodgeNow", 0.5 + traits.Dodge)
		end
	else
		if canDash and timeLeft > 0.03 then
			add("Dodge", traits.Dodge * (0.3 + 0.6 * power) * (1.25 - 0.35 * health))
		end
		if sim.Now >= f.StepReadyAt and not f.Mods.CannotMove and f.Motion == nil and timeLeft > 0.02
			and (threat.Kind == "Melee" or threat.Kind == "Projectile" or threat.Kind == "Charge") then
			add("Step", traits.Dodge * (if power < 1.2 then 1.15 else 0.7))
		end
		if threat.Kind == "Projectile" and power >= 0.75 and not casting then
			local answer = counterFire(sim, f, source, timeLeft)
			if answer then
				add("Counterfire", 0.9 + traits.Flair, answer)
			end
		end
		if f.Guard > 25 and not threat.Unblockable and threat.Kind ~= "Barrage" and not casting then
			local facing = Vec.facingError(f.Pos, f.Yaw, source.Pos)
			if facing < math.rad(130) then
				add("Guard", traits.Guard * (0.5 + 0.35 * power))
			end
		end
		if (threat.Kind == "Melee" or threat.Kind == "Charge") and not casting and health > 0.18 then
			local ability = clashAbility(sim, f, source, timeLeft)
			if ability then
				add("Clash", traits.Aggression * (0.25 + 0.55 * traits.Flair) * (0.5 + 0.6 * health), ability)
			end
		end
	end
	if not casting then
		for _, ability in f.Abilities do
			if ability.Tags.Escape and AbilityService.IsReady(sim, f, ability) and AbilityService.MeetsConditions(sim, f, ability, nil) then
				add("Escape", traits.Caution * 0.35 * power, ability)
			end
		end
	end

	local kind, ability = pickWeighted(sim, weights)
	if kind == "Ignore" then
		return false
	end
	if casting then
		ActionControl.Interrupt(sim, f)
	end
	if kind == "Dodge" then
		-- Esquive au dernier moment, avec une erreur d'appréciation propre au mob
		local ideal = sim.Rng:Range(0.07, 0.17) + (1 - f.Skill) * sim.Rng:Range(-0.12, 0.1)
		brain.Planned = { Kind = "Dodge", At = math.max(sim.Now, impactAt - ideal), ThreatId = threat.Id, TargetId = source.Id }
		f.FaceId = source.Id
	elseif kind == "Step" then
		local ideal = sim.Rng:Range(0.05, 0.14) + (1 - f.Skill) * sim.Rng:Range(-0.12, 0.1)
		brain.Planned = { Kind = "Step", At = math.max(sim.Now, impactAt - ideal), ThreatId = threat.Id, TargetId = source.Id }
		f.FaceId = source.Id
	elseif kind == "Counterfire" and ability then
		return launch(sim, f, ability, source)
	elseif kind == "DodgeNow" then
		brain.Planned = { Kind = "Dodge", At = sim.Now, ThreatId = threat.Id, TargetId = source.Id }
	elseif kind == "Guard" then
		local ideal = sim.Rng:Range(0.05, 0.4)
		brain.Planned = { Kind = "Guard", At = math.max(sim.Now, impactAt - ideal), ThreatId = threat.Id, TargetId = source.Id }
		f.FaceId = source.Id
	elseif kind == "Clash" and ability then
		brain.Planned = {
			Kind = "Clash", At = math.max(sim.Now, impactAt - ability.ImpactAt / f.Mods.ActionSpeed), ThreatId = threat.Id,
			Ability = ability, TargetId = source.Id,
		}
		f.FaceId = source.Id
	elseif kind == "Escape" and ability then
		return launch(sim, f, ability, nil)
	elseif kind == "Evade" then
		local away = Vec.direction2D(threat.Pos, f.Pos, Vec.forward(f.Yaw))
		local distance = threat.Radius + f.Radius + 4 - Vec.distance2D(f.Pos, threat.Pos)
		local dir = MovementController.SafestDirection(sim, f, distance, away, math.rad(75))
		setGoal(sim, f, "Evade", math.min(1, timeLeft + 0.1), nil)
		StateMachine.Set(sim, f, "Move")
		f.FaceId = 0
		MovementController.ToPoint(f, f.Pos + dir * (distance + 3), 1.3)
	end
	return true
end

local function respond(sim: Sim, f: Fighter): boolean
	local brain = f.Brain
	for id, at in brain.Noticed do
		if sim.Now >= at and not brain.Handled[id] then
			local threat = sim.Threats[id]
			if threat and sim.Fighters[threat.SourceId].Alive then
				brain.Handled[id] = true
				if react(sim, f, threat) then
					return true
				end
			else
				brain.Noticed[id] = nil
			end
		end
	end
	return false
end

-- Exécute une réaction planifiée à l'instant prévu.
local function runPlanned(sim: Sim, f: Fighter)
	local brain = f.Brain
	local planned = brain.Planned
	if not planned or sim.Now < planned.At then
		return
	end
	brain.Planned = nil
	if StateMachine.IsDisabled(f) or f.Motion then
		return
	end
	local source = sim.Fighters[planned.TargetId]
	if planned.Kind == "Dodge" then
		if sim.Now < f.MobilityReadyAt or f.Mods.CannotMove then
			return
		end
		if f.Action then
			ActionControl.End(sim, f, ActionControl.Reasons.Cancelled)
		end
		local toSource = Vec.direction2D(f.Pos, source.Pos, Vec.forward(f.Yaw))
		local threat = sim.Threats[planned.ThreatId]
		local dir: vector
		if threat and threat.Kind == "Area" then
			dir = MovementController.SafestDirection(sim, f, f.Mobility.Distance, Vec.direction2D(threat.Pos, f.Pos, toSource * -1), math.rad(80))
		else
			-- Pas de côté de préférence ; les fonceurs passent parfois derrière l'attaquant.
			local side = chooseSide(sim, f, source)
			local angle = sim.Rng:Range(1.25, 2.3)
			if f.Traits.Flair > 0.75 and f.PreferredRange < 12 and sim.Rng:Chance(0.35) then
				angle = sim.Rng:Range(0.5, 0.9)
			end
			dir = Vec.rotateY(toSource, side * angle)
			if Arena.EdgeDistance(sim.Arena, f.Pos + dir * f.Mobility.Distance) < 1 then
				dir = Vec.rotateY(toSource, -side * angle)
			end
		end
		clearGoal(f)
		MovementController.Mobility(sim, f, dir, f.Mobility.Distance * 0.9, "Dodge", 0.26)
		StateMachine.Set(sim, f, "Dodge", f.Mobility.Duration)
		brain.NextThink = sim.Now + f.Mobility.Duration + sim.Rng:Range(0.02, 0.1)
	elseif planned.Kind == "Step" then
		if sim.Now < f.StepReadyAt or f.Mods.CannotMove then
			return
		end
		if f.Action then
			ActionControl.End(sim, f, ActionControl.Reasons.Cancelled)
		end
		-- Glisser sur le côté, ou reculer juste hors de portée
		local toSource = Vec.direction2D(f.Pos, source.Pos, Vec.forward(f.Yaw))
		local side = chooseSide(sim, f, source)
		local dir = Vec.rotateY(toSource, side * (if sim.Rng:Chance(0.7) then sim.Rng:Range(1.15, 1.9) else sim.Rng:Range(2.4, 3.1)))
		if Arena.EdgeDistance(sim.Arena, f.Pos + dir * CombatConfig.Step.Distance) < 1 then
			dir = Vec.rotateY(toSource, -side * sim.Rng:Range(1.0, 1.7))
		end
		clearGoal(f)
		MovementController.Step(sim, f, dir)
		StateMachine.Set(sim, f, "Dodge", CombatConfig.Step.Duration)
		brain.NextThink = sim.Now + CombatConfig.Step.Duration + sim.Rng:Range(0, 0.08)
	elseif planned.Kind == "Guard" then
		if f.Action then
			return
		end
		clearGoal(f)
		MovementController.Hold(f)
		StateMachine.Set(sim, f, "Guard", sim.Rng:Range(0.5, 0.95))
		f.GuardSince = sim.Now
		brain.NextThink = sim.Now + 0.35
	elseif planned.Kind == "Clash" and planned.Ability and source.Alive then
		launch(sim, f, planned.Ability, source)
	end
end

---------------------------------------------------------------------------------------------------
-- Exécution de l'objectif courant (vérifiée à chaque pas : peu coûteux)
---------------------------------------------------------------------------------------------------
local function pursue(sim: Sim, f: Fighter)
	local goal = f.Brain.Goal
	if f.Action or f.Motion or StateMachine.IsDisabled(f) or f.State == "Guard" then
		return
	end
	local ability = goal.Ability
	if goal.Kind == "Engage" then
		local target = sim.Fighters[goal.TargetId]
		if not target or not target.Alive or target.Untargetable then
			clearGoal(f)
			f.Brain.NextThink = sim.Now
			return
		end
		if ability then
			local distance = Vec.distance2D(f.Pos, target.Pos) - (target.Radius - 2)
			if distance <= ability.MaxRange * 0.96 and distance >= ability.MinRange then
				local facing = Vec.facingError(f.Pos, f.Yaw, target.Pos)
				if facing < math.rad(75) and AbilityService.IsReady(sim, f, ability) then
					if not launch(sim, f, ability, target) then
						f.Brain.NextThink = math.min(f.Brain.NextThink, sim.Now + 0.05)
						goal.Ability = nil
					end
				end
			end
		end
	elseif goal.Kind == "Support" and ability then
		local ally = sim.Fighters[goal.AllyId]
		if not ally or not ally.Alive then
			clearGoal(f)
		elseif Vec.distance2D(f.Pos, ally.Pos) <= ability.MaxRange and AbilityService.IsReady(sim, f, ability) then
			launch(sim, f, ability, ally)
		end
	end
end

-- Enchaîne sur une autre capacité pendant la récupération, si le coup a porté.
local function tryChain(sim: Sim, f: Fighter, action: SimTypes.Action)
	local target = sim.Fighters[action.TargetId]
	if not target or not target.Alive or target.Team == f.Team or target.Untargetable then
		return
	end
	local distance = Vec.distance2D(f.Pos, target.Pos)
	for _, ability in f.Abilities do
		if ability.Def.Target == "Enemy" and AbilityService.CanStart(sim, f, ability) and AbilityService.IsReady(sim, f, ability)
			and distance <= ability.MaxRange and distance >= ability.MinRange
			and AbilityService.MeetsConditions(sim, f, ability, target) then
			local will = 0.3 + 0.35 * f.Traits.Flair + (if target.Airborne then 0.3 else 0)
			if sim.Rng:Chance(will * (1 - 0.35 * f.Brain.Fatigue)) then
				launch(sim, f, ability, target)
				return
			end
		end
	end
end

-- Un mob qui veut avancer mais n'avance pas change d'idée au lieu de pousser dans le vide.
local function watchStuck(sim: Sim, f: Fighter, dt: number)
	local brain = f.Brain
	local moving = f.Move.Mode ~= "Hold" and f.Action == nil and f.Motion == nil and not StateMachine.IsDisabled(f)
		and not f.Mods.CannotMove and (brain.Goal.Kind == "Engage" or brain.Goal.Kind == "Protect" or brain.Goal.Kind == "Support")
	local moved = Vec.distance2D(f.Pos, brain.LastPos)
	brain.LastPos = f.Pos
	if moving and moved < f.BaseSpeed * 0.12 * dt then
		brain.StuckFor += dt
		if brain.StuckFor > 0.45 then
			brain.StuckFor = 0
			brain.Side = -brain.Side
			brain.SideUntil = sim.Now + 1.5
			clearGoal(f)
			brain.NextThink = sim.Now
			f.Record.Unstuck = (f.Record.Unstuck or 0) + 1
		end
	else
		brain.StuckFor = 0
	end
end

function MobAI.Update(sim: Sim, f: Fighter, dt: number)
	if not f.Alive or f.PendingDeath then
		return
	end
	local brain = f.Brain
	if not f.Action then
		brain.Fatigue = math.max(0, brain.Fatigue - dt * 0.24)
	end
	if f.Move.Mode == "Orbit" and not f.Action and f.Move.Id ~= 0 then
		local center = sim.Fighters[f.Move.Id]
		local distance = math.max(6, Vec.distance2D(f.Pos, center.Pos))
		brain.OrbitDrift += Vec.length2D(f.Vel) * dt / distance * f.Move.Side
	end
	if f.State == "Guard" and sim.Now >= f.StateUntil then
		StateMachine.Set(sim, f, "Observe")
	elseif f.State == "Dodge" and f.Motion == nil then
		StateMachine.Set(sim, f, "Observe")
	end

	runPlanned(sim, f)
	watchStuck(sim, f, dt)
	pursue(sim, f)
	if sim.Now < brain.NextThink then
		return
	end
	brain.NextThink = sim.Now + sim.Rng:Range(AI.ThinkMin, AI.ThinkMax)

	if StateMachine.IsDisabled(f) or f.Motion then
		brain.NextThink = sim.Now + 0.07
		return
	end
	local action = f.Action
	if action then
		if respond(sim, f) then
			return
		end
		if action.Clock >= action.Ability.LastStepAt then
			tryChain(sim, f, action)
		end
		brain.NextThink = sim.Now + 0.07
		return
	end
	if respond(sim, f) then
		return
	end
	local planned = brain.Planned
	if planned and planned.At - sim.Now < 0.35 then
		return -- concentré sur la réaction à venir
	end
	if f.State == "Guard" and sim.Now < f.StateUntil and f.CounterUntil <= sim.Now then
		return
	end
	local goal = brain.Goal
	if goal.Kind == "Evade" and sim.Now < goal.Until then
		return
	end
	-- Laisse un objectif s'exécuter un minimum avant de le remettre en question.
	local commitTime = if goal.Kind == "Engage" then 0.45 elseif goal.Kind == "Retreat" then 0.6 elseif goal.Kind == "None" then 0 else 0.3
	if goal.Until > sim.Now and sim.Now - goal.Since < commitTime and f.CounterUntil <= sim.Now then
		return
	end
	deliberate(sim, f)
end

return MobAI
