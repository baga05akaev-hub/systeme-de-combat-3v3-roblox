--!strict
--[[
	Point d'entrée du système, à appeler depuis TES scripts serveur :

		local CombatService = require(game.ServerScriptService.Combat3v3Server.CombatService)

		local battle, erreur = CombatService.StartBattle({
			Teams = { { mobA, mobB, mobC }, { mobD, mobE, mobF } },  -- 1 à 3 mobs par équipe
			Players = { player },                                    -- joueurs de l'équipe 1
			Context = { Reward = 250 },                              -- rendu tel quel à la fin
			OnResolved = function(result)                            -- résultat serveur : récompenses ici
				if result.Winner == 1 then … end
			end,
		})

	Options facultatives :
		Players    = { { joueur1 }, { joueur2 } }   un joueur par camp (JcJ)
		Arena      = nil          arène privée, construite uniquement chez les joueurs concernés
		           = "Map"        première Part/Model libre portant le tag "Combat3v3Arena"
		           = une Part, un Model ou un CFrame de ta map
		TeamNames  = { "Équipe de Léa", "Meute sauvage" }
		TimeLimit, AllowSkip, Seed, OnFinished
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Remotes = require(Shared.Net.Remotes)
local Types = require(Shared.Types)
local ArenaService = require(script.Parent.ArenaService)
local BattleManager = require(script.Parent.BattleManager)
local GameAdapter = require(script.Parent.GameAdapter)
local ModelProvider = require(script.Parent.ModelProvider)
local RosterBuilder = require(script.Parent.RosterBuilder)
local Simulation = require(script.Parent.Simulation)

local CombatService = {}

export type BattleOptions = {
	Teams: { { any } },
	Players: { any }?,
	Arena: any?,
	TeamNames: { string }?,
	TimeLimit: number?,
	AllowSkip: boolean?,
	Seed: number?,
	Context: any?,
	OnResolved: ((result: Types.BattleResult, context: any) -> ())?,
	OnFinished: ((result: Types.BattleResult, context: any) -> ())?,
}

local started = false
local seeds = Random.new()

---------------------------------------------------------------------------------------------------
-- Préparation d'un combat
---------------------------------------------------------------------------------------------------

-- Accepte { joueur } ou { { joueurs équipe 1 }, { joueurs équipe 2 } }.
local function readPlayers(list: { any }?): { [Player]: number }
	local result: { [Player]: number } = {}
	local function add(item: any, team: number)
		if typeof(item) == "Instance" and (item :: Instance):IsA("Player") then
			result[item :: Player] = team
		end
	end
	for index, item in (list or {}) :: { any } do
		if type(item) == "table" then
			for _, player in item do
				add(player, if index == 2 then 2 else 1)
			end
		else
			add(item, 1)
		end
	end
	return result
end

local function readTeams(teams: any, participants: { [Player]: number }): ({ { Types.MobEntry } }?, string?)
	if type(teams) ~= "table" or #teams ~= 2 then
		return nil, "Teams doit contenir exactement deux équipes"
	end
	local entries: { { Types.MobEntry } } = {}
	for teamId, team in teams do
		if type(team) ~= "table" or #team < 1 or #team > 3 then
			return nil, `l'équipe {teamId} doit contenir de 1 à 3 mobs`
		end
		local owner: Player? = nil
		for player, side in participants do
			if side == teamId then
				owner = player
			end
		end
		entries[teamId] = {}
		for slot, mob in team do
			local ok, entry = pcall(GameAdapter.GetMob, mob, owner)
			if not ok then
				return nil, `mob {slot} de l'équipe {teamId} illisible : {entry}`
			elseif type(entry) ~= "table" or type(entry.MobId) ~= "string" then
				return nil, `GameAdapter.GetMob doit renvoyer une table avec un MobId (équipe {teamId}, mob {slot})`
			end
			entries[teamId][slot] = entry
		end
	end
	return entries, nil
end

local function call(label: string, callback: any, ...: any)
	if type(callback) ~= "function" then
		return
	end
	local ok, message = xpcall(callback, function(err)
		return debug.traceback(tostring(err))
	end, ...)
	if not ok then
		warn(`[Combat3v3] Erreur dans {label} :\n{message}`)
	end
end

function CombatService.StartBattle(options: BattleOptions): (BattleManager.Battle?, string?)
	CombatService.Start()
	if type(options) ~= "table" then
		return nil, "StartBattle attend une table d'options"
	end
	if BattleManager.Count() >= CombatConfig.Service.MaxConcurrentBattles then
		return nil, "trop de combats en cours sur ce serveur"
	end
	local participants = readPlayers(options.Players)
	for player in participants do
		if player.Parent ~= Players then
			participants[player] = nil
		elseif BattleManager.GetByPlayer(player) then
			return nil, `{player.Name} est déjà en combat`
		end
	end
	local entries, problem = readTeams(options.Teams, participants)
	if not entries then
		return nil, problem
	end

	local teams = { RosterBuilder.BuildTeam(entries[1]), RosterBuilder.BuildTeam(entries[2]) }
	local models: { { Instance? } } = { {}, {} }
	for teamId, team in entries do
		for slot, entry in team do
			models[teamId][slot] = ModelProvider.Acquire(entry.Model)
		end
	end
	local placement = ArenaService.Acquire(options.Arena)
	local function release()
		ArenaService.Release(placement)
		for _, team in entries do
			for _, entry in team do
				ModelProvider.Release(entry.Model)
			end
		end
	end
	local ok, created = pcall(BattleManager.Create, {
		Teams = teams, Models = models, Placement = placement, Participants = participants,
		Seed = options.Seed or seeds:NextInteger(1, 2 ^ 31 - 1),
		TimeLimit = options.TimeLimit, TeamNames = options.TeamNames, AllowSkip = options.AllowSkip, Context = options.Context,
	})
	if not ok then
		release()
		return nil, `combat impossible à préparer (capacité mal configurée ?) : {created}`
	end
	local battle = created :: BattleManager.Battle
	battle.Janitor:Add(release)
	battle.Resolved:Connect(function(result)
		call("OnResolved", options.OnResolved, result, options.Context)
		call("GameAdapter.OnResolved", GameAdapter.OnResolved, result, options.Context)
	end)
	battle.Finished:Connect(function(result)
		call("OnFinished", options.OnFinished, result, options.Context)
		call("GameAdapter.OnFinished", GameAdapter.OnFinished, result, options.Context)
	end)
	if not placement.Private then
		-- Jeux avec StreamingEnabled : demande au moteur de charger les environs de l'arène.
		for player in participants do
			task.spawn(function()
				pcall(function()
					player:RequestStreamAroundAsync(placement.CFrame.Position)
				end)
			end)
		end
	end
	return battle, nil
end

-- Calcule un combat instantanément, sans aucun affichage (combats hors ligne, estimation…).
-- Avec la même graine et les mêmes mobs, le résultat est celui du combat affiché.
function CombatService.Simulate(options: { Teams: { { any } }, Seed: number?, TimeLimit: number? }): (Types.BattleResult?, string?)
	local entries, problem = readTeams(options.Teams, {})
	if not entries then
		return nil, problem
	end
	local sim = Simulation.new({
		Seed = options.Seed or seeds:NextInteger(1, 2 ^ 31 - 1),
		Teams = { RosterBuilder.BuildTeam(entries[1]), RosterBuilder.BuildTeam(entries[2]) },
		TimeLimit = options.TimeLimit,
	})
	while not sim.Result do
		Simulation.Step(sim)
		table.clear(sim.Events)
	end
	return sim.Result, nil
end

---------------------------------------------------------------------------------------------------
-- Pilotage
---------------------------------------------------------------------------------------------------
function CombatService.GetBattle(player: Player): BattleManager.Battle?
	return BattleManager.GetByPlayer(player)
end

function CombatService.CancelBattle(battle: BattleManager.Battle)
	BattleManager.Cancel(battle)
end

-- Fait regarder un combat à un joueur qui n'y participe pas.
function CombatService.AddSpectator(battle: BattleManager.Battle, player: Player): boolean
	local allowed = false
	call("GameAdapter.CanSpectate", function()
		allowed = GameAdapter.CanSpectate(player, not battle.Placement.Private, battle.Context) == true
	end)
	if allowed then
		BattleManager.AddWatcher(battle, player, true)
	end
	return allowed
end

---------------------------------------------------------------------------------------------------
-- Demandes des clients. Elles ne concernent que l'affichage ; tout le reste est ignoré.
---------------------------------------------------------------------------------------------------
local allowance: { [Player]: { Tokens: number, At: number } } = {}

local function withinRate(player: Player): boolean
	local rate = CombatConfig.Service.RequestsPerSecond
	local clock = os.clock()
	local bucket = allowance[player]
	if not bucket then
		bucket = { Tokens = rate * 2, At = clock }
		allowance[player] = bucket
	end
	bucket.Tokens = math.min(rate * 2, bucket.Tokens + (clock - bucket.At) * rate)
	bucket.At = clock
	if bucket.Tokens < 1 then
		return false
	end
	bucket.Tokens -= 1
	return true
end

local function onRequest(player: Player, action: any, battleId: any)
	if type(action) ~= "string" or type(battleId) ~= "number" or battleId ~= battleId or not withinRate(player) then
		return
	end
	local battle = BattleManager.Get(battleId)
	if not battle or not (battle.Participants[player] or battle.Watchers[player]) then
		return
	end
	if action == "Skip" then
		BattleManager.VoteSkip(battle, player)
	elseif action == "Leave" then
		BattleManager.RemovePlayer(battle, player, true)
	end
end

-- Les joueurs proches d'un combat situé dans la map le voient ; ceux qui s'éloignent cessent de le recevoir.
local function updateBystanders()
	local radius = CombatConfig.Service.PublicRadius
	for _, battle in BattleManager.All() do
		if battle.State == "Running" and not battle.Placement.Private then
			local center = battle.Placement.CFrame.Position
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local distance = if character then (character:GetPivot().Position - center).Magnitude else math.huge
				if battle.Watchers[player] then
					if distance > radius * 1.25 then
						BattleManager.RemovePlayer(battle, player, true)
					end
				elseif distance <= radius and not BattleManager.GetByPlayer(player) then
					BattleManager.AddWatcher(battle, player, false)
				end
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Démarrage (automatique : par le script Main ou au premier StartBattle)
---------------------------------------------------------------------------------------------------
function CombatService.Start()
	if started then
		return
	end
	started = true
	local remotes = Remotes.Create()
	BattleManager.Send = function(player, kind, payload)
		remotes.Stream:FireClient(player, kind, payload)
	end
	remotes.Request.OnServerEvent:Connect(onRequest)
	Players.PlayerRemoving:Connect(function(player)
		allowance[player] = nil
		BattleManager.ForgetPlayer(player)
	end)
	local sinceScan = 0
	RunService.Heartbeat:Connect(function(dt)
		BattleManager.Update(dt)
		sinceScan += dt
		if sinceScan >= 1 then
			sinceScan = 0
			updateBystanders()
		end
	end)
	game:BindToClose(BattleManager.FinishAll)
end

return CombatService
