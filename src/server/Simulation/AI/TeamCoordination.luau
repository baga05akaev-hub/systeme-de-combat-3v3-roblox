--!strict
--[[
	Mémoire partagée d'une équipe : ouvertures à exploiter, cible prioritaire, protections en
	cours et répartition des attaquants. Les mobs ne reçoivent jamais d'ordre : ils consultent
	ces informations au moment de décider.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CombatConfig = require(ReplicatedStorage.Combat3v3.Config.CombatConfig)
local Vec = require(ReplicatedStorage.Combat3v3.Util.Vec)
local SimTypes = require(script.Parent.Parent.SimTypes)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local TeamCoordination = {}

function TeamCoordination.new(id: number): SimTypes.Team
	return {
		Id = id,
		Members = {},
		Openings = {},
		UltimateLockUntil = 0,
		FocusId = 0,
		FocusUntil = 0,
		Peel = {},
	}
end

-- Signale à l'équipe de "source" que "victim" est vulnérable pendant un moment.
function TeamCoordination.Open(sim: Sim, victim: Fighter, source: Fighter, kind: string, duration: number)
	local team = sim.Teams[source.Team]
	local current = team.Openings[victim.Id]
	local until_ = sim.Now + duration
	if current and current.Until > until_ and current.Kind ~= "Airborne" then
		return
	end
	team.Openings[victim.Id] = { TargetId = victim.Id, Kind = kind, SourceId = source.Id, Until = until_ }
	-- Les alliés attentifs réagissent plus vite que leur rythme de décision normal.
	for _, ally in team.Members do
		if ally.Alive and ally ~= source and sim.Rng:Chance(0.35 + 0.6 * ally.Traits.Teamwork) then
			local delay = CombatConfig.AI.ReactionTime * sim.Rng:Range(0.35, 0.95)
			ally.Brain.NextThink = math.min(ally.Brain.NextThink, sim.Now + delay)
		end
	end
end

function TeamCoordination.GetOpening(sim: Sim, teamId: number, targetId: number): SimTypes.Opening?
	local opening = sim.Teams[teamId].Openings[targetId]
	if opening and opening.Until > sim.Now then
		return opening
	end
	return nil
end

-- Nombre d'alliés (hors "except") qui s'en prennent actuellement à cette cible.
function TeamCoordination.CountOn(sim: Sim, teamId: number, targetId: number, except: Fighter?, meleeOnly: boolean?): number
	local count = 0
	for _, ally in sim.Teams[teamId].Members do
		if ally.Alive and ally ~= except then
			local action = ally.Action
			local goal = ally.Brain.Goal
			local onTarget = (action ~= nil and action.TargetId == targetId)
				or (goal.TargetId == targetId and goal.Kind == "Engage")
			if onTarget and (not meleeOnly or ally.PreferredRange < 12) then
				count += 1
			end
		end
	end
	return count
end

-- Un attaquant au corps à corps peut-il se joindre à la mêlée autour de cette cible ?
function TeamCoordination.HasRoom(sim: Sim, f: Fighter, targetId: number): boolean
	local limit = CombatConfig.AI.MaxAttackersPerTarget
	local enemiesAlive = 0
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive then
			enemiesAlive += 1
		end
	end
	if enemiesAlive <= 1 or TeamCoordination.GetOpening(sim, f.Team, targetId) ~= nil then
		limit += 1
	end
	return TeamCoordination.CountOn(sim, f.Team, targetId, f, true) < limit
end

--[[
	Danger couru par un combattant (0 = tranquille, 1 et plus = en train de mourir).
	Estimation à partir de ce qui est visible : PV bas, ennemis proches qui le visent.
]]
function TeamCoordination.Danger(sim: Sim, f: Fighter): number
	local ratio = f.Health / f.MaxHealth
	local pressure = 0
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive then
			local distance = Vec.distance2D(enemy.Pos, f.Pos)
			local action = enemy.Action
			local aiming = (action ~= nil and action.TargetId == f.Id) or enemy.Brain.TargetId == f.Id
			if aiming then
				pressure += if distance < 14 then 0.42 elseif distance < 30 then 0.24 else 0.12
			elseif distance < 10 then
				pressure += 0.15
			end
		end
	end
	local danger = pressure * (0.45 + 0.75 * f.Fragility) + (1 - ratio) ^ 1.6 * 0.75
	if f.State == "Stunned" or f.State == "Launched" or f.State == "Downed" then
		danger += 0.2
	end
	return danger
end

function TeamCoordination.SetFocus(sim: Sim, teamId: number, targetId: number, duration: number)
	local team = sim.Teams[teamId]
	team.FocusId = targetId
	team.FocusUntil = sim.Now + duration
end

function TeamCoordination.GetFocus(sim: Sim, teamId: number): number
	local team = sim.Teams[teamId]
	return if team.FocusUntil > sim.Now then team.FocusId else 0
end

-- Réserve un ennemi à un protecteur, pour que deux tanks ne protègent pas du même agresseur.
function TeamCoordination.ClaimPeel(sim: Sim, f: Fighter, threatId: number, allyId: number, duration: number)
	sim.Teams[f.Team].Peel[threatId] = { By = f.Id, Until = sim.Now + duration, AllyId = allyId }
end

function TeamCoordination.PeelTaken(sim: Sim, f: Fighter, threatId: number): boolean
	local claim = sim.Teams[f.Team].Peel[threatId]
	return claim ~= nil and claim.Until > sim.Now and claim.By ~= f.Id
end

function TeamCoordination.Alive(sim: Sim, teamId: number): number
	local count = 0
	for _, member in sim.Teams[teamId].Members do
		if member.Alive then
			count += 1
		end
	end
	return count
end

return TeamCoordination
