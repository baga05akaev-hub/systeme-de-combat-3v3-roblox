--!nocheck
-- Outils communs aux tests : lance un combat complet et vérifie ses invariants à chaque pas.
local Server = game:GetService("ServerScriptService").Combat3v3Server
local Shared = game:GetService("ReplicatedStorage").Combat3v3
local Simulation = require(Server.Simulation)
local RosterBuilder = require(Server.RosterBuilder)
local StateMachine = require(Server.Simulation.StateMachine)
local Events = require(Server.Simulation.Events)
local Arena = require(Server.Simulation.Arena)
local Vec = require(Shared.Util.Vec)
local CombatConfig = require(Shared.Config.CombatConfig)
local MobDefinitions = require(Shared.Config.MobDefinitions)

local Harness = {}
Harness.MobIds = {}
for id in MobDefinitions do
	table.insert(Harness.MobIds, id)
end
table.sort(Harness.MobIds)

function Harness.Team(ids, overrides)
	local entries = {}
	for _, id in ids do
		local entry = { MobId = id }
		for key, value in overrides or {} do
			entry[key] = value
		end
		table.insert(entries, entry)
	end
	return RosterBuilder.BuildTeam(entries)
end

local function finite(v)
	return v == v and math.abs(v) < 1e7
end

-- Renvoie { Result, Counts, Metrics, Violations, Events }
function Harness.Run(options)
	local sim = Simulation.new(options)
	local violations = {}
	local function violate(text)
		if #violations < 20 then
			table.insert(violations, string.format("[graine %d, t=%.2f] %s", options.Seed, sim.Now, text))
		end
	end
	local counts, kinds = {}, {}
	local history = {}
	local previousYaw, previousPos = {}, {}
	local lastAction = {} -- [f][slot] = instant
	local continuous = {}
	local recent = {} -- { A, V, T }
	local metrics = {
		Configs = {}, Idle = 0, Samples = 0, Overlap = 0, Clump = 0, LongestLull = 0, FirstHit = nil,
		MaxDisabled = 0, MaxCombo = 0, Stuck = 0, States = {}, Synergies = {}, Slots = {}, Moments = {},
		FirstDeath = nil, LeadChanges = 0, Spread = 0, SpreadSamples = 0, Airborne = 0, Moving = 0, Speed = 0, Center = 0,
	}
	local lastHitAt
	local alive = {}
	for _, f in sim.Fighters do
		previousYaw[f.Id], previousPos[f.Id], lastAction[f.Id], continuous[f.Id], alive[f.Id] = f.Yaw, f.Pos, {}, 0, true
	end
	local blinked = {}
	while sim.Phase ~= "Done" do
		Simulation.Step(sim)
		if sim.Tick > 30 * 200 then
			violate("combat interminable")
			break
		end
		table.clear(blinked)
		for _, event in Simulation.DrainEvents(sim) do
			local kind = event.K
			counts[kind] = (counts[kind] or 0) + 1
			if options.Record then
				table.insert(history, event)
			end
			if kind == "Blink" then
				blinked[event.F] = true
			elseif kind == "Action" then
				local f = sim.Fighters[event.F]
				local ability = f.Abilities[event.Slot]
				metrics.Slots[ability.Id] = (metrics.Slots[ability.Id] or 0) + 1
				local last = lastAction[event.F][event.Slot]
				if last and event.T - last < ability.Def.Cooldown * 0.3 and ability.Def.Cooldown > 3 and not (f.Record.Kills and ability.Tags.Engage) then
					violate(`{f.Name} relance {ability.Id} après {event.T - last}s`)
				end
				lastAction[event.F][event.Slot] = event.T
				if not alive[event.F] then
					violate(`{f.Name} agit après son élimination`)
				end
			elseif kind == "Hit" then
				if lastHitAt then
					metrics.LongestLull = math.max(metrics.LongestLull, event.T - lastHitAt)
				else
					metrics.FirstHit = event.T - sim.FightStart
				end
				lastHitAt = event.T
				metrics.MaxCombo = math.max(metrics.MaxCombo, event.Count)
				if event.A ~= event.V then
					table.insert(recent, { A = event.A, V = event.V, T = event.T })
				end
				if event.Amount < 0 or not finite(event.Amount) then
					violate("dégâts invalides")
				end
			elseif kind == "Synergy" then
				metrics.Synergies[event.Id] = (metrics.Synergies[event.Id] or 0) + 1
			elseif kind == "Moment" then
				metrics.Moments[event.Kind] = (metrics.Moments[event.Kind] or 0) + 1
			elseif kind == "Death" then
				if not alive[event.F] then
					violate("double élimination")
				end
				alive[event.F] = false
				metrics.FirstDeath = metrics.FirstDeath or { Team = sim.Fighters[event.F].Team, At = event.T - sim.FightStart }
			end
		end

		for _, f in sim.Fighters do
			if not (finite(f.Pos.x) and finite(f.Pos.y) and finite(f.Pos.z) and finite(f.Yaw) and finite(f.Vel.x) and finite(f.Health)) then
				violate(`{f.Name} : valeur non finie`)
				return { Sim = sim, Violations = violations, Result = sim.Result, Counts = counts, Metrics = metrics, Events = history }
			end
			if f.Health < 0 or f.Health > f.MaxHealth + 1e-6 then
				violate(`{f.Name} : PV hors bornes {f.Health}`)
			end
			if f.Energy < 0 or f.Energy > 100.001 or f.Ultimate < 0 or f.Ultimate > 100.001 then
				violate(`{f.Name} : énergie/ultime hors bornes {f.Energy} {f.Ultimate}`)
			end
			if f.Pos.y < -0.001 or f.Pos.y > 60 then
				violate(`{f.Name} : hauteur {f.Pos.y}`)
			end
			local _, normal = Arena.Clamp(sim.Arena, f.Pos, 0)
			if normal then
				violate(`{f.Name} : hors de l'arène {f.Pos}`)
			end
			if f.Alive ~= alive[f.Id] then
				violate(`{f.Name} : incohérence vie/mort`)
			end
			if f.Alive and sim.Phase == "Fight" then
				local turned = math.abs(Vec.wrapAngle(f.Yaw - previousYaw[f.Id]))
				if turned > math.rad(1100) * sim.Dt and not blinked[f.Id] then
					metrics.FastTurn = (metrics.FastTurn or 0) + 1
				end
				local moved = Vec.distance2D(previousPos[f.Id], f.Pos)
				if moved > 11 and not blinked[f.Id] then
					violate(`{f.Name} : saut de position de {moved} studs (état {f.State})`)
				end
				metrics.Samples += 1
				metrics.States[f.State] = (metrics.States[f.State] or 0) + 1
				metrics.Speed += moved / sim.Dt
				if moved / sim.Dt > 3 then
					metrics.Moving += 1
				end
				if f.Airborne or f.Pos.y > 1 then
					metrics.Airborne += 1
				end
				if moved / sim.Dt < 1 and not f.Action and not StateMachine.IsDisabled(f) and f.State ~= "Guard" then
					metrics.Idle += 1
				end
				if StateMachine.IsDisabled(f) then
					continuous[f.Id] += sim.Dt
					metrics.MaxDisabled = math.max(metrics.MaxDisabled, continuous[f.Id])
				else
					continuous[f.Id] = 0
				end
				metrics.Center += vector.magnitude(f.Pos * vector.create(1, 0, 1))
			end
			previousYaw[f.Id], previousPos[f.Id] = f.Yaw, f.Pos
		end

		if sim.Phase == "Fight" and sim.Tick % 15 == 0 then
			-- Configuration d'engagement : composantes connexes du graphe « qui frappe qui » (1,6 s)
			local parent = {}
			local function find(id)
				while parent[id] ~= id do
					id = parent[id]
				end
				return id
			end
			local list = {}
			for _, f in sim.Fighters do
				if f.Alive then
					parent[f.Id] = f.Id
					table.insert(list, f)
				end
			end
			for index = #recent, 1, -1 do
				local link = recent[index]
				if sim.Now - link.T > 1.6 then
					table.remove(recent, index)
				elseif parent[link.A] and parent[link.V] then
					parent[find(link.A)] = find(link.V)
				end
			end
			local groups = {}
			for _, f in list do
				local key = find(f.Id)
				groups[key] = groups[key] or { 0, 0 }
				groups[key][f.Team] += 1
			end
			for _, group in groups do
				if group[1] > 0 and group[2] > 0 then
					local name = `{group[1]}v{group[2]}`
					metrics.Configs[name] = (metrics.Configs[name] or 0) + 1
				end
			end
			local shares = { 0, 0 }
			for _, f in sim.Fighters do
				shares[f.Team] += (if f.Alive then f.Health else 0) / f.MaxHealth
			end
			local gap = shares[1] - shares[2]
			local lead = if gap > 0.25 then 1 elseif gap < -0.25 then 2 else metrics.Lead
			if lead and metrics.Lead and lead ~= metrics.Lead then
				metrics.LeadChanges += 1
			end
			metrics.Lead = lead
			local total, pairsCount, closest = 0, 0, math.huge
			for i = 1, #list do
				for j = i + 1, #list do
					local a, b = list[i], list[j]
					local distance = Vec.distance2D(a.Pos, b.Pos)
					total += distance
					pairsCount += 1
					if distance < (a.Radius + b.Radius) * 0.75 and math.abs(a.Pos.y - b.Pos.y) < 3 then
						metrics.Overlap += 1
					end
				end
			end
			if pairsCount > 0 then
				metrics.Spread += total / pairsCount
				metrics.SpreadSamples += 1
				if pairsCount >= 10 and total / pairsCount < 9 then
					metrics.Clump += 1
				end
			end
		end
	end
	if not sim.Result then
		violate("aucun résultat")
	end
	return { Sim = sim, Result = sim.Result, Counts = counts, Metrics = metrics, Violations = violations, Events = history }
end

return Harness
