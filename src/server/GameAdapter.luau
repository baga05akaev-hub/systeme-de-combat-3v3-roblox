--!strict
--[[
	╔══════════════════════════════════════════════════════════════════════════════════════════╗
	║  LE SEUL FICHIER À ADAPTER À TON JEU                                                     ║
	║  Le moteur de combat ne connaît ni ton inventaire, ni ton farming, ni ta progression.    ║
	║  Il demande tout ici, et il rend le résultat ici.                                        ║
	╚══════════════════════════════════════════════════════════════════════════════════════════╝

	Rien n'est obligatoire : par défaut, l'adaptateur comprend déjà
	  - un identifiant texte                    "Gorath"
	  - un modèle Roblox avec des attributs     Health, Attack, Defense, Speed, Role, Level…
	  - une table de ton jeu                    { Id = "Loup", HP = 300, ATK = 25, Role = "Assassin" }
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Types = require(ReplicatedStorage.Combat3v3.Types)

local GameAdapter = {}

-- Dossiers (dans ReplicatedStorage ou ServerStorage) où chercher le modèle d'un mob par son nom.
GameAdapter.ModelFolders = { "Mobs", "Monsters", "Monstres", "Pets", "Units", "Enemies", "NPCs", "Characters" }

-- Noms de champs reconnus, du plus prioritaire au moins prioritaire. Ajoute les tiens si besoin.
GameAdapter.Aliases = {
	Id = { "MobId", "Id", "ID", "Key", "Name" },
	Name = { "DisplayName", "Name", "Nom" },
	Level = { "Level", "Lvl", "Niveau" },
	Role = { "Role", "Class", "Classe" },
	Element = { "Element", "Élément" },
	Health = { "MaxHealth", "Health", "MaxHP", "HP", "PV", "Vie" },
	Attack = { "Attack", "ATK", "Damage", "Strength", "Attaque", "Degats", "Force" },
	Defense = { "Defense", "Defence", "DEF", "Armor", "Armure" },
	Speed = { "Speed", "WalkSpeed", "Vitesse" },
	CritChance = { "CritChance", "Crit" },
	CritDamage = { "CritDamage" },
}

-- Correspondance entre les rôles de ton jeu et ceux du moteur.
GameAdapter.RoleNames = {
	Tank = "Tank", Defenseur = "Tank", Guardian = "Tank", Gardien = "Tank",
	Attacker = "Attacker", Attaquant = "Attacker", Warrior = "Attacker", Guerrier = "Attacker", DPS = "Attacker", Fighter = "Attacker",
	Healer = "Healer", Soigneur = "Healer", Heal = "Healer", Priest = "Healer",
	Assassin = "Assassin", Rogue = "Assassin",
	Mage = "Mage", Caster = "Mage", Ranged = "Mage", Archer = "Mage",
	Support = "Support", Soutien = "Support", Buffer = "Support",
}

local function read(source: any, names: { string }): any
	for _, name in names do
		local value: any
		if typeof(source) == "Instance" then
			value = (source :: Instance):GetAttribute(name)
			if value == nil then
				local child = (source :: Instance):FindFirstChild(name)
				if child and child:IsA("ValueBase") then
					value = (child :: any).Value
				end
			end
		else
			value = source[name]
		end
		if value ~= nil then
			return value
		end
	end
	return nil
end

local function findModel(id: string): Instance?
	for _, container in { ReplicatedStorage :: Instance, ServerStorage :: Instance } do
		for _, name in GameAdapter.ModelFolders do
			local folder = container:FindFirstChild(name)
			local model = folder and folder:FindFirstChild(id, true)
			if model and model:IsA("Model") then
				return model
			end
		end
	end
	return nil
end

--[[
	1) TON MOB → UN COMBATTANT
	"mob" est ce que tu as mis dans Teams au moment d'appeler CombatService.StartBattle.
	Remplace le contenu de cette fonction si ton jeu range ses mobs autrement, par exemple :

		local data = MobDatabase[mob.MobId]              -- ta base de mobs
		return {
			MobId = mob.MobId,
			Name = data.DisplayName,
			Level = mob.Level,
			Role = data.Role,                            -- "Tank", "Healer", "Mage"…
			Stats = { Health = MobStats.GetHealth(mob), Attack = MobStats.GetAttack(mob), Defense = 0 },
			Model = ReplicatedStorage.Mobs[mob.MobId],   -- jamais modifié, seulement copié
		}
]]
function GameAdapter.GetMob(mob: any, _player: Player?): Types.MobEntry
	if type(mob) == "string" then
		return { MobId = mob, Model = findModel(mob) }
	end
	local isInstance = typeof(mob) == "Instance"
	if not isInstance and type(mob) ~= "table" then
		error(`[Combat3v3] GameAdapter.GetMob ne sait pas lire ce mob : {typeof(mob)}`)
	end
	local aliases = GameAdapter.Aliases
	local id: string = if isInstance then tostring(read(mob, { "MobId", "Id" }) or mob.Name) else tostring(read(mob, aliases.Id) or "Mob")
	local role = read(mob, aliases.Role)
	local roles: any = if isInstance then nil else mob.Roles

	local health = read(mob, aliases.Health)
	if health == nil and isInstance then
		local humanoid = mob:FindFirstChildOfClass("Humanoid")
		health = if humanoid then humanoid.MaxHealth else nil
	end
	local stats: any = if not isInstance and type(mob.Stats) == "table" then mob.Stats else nil
	local function stat(name: string): number?
		local value = if stats then read(stats, aliases[name]) else nil
		if value == nil then
			value = if name == "Health" then health else read(mob, aliases[name])
		end
		return tonumber(value)
	end
	return {
		MobId = id,
		Name = if isInstance then read(mob, { "DisplayName" }) or mob.Name else read(mob, aliases.Name),
		Level = tonumber(read(mob, aliases.Level)),
		Role = if role ~= nil then GameAdapter.RoleNames[tostring(role)] or tostring(role) else nil,
		Roles = roles,
		Element = read(mob, aliases.Element),
		Stats = {
			Health = stat("Health"), Attack = stat("Attack"), Defense = stat("Defense"),
			Speed = stat("Speed"), CritChance = stat("CritChance"), CritDamage = stat("CritDamage"),
		} :: any,
		Abilities = if isInstance then nil else mob.Abilities,
		Passives = if isInstance then nil else mob.Passives,
		Model = if isInstance then mob else (mob.Model or findModel(id)),
		Portrait = read(mob, { "Portrait", "Icon", "Image" }),
		Skill = tonumber(read(mob, { "Skill" })),
	}
end

--[[
	2) LE RÉSULTAT EST CONNU (tout de suite, côté serveur : c'est ici qu'il faut donner les récompenses).
	Le joueur, lui, voit encore la fin du combat pendant quelques secondes.
	result.Winner : 0 = égalité, 1 ou 2. context : la table Context passée à StartBattle.
]]
function GameAdapter.OnResolved(_result: Types.BattleResult, _context: any)
end

-- 3) LA PRÉSENTATION EST TERMINÉE : bon moment pour afficher tes propres écrans.
function GameAdapter.OnFinished(_result: Types.BattleResult, _context: any)
end

-- 4) Un joueur demande à regarder un combat qui n'est pas le sien.
function GameAdapter.CanSpectate(_player: Player, isPublic: boolean, _context: any): boolean
	return isPublic
end

return GameAdapter
