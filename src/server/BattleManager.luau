--!strict
--[[
	Fait vivre les combats : avance chaque simulation à pas fixe, envoie les images aux
	spectateurs, gère les départs, les demandes « Passer » et le nettoyage.

	Un combat ne crée aucune instance dans le monde : le serveur calcule, les clients affichent.
	Si plus personne ne regarde, la fin est calculée d'une traite, avec exactement les mêmes règles.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Protocol = require(Shared.Net.Protocol)
local Types = require(Shared.Types)
local Janitor = require(Shared.Util.Janitor)
local Signal = require(Shared.Util.Signal)
local ArenaService = require(script.Parent.ArenaService)
local Simulation = require(script.Parent.Simulation)
local StateMachine = require(script.Parent.Simulation.StateMachine)

local BattleManager = {}

local Flags = Protocol.Flags
local TICK = 1 / CombatConfig.Simulation.TickRate
local TICKS_PER_PACKET = math.max(1, math.floor(CombatConfig.Simulation.TickRate / CombatConfig.Simulation.SendRate))
local STATE_INDEX: { [string]: number } = {}
for index, name in StateMachine.Order do
	STATE_INDEX[name] = index
end

export type Battle = {
	Id: number,
	Sim: any,
	Placement: ArenaService.Placement,
	Participants: { [Player]: number }, -- joueurs concernés par le combat -> équipe
	Watchers: { [Player]: boolean }, -- passants et spectateurs libres
	Votes: { [Player]: boolean }, -- demandes « Passer »
	AllowSkip: boolean,
	FastForward: boolean,
	RealTime: boolean, -- combat visible dans la map : jamais accéléré faute de spectateur
	State: string, -- "Running" | "Closing" | "Closed"
	CloseAt: number,
	Result: Types.BattleResult?,
	Context: any,
	Resolved: Signal.Signal, -- résultat connu (récompenses)
	Finished: Signal.Signal, -- présentation terminée
	Janitor: Janitor.Janitor,
	_writer: Protocol.Writer,
	_accumulator: number,
	_info: { [string]: any },
	_poses: { Protocol.Pose },
	_vitals: { Protocol.Vitals },
}

local battles: { [number]: Battle } = {}
local playing: { [Player]: Battle } = {}
local lastId = 0
local now = 0

-- Remplacé par CombatService au démarrage (et par les tests).
BattleManager.Send = function(_player: Player, _kind: string, _payload: any) end

local function broadcast(battle: Battle, kind: string, payload: any)
	for player in battle.Participants do
		BattleManager.Send(player, kind, payload)
	end
	for player in battle.Watchers do
		BattleManager.Send(player, kind, payload)
	end
end

---------------------------------------------------------------------------------------------------
-- Spectateurs
---------------------------------------------------------------------------------------------------

-- État déjà en place (effets, zones) pour quelqu'un qui arrive en cours de combat.
local function resumeEvents(battle: Battle): { { [string]: any } }
	local sim = battle.Sim
	local events: { any } = {}
	for _, f in sim.Fighters do
		for _, status in f.Statuses do
			table.insert(events, {
				K = "Status", V = f.Id, S = status.SourceId, Id = status.Id, Duration = math.max(0.05, status.Until - sim.Now), Stacks = status.Stacks,
			})
		end
	end
	for _, zone in sim.Zones do
		local index = table.find(zone.Ability.Def.Steps, zone.Step) or 1
		table.insert(events, {
			K = "Zone", Id = zone.Id, F = zone.OwnerId, Slot = zone.Ability.Slot, Step = index,
			X = zone.Pos.x, Z = zone.Pos.z, Radius = zone.Radius, Duration = math.max(0.05, zone.Until - sim.Now),
		})
	end
	return events
end

local function welcome(battle: Battle, player: Player, mode: string, team: number)
	local info = table.clone(battle._info)
	info.Mode = mode
	info.Team = team
	info.Tick = battle.Sim.Tick
	info.Now = battle.Sim.Now
	info.FightStart = battle.Sim.FightStart
	info.Phase = battle.Sim.Phase
	info.Resume = resumeEvents(battle)
	BattleManager.Send(player, "Start", info)
	if battle.Result then
		BattleManager.Send(player, "Result", { Id = battle.Id, Result = battle.Result, Skipped = false })
	end
end

function BattleManager.AddParticipant(battle: Battle, player: Player, team: number)
	if battle.State == "Closed" or playing[player] then
		return
	end
	-- Un joueur qui entre en combat cesse de suivre les combats alentour.
	for _, other in battles do
		if other.Watchers[player] then
			BattleManager.RemovePlayer(other, player, true)
		end
	end
	battle.Participants[player] = team
	playing[player] = battle
	player:SetAttribute("InCombat3v3", battle.Id)
	welcome(battle, player, "Focus", team)
end

function BattleManager.AddWatcher(battle: Battle, player: Player, focus: boolean?)
	if battle.State ~= "Running" or battle.Participants[player] or battle.Watchers[player] or playing[player] then
		return
	end
	battle.Watchers[player] = true
	welcome(battle, player, if focus then "Focus" else "Ambient", 1)
end

local function hasViewers(battle: Battle): boolean
	return next(battle.Participants) ~= nil or next(battle.Watchers) ~= nil
end

-- Accélère si tous les joueurs concernés l'ont demandé, ou si plus personne ne regarde.
local function refreshSpeed(battle: Battle)
	if battle.FastForward or battle.State ~= "Running" then
		return
	end
	if next(battle.Participants) then
		for player in battle.Participants do
			if not battle.Votes[player] then
				return
			end
		end
		battle.FastForward = true
	elseif not battle.RealTime and not hasViewers(battle) then
		battle.FastForward = true
	end
end

function BattleManager.RemovePlayer(battle: Battle, player: Player, notify: boolean?)
	local known = battle.Participants[player] ~= nil or battle.Watchers[player] ~= nil
	battle.Participants[player] = nil
	battle.Watchers[player] = nil
	battle.Votes[player] = nil
	if playing[player] == battle then
		playing[player] = nil
		if player.Parent then
			player:SetAttribute("InCombat3v3", nil)
		end
	end
	if known and notify then
		BattleManager.Send(player, "End", battle.Id)
	end
	refreshSpeed(battle)
end

-- Déconnexion : le combat continue et se termine normalement, sans spectateur s'il le faut.
function BattleManager.ForgetPlayer(player: Player)
	for _, battle in battles do
		if battle.Participants[player] or battle.Watchers[player] then
			BattleManager.RemovePlayer(battle, player)
		end
	end
	playing[player] = nil
end

function BattleManager.VoteSkip(battle: Battle, player: Player)
	if not battle.AllowSkip or battle.State ~= "Running" or not battle.Participants[player] or battle.Votes[player] then
		return
	end
	battle.Votes[player] = true
	refreshSpeed(battle)
	if not battle.FastForward then
		local votes, total = 0, 0
		for participant in battle.Participants do
			total += 1
			if battle.Votes[participant] then
				votes += 1
			end
		end
		for participant in battle.Participants do
			BattleManager.Send(participant, "Votes", { Id = battle.Id, Votes = votes, Total = total })
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Création
---------------------------------------------------------------------------------------------------
export type Options = {
	Teams: { { Types.FighterSetup } },
	Models: { { Instance? } }, -- modèles clonables par les clients, dans le même ordre
	Placement: ArenaService.Placement,
	Participants: { [Player]: number },
	Seed: number,
	TimeLimit: number?,
	TeamNames: { string }?,
	AllowSkip: boolean?,
	Context: any,
}

local function describe(battle: Battle, options: Options): { [string]: any }
	local fighters: { [number]: any } = {}
	for _, f in battle.Sim.Fighters do
		local setup: Types.FighterSetup = f.Setup
		local model = options.Models[f.Team][f.Slot]
		fighters[f.Id] = {
			Id = f.Id, Team = f.Team, Slot = f.Slot, MobId = setup.MobId, Name = setup.Name, Title = setup.Title,
			Level = setup.Level, Roles = setup.Roles, Element = setup.Element, Style = setup.Style,
			MaxHealth = f.MaxHealth, Radius = f.Radius, Height = f.Height, Weight = f.Weight, Scale = setup.Scale,
			Mobility = setup.Mobility.Style, Abilities = setup.Abilities, Passives = setup.Passives,
			Portrait = setup.Portrait, Look = setup.Look, Model = model,
			-- Permet au client d'attendre l'arrivée complète d'un modèle tout juste copié.
			ModelSize = if model then #model:GetDescendants() else 0,
		}
	end
	local info: { [string]: any } = {
		Id = battle.Id, Center = battle.Placement.CFrame, Arena = battle.Placement.Spec, Private = battle.Placement.Private,
		TimeLimit = options.TimeLimit or CombatConfig.Battle.TimeLimit,
		IntroDuration = CombatConfig.Battle.IntroDuration,
		TeamNames = options.TeamNames, CanSkip = battle.AllowSkip, Fighters = fighters,
	}
	return info
end

function BattleManager.Create(options: Options): Battle
	lastId += 1
	local sim = Simulation.new({
		Seed = options.Seed, Teams = options.Teams, Arena = options.Placement.Spec, TimeLimit = options.TimeLimit,
	})
	local battle: Battle = {
		Id = lastId, Sim = sim, Placement = options.Placement, Participants = {}, Watchers = {}, Votes = {},
		AllowSkip = CombatConfig.Service.AllowSkip and options.AllowSkip ~= false,
		FastForward = false, RealTime = not options.Placement.Private, State = "Running", CloseAt = 0, Result = nil,
		Context = options.Context, Resolved = Signal.new(), Finished = Signal.new(), Janitor = Janitor.new(),
		_writer = Protocol.NewWriter(lastId, #sim.Fighters), _accumulator = 0, _info = {}, _poses = {}, _vitals = {},
	}
	for id = 1, #sim.Fighters do
		battle._poses[id] = { X = 0, Y = 0, Z = 0, Yaw = 0, State = 1, Flags = 0 }
		battle._vitals[id] = { Health = 1, Shield = 0, Energy = 0, Ultimate = 0 }
	end
	battle._info = describe(battle, options)
	battles[battle.Id] = battle
	for player, team in options.Participants do
		BattleManager.AddParticipant(battle, player, team)
	end
	refreshSpeed(battle)
	return battle
end

---------------------------------------------------------------------------------------------------
-- Déroulement
---------------------------------------------------------------------------------------------------
local function capture(battle: Battle)
	local sim = battle.Sim
	for _, f in sim.Fighters do
		local pose = battle._poses[f.Id]
		pose.X, pose.Y, pose.Z = f.Pos.x, f.Pos.y, f.Pos.z
		pose.Yaw = f.Yaw
		pose.State = STATE_INDEX[f.State] or 1
		pose.Flags = (if f.Alive then Flags.Alive else 0)
			+ (if f.Airborne or f.Pos.y > 0.15 then Flags.Airborne else 0)
			+ (if f.Untargetable then Flags.Hidden else 0)
			+ (if f.Mods.Stealth then Flags.Stealth else 0)
			+ (if sim.Now < f.InvulnerableUntil or f.Mods.Invulnerable then Flags.Invulnerable else 0)
			+ (if #f.Shields > 0 then Flags.Shielded else 0)
			+ (if f.Motion then Flags.Dashing else 0)
			+ (if f.Action then Flags.Acting else 0)
	end
	battle._writer:WriteTick(sim.Tick, battle._poses)
end

local function flush(battle: Battle)
	if battle._writer:Ticks() == 0 then
		return
	end
	local sim = battle.Sim
	for _, f in sim.Fighters do
		local vitals = battle._vitals[f.Id]
		local shield = 0
		for _, item in f.Shields do
			shield += item.Amount
		end
		vitals.Health = f.Health / f.MaxHealth
		vitals.Shield = shield / f.MaxHealth
		vitals.Energy = f.Energy / CombatConfig.Energy.Max
		vitals.Ultimate = f.Ultimate / CombatConfig.Ultimate.Max
	end
	local packet = battle._writer:Finish(battle._vitals, Simulation.DrainEvents(sim))
	broadcast(battle, "Frame", packet)
end

local function resolve(battle: Battle, result: Types.BattleResult)
	if battle.Result then
		return
	end
	battle.Result = result
	broadcast(battle, "Result", { Id = battle.Id, Result = result, Skipped = battle.FastForward })
	battle.Resolved:Fire(result)
end

function BattleManager.Close(battle: Battle)
	if battle.State == "Closed" then
		return
	end
	battle.State = "Closed"
	battles[battle.Id] = nil
	for player in table.clone(battle.Participants) do
		BattleManager.RemovePlayer(battle, player, true)
	end
	for player in table.clone(battle.Watchers) do
		BattleManager.RemovePlayer(battle, player, true)
	end
	local result = battle.Result
	if result then
		battle.Finished:Fire(result)
	end
	battle.Janitor:Destroy()
	-- Laisse aux gestionnaires déjà lancés le temps de se terminer avant de les oublier.
	battle.Resolved:Destroy()
	battle.Finished:Destroy()
end

function BattleManager.Cancel(battle: Battle)
	if battle.State == "Closed" then
		return
	end
	resolve(battle, {
		Winner = 0, Reason = "Cancelled", Duration = math.max(0, battle.Sim.Now - battle.Sim.FightStart),
		Survivors = { {}, {} }, Fighters = {},
	})
	BattleManager.Close(battle)
end

local function beginClosing(battle: Battle)
	battle.State = "Closing"
	battle.CloseAt = now + (if next(battle.Participants) then CombatConfig.Service.ResultTimeout else 3)
end

-- Avance un combat d'un pas ; protégé : une capacité mal configurée n'arrête pas les autres combats.
local function step(battle: Battle): boolean
	local ok, message = (xpcall :: any)(Simulation.Step, function(err)
		return debug.traceback(tostring(err))
	end, battle.Sim)
	if not ok then
		warn(`[Combat3v3] Combat {battle.Id} interrompu par une erreur :\n{message}`)
		BattleManager.Cancel(battle)
		return false
	end
	return true
end

local function runRealTime(battle: Battle, dt: number)
	local limit = CombatConfig.Simulation.MaxCatchUpTicks * TICK
	battle._accumulator = math.min(battle._accumulator + dt, limit)
	while battle._accumulator >= TICK do
		battle._accumulator -= TICK
		if not step(battle) then
			return
		end
		capture(battle)
		local sim = battle.Sim
		if sim.Result then
			resolve(battle, sim.Result)
		end
		if battle._writer:Ticks() >= TICKS_PER_PACKET or sim.Phase == "Done" then
			flush(battle)
		end
		if sim.Phase == "Done" then
			beginClosing(battle)
			return
		end
	end
end

-- Termine le combat d'une traite, dans la limite du temps de calcul accordé.
local function runFast(battle: Battle, deadline: number)
	local count = 0
	while battle.State == "Running" do
		if not step(battle) then
			return
		end
		table.clear(battle.Sim.Events)
		if battle.Sim.Result then
			resolve(battle, battle.Sim.Result)
			beginClosing(battle)
			return
		end
		count += 1
		if count % 8 == 0 and os.clock() >= deadline then
			return
		end
	end
end

function BattleManager.Update(dt: number)
	now += dt
	local deadline: number? = nil
	for _, battle in table.clone(battles) do
		if battle.State == "Running" then
			if battle.FastForward then
				deadline = deadline or os.clock() + CombatConfig.Service.FastForwardBudget
				runFast(battle, deadline :: number)
			else
				runRealTime(battle, dt)
			end
		elseif battle.State == "Closing" and (now >= battle.CloseAt or (not next(battle.Participants) and not next(battle.Watchers))) then
			BattleManager.Close(battle)
		end
	end
end

-- Arrêt du serveur : chaque combat en cours est mené à son terme pour que son résultat compte.
function BattleManager.FinishAll()
	for _, battle in table.clone(battles) do
		if battle.State == "Running" then
			battle.FastForward = true
			runFast(battle, math.huge)
		end
		BattleManager.Close(battle)
	end
end

---------------------------------------------------------------------------------------------------
-- Consultation
---------------------------------------------------------------------------------------------------
function BattleManager.Get(id: number): Battle?
	return battles[id]
end

function BattleManager.GetByPlayer(player: Player): Battle?
	return playing[player]
end

function BattleManager.All(): { [number]: Battle }
	return battles
end

function BattleManager.Count(): number
	local count = 0
	for _ in battles do
		count += 1
	end
	return count
end

return BattleManager
