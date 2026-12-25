--!strict
--[[ Déclenche les passifs (PassiveDefinitions) en réponse aux évènements du combat. ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Vec = require(Shared.Util.Vec)
local DamageService = require(script.Parent.DamageService)
local Events = require(script.Parent.Events)
local SimTypes = require(script.Parent.SimTypes)
local StatusEffectService = require(script.Parent.StatusEffectService)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local PassiveService = {}

local function run(sim: Sim, f: Fighter, passive: any, info: { [string]: any })
	local def = passive.Def
	local effects = def.Effects
	local ally: Fighter? = if info.Ally then info.Ally :: Fighter else nil
	if effects.Shield then
		local spec = effects.Shield
		local amount = (spec.MaxHealthRatio or 0) * f.MaxHealth + (spec.Power or 0) * f.Attack * sim.Scale
		DamageService.Shield(sim, f, f, amount, spec.Duration or 4)
	end
	if effects.Heal then
		DamageService.Heal(sim, f, f, effects.Heal)
	end
	if effects.Energy then
		f.Energy = math.min(CombatConfig.Energy.Max, f.Energy + effects.Energy)
	end
	for _, spec in effects.Statuses or {} do
		StatusEffectService.Apply(sim, f, f, spec)
	end
	if effects.ResetTag then
		for _, ability in f.Abilities do
			if ability.Tags[effects.ResetTag] then
				f.Cooldowns[ability.Slot] = sim.Now
			end
		end
		f.MobilityReadyAt = sim.Now
	end
	if effects.AllyEnergy then
		for _, member in sim.Teams[f.Team].Members do
			if member ~= f and member.Alive then
				member.Energy = math.min(CombatConfig.Energy.Max, member.Energy + effects.AllyEnergy)
			end
		end
	end
	if ally ~= nil then
		if effects.AllyShield then
			local spec = effects.AllyShield
			DamageService.Shield(sim, f, ally, (spec.Power or 0) * f.Attack * sim.Scale, spec.Duration or 3)
		end
		for _, spec in effects.AllyStatuses or {} do
			StatusEffectService.Apply(sim, ally, f, spec)
		end
	end
	local victim: any = info.Victim
	if effects.Strike and victim ~= nil then
		DamageService.ApplyHit(sim, f, victim :: Fighter, effects.Strike, {
			Ability = info.Ability, Dir = info.Dir, Source = "Passive",
		})
	end
	Events.Emit(sim, "Passive", { F = f.Id, Id = passive.Id })
end

function PassiveService.Trigger(sim: Sim, trigger: string, f: Fighter, info: { [string]: any })
	if info.Bonus then
		return -- un effet de passif ne déclenche pas d'autres passifs
	end
	for _, passive in f.Passives do
		local def = passive.Def
		if def.Trigger == trigger and not passive.Used and sim.Now >= passive.ReadyAt then
			local allowed = true
			if trigger == "OnLowHealth" then
				allowed = f.Health > 0 and f.Health / f.MaxHealth <= (def.Threshold or 0.35)
			elseif trigger == "OnAllyLow" then
				local ally: Fighter = info.Ally
				allowed = ally.Health > 0
					and ally.Health / ally.MaxHealth <= (def.Threshold or 0.3)
					and Vec.distance2D(ally.Pos, f.Pos) <= (def.Range or 30)
			end
			if allowed and def.Every then
				passive.Count += 1
				allowed = passive.Count >= def.Every
				if allowed then
					passive.Count = 0
				end
			end
			if allowed then
				passive.Used = def.Once == true
				passive.ReadyAt = sim.Now + (def.Cooldown or 0)
				run(sim, f, passive, info)
			end
		end
	end
end

return PassiveService
