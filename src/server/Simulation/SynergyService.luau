--!strict
--[[ Évalue les synergies de SynergyDefinitions pour un coup donné (moteur) ou envisagé (IA). ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SynergyDefinitions = require(ReplicatedStorage.Combat3v3.Config.SynergyDefinitions)
local ComboService = require(script.Parent.ComboService)
local SimTypes = require(script.Parent.SimTypes)
local StatusEffectService = require(script.Parent.StatusEffectService)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local SynergyService = {}

-- Ordre stable : priorité décroissante, puis nom.
type Entry = { Id: string, Def: SynergyDefinitions.SynergyDef }
local ORDERED: { Entry } = {}
for id, def in SynergyDefinitions do
	table.insert(ORDERED, { Id = id, Def = def })
end
table.sort(ORDERED, function(a: Entry, b: Entry)
	if a.Def.Priority ~= b.Def.Priority then
		return a.Def.Priority > b.Def.Priority
	end
	return a.Id < b.Id
end)

function SynergyService.IsBuffedByAlly(f: Fighter): boolean
	for _, status in f.Statuses do
		if status.Category == "Buff" and status.SourceId ~= f.Id and status.Id == "AttackUp" then
			return true
		end
	end
	return false
end

-- "dir" nil = simple prévision par l'IA (la tenaille n'est alors pas prise en compte).
function SynergyService.Evaluate(
	sim: Sim,
	attacker: Fighter,
	victim: Fighter,
	ability: SimTypes.Ability,
	dir: vector?,
	buffed: boolean?
): (string?, SynergyDefinitions.SynergyDef?)
	for _, entry in ORDERED do
		local needs = entry.Def.Needs
		local ok = sim.Now >= (victim.SynergyAt[entry.Id] or -10) + (entry.Def.Cooldown or 1.5)
		if not ok then
			continue
		elseif needs.Tag and not ability.Tags[needs.Tag] then
			ok = false
		elseif needs.Element and ability.Element ~= needs.Element then
			ok = false
		elseif needs.Airborne then
			ok = victim.Airborne and victim.Pos.y > 1.5
			if ok and needs.Ally then
				ok = victim.KnockTeam == attacker.Team and victim.KnockBy ~= attacker.Id
			end
		end
		if ok and needs.Status then
			ok = false
			for _, id in needs.Status do
				local status = StatusEffectService.Get(victim, id)
				if status and (not needs.Ally or (status.SourceTeam == attacker.Team and status.SourceId ~= attacker.Id)) then
					ok = true
					break
				end
			end
		end
		if ok and needs.Pincer then
			ok = dir ~= nil and ComboService.IsPincer(sim, attacker, victim, dir)
		end
		if ok and needs.Buffed then
			ok = if buffed ~= nil then buffed else SynergyService.IsBuffedByAlly(attacker)
		end
		if ok then
			return entry.Id, entry.Def
		end
	end
	return nil, nil
end

return SynergyService
