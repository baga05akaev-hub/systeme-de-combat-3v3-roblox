--!strict
--[[
	Transforme un mob du jeu (MobEntry, fourni par l'adaptateur) en fiche de combattant complète.

	Ordre de priorité pour chaque valeur :
	  1. ce que fournit l'adaptateur (tes vraies données) ;
	  2. MobDefinitions[MobId], si le mob y est décrit ;
	  3. les valeurs par défaut de son rôle.
	Un mob inconnu, avec seulement un rôle et des stats, est donc immédiatement jouable.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local AbilityDefinitions = require(Shared.Config.AbilityDefinitions)
local CombatConfig = require(Shared.Config.CombatConfig)
local MobDefinitions = require(Shared.Config.MobDefinitions)
local PassiveDefinitions = require(Shared.Config.PassiveDefinitions)
local RoleDefinitions = require(Shared.Config.RoleDefinitions)
local Types = require(Shared.Types)

local RosterBuilder = {}

local function finite(value: any, fallback: number, minimum: number, maximum: number): number
	if type(value) ~= "number" or value ~= value then
		return fallback
	end
	return math.clamp(value, minimum, maximum)
end

-- Sans rôle renseigné, on le déduit du profil de stats.
local function inferRole(stats: any): string
	if type(stats) ~= "table" then
		return "Attacker"
	end
	local health = finite(stats.Health, 1, 1, math.huge)
	local attack = finite(stats.Attack, 1, 0.001, math.huge)
	local ratio = health / attack
	if ratio > 21 then
		return "Tank"
	elseif ratio < 9.5 then
		return "Assassin"
	end
	return "Attacker"
end

local function validRoles(roles: { string }): { string }
	local result = {}
	for _, role in roles do
		if RoleDefinitions[role] and not table.find(result, role) and #result < 3 then
			table.insert(result, role)
		elseif not RoleDefinitions[role] then
			warn(`[Combat3v3] Rôle inconnu "{role}" ignoré (rôles valides : voir RoleDefinitions).`)
		end
	end
	return result
end

function RosterBuilder.Build(entry: Types.MobEntry): Types.FighterSetup
	local def = MobDefinitions[entry.MobId]
	local roles = validRoles(entry.Roles or (if entry.Role then { entry.Role } else nil) or (if def then def.Roles else nil) or {})
	if #roles == 0 then
		roles = { inferRole(entry.Stats) }
	end
	local role = RoleDefinitions[roles[1]]

	local base: any = if def then def.Stats else role.DefaultStats
	local given: any = entry.Stats or {}
	local huge = 1e12
	local stats = {
		Health = finite(given.Health, base.Health, 1, huge),
		Attack = finite(given.Attack, base.Attack, 0.001, huge),
		Defense = finite(given.Defense, base.Defense, 0, 1e6),
		Speed = finite(given.Speed, base.Speed or role.DefaultStats.Speed, 12, 42),
		CritChance = finite(given.CritChance, base.CritChance or role.DefaultStats.CritChance, 0, 1),
		CritDamage = finite(given.CritDamage, base.CritDamage or 1.6, 1, 5),
	}

	local abilities: { string } = {}
	local wanted: { string } = entry.Abilities or (if def then def.Abilities else role.DefaultAbilities)
	for _, id in wanted do
		if AbilityDefinitions[id] then
			if not table.find(abilities, id) and #abilities < 12 then
				table.insert(abilities, id)
			end
		else
			warn(`[Combat3v3] Capacité inconnue "{id}" pour le mob "{entry.MobId}".`)
		end
	end
	-- Un mob doit toujours pouvoir attaquer : sans attaque de base valide, on prend celle du rôle.
	local hasBasic = false
	for _, id in abilities do
		hasBasic = hasBasic or AbilityDefinitions[id].Kind == "Basic"
	end
	if not hasBasic then
		table.insert(abilities, 1, role.DefaultAbilities[1])
	end

	local passives: { string } = {}
	local wantedPassives: { string } = entry.Passives or (if def then def.Passives or {} else role.DefaultPassives)
	for _, id in wantedPassives do
		if PassiveDefinitions[id] then
			table.insert(passives, id)
		else
			warn(`[Combat3v3] Passif inconnu "{id}" pour le mob "{entry.MobId}".`)
		end
	end

	return {
		MobId = entry.MobId,
		ModelKey = entry.MobId,
		Name = entry.Name or (if def then def.Name else entry.MobId),
		Title = if def and def.Title then def.Title else "",
		Level = entry.Level,
		Roles = roles,
		Element = entry.Element or (if def then def.Element else "Neutral"),
		Style = if def and def.Style then def.Style else role.DefaultStyle,
		Temperament = if def and def.Temperament then def.Temperament else role.DefaultTemperament,
		Stats = stats,
		Weight = if def and def.Weight then def.Weight else role.DefaultWeight,
		Scale = if def and def.Scale then def.Scale else 1,
		Mobility = if def and def.Mobility then def.Mobility else role.Mobility,
		Abilities = abilities,
		Passives = passives,
		Traits = if def and def.Traits then def.Traits else {},
		Skill = finite(entry.Skill, CombatConfig.AI.DefaultSkill, 0, 1),
		Portrait = entry.Portrait,
		Look = if def then def.Look else nil,
	}
end

function RosterBuilder.BuildTeam(entries: { Types.MobEntry }): { Types.FighterSetup }
	local team = {}
	for index, entry in entries do
		if index > 3 then
			break
		end
		table.insert(team, RosterBuilder.Build(entry))
	end
	return team
end

return RosterBuilder
