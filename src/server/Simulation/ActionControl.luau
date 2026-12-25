--!strict
--[[ Fin et interruption des actions (séparé d'AbilityService pour éviter les dépendances circulaires). ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CombatConfig = require(ReplicatedStorage.Combat3v3.Config.CombatConfig)
local Events = require(script.Parent.Events)
local SimTypes = require(script.Parent.SimTypes)

local ActionControl = {}

ActionControl.Reasons = { Done = 0, Interrupted = 1, Cancelled = 2, Death = 3 }

function ActionControl.End(sim: SimTypes.Sim, f: SimTypes.Fighter, reason: number)
	local action = f.Action
	if not action then
		return
	end
	f.Action = nil
	f.Untargetable = false
	local motion = f.Motion
	if motion and motion.ActionId == action.Id then
		f.Motion = nil
	end
	local threat = sim.Threats[action.ThreatId]
	if threat and action.Clock < action.Ability.LastStepAt then
		-- L'attaque n'aura pas lieu : les défenseurs n'ont plus à y répondre.
		sim.Threats[action.ThreatId] = nil
	end
	Events.Emit(sim, "ActionEnd", { F = f.Id, Reason = reason })
end

--[[
	Interrompt l'action en cours. Si la préparation n'était pas terminée, une partie du coût
	est rendue : se faire interrompre coûte cher, mais n'annule pas tout.
]]
function ActionControl.Interrupt(sim: SimTypes.Sim, f: SimTypes.Fighter, by: SimTypes.Fighter?): boolean
	local action = f.Action
	if not action then
		return false
	end
	local ability = action.Ability
	local prevented = action.Clock < ability.ImpactAt
	if prevented then
		if ability.IsUltimate then
			f.Ultimate = CombatConfig.Ultimate.Max * CombatConfig.Ultimate.RefundOnInterrupt
			f.Record.UltimatesInterrupted = (f.Record.UltimatesInterrupted or 0) + 1
		else
			f.Energy = math.min(CombatConfig.Energy.Max, f.Energy + ability.Energy * 0.5)
			local readyAt = f.Cooldowns[ability.Slot] or 0
			f.Cooldowns[ability.Slot] = sim.Now + math.max(0.6, (readyAt - sim.Now) * 0.5)
		end
		if by and by ~= f then
			by.Record.Interrupts = (by.Record.Interrupts or 0) + 1
			Events.Emit(sim, "Interrupt", { F = f.Id, By = by.Id, Slot = ability.Slot })
		end
	end
	ActionControl.End(sim, f, ActionControl.Reasons.Interrupted)
	return prevented
end

return ActionControl
