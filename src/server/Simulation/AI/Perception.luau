--!strict
--[[
	Perception des attaques adverses.
	Une attaque n'est jamais "connue" d'office : chaque défenseur a une chance de la remarquer
	(attention, orientation, occupation), puis seulement après un temps de réaction.
	C'est ce qui empêche l'IA d'esquiver systématiquement.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Vec = require(Shared.Util.Vec)
local Events = require(script.Parent.Parent.Events)
local SimTypes = require(script.Parent.Parent.SimTypes)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local Perception = {}

export type ThreatInfo = {
	Kind: string,
	TargetId: number?,
	Pos: vector,
	Radius: number?,
	ImpactAt: number,
	Power: number,
	Unblockable: boolean?,
	Life: number?,
}

local function notice(sim: Sim, threat: SimTypes.Threat, source: Fighter, f: Fighter)
	local chance = f.Traits.Awareness * (0.8 + 0.3 * f.Skill)
	local fromBehind = Vec.facingError(f.Pos, f.Yaw, source.Pos) > math.rad(105)
	if threat.Kind == "Area" then
		chance *= 1.25 -- le marquage au sol se voit de partout
	elseif fromBehind then
		chance *= 0.38
	end
	local action = f.Action
	if action and action.Clock < action.Ability.LastStepAt then
		chance *= 0.62 -- concentré sur sa propre attaque
	end
	if source.Mods.Stealth then
		chance *= 0.4
	end
	if threat.Power >= 2 then
		chance *= 1.15 -- une attaque ultime se remarque davantage
	end
	if not sim.Rng:Chance(math.min(chance, 0.95)) then
		return
	end
	local delay = CombatConfig.AI.ReactionTime * (1.3 - 0.5 * f.Skill) * sim.Rng:Range(0.8, 1.35)
	local at = sim.Now + delay
	-- Trop lent pour le premier coup ? On peut encore réagir à la suite d'un enchaînement.
	if at < threat.Expires - 0.1 then
		f.Brain.Noticed[threat.Id] = at
		f.Brain.NextThink = math.min(f.Brain.NextThink, at)
	end
end

function Perception.Announce(sim: Sim, source: Fighter, info: ThreatInfo): number
	local id = Events.NextId(sim)
	local threat: SimTypes.Threat = {
		Id = id,
		Team = source.Team,
		SourceId = source.Id,
		TargetId = info.TargetId or 0,
		Kind = info.Kind,
		Pos = info.Pos,
		Radius = info.Radius or 0,
		ImpactAt = info.ImpactAt,
		Power = info.Power,
		Unblockable = info.Unblockable == true,
		Expires = info.ImpactAt + (info.Life or 0.35),
	}
	sim.Threats[id] = threat
	for _, enemy in sim.Teams[3 - source.Team].Members do
		if enemy.Alive then
			local concerned = enemy.Id == threat.TargetId
			if not concerned and threat.Radius > 0 then
				concerned = Vec.distance2D(enemy.Pos, threat.Pos) < threat.Radius + 7
			end
			if not concerned and threat.TargetId ~= 0 and enemy.Traits.Teamwork > 0.6 then
				-- Un protecteur surveille aussi ce qui menace ses alliés proches.
				local target = sim.Fighters[threat.TargetId]
				concerned = target ~= nil and Vec.distance2D(enemy.Pos, target.Pos) < 26
			end
			if concerned then
				notice(sim, threat, source, enemy)
			end
		end
	end
	return id
end

function Perception.Update(sim: Sim)
	for id, threat in sim.Threats do
		if sim.Now > threat.Expires then
			sim.Threats[id] = nil
			for _, f in sim.Fighters do
				f.Brain.Noticed[id] = nil
				f.Brain.Handled[id] = nil
			end
		end
	end
end

return Perception
