-- Mesures en masse (un processus). Écrit des lignes "S<tab>catégorie<tab>clé<tab>valeur" (sommes) et
-- "L<tab>liste<tab>valeur" (distributions), fusionnées ensuite par stats.py.
local Harness = __harness
local arguments = { ... }
local first, amount = tonumber(arguments[1]) or 1, tonumber(arguments[2]) or 100
local mode = arguments[3] or "random"
local Rng = require(game:GetService("ReplicatedStorage").Combat3v3.Util.Rng)

-- Réglages temporaires pour comparer des variantes : "Config.Battle.TimeLimit=80;Mob.Kaien.Stats.Attack=100"
local Config = game:GetService("ReplicatedStorage").Combat3v3.Config
local roots = {
	Config = require(Config.CombatConfig), Mob = require(Config.MobDefinitions), Ability = require(Config.AbilityDefinitions),
	Role = require(Config.RoleDefinitions), Status = require(Config.StatusDefinitions), Passive = require(Config.PassiveDefinitions),
}
for assignment in string.gmatch(arguments[4] or "", "[^;]+") do
	local path, value = string.match(assignment, "^%s*(.-)%s*=%s*(.-)%s*$")
	local keys = string.split(path, ".")
	local holder = roots
	for index = 1, #keys - 1 do
		holder = holder[tonumber(keys[index]) or keys[index]]
	end
	local last = tonumber(keys[#keys]) or keys[#keys]
	assert(holder[last] ~= nil, "réglage inconnu : " .. path)
	holder[last] = tonumber(value) or value
end

local sums: { [string]: number } = {}
local function add(category, key, value)
	local id = category .. "\t" .. key
	sums[id] = (sums[id] or 0) + value
end
local function sample(name, value)
	print("L\t" .. name .. "\t" .. string.format("%.4f", value))
end
local clock = os.clock()
for seed = first, first + amount - 1 do
	local rng = Rng.new(seed * 7919)
	local function pick(count)
		local pool, team = table.clone(Harness.MobIds), {}
		for _ = 1, count do
			table.insert(team, table.remove(pool, rng:Int(1, #pool)))
		end
		return team
	end
	local sizeA, sizeB = 3, 3
	if mode ~= "random" and mode ~= "mirror" then
		sizeA, sizeB = tonumber(string.sub(mode, 1, 1)), tonumber(string.sub(mode, 3, 3))
	end
	local a, b = pick(sizeA), pick(sizeB)
	if mode == "mirror" then
		b = table.clone(a)
	end
	local run = Harness.Run({ Seed = seed, Teams = { Harness.Team(a), Harness.Team(b) } })
	for _, text in run.Violations do
		print("V\t" .. text)
	end
	local result, m = run.Result, run.Metrics
	if result then
		add("camp", tostring(result.Winner), 1)
		add("fin", result.Reason, 1)
		sample("durée", result.Duration)
		for index, team in { a, b } do
			for _, id in team do
				add("parties", id, 1)
				add("victoires", id, if result.Winner == index then 1 elseif result.Winner == 0 then 0.5 else 0)
			end
		end
		for _, f in result.Fighters do
			for key, value in f.Stats do
				add("fiche:" .. f.MobId, key, value)
			end
		end
		if result.Winner ~= 0 then
			add("survivants", tostring(#result.Survivors[result.Winner]), 1)
			if m.FirstDeath then
				add("divers", "premier KO", 1)
				add("divers", "premier KO puis victoire", if m.FirstDeath.Team ~= result.Winner then 1 else 0)
				sample("1er KO", m.FirstDeath.At)
			end
		end
	end
	sample("1er coup", m.FirstHit or 99)
	sample("accalmie max", m.LongestLull)
	sample("contrôle max", m.MaxDisabled)
	sample("combo max", m.MaxCombo)
	for _, category in { "Configs", "States", "Synergies", "Slots", "Moments" } do
		for key, value in m[category] do
			add(category, key, value)
		end
	end
	for key, value in run.Counts do
		add("Counts", key, value)
	end
	for _, key in { "Idle", "Samples", "Overlap", "Clump", "Spread", "SpreadSamples", "Airborne", "Moving", "Speed", "Center", "FastTurn", "LeadChanges" } do
		add("divers", key, m[key] or 0)
	end
	add("divers", "combats", 1)
	add("divers", "pas", run.Sim.Tick)
end
add("divers", "secondes", os.clock() - clock)
for id, value in sums do
	print("S\t" .. id .. "\t" .. string.format("%.5f", value))
end
