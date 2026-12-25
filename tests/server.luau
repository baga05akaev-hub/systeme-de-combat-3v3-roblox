--!nolint
-- Le vrai code serveur (service, réseau, adaptateur) exécuté dans le Roblox de test : sécurité, déconnexions, nettoyage.
-- Lancement : lune run tests/server.luau
local roblox = require("@lune/roblox")
local Mock = require("./roblox/mock")
Mock.Quiet = true

local server = Mock.StartServer()
local Service = Mock.Require(server, "ServerScriptService.Combat3v3Server.CombatService")
local Manager = Mock.Require(server, "ServerScriptService.Combat3v3Server.BattleManager")
local Protocol = Mock.Require(server, "ReplicatedStorage.Combat3v3.Net.Protocol")
local Remotes = server:GetService("ReplicatedStorage"):FindFirstChild("Combat3v3Remotes")

local passed = 0
local function check(label, condition, detail)
	if not condition then
		error(`ÉCHEC : {label} {tostring(detail or "")}`, 2)
	end
	passed += 1
end

local TEAM_A, TEAM_B = { "Gorath", "Kaien", "Seraphine" }, { "Aldric", "Nyx", "Ignis" }

-- Joueur qui enregistre ce qu'il reçoit et peut envoyer n'importe quoi.
local function join(name, options)
	options = options or {}
	options.Scripts = false
	local player, client = Mock.Join(name, options)
	local remotes = client:GetService("ReplicatedStorage"):FindFirstChild("Combat3v3Remotes")
	local log = { Start = {}, Frame = {}, Result = {}, End = {}, Votes = {} }
	remotes.Stream.OnClientEvent:Connect(function(kind, payload)
		table.insert(log[kind], payload)
	end)
	return player, remotes.Request, log, client
end

