--!strict
--[[
	Repère les moments mémorables pendant qu'ils se produisent (sauvetage, dernier survivant,
	retournement de situation…). Purement descriptif : n'influence JAMAIS le combat.
	La caméra et l'interface s'en servent pour les mettre en valeur.
]]
local Events = require(script.Parent.Events)
local SimTypes = require(script.Parent.SimTypes)
local TeamCoordination = require(script.Parent.AI.TeamCoordination)

type Sim = SimTypes.Sim

local MomentDetector = {}

-- L'ordre fixe l'identifiant réseau : ajoute à la fin.
MomentDetector.Kinds = {
	"FirstImpact", "LastStand", "Duel", "ClutchSave", "HealerDown", "DoubleKill", "DoubleKO",
	"TankWall", "DesperateUltimate", "Comeback", "TeamCombo", "UltimateDenied", "FinalBlow",
}

local function announce(sim: Sim, kind: string, f: number, other: number?)
	Events.Emit(sim, "Moment", { Kind = kind, F = f, O = other or 0 })
end

local function teamHealth(sim: Sim, teamId: number): number
	local current, maximum = 0, 0
	for _, member in sim.Teams[teamId].Members do
		current += if member.Alive then member.Health else 0
		maximum += member.MaxHealth
	end
	return if maximum > 0 then current / maximum else 0
end

function MomentDetector.Update(sim: Sim, firstEvent: number)
	local seen = sim.Moments
	local shields: { [number]: number } = {}
	-- La liste peut s'allonger pendant la lecture (moments ajoutés) : on fige la fin.
	local last = #sim.Events
	for index = firstEvent, last do
		local event = sim.Events[index]
		local kind = event.K
		if kind == "Clash" or (kind == "Hit" and event.Weight >= 3) then
			if not seen.First then
				seen.First = true
				announce(sim, "FirstImpact", event.A, if kind == "Clash" then event.B else event.V)
			end
		end
		if kind == "Hit" then
			local victim = sim.Fighters[event.V]
			if event.Count >= 9 and victim.Combo.Team and sim.Now - (seen.TeamCombo or -99) > 11 then
				seen.TeamCombo = sim.Now
				announce(sim, "TeamCombo", event.A, event.V)
			end
		elseif kind == "Shield" then
			local source = sim.Fighters[event.S]
			if event.S ~= event.V and source.RoleSet.Tank then
				shields[event.S] = (shields[event.S] or 0) + 1
				if shields[event.S] == 2 then
					announce(sim, "TankWall", event.S)
				end
			end
		elseif kind == "Action" then
			local f = sim.Fighters[event.F]
			local ability = f.Abilities[event.Slot]
			if ability.IsUltimate and f.Health / f.MaxHealth < 0.22 then
				announce(sim, "DesperateUltimate", f.Id, event.Target)
			end
		elseif kind == "Interrupt" then
			local f = sim.Fighters[event.F]
			if f.Abilities[event.Slot].IsUltimate then
				announce(sim, "UltimateDenied", event.By, event.F)
			end
		elseif kind == "Death" then
			local victim = sim.Fighters[event.F]
			local killer = sim.Fighters[event.By]
			if killer and killer.Team ~= victim.Team then
				local key = `Kills{killer.Id}`
				local previous = seen[key]
				if previous and sim.Now - previous < 5 and killer.Alive then
					announce(sim, "DoubleKill", killer.Id, victim.Id)
				elseif victim.Role == "Healer" and killer.RoleSet.Assassin then
					announce(sim, "HealerDown", killer.Id, victim.Id)
				end
				seen[key] = sim.Now
			end
			local lastDeath = seen.LastDeath
			if lastDeath and lastDeath.Team ~= victim.Team and sim.Now - lastDeath.At < 0.12 then
				announce(sim, "DoubleKO", victim.Id, lastDeath.Id)
			end
			seen.LastDeath = { Team = victim.Team, At = sim.Now, Id = victim.Id }
		end
	end

	-- Sauvetages signalés par DamageService
	for _, source in { "ClutchHeal", "ShieldSave", "Intercept" } do
		local save = seen[source]
		if save then
			seen[source] = nil
			local ally = sim.Fighters[save.Ally]
			local key = `Save{save.Ally}`
			if ally.Alive and ally.Health / ally.MaxHealth < 0.3 and (not seen[key] or sim.Now - seen[key] > 5) then
				seen[key] = sim.Now
				sim.Fighters[save.By].Record.Saves = (sim.Fighters[save.By].Record.Saves or 0) + 1
				announce(sim, "ClutchSave", save.By, save.Ally)
			end
		end
	end

	local alive1, alive2 = TeamCoordination.Alive(sim, 1), TeamCoordination.Alive(sim, 2)
	if alive1 == 1 and alive2 == 1 and not seen.Duel then
		seen.Duel = true
		local ids = {}
		for _, f in sim.Fighters do
			if f.Alive then
				table.insert(ids, f.Id)
			end
		end
		if #sim.Fighters > 2 then
			announce(sim, "Duel", ids[1], ids[2])
		end
	end
	for teamId, alive in { alive1, alive2 } do
		local others = if teamId == 1 then alive2 else alive1
		if alive == 1 and others >= 2 and #sim.Teams[teamId].Members > 1 then
			for _, f in sim.Teams[teamId].Members do
				if f.Alive and not seen[`Stand{f.Id}`] then
					seen[`Stand{f.Id}`] = true
					announce(sim, "LastStand", f.Id)
				end
			end
		end
	end

	-- Retournement : une équipe nettement menée repasse devant.
	if sim.Tick % 15 == 0 then
		local gap = teamHealth(sim, 1) - teamHealth(sim, 2)
		seen.Lowest1 = math.min(seen.Lowest1 or 0, gap)
		seen.Lowest2 = math.min(seen.Lowest2 or 0, -gap)
		if seen.Lowest1 < -0.26 and gap > 0.05 and not seen.Comeback then
			seen.Comeback = true
			announce(sim, "Comeback", 1)
		elseif seen.Lowest2 < -0.26 and gap < -0.05 and not seen.Comeback then
			seen.Comeback = true
			announce(sim, "Comeback", 2)
		end
	end
end

return MomentDetector
