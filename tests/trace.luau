local Simulation = require(game:GetService("ServerScriptService").Combat3v3Server.Simulation)
local RosterBuilder = require(game:GetService("ServerScriptService").Combat3v3Server.RosterBuilder)
local args = { ... }
local function team(text)
	local entries = {}
	for id in string.gmatch(text, "[^,]+") do table.insert(entries, { MobId = id }) end
	return RosterBuilder.BuildTeam(entries)
end
local sim = Simulation.new({ Seed = tonumber(args[1]), Teams = { team(args[2]), team(args[3]) } })
for _, f in sim.Fighters do print("F", f.Id, f.Team, f.Name, f.MaxHealth, f.Radius) end
while sim.Phase ~= "Done" do
	Simulation.Step(sim)
	for _, e in Simulation.DrainEvents(sim) do
		local parts = {}
		for k, v in e do table.insert(parts, k .. "=" .. tostring(v)) end
		if e.K == "Action" then table.insert(parts, "Ability=" .. sim.Fighters[e.F].Abilities[e.Slot].Id) end
		print("E", table.concat(parts, "|"))
	end
	for _, f in sim.Fighters do
		print("P", string.format("%.3f %d %.2f %.2f %.2f %.3f %s %.3f %d", sim.Now, f.Id, f.Pos.x, f.Pos.y, f.Pos.z, f.Yaw, f.State, f.Health / f.MaxHealth, if f.Alive then 1 else 0))
	end
end
print("R", sim.Result.Winner, sim.Result.Reason, sim.Result.Duration)