-- 1. Déroulement normal -----------------------------------------------------------------------------
local alice, aliceRequest, aliceLog = join("Alice")
local resolved, finished = nil, nil
local battle, problem = Service.StartBattle({
	Teams = { TEAM_A, TEAM_B }, Players = { alice }, Context = { Reward = 250 }, Seed = 7,
	OnResolved = function(result, context) resolved = { result, context } end,
	OnFinished = function(result) finished = result end,
})
check("le combat démarre", battle, problem)
check("attribut posé sur le joueur", alice:GetAttribute("InCombat3v3") == battle.Id)
local again, reason = Service.StartBattle({ Teams = { TEAM_A, TEAM_B }, Players = { alice } })
check("un joueur ne peut pas être dans deux combats", again == nil and string.find(reason, "déjà en combat"))
Mock.Advance(1)
check("présentation reçue", #aliceLog.Start == 1 and aliceLog.Start[1].Mode == "Focus" and #aliceLog.Start[1].Fighters == 6)
check("flux d'environ 10 images par seconde", #aliceLog.Frame >= 8 and #aliceLog.Frame <= 11, #aliceLog.Frame)
local steps = 0
while not resolved and steps < 60 * 130 do
	Mock.Step(1 / 60)
	steps += 1
end
check("résultat connu", resolved and resolved[1].Winner == 1 and resolved[2].Reward == 250)
Mock.Advance(0.2)
check("résultat transmis au client", #aliceLog.Result == 1 and aliceLog.Result[1].Result.Winner == 1 and not aliceLog.Result[1].Skipped)
Mock.Advance(12)
check("le combat attend la fermeture de l'écran de résultat", finished == nil and #aliceLog.End == 0)
aliceRequest:FireServer("Leave", battle.Id)
Mock.Advance(0.5)
check("présentation terminée", finished ~= nil and #aliceLog.End == 1 and Manager.Count() == 0)
check("attribut retiré", alice:GetAttribute("InCombat3v3") == nil)

-- Les images reçues doivent être continues et décrire tout le combat.
local expected, kinds = 1, {}
for _, packet in aliceLog.Frame do
	local frame = Protocol.Decode(packet)
	check("images sans trou", frame.FirstTick == expected, `{frame.FirstTick} au lieu de {expected}`)
	expected += frame.Ticks
	for _, event in frame.Events do kinds[event.K] = (kinds[event.K] or 0) + 1 end
end
check("évènements présents", kinds.Phase and kinds.Phase >= 3 and kinds.Hit > 20 and kinds.Death >= 3 and kinds.Action > 20)

-- 2. Client malveillant -----------------------------------------------------------------------------
battle = Service.StartBattle({ Teams = { TEAM_A, TEAM_B }, Players = { alice }, Seed = 8 })
local before = battle.Sim.Fighters[1].Health
local intrus, intrusRequest, intrusLog = join("Intrus")
for _, args in {
	{ "Skip", battle.Id }, { "Leave", battle.Id }, { "Kill", battle.Id }, { "Skip" }, { nil }, { {}, {} }, { "Skip", "1" }, { "Skip", 0 / 0 },
	{ "Skip", math.huge }, { "Win", battle.Id, 1 }, { "Damage", battle.Id, 1, 99999 }, { "Skip", { battle.Id } }, { 12, 12 },
} do
	intrusRequest:FireServer(table.unpack(args, 1, 4))
end
Mock.Advance(1.5)
check("un joueur extérieur ne peut rien déclencher", not battle.FastForward and battle.State == "Running" and #intrusLog.Start == 0)
for _ = 1, 500 do aliceRequest:FireServer("Win", battle.Id, 1) end
Mock.Advance(0.5)
check("demandes inconnues ignorées", battle.State == "Running" and battle.Result == nil and battle.Sim.Fighters[1].Health == before)
Mock.Advance(3)
aliceRequest:FireServer("Skip", battle.Id)
Mock.Advance(0.5)
check("« Passer » : la fin est calculée par le serveur", battle.Result and aliceLog.Result[2].Skipped == true)
aliceRequest:FireServer("Leave", battle.Id)
Mock.Advance(0.5)
check("combat libéré", Manager.Count() == 0)

-- 3. Deux joueurs : il faut l'accord des deux pour passer -----------------------------------------------
local bob, bobRequest, bobLog = join("Bob")
battle = Service.StartBattle({ Teams = { TEAM_A, TEAM_B }, Players = { { alice }, { bob } } })
Mock.Advance(0.5)
check("chacun voit son camp", aliceLog.Start[3].Team == 1 and bobLog.Start[1].Team == 2)
Mock.Advance(2)
aliceRequest:FireServer("Skip", battle.Id)
Mock.Advance(0.3)
check("un seul vote ne suffit pas", not battle.FastForward and bobLog.Votes[1].Votes == 1 and bobLog.Votes[1].Total == 2)
bobRequest:FireServer("Skip", battle.Id)
Mock.Advance(0.3)
check("deux votes suffisent", battle.Result ~= nil)
aliceRequest:FireServer("Leave", battle.Id)
bobRequest:FireServer("Leave", battle.Id)
Mock.Advance(0.5)
check("combat libéré", Manager.Count() == 0)

-- 4. Déconnexion en plein combat ------------------------------------------------------------------------
local rewarded = 0
battle = Service.StartBattle({ Teams = { TEAM_A, TEAM_B }, Players = { bob }, OnResolved = function() rewarded += 1 end })
Mock.Advance(6)
check("combat en cours", battle.Result == nil)
Mock.Leave(bob)
Mock.Advance(1)
check("le résultat est quand même calculé", rewarded == 1 and Manager.Count() == 0)

-- 5. Combat dans la map : les passants le voient, puis cessent de le recevoir en s'éloignant ----------------
local arena = Mock.Create("Part", server:GetService("Workspace"), { Name = "Arene", Size = roblox.Vector3.new(120, 4, 120), Anchored = true })
arena:AddTag("Combat3v3Arena")
arena.CFrame = roblox.CFrame.new(300, 10, 0)
battle = Service.StartBattle({ Teams = { TEAM_A, { "Raijin" } }, Players = {}, Arena = "Map" })
check("arène de la map réservée", battle.Placement.Instance == arena and math.abs(battle.Placement.CFrame.Position.Y - 12) < 0.01 and battle.Placement.Spec.Radius == 58)
local other = Service.StartBattle({ Teams = { { "Nyx" }, { "Raijin" } }, Players = {}, Arena = "Map" })
check("arène occupée : repli sur une arène privée", other.Placement.Private)
intrus.Character:PivotTo(roblox.CFrame.new(320, 12, 30))
Mock.Advance(2)
check("un passant voit le combat", #intrusLog.Start == 1 and intrusLog.Start[1].Mode == "Ambient" and #intrusLog.Frame > 5)
check("un combat privé sans spectateur est réglé aussitôt", other.Result ~= nil)
intrus.Character:PivotTo(roblox.CFrame.new(-900, 12, 30))
Mock.Advance(1.5)
check("il ne le reçoit plus en s'éloignant", #intrusLog.End == 1)
local count = #intrusLog.Frame
Mock.Advance(1)
check("plus aucune image envoyée", #intrusLog.Frame <= count + 1)
Manager.Cancel(battle)
Mock.Advance(0.2)
check("arène rendue", Manager.Count() == 0 and Service.StartBattle({ Teams = { { "Nyx" }, { "Lyra" } }, Arena = "Map" }).Placement.Instance == arena)
Manager.FinishAll()

-- 6. Paramètres invalides et capacité cassée ----------------------------------------------------------------
for label, options in {
	["trois équipes"] = { Teams = { TEAM_A, TEAM_B, TEAM_A } }, ["équipe vide"] = { Teams = { {}, TEAM_B } },
	["quatre mobs"] = { Teams = { { "Nyx", "Nyx", "Nyx", "Nyx" }, TEAM_B } }, ["pas d'équipe"] = {}, ["mob illisible"] = { Teams = { { 12 }, TEAM_B } },
} do
	local result, message = Service.StartBattle(options)
	check("refusé proprement : " .. label, result == nil and type(message) == "string")
end
local Abilities = Mock.Require(server, "ReplicatedStorage.Combat3v3.Config.AbilityDefinitions")
Abilities.Piegee = table.clone(Abilities.BladeDance)
Abilities.Piegee.Steps = { { At = 0.1, Do = "Strike", Hit = { Power = 1, Weight = "Light", Reaction = "Flinch" }, Range = 9, Arc = 200 }, { At = 0.4, Do = "Strike", Hit = { Power = "beaucoup", Weight = "Light" }, Range = 9, Arc = 200 } }
local impossible, cause = Service.StartBattle({ Teams = { { { Id = "Test", Role = "Attacker", Abilities = { "Piegee" } } }, { "Nyx" } }, Players = { alice } })
check("une capacité illisible refuse le combat sans bloquer le joueur", impossible == nil and string.find(cause, "impossible à préparer") and Manager.GetByPlayer(alice) == nil and Manager.Count() == 0, cause)
Abilities.Piegee.Steps[2] = { At = 0.4, Do = "Strike", Hit = { Power = 1, Weight = "Light" }, Range = 9, Arc = "large" }
local warnings = #Mock.Warnings
local broken = Service.StartBattle({ Teams = { { { Id = "Test", Role = "Attacker", Abilities = { "Piegee" } } }, { "Nyx" } }, Players = { alice } })
local healthy = Service.StartBattle({ Teams = { TEAM_A, TEAM_B }, Players = { intrus } })
Mock.Advance(12)
check("une capacité cassée annule seulement son combat", broken.State == "Closed" and broken.Result.Reason == "Cancelled" and healthy.State == "Running")
check("l'erreur est signalée", #Mock.Warnings > warnings and string.find(Mock.Warnings[#Mock.Warnings], "interrompu par une erreur"), Mock.Warnings[#Mock.Warnings])
check("le joueur est libéré", alice:GetAttribute("InCombat3v3") == nil)
Manager.Cancel(healthy)

-- 7. Modèle du jeu : jamais modifié, scripts retirés de la copie ----------------------------------------------
local storage = server:GetService("ServerStorage")
local folder = Mock.Create("Folder", storage, { Name = "Mobs" })
local wolf = Mock.Create("Model", folder, { Name = "Loup" })
local body = Mock.Create("Part", wolf, { Name = "HumanoidRootPart" })
Mock.Create("Script", wolf, { Name = "IA" })
wolf:SetAttribute("Role", "Assassin")
wolf:SetAttribute("HP", 900)
wolf:SetAttribute("ATK", 80)
battle = Service.StartBattle({ Teams = { { "Loup", wolf }, { "Aldric" } }, Players = { alice } })
local setup = battle.Sim.Fighters[2].Setup
check("attributs du modèle lus", setup.Roles[1] == "Assassin" and setup.Stats.Health == 900 and setup.Stats.Attack == 80)
Mock.Advance(0.2)
local seen = aliceLog.Start[#aliceLog.Start].Fighters[1].Model
check("modèle visible du client", seen and seen:FindFirstChild("HumanoidRootPart") and not seen:FindFirstChild("IA"))
check("modèle d'origine intact", wolf:FindFirstChild("IA") and wolf.Parent == folder)
Manager.Cancel(battle)

-- 8. Charge et fermeture du serveur ----------------------------------------------------------------------------
local many, results = {}, 0
for index = 1, 24 do
	local item, message = Service.StartBattle({ Teams = { TEAM_A, TEAM_B }, Players = {}, Arena = { CFrame = roblox.CFrame.new(index * 500, 0, 0), Radius = 50 }, OnResolved = function() results += 1 end })
	check("combat simultané " .. index, item, message)
end
local refused, why = Service.StartBattle({ Teams = { TEAM_A, TEAM_B } })
check("limite de combats respectée", refused == nil and string.find(why, "trop de combats"))
Mock.Advance(1)
local clock = os.clock()
Mock.Advance(5, 1 / 60)
local cost = (os.clock() - clock) / 300 * 1000
check("aucun combat dans la map n'est accéléré", results == 0 and Manager.Count() == 24)
Mock.Shutdown()
check("fermeture : tous les résultats sont rendus", results == 24 and Manager.Count() == 0)

-- 9. Calcul instantané et répartition -----------------------------------------------------------------------------
local report = Service.Simulate({ Teams = { TEAM_A, TEAM_B }, Seed = 7 })
check("Simulate donne le même vainqueur que le combat affiché", report.Winner == 1)

Mock.Advance(2)
check("aucune erreur d'exécution", #Mock.Errors == 0, Mock.Errors[1])
print(`serveur : {passed} vérifications réussies ; 24 combats simultanés = {string.format("%.2f", cost)} ms par image ; propriétés obsolètes utilisées : {next(Mock.Deprecated) or "aucune"}`)
