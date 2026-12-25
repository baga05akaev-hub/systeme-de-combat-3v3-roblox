-- Le validateur ne doit rien signaler sur la configuration livrée, et tout signaler sur une configuration cassée.
local Shared = game:GetService("ReplicatedStorage").Combat3v3
local Server = game:GetService("ServerScriptService").Combat3v3Server
local Validator = require(Server.DefinitionValidator)
local problems = Validator.Check()
for _, problem in problems do
	print("  inattendu :", problem)
end
assert(#problems == 0, "configuration livrée invalide")

local Abilities = require(Shared.Config.AbilityDefinitions)
local Mobs = require(Shared.Config.MobDefinitions)
Abilities.Cassee = {
	Kind = "Bidule", Target = "Enemy", Range = { 0 }, Cooldown = -1, Windup = 0.2, Duration = 0.5, Damage = 12,
	Steps = {
		{ At = 0.4, Do = "Strike", Hit = { Power = 1, Wheight = "Light", Statuses = { { Id = "Brulure", Duration = 1 } } } },
		{ At = 0.2, Do = "Teleportation" },
		{ At = 0.9, Do = "Projectile" },
	},
	Clips = { { Clip = "Inconnu", At = 0 } },
}
Mobs.Casse = { Name = "X", Roles = { "Danseur" }, Element = "Fire", Style = "Arc", Temperament = "Zen", Stats = { Health = 0, Attack = 0, Defense = 0 }, Abilities = { "Rien" }, Passives = { "Nul" } }
local found = table.concat(Validator.Check(), "\n")
for _, expected in {
	'champ inconnu "Damage"', 'Kind "Bidule"', "Cooldown doit être au moins 0", "il manque le nom affiché", "Range doit avoir la forme",
	'champ inconnu "Wheight"', 'effet de statut inconnu "Brulure"', 'action "Teleportation" inconnue', "rangées par At croissant",
	"dépasse la durée", "a besoin d'un champ Hit", 'animation "Inconnu"', 'rôle inconnu "Danseur"', 'tempérament inconnu "Zen"',
	'Style "Arc"', "Stats.Health doit être au moins 1", 'capacité inconnue "Rien"', "au moins une capacité de type Basic", 'passif inconnu "Nul"',
} do
	assert(string.find(found, expected, 1, true), "non détecté : " .. expected .. "\n" .. found)
end
Abilities.Cassee, Mobs.Casse = nil, nil
print("validateur : configuration livrée correcte, 19 types d'erreurs détectés")
