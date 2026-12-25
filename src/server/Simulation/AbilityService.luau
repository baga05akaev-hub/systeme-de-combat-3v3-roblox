--!strict
--[[
	Lancement et déroulement des capacités : conditions, coûts, recharges, chronologie, annulations.
	Toutes les vérifications sont faites ici, côté serveur.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Vec = require(Shared.Util.Vec)
local AbilityEffects = require(script.Parent.AbilityEffects)
local ActionControl = require(script.Parent.ActionControl)
local Events = require(script.Parent.Events)
local Perception = require(script.Parent.AI.Perception)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)
local StatusEffectService = require(script.Parent.StatusEffectService)
local SynergyService = require(script.Parent.SynergyService)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter
type Ability = SimTypes.Ability

local AbilityService = {}

-- Recharge, énergie, silence, ultime disponible.
function AbilityService.IsReady(sim: Sim, f: Fighter, ability: Ability): boolean
	if sim.Now < (f.Cooldowns[ability.Slot] or 0) then
		return false
	end
	if ability.IsUltimate then
		return f.Ultimate >= CombatConfig.Ultimate.Max
			and sim.Now - sim.FightStart >= CombatConfig.Ultimate.FirstUltimateDelay
			and sim.Now >= sim.Teams[f.Team].UltimateLockUntil
			and not f.Mods.CannotCast
	end
	if f.Energy < ability.Energy then
		return false
	end
	return ability.Kind == "Basic" or not f.Mods.CannotCast
end

function AbilityService.CountEnemiesWithin(sim: Sim, f: Fighter, center: vector, radius: number): number
	local count = 0
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive and not enemy.Untargetable and Vec.distance2D(enemy.Pos, center) <= radius then
			count += 1
		end
	end
	return count
end

-- Conditions d'utilisation propres à la capacité (champ Conditions).
function AbilityService.MeetsConditions(sim: Sim, f: Fighter, ability: Ability, target: Fighter?): boolean
	local conditions = ability.Def.Conditions
	if not conditions then
		return true
	end
	local health = f.Health / f.MaxHealth
	if conditions.SelfHealthBelow and health > conditions.SelfHealthBelow then
		return false
	end
	if conditions.SelfHealthAbove and health < conditions.SelfHealthAbove then
		return false
	end
	if conditions.EnemiesWithin
		and AbilityService.CountEnemiesWithin(sim, f, f.Pos, conditions.EnemiesWithin.Radius) < conditions.EnemiesWithin.Count then
		return false
	end
	if conditions.AlliesAlive then
		local alive = 0
		for _, ally in sim.Teams[f.Team].Members do
			alive += if ally.Alive and ally ~= f then 1 else 0
		end
		if alive < conditions.AlliesAlive then
			return false
		end
	end
	if target then
		if conditions.TargetHealthBelow and target.Health / target.MaxHealth > conditions.TargetHealthBelow then
			return false
		end
		if conditions.TargetAirborne and not (target.Airborne and target.Pos.y > 2) then
			return false
		end
		if conditions.TargetGrounded and target.Airborne then
			return false
		end
		if conditions.TargetHasStatus then
			local found = false
			for _, id in conditions.TargetHasStatus do
				found = found or StatusEffectService.Get(target, id) ~= nil
			end
			if not found then
				return false
			end
		end
	end
	return true
end

--[[
	Le mob peut-il lancer cette capacité maintenant ?
	Une action en phase de récupération peut être annulée par un enchaînement prévu (CancelInto),
	à condition que le coup précédent ait porté.
]]
function AbilityService.CanStart(sim: Sim, f: Fighter, ability: Ability?): boolean
	if not f.Alive or f.PendingDeath or StateMachine.IsDisabled(f) or f.Motion ~= nil then
		return false
	end
	local action = f.Action
	if not action then
		return true
	end
	if not ability or not action.Connected or action.Clock < action.Ability.LastStepAt then
		return false
	end
	for _, tag in (action.Ability.Def.CancelInto or {}) :: { string } do
		if ability.Tags[tag] then
			return f.Brain.ChainCount < 3
		end
	end
	return false
end

local function visibleState(ability: Ability, action: SimTypes.Action, chained: boolean): string
	if action.Counter then
		return "Counter"
	elseif ability.Tags.Protect then
		return "Protect"
	elseif ability.Def.Target ~= "Enemy" and (ability.HealPower > 0 or ability.ShieldPower > 0 or ability.Tags.Buff) then
		return "Heal"
	elseif ability.IsUltimate or ability.Def.Windup >= 0.7 then
		return "Charge"
	elseif chained then
		return "Combo"
	end
	return "Attack"
end

function AbilityService.Start(sim: Sim, f: Fighter, ability: Ability, target: Fighter?, aim: vector?): boolean
	if not AbilityService.CanStart(sim, f, ability) or not AbilityService.IsReady(sim, f, ability) then
		return false
	end
	if not AbilityService.MeetsConditions(sim, f, ability, target) then
		return false
	end
	local chained = f.Action ~= nil
	if chained then
		ActionControl.End(sim, f, ActionControl.Reasons.Cancelled)
		f.Brain.ChainCount += 1
	else
		f.Brain.ChainCount = 0
	end

	local counter = f.CounterUntil > sim.Now and ability.Def.Target == "Enemy" and ability.IsMelee
	if counter then
		f.CounterUntil = 0
	end
	local focus = target or f
	local action: SimTypes.Action = {
		Id = Events.NextId(sim),
		Ability = ability,
		TargetId = focus.Id,
		Clock = 0,
		Rate = f.Mods.ActionSpeed * (if counter then 1.2 else 1),
		NextStep = 1,
		Aim = aim or focus.Pos,
		AimYaw = f.Yaw,
		Connected = false,
		Hits = 0,
		Counter = counter,
		ThreatId = 0,
		Buffed = SynergyService.IsBuffedByAlly(f),
		Holding = false,
		Data = {},
	}
	f.Action = action
	f.Energy -= ability.Energy
	f.Cooldowns[ability.Slot] = sim.Now + ability.Def.Cooldown
	if ability.IsUltimate then
		f.Ultimate = 0
		sim.Teams[f.Team].UltimateLockUntil = sim.Now + CombatConfig.Ultimate.TeamLock
		f.Record.Ultimates = (f.Record.Ultimates or 0) + 1
	end
	f.Record.Actions = (f.Record.Actions or 0) + 1

	StateMachine.Set(sim, f, visibleState(ability, action, chained))
	Events.Emit(sim, "Action", {
		F = f.Id, Slot = ability.Slot, Target = action.TargetId, Rate = action.Rate, X = action.Aim.x, Z = action.Aim.z,
		Mode = if counter then 2 elseif chained then 1 else 0,
	})

	-- Annonce la menace aux adversaires (ils ne la remarqueront pas forcément).
	local kind = ability.ThreatKind
	local announced = kind == "Melee" or kind == "Charge" or kind == "Beam" or kind == "Barrage"
		or (kind == "Projectile" and ability.Def.Windup >= 0.5) -- une grosse incantation se voit venir
	if target and target.Team ~= f.Team and announced then
		local travel = 0
		local distance = Vec.distance2D(f.Pos, target.Pos)
		for _, step in ability.Def.Steps do
			if (step.Do == "Dash" or step.Do == "Projectile") and step.Hit then
				travel = math.max(0, distance - 5) / (step.Speed or 80)
			end
		end
		action.ThreatId = Perception.Announce(sim, f, {
			Kind = kind, TargetId = target.Id, Pos = target.Pos, Radius = 0,
			ImpactAt = sim.Now + (ability.ImpactAt + travel) / action.Rate,
			Power = math.min(ability.ExpectedPower, 3),
			Life = if kind == "Projectile" then 1 else (ability.LastStepAt - ability.ImpactAt) / action.Rate + 0.2,
		})
	elseif ability.IsArea and ability.Def.Target == "Self" and ability.ExpectedPower > 0 then
		action.ThreatId = Perception.Announce(sim, f, {
			Kind = "Area", Pos = f.Pos, Radius = ability.Radius, ImpactAt = sim.Now + ability.ImpactAt / action.Rate,
			Power = ability.ExpectedPower,
		})
	end
	if ability.Kind ~= "Basic" then
		sim.Trigger(sim, "OnCast", f, { Ability = ability })
	end
	return true
end

function AbilityService.Update(sim: Sim, f: Fighter, dt: number)
	local action = f.Action
	if not action then
		return
	end
	if action.Holding then
		return -- duel de puissance en cours : le geste reste figé
	end
	action.Clock += dt * action.Rate
	local steps = action.Ability.Def.Steps
	while f.Action == action and action.NextStep <= #steps and steps[action.NextStep].At <= action.Clock + 1e-6 do
		local index = action.NextStep
		action.NextStep += 1
		AbilityEffects.Run(sim, f, action, steps[index], index)
	end
	if f.State == "Charge" and f.Action == action and action.Clock >= action.Ability.ImpactAt then
		StateMachine.Set(sim, f, "Attack") -- la charge est libérée
	end
	if f.Action == action and action.Clock >= action.Ability.Def.Duration then
		ActionControl.End(sim, f, ActionControl.Reasons.Done)
		StateMachine.Set(sim, f, "Observe")
	end
end

return AbilityService
