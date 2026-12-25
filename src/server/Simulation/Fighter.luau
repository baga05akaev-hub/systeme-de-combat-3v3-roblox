--!strict
--[[ Construit un combattant à partir de sa fiche (FighterSetup) : rôles, tempérament, stats. ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local AbilityDefinitions = require(Shared.Config.AbilityDefinitions)
local CombatConfig = require(Shared.Config.CombatConfig)
local PassiveDefinitions = require(Shared.Config.PassiveDefinitions)
local RoleDefinitions = require(Shared.Config.RoleDefinitions)
local TemperamentDefinitions = require(Shared.Config.TemperamentDefinitions)
local Types = require(Shared.Types)
local AbilityCompiler = require(script.Parent.AbilityCompiler)
local MobAI = require(script.Parent.AI.MobAI)
local ComboService = require(script.Parent.ComboService)
local SimTypes = require(script.Parent.SimTypes)
local StatusEffectService = require(script.Parent.StatusEffectService)

local Fighter = {}

local ROLE_BLEND = { { 1 }, { 0.65, 0.35 }, { 0.55, 0.27, 0.18 } }

function Fighter.new(sim: SimTypes.Sim, setup: Types.FighterSetup, id: number, team: number, slot: number, pos: vector, yaw: number): SimTypes.Fighter
	local roles = setup.Roles
	local primary = RoleDefinitions[roles[1]]
	local blend = ROLE_BLEND[math.min(3, #roles)]

	-- Traits : mélange des rôles, puis tempérament, puis réglages propres au mob
	local traits: { [string]: number } = {}
	local fragility = 0
	for index = 1, math.min(3, #roles) do
		local role = RoleDefinitions[roles[index]]
		for name, value in role.Traits do
			traits[name] = (traits[name] or 0) + value * blend[index]
		end
		fragility += role.Fragility * blend[index]
	end
	local temperament = TemperamentDefinitions[setup.Temperament] or TemperamentDefinitions.Balanced
	for name, value in (temperament.Traits or {}) :: { [string]: number } do
		traits[name] = (traits[name] or 0) + value
	end
	for name, value in setup.Traits do
		traits[name] = value
	end
	for name, value in traits do
		traits[name] = math.clamp(value, 0, 1.2)
	end

	local roleSet: { [string]: boolean } = {}
	for _, role in roles do
		roleSet[role] = true
	end

	local abilities = {}
	local cooldowns = {}
	for index, abilityId in setup.Abilities do
		local ability = AbilityCompiler.Compile(abilityId, AbilityDefinitions[abilityId], index, setup.Element)
		abilities[index] = ability
		-- Les capacités fortes ne sont pas toutes disponibles dès la première seconde.
		cooldowns[index] = if ability.Kind == "Basic" or ability.Tags.Engage
			then 0
			else sim.FightStart + ability.Def.Cooldown * sim.Rng:Range(0.05, 0.4)
	end

	local passives = {}
	for _, passiveId in setup.Passives do
		table.insert(passives, { Id = passiveId, Def = PassiveDefinitions[passiveId], ReadyAt = 0, Used = false, Count = 0 })
	end

	local stats = setup.Stats
	local poise = math.max(20, 26 + (setup.Weight - 0.8) * 45)
	local f: SimTypes.Fighter = {
		Id = id, Team = team, Slot = slot, Setup = setup, Name = setup.Name,
		Roles = roles, Role = roles[1], RoleSet = roleSet, Element = setup.Element, Skill = setup.Skill,
		Traits = traits, Weights = temperament.Weights or {},
		LowHealthAggression = temperament.LowHealthAggression or 0,
		IsolationBonus = temperament.IsolationBonus or 0,
		ClusterBonus = temperament.ClusterBonus or 0,
		PreferredRange = primary.PreferredRange, SafeDistance = primary.SafeDistance, Fragility = fragility,

		MaxHealth = stats.Health, Health = stats.Health, Attack = stats.Attack, Defense = stats.Defense,
		BaseSpeed = stats.Speed, CritChance = stats.CritChance, CritDamage = stats.CritDamage,
		Weight = setup.Weight, Radius = 2 * setup.Scale, Height = 5.2 * setup.Scale,
		Energy = CombatConfig.Energy.Start, Ultimate = 0,
		MaxPoise = poise, Poise = poise, PoiseRegenAt = 0, Guard = CombatConfig.Damage.GuardMax, Shields = {},

		Pos = pos, Vel = vector.zero, Yaw = yaw, Knock = vector.zero, Vy = 0, Airborne = false, Float = 0,
		Slamming = false, KnockTeam = 0, KnockBy = 0, WallSlammed = false,

		State = "Intro", StateSince = 0, StateUntil = math.huge, Alive = true, Untargetable = false,
		InvulnerableUntil = 0, DodgeAt = -10, GuardSince = 0, CounterUntil = 0,

		Action = nil, Motion = nil,
		Move = { Mode = "Hold", Id = 0, AllyId = 0, Point = pos, Distance = 0, Speed = 1, Side = 1, Curve = 0 },
		FaceId = 0, FacePoint = nil,

		Abilities = abilities, Cooldowns = cooldowns, MobilityReadyAt = 0, StepReadyAt = 0, Mobility = setup.Mobility, Passives = passives,

		Statuses = {}, Mods = StatusEffectService.NewMods(), ControlCount = 0, ControlResetAt = 0,
		DisabledTime = 0, BurstReadyAt = 0, SynergyAt = {}, HealFatigue = 0,

		Combo = ComboService.NewState(),
		Brain = nil :: any,
		PendingDeath = nil,
		Record = {},
	}
	f.Brain = MobAI.NewBrain(sim, f)
	return f
end

return Fighter
