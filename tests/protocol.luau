-- Aller-retour complet du protocole : tout ce que la simulation émet doit revenir à l'identique (à la précision près).
local Shared = game:GetService("ReplicatedStorage").Combat3v3
local Server = game:GetService("ServerScriptService").Combat3v3Server
local Protocol = require(Shared.Net.Protocol)
local StateMachine = require(Server.Simulation.StateMachine)
local MomentDetector = require(Server.Simulation.MomentDetector)
local Events = require(Server.Simulation.Events)
local Harness = __harness

for index, name in StateMachine.Order do
	assert(Protocol.States[index] == name, "états désynchronisés : " .. name)
end
assert(#Protocol.States == #StateMachine.Order)
for index, name in MomentDetector.Kinds do
	assert(Protocol.Enums.Moment[index] == name, "moments désynchronisés : " .. name)
end
for name, value in Events.HitFlags do
	assert(Protocol.HitFlags[name] == value, "indicateur désynchronisé : " .. name)
end

local bytes, seconds, checked, kinds = 0, 0, 0, {}
local Rng = require(Shared.Util.Rng)
for seed = 900, 960 do
	local rng = Rng.new(seed)
	local function pick()
		local pool, team = table.clone(Harness.MobIds), {}
		for _ = 1, 3 do table.insert(team, table.remove(pool, rng:Int(1, #pool))) end
		return team
	end
	local run = Harness.Run({ Seed = seed, Record = true, Teams = { Harness.Team(pick()), Harness.Team(pick()) } })
	local writer = Protocol.NewWriter(seed, 6)
	local cursor = 1
	for tick = 0, run.Sim.Tick do
		local poses = {}
		for id = 1, 6 do
			poses[id] = { X = id * 10 - 35.125, Y = 3.5, Z = tick % 90 - 45, Yaw = (tick * id * 0.1) % 7 - 3, State = id, Flags = 1 + id * 8 }
		end
		writer:WriteTick(tick, poses)
		if writer:Ticks() == 3 or tick == run.Sim.Tick then
			local events = {}
			while run.Events[cursor] and run.Events[cursor].T <= tick / 30 + 1e-6 do
				table.insert(events, run.Events[cursor])
				cursor += 1
			end
			local vitals = {}
			for id = 1, 6 do vitals[id] = { Health = if id == 1 then 1e-7 else id / 6, Shield = 0.2, Energy = 0.5, Ultimate = 1 } end
			local ticks = writer:Ticks()
			local packet = writer:Finish(vitals, events)
			bytes += buffer.len(packet)
			local decoded = Protocol.Decode(packet)
			assert(Protocol.BattleOf(packet) == seed and decoded.Battle == seed)
			assert(decoded.Ticks == ticks and decoded.FirstTick == tick - ticks + 1)
			for id = 1, 6 do
				local p, q = poses[id], decoded.Poses[ticks][id]
				assert(math.abs(p.X - q.X) < 0.01 and math.abs(p.Y - q.Y) < 0.01 and math.abs(p.Z - q.Z) < 0.01)
				local d = (p.Yaw - q.Yaw) % (2 * math.pi)
				assert(math.min(d, 2 * math.pi - d) < 0.001 and p.State == q.State and p.Flags == q.Flags)
				assert(math.abs(decoded.Vitals[id].Health - vitals[id].Health) < 1e-4 and decoded.Vitals[id].Health > 0)
				assert(decoded.Vitals[id].Ultimate == 1)
			end
			assert(#decoded.Events == #events, `évènements perdus : {#decoded.Events}/{#events}`)
			for index, event in events do
				local copy = decoded.Events[index]
				assert(copy.K == event.K, copy.K .. " ~= " .. event.K)
				assert(math.abs(copy.T - event.T) < 1e-4, `instant de {event.K} : {copy.T} au lieu de {event.T}`)
				kinds[event.K] = true
				for key, value in event do
					if key ~= "K" and key ~= "T" then
						local got = copy[key]
						assert(got ~= nil, `champ {event.K}.{key} absent du protocole`)
						if type(value) == "number" then
							local tolerance = if key == "Yaw" then 0.03 elseif key == "Radius" or key == "Length" or key == "Width" then 0.26 elseif key == "Rate" then 0.006 else 0.01
							local gap = math.abs(got - value)
							if key == "Yaw" then
								gap = (got - value) % (2 * math.pi)
								gap = math.min(gap, 2 * math.pi - gap)
							elseif key == "Amount" then
								tolerance = math.max(0.01, value * 1e-5)
							end
							assert(gap <= tolerance, `{event.K}.{key} : {got} au lieu de {value}`)
						else
							assert(got == value, `{event.K}.{key} : {tostring(got)} au lieu de {tostring(value)}`)
						end
						checked += 1
					end
				end
				for key in copy do
					assert(event[key] ~= nil, `{event.K}.{key} jamais fourni par la simulation`)
				end
			end
		end
	end
	seconds += run.Sim.Tick / 30
end
local missing = {}
for kind in Protocol.EventKinds do
	if not kinds[kind] then table.insert(missing, kind) end
end
print(string.format("protocole : %d champs vérifiés, %.2f Ko/s, évènements jamais vus : %s", checked, bytes / seconds / 1024, table.concat(missing, ", ")))
