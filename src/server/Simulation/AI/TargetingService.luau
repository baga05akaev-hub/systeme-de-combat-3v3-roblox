--!strict
--[[
	Choix des cibles. Chaque ennemi reçoit une note tenant compte du rôle, de la distance, des PV,
	de l'isolement, des alliés déjà engagés, des menaces sur les alliés fragiles et de la rancune.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local RoleDefinitions = require(Shared.Config.RoleDefinitions)
local Vec = require(Shared.Util.Vec)
local SimTypes = require(script.Parent.Parent.SimTypes)
local StatusEffectService = require(script.Parent.Parent.StatusEffectService)
local TeamCoordination = require(script.Parent.TeamCoordination)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

export type Candidate = { Fighter: Fighter, Score: number, Distance: number }

local TargetingService = {}

local function scoreTarget(sim: Sim, f: Fighter, enemy: Fighter, distance: number): number
	local brain = f.Brain
	local ranged = f.PreferredRange > 12
	local reach = if ranged then 75 else 58
	local weight = if ranged then 0.32 elseif f.RoleSet.Assassin then 0.28 else 0.55
	local focus = RoleDefinitions[f.Role].Focus[enemy.Role] or 1
	local score = focus * (1 - weight * math.clamp((distance - f.PreferredRange) / reach, 0, 1))

	-- Cible affaiblie : tentante, sans être une obsession
	score += (1 - enemy.Health / enemy.MaxHealth) ^ 1.5 * 0.42

	-- Isolement et protection par un tank
	local isolation = math.huge
	for _, other in sim.Teams[enemy.Team].Members do
		if other.Alive and other ~= enemy then
			isolation = math.min(isolation, Vec.distance2D(other.Pos, enemy.Pos))
			if not ranged and other.RoleSet.Tank then
				local off, t = Vec.segmentDistance2D(other.Pos, f.Pos, enemy.Pos)
				if off < 5 and t > 0.15 and t < 0.92 then
					score -= if f.RoleSet.Assassin then 0.06 else 0.2
				end
			end
		end
	end
	if isolation > 15 then
		score += 0.07 + f.IsolationBonus
	end

	-- Travail d'équipe : se joindre à un allié, sans s'entasser à trois sur la même cible
	local opening = TeamCoordination.GetOpening(sim, f.Team, enemy.Id)
	local engaged = TeamCoordination.CountOn(sim, f.Team, enemy.Id, f, true)
	if engaged == 1 then
		score += 0.13 * f.Traits.Teamwork
	elseif engaged >= 2 and not opening then
		score -= 0.3
	end
	if opening and opening.SourceId ~= f.Id then
		score += 0.38 * (0.45 + 0.55 * f.Traits.Teamwork)
	end
	if TeamCoordination.GetFocus(sim, f.Team) == enemy.Id then
		score += 0.16 * f.Traits.Teamwork
	end

	-- Secourir un allié attaqué
	local action = enemy.Action
	local victim = if action then sim.Fighters[action.TargetId] else nil
	if victim and victim.Team == f.Team and victim ~= f and victim.Alive then
		score += victim.Fragility * f.Traits.Teamwork * (if f.RoleSet.Tank then 0.55 else 0.3)
	end

	local hurtAt = brain.Grudge[enemy.Id]
	if hurtAt and sim.Now - hurtAt < 2.5 then
		score += 0.16
	end
	if enemy.Mods.Stealth then
		score -= 0.9
	end
	-- Constance : on garde sa cible quelques secondes, puis l'attachement s'estompe.
	if enemy.Id == brain.TargetId then
		score += 0.2 * math.max(0, 1 - (sim.Now - brain.TargetSince) / 7)
	end
	return score + sim.Rng:Bell() * 0.13
end

function TargetingService.Rank(sim: Sim, f: Fighter): { Candidate }
	local taunt = StatusEffectService.Get(f, "Taunt")
	local forced = if taunt then taunt.SourceId else 0
	local list: { Candidate } = {}
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive and not enemy.Untargetable then
			local distance = Vec.distance2D(f.Pos, enemy.Pos)
			local score = scoreTarget(sim, f, enemy, distance)
			if enemy.Id == forced then
				score += 3
			end
			table.insert(list, { Fighter = enemy, Score = math.max(0.05, score), Distance = distance })
		end
	end
	table.sort(list, function(a: Candidate, b: Candidate)
		return a.Score > b.Score
	end)
	return list
end

-- Meilleur centre pour une attaque de zone, et nombre d'ennemis touchés.
function TargetingService.BestCluster(sim: Sim, f: Fighter, origin: vector, maxRange: number, radius: number, lead: number): (vector?, number)
	local points: { vector } = {}
	local enemies: { Fighter } = {}
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive and not enemy.Untargetable and not enemy.Mods.Stealth then
			table.insert(enemies, enemy)
			table.insert(points, Vec.flat(enemy.Pos + enemy.Vel * lead))
		end
	end
	local best: vector?, bestCount, bestSpread = nil, 0, math.huge
	local function consider(center: vector)
		if Vec.distance2D(center, origin) > maxRange + 2 then
			return
		end
		local count, spread = 0, 0
		for _, point in points do
			local distance = Vec.distance2D(point, center)
			if distance <= radius then
				count += 1
				spread += distance
			end
		end
		if count > bestCount or (count == bestCount and spread < bestSpread) then
			best, bestCount, bestSpread = center, count, spread
		end
	end
	for index, point in points do
		consider(point)
		for other = index + 1, #points do
			consider((point + points[other]) * 0.5)
		end
	end
	if #points == 3 then
		consider((points[1] + points[2] + points[3]) / 3)
	end
	return best, bestCount
end

return TargetingService
