--!strict
--[[
	Effets de statut : application, cumul, rendement décroissant des contrôles, dégâts et soins
	périodiques. Les modificateurs actifs sont agrégés dans f.Mods, seule source lue ailleurs.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local StatusDefinitions = require(Shared.Config.StatusDefinitions)
local Types = require(Shared.Types)
local ActionControl = require(script.Parent.ActionControl)
local Events = require(script.Parent.Events)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local StatusEffectService = {}

function StatusEffectService.NewMods(): SimTypes.Mods
	return {
		Speed = 1, Attack = 1, DamageTaken = 1, HealTaken = 1, ActionSpeed = 1,
		CannotMove = false, CannotAct = false, CannotCast = false,
		Unstoppable = false, Invulnerable = false, Stealth = false,
	}
end

function StatusEffectService.Recompute(f: Fighter)
	local mods = StatusEffectService.NewMods() :: any
	for _, status in f.Statuses do
		local def = StatusDefinitions[status.Id]
		for key, value in (def.Mods or {}) :: { [string]: any } do
			if value == true then
				mods[key] = true
			elseif value == "Magnitude" then
				mods[key] += status.Magnitude * status.Stacks
			elseif value == "-Magnitude" then
				mods[key] -= status.Magnitude * status.Stacks
			elseif type(value) == "number" then
				mods[key] += value * status.Stacks
			end
		end
	end
	-- Bornes : aucun cumul ne peut paralyser complètement ni rendre invincible.
	mods.Speed = math.clamp(mods.Speed, 0.3, 1.9)
	mods.ActionSpeed = math.clamp(mods.ActionSpeed, 0.5, 1.4)
	mods.Attack = math.clamp(mods.Attack, 0.4, 1.8)
	mods.DamageTaken = math.clamp(mods.DamageTaken, 0.4, 1.8)
	f.Mods = mods
end

function StatusEffectService.Get(f: Fighter, id: string): SimTypes.StatusInstance?
	for _, status in f.Statuses do
		if status.Id == id then
			return status
		end
	end
	return nil
end

function StatusEffectService.Remove(sim: Sim, f: Fighter, id: string)
	for index, status in f.Statuses do
		if status.Id == id then
			table.remove(f.Statuses, index)
			StatusEffectService.Recompute(f)
			Events.Emit(sim, "StatusEnd", { V = f.Id, Id = id })
			return
		end
	end
end

-- Retire tous les effets négatifs (purification, libération après un combo trop long).
function StatusEffectService.Cleanse(sim: Sim, f: Fighter, onlyControl: boolean?)
	for index = #f.Statuses, 1, -1 do
		local category = f.Statuses[index].Category
		local negative = category == "HardCC" or category == "SoftCC"
		if not onlyControl then
			negative = negative or category == "DoT" or category == "Debuff"
		end
		if negative then
			local id = f.Statuses[index].Id
			table.remove(f.Statuses, index)
			Events.Emit(sim, "StatusEnd", { V = f.Id, Id = id })
		end
	end
	StatusEffectService.Recompute(f)
end

function StatusEffectService.Apply(sim: Sim, victim: Fighter, source: Fighter, spec: Types.StatusSpec): boolean
	local def = StatusDefinitions[spec.Id]
	if not def or not victim.Alive then
		return false
	end
	if spec.Chance and not sim.Rng:Chance(spec.Chance) then
		return false
	end
	local hostile = victim.Team ~= source.Team
	local category = def.Category
	local duration = spec.Duration
	if hostile then
		if victim.Mods.Invulnerable or victim.InvulnerableUntil > sim.Now then
			return false
		end
		if category == "HardCC" or category == "SoftCC" then
			if victim.Mods.Unstoppable then
				return false
			end
			local action = victim.Action
			if category == "HardCC" and action and action.Ability.ArmorLevel >= 4 then
				return false
			end
		end
		if category == "HardCC" or spec.Id == "Root" then
			-- Rendement décroissant : 100 %, 60 %, 35 %, puis immunité.
			if sim.Now > victim.ControlResetAt then
				victim.ControlCount = 0
			end
			local steps = CombatConfig.Control.Diminishing
			local factor = steps[math.min(#steps, victim.ControlCount + 1)]
			if factor <= 0 then
				return false
			end
			duration *= factor
			victim.ControlCount += 1
			victim.ControlResetAt = sim.Now + CombatConfig.Control.DiminishingWindow
		end
	end

	local magnitude = spec.Magnitude or def.Magnitude or 0
	local existing = StatusEffectService.Get(victim, spec.Id)
	local stacks = 1
	if existing then
		stacks = math.min(def.MaxStacks or 1, existing.Stacks + 1)
		existing.Stacks = stacks
		existing.Until = math.max(existing.Until, sim.Now + duration)
		existing.Magnitude = math.max(existing.Magnitude, magnitude)
		existing.SourceId = source.Id
		existing.SourceTeam = source.Team
	else
		table.insert(victim.Statuses, {
			Id = spec.Id,
			Category = category,
			SourceId = source.Id,
			SourceTeam = source.Team,
			Until = sim.Now + duration,
			Magnitude = magnitude,
			Stacks = 1,
			NextTick = sim.Now + (if def.Tick then def.Tick.Every else math.huge),
		})
	end
	StatusEffectService.Recompute(victim)

	if category == "HardCC" then
		ActionControl.Interrupt(sim, victim, source)
		if victim.State ~= "Launched" and victim.State ~= "Downed" then
			victim.Motion = nil
			StateMachine.Set(sim, victim, "Stunned", duration)
		end
	end
	if spec.Id == "Root" and victim.Motion and victim.Action == nil then
		victim.Motion = nil
	end
	-- Un effet simplement prolongé à l'identique n'est pas renvoyé sur le réseau.
	if not existing or stacks > 1 or duration > 0.95 then
		Events.Emit(sim, "Status", { V = victim.Id, S = source.Id, Id = spec.Id, Duration = duration, Stacks = stacks })
	end
	return true
end

-- Avance les effets d'un combattant. "onTick" applique les dégâts ou soins périodiques.
function StatusEffectService.Update(
	sim: Sim,
	f: Fighter,
	onTick: (sim: Sim, f: Fighter, status: SimTypes.StatusInstance, damage: number?, heal: number?) -> ()
)
	local changed = false
	for index = #f.Statuses, 1, -1 do
		local status = f.Statuses[index]
		local def = StatusDefinitions[status.Id]
		local tick = def.Tick
		if tick and sim.Now >= status.NextTick and sim.Now <= status.Until + 0.01 then
			status.NextTick += tick.Every
			onTick(sim, f, status, tick.Damage, tick.Heal)
		end
		if sim.Now >= status.Until then
			table.remove(f.Statuses, index)
			changed = true
			Events.Emit(sim, "StatusEnd", { V = f.Id, Id = status.Id })
		end
	end
	if changed then
		StatusEffectService.Recompute(f)
	end
end

return StatusEffectService
