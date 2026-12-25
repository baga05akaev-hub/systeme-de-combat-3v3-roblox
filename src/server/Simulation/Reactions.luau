--!strict
--[[ Réactions corporelles aux impacts : recul, projection, mise en l'air, écrasement au sol. ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CombatConfig = require(ReplicatedStorage.Combat3v3.Config.CombatConfig)
local ActionControl = require(script.Parent.ActionControl)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local Reactions = {}
local CONFIG = CombatConfig.Reactions

export type Params = {
	Force: number?,
	Lift: number?,
	Stun: number?,
	StunScale: number?,
	By: Fighter?,
}

local function loseControl(sim: Sim, victim: Fighter, by: Fighter?)
	ActionControl.Interrupt(sim, victim, by)
	victim.Motion = nil
	victim.Vel = vector.zero
	victim.Brain.Planned = nil
	victim.Brain.Goal.Kind = "None"
	victim.Brain.Goal.Until = 0
	if by then
		victim.KnockTeam = by.Team
		victim.KnockBy = by.Id
	end
	victim.WallSlammed = false
end

function Reactions.Apply(sim: Sim, victim: Fighter, kind: string, dir: vector, params: Params)
	if kind == "None" or not victim.Alive then
		return
	end
	local scale = params.StunScale or 1
	local inertia = 1 / victim.Weight
	loseControl(sim, victim, params.By)

	if victim.Airborne and (kind == "Flinch" or kind == "Stagger") then
		-- Touché en l'air : le corps reste suspendu un instant, ce qui rend le jonglage possible.
		victim.Vy = math.max(victim.Vy, 15 * scale)
		victim.Float = math.max(victim.Float, CONFIG.Launch.Float * scale)
		victim.Knock = dir * (params.Force or 5)
		StateMachine.Set(sim, victim, "Launched")
	elseif kind == "Flinch" then
		victim.Knock = dir * ((params.Force or CONFIG.Flinch.Push) * inertia)
		StateMachine.Set(sim, victim, "Stunned", (params.Stun or CONFIG.Flinch.Duration) * scale)
	elseif kind == "Stagger" then
		victim.Knock = dir * ((params.Force or CONFIG.Stagger.Push) * inertia)
		StateMachine.Set(sim, victim, "Stunned", (params.Stun or CONFIG.Stagger.Duration) * scale)
	elseif kind == "Knockback" then
		local force = (params.Force or 40) * inertia ^ 0.6
		victim.Knock = dir * force
		local lift = params.Lift or (if force > 46 then 13 else 0)
		if lift > 0 or victim.Airborne then
			victim.Vy = math.max(lift * inertia ^ 0.3, if victim.Airborne then 10 else 0)
			victim.Airborne = true
		end
		StateMachine.Set(sim, victim, "Launched")
	elseif kind == "Launch" then
		victim.Knock = dir * ((params.Force or 6) * inertia ^ 0.6)
		victim.Vy = (params.Lift or 48) * inertia ^ 0.3
		victim.Airborne = true
		victim.Float = 0
		StateMachine.Set(sim, victim, "Launched")
	elseif kind == "Slam" then
		victim.Knock = dir * 10
		if victim.Airborne then
			victim.Vy = -96
			victim.Float = 0
			victim.Slamming = true
			StateMachine.Set(sim, victim, "Launched")
		else
			StateMachine.Set(sim, victim, "Launched")
			StateMachine.Set(sim, victim, "Downed", CONFIG.Downed)
		end
	end
end

return Reactions
