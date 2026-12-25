--!strict
--[[
	Vérifie les fichiers de configuration au démarrage du serveur et explique clairement chaque
	erreur (nom mal orthographié, capacité inexistante, étape hors de la durée…).
	Une erreur n'arrête jamais le jeu : elle est affichée dans la sortie.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = ReplicatedStorage.Combat3v3.Config
local AbilityDefinitions = require(Config.AbilityDefinitions)
local AnimationConfig = require(Config.AnimationConfig)
local MobDefinitions = require(Config.MobDefinitions)
local PassiveDefinitions = require(Config.PassiveDefinitions)
local RoleDefinitions = require(Config.RoleDefinitions)
local StatusDefinitions = require(Config.StatusDefinitions)
local SynergyDefinitions = require(Config.SynergyDefinitions)
local TemperamentDefinitions = require(Config.TemperamentDefinitions)
local AbilityEffects = require(script.Parent.Simulation.AbilityEffects)

local DefinitionValidator = {}

local function set(text: string): { [string]: boolean }
	local result = {}
	for word in string.gmatch(text, "%S+") do
		result[word] = true
	end
	return result
end

local ABILITY_KEYS = set("Name Description Kind Element Target Range Cooldown Energy Windup Duration Armor Track Turn LockAim Steps Clips Tags CancelInto Conditions AI")
local STEP_KEYS = set([[At Do Hit Range Arc Radius MaxTargets Air Mode Speed Distance StopAt Width Length Through IFrames Height
	Duration Every Delay Center Count Interval Spread Scatter Homing Life Pierce Clash Explode Visual Size Who Power MaxHealthRatio
	Statuses Enemy Ally Strength Jumps JumpRange Falloff Cleanse Energy Final Fx Sfx]])
local HIT_KEYS = set("Power Weight Reaction Force Lift Direction Stun Poise Statuses Unblockable Backstab Execute Lifesteal")
local CONDITION_KEYS = set("SelfHealthBelow SelfHealthAbove TargetHealthBelow TargetAirborne TargetGrounded TargetHasStatus EnemiesWithin AlliesAlive")
local KINDS = set("Basic Heavy Active Defensive Movement Ultimate")
local TARGETS = set("Enemy Ally Self")
local ARMORS = set("None Light Heavy Full")
local WEIGHTS = set("Light Medium Heavy Ultimate")
local REACTIONS = set("None Flinch Stagger Knockback Launch Slam")
local DIRECTIONS = set("Away TowardAlly TowardCaster Forward")
local TRIGGERS = set("OnHit OnLowHealth OnKill OnCast OnAllyLow OnDodge OnParry Stat")
local CATEGORIES = set("HardCC SoftCC DoT Buff Debuff")
local STYLES = set("Fists Blade Dagger Staff Hammer")

function DefinitionValidator.Check(): { string }
	local problems: { string } = {}
	local function report(where: string, text: string)
		table.insert(problems, `{where} : {text}`)
	end
	local function unknownKeys(where: string, object: any, allowed: { [string]: boolean })
		for key in object do
			if not allowed[key] then
				report(where, `champ inconnu "{key}" (faute de frappe ?)`)
			end
		end
	end
	local function choice(where: string, label: string, value: any, allowed: { [string]: boolean })
		if value ~= nil and not allowed[value] then
			local names = {}
			for name in allowed do
				table.insert(names, name)
			end
			table.sort(names)
			report(where, `{label} "{value}" invalide. Valeurs possibles : {table.concat(names, ", ")}`)
		end
	end
	local function number(where: string, label: string, value: any, minimum: number)
		if type(value) ~= "number" or value ~= value then
			report(where, `{label} doit être un nombre`)
		elseif value < minimum then
			report(where, `{label} doit être au moins {minimum}`)
		end
	end
	local function statuses(where: string, list: any)
		for _, spec in list or {} do
			if not StatusDefinitions[spec.Id] then
				report(where, `effet de statut inconnu "{spec.Id}" (voir StatusDefinitions)`)
			end
			number(where, `durée de l'effet {spec.Id}`, spec.Duration, 0)
		end
	end
	local function hit(where: string, spec: any)
		unknownKeys(where, spec, HIT_KEYS)
		number(where, "Hit.Power", spec.Power, 0)
		choice(where, "Hit.Weight", spec.Weight, WEIGHTS)
		choice(where, "Hit.Reaction", spec.Reaction, REACTIONS)
		choice(where, "Hit.Direction", spec.Direction, DIRECTIONS)
		statuses(where, spec.Statuses)
	end

	for id, definition in AbilityDefinitions do
		local where = `Capacité {id}`
		local ability: any = definition
		unknownKeys(where, ability, ABILITY_KEYS)
		choice(where, "Kind", ability.Kind or "?", KINDS)
		choice(where, "Target", ability.Target or "?", TARGETS)
		choice(where, "Armor", ability.Armor, ARMORS)
		number(where, "Cooldown", ability.Cooldown, 0)
		number(where, "Windup", ability.Windup, 0)
		number(where, "Duration", ability.Duration, 0.05)
		if type(ability.Name) ~= "string" then
			report(where, "il manque le nom affiché (Name)")
		end
		if type(ability.Range) ~= "table" or type(ability.Range[1]) ~= "number" or type(ability.Range[2]) ~= "number" then
			report(where, "Range doit avoir la forme { minimum, maximum }")
		end
		if ability.Conditions then
			unknownKeys(`{where}, Conditions`, ability.Conditions, CONDITION_KEYS)
		end
		if type(ability.Steps) ~= "table" or #ability.Steps == 0 then
			report(where, "il faut au moins une étape dans Steps")
		else
			local previous = 0
			for index, step in ability.Steps do
				local at = `{where}, étape {index}`
				unknownKeys(at, step, STEP_KEYS)
				if not AbilityEffects.Handlers[step.Do] then
					report(at, `action "{tostring(step.Do)}" inconnue`)
				end
				number(at, "At", step.At, 0)
				if type(step.At) == "number" then
					if type(ability.Duration) == "number" and step.At > ability.Duration then
						report(at, `At ({step.At}) dépasse la durée de la capacité ({ability.Duration})`)
					end
					if step.At < previous then
						report(at, "les étapes doivent être rangées par At croissant")
					end
					previous = step.At
				end
				if step.Hit then
					hit(at, step.Hit)
				elseif step.Do == "Strike" or step.Do == "Projectile" or step.Do == "Beam" or step.Do == "Chain" or step.Do == "Barrage" then
					report(at, `une étape {step.Do} a besoin d'un champ Hit`)
				end
				if step.Explode then
					hit(`{at}, Explode`, step.Explode.Hit)
				end
				if step.Final then
					hit(`{at}, Final`, step.Final)
				elseif step.Do == "Barrage" then
					report(at, "une étape Barrage a besoin d'un coup final (Final)")
				end
				statuses(at, step.Statuses)
				statuses(at, step.Enemy and step.Enemy.Statuses)
				statuses(at, step.Ally and step.Ally.Statuses)
			end
		end
		for _, cue in ability.Clips or {} do
			if not AnimationConfig.Clips[cue.Clip] then
				report(where, `animation "{cue.Clip}" absente d'AnimationConfig.Clips`)
			end
		end
	end

	local function abilityList(where: string, list: { string })
		local basic = false
		for _, id in list do
			local ability = AbilityDefinitions[id]
			if not ability then
				report(where, `capacité inconnue "{id}"`)
			elseif ability.Kind == "Basic" then
				basic = true
			end
		end
		if not basic then
			report(where, "il faut au moins une capacité de type Basic")
		end
	end
	local function passiveList(where: string, list: { string }?)
		for _, id in (list or {}) :: { string } do
			if not PassiveDefinitions[id] then
				report(where, `passif inconnu "{id}"`)
			end
		end
	end

	for id, role in RoleDefinitions do
		abilityList(`Rôle {id}`, role.DefaultAbilities)
		passiveList(`Rôle {id}`, role.DefaultPassives)
		if not TemperamentDefinitions[role.DefaultTemperament] then
			report(`Rôle {id}`, `tempérament inconnu "{role.DefaultTemperament}"`)
		end
		for other in RoleDefinitions do
			if type(role.Focus[other]) ~= "number" then
				report(`Rôle {id}`, `Focus.{other} manquant`)
			end
		end
	end
	for id, mob in MobDefinitions do
		local where = `Mob {id}`
		if #mob.Roles == 0 then
			report(where, "il faut au moins un rôle")
		end
		for _, role in mob.Roles do
			if not RoleDefinitions[role] then
				report(where, `rôle inconnu "{role}"`)
			end
		end
		if mob.Temperament and not TemperamentDefinitions[mob.Temperament] then
			report(where, `tempérament inconnu "{mob.Temperament}"`)
		end
		choice(where, "Style", mob.Style, STYLES)
		number(where, "Stats.Health", mob.Stats.Health, 1)
		number(where, "Stats.Attack", mob.Stats.Attack, 0.001)
		number(where, "Stats.Defense", mob.Stats.Defense, 0)
		abilityList(where, mob.Abilities)
		passiveList(where, mob.Passives)
	end
	for id, passive in PassiveDefinitions do
		local where = `Passif {id}`
		choice(where, "Trigger", passive.Trigger, TRIGGERS)
		statuses(where, passive.Effects.Statuses)
		statuses(where, passive.Effects.AllyStatuses)
		if passive.Effects.Strike then
			hit(where, passive.Effects.Strike)
		end
	end
	for id, status in StatusDefinitions do
		choice(`Effet {id}`, "Category", status.Category, CATEGORIES)
	end
	for id, synergy in SynergyDefinitions do
		for _, status in (synergy.Needs.Status or {}) :: { string } do
			if not StatusDefinitions[status] then
				report(`Synergie {id}`, `effet inconnu "{status}"`)
			end
		end
	end
	table.sort(problems)
	return problems
end

return DefinitionValidator
