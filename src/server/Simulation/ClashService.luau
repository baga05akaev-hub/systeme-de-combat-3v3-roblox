--!strict
--[[
	Collisions d'attaques.
	  - deux attaques au contact lancées l'une contre l'autre au même moment ;
	  - deux projectiles opposés, avec un duel de puissance s'ils sont tous deux majeurs.
	L'issue dépend de l'Attaque, de la capacité utilisée et des améliorations actives.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Types = require(Shared.Types)
local Vec = require(Shared.Util.Vec)
local ActionControl = require(script.Parent.ActionControl)
local DamageService = require(script.Parent.DamageService)
local Events = require(script.Parent.Events)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local ClashService = {}
local CLASH = CombatConfig.Clash
local WEIGHT_INDEX = { Light = 1, Medium = 2, Heavy = 3, Ultimate = 4 }

-- Coup que "f" est en train de porter à cet instant (ou presque), s'il peut entrer en collision.
local function activeBlow(f: Fighter): (Types.HitSpec?, number)
	local action = f.Action
	if not action or not action.Ability.IsMelee or f.Untargetable then
		return nil, 0
	end
	local motion = f.Motion
	if motion and motion.Hit and motion.ActionId == action.Id then
		return motion.Hit, motion.Clash
	end
	local window = CLASH.Window * action.Rate
	for _, step in action.Ability.Def.Steps do
		if step.Do == "Strike" and step.Hit and math.abs(step.At - action.Clock) <= window then
			return step.Hit, step.Clash or 1
		end
	end
	return nil, 0
end

local function strength(sim: Sim, f: Fighter, hit: Types.HitSpec, clash: number): number
	return f.Attack * f.Mods.Attack * hit.Power * clash * f.Weight ^ 0.35 * sim.Rng:Range(0.92, 1.08)
end

local function chainCount(sim: Sim, a: Fighter, b: Fighter): number
	local key = `Clash:{math.min(a.Id, b.Id)}:{math.max(a.Id, b.Id)}`
	local previous = sim.Moments[key]
	local count = 1
	if previous and sim.Now - previous.At <= CLASH.ChainWindow then
		count = previous.Count + 1
	end
	sim.Moments[key] = { At = sim.Now, Count = count }
	return count
end

-- Renvoie true si le coup de "a" vers "b" s'est transformé en collision d'attaques.
function ClashService.TryMelee(sim: Sim, a: Fighter, b: Fighter, hitA: Types.HitSpec, clashA: number): boolean
	local hitB, clashB = activeBlow(b)
	if not hitB or b.InvulnerableUntil > sim.Now then
		return false
	end
	local actionB = b.Action :: SimTypes.Action
	if actionB.TargetId ~= a.Id or a.Airborne ~= b.Airborne then
		return false
	end
	if Vec.facingError(b.Pos, b.Yaw, a.Pos) > math.rad(80) then
		return false
	end
	local weightA, weightB = WEIGHT_INDEX[hitA.Weight or "Light"] or 1, WEIGHT_INDEX[hitB.Weight or "Light"] or 1
	-- Deux petits coups simultanés ne font pas systématiquement une collision.
	if math.max(weightA, weightB) == 1 and not sim.Rng:Chance(0.45) then
		return false
	end

	local powerA, powerB = strength(sim, a, hitA, clashA), strength(sim, b, hitB, clashB)
	local chain = chainCount(sim, a, b)
	local dir = Vec.direction2D(a.Pos, b.Pos, Vec.forward(a.Yaw))
	local middle = (a.Pos + b.Pos) * 0.5
	local winner = 0
	if powerA > powerB * CLASH.EvenRatio then
		winner = a.Id
	elseif powerB > powerA * CLASH.EvenRatio then
		winner = b.Id
	elseif chain >= CLASH.MaxChain then
		-- Après plusieurs échanges égaux, l'un des deux cède, à proportion de sa puissance.
		winner = if sim.Rng:Chance(powerA / (powerA + powerB)) then a.Id else b.Id
	end

	Events.Emit(sim, "Clash", {
		A = a.Id, B = b.Id, X = middle.x, Z = middle.z,
		Power = math.min(4, math.max(weightA, weightB) + (if chain > 1 then 1 else 0)), Winner = winner, Chain = chain,
	})
	a.Record.Clashes = (a.Record.Clashes or 0) + 1
	b.Record.Clashes = (b.Record.Clashes or 0) + 1
	DamageService.GainUltimate(a, 3)
	DamageService.GainUltimate(b, 3)

	if winner == 0 then
		for index, f in { a, b } do
			local push = if index == 1 then dir * -1 else dir
			ActionControl.End(sim, f, ActionControl.Reasons.Cancelled)
			f.Motion = nil
			f.Knock = push * (CLASH.PushForce / f.Weight ^ 0.6)
			StateMachine.Set(sim, f, "Stunned", 0.24)
			-- L'échange relance l'envie d'en découdre.
			f.Brain.NextThink = sim.Now + 0.25 + sim.Rng:Range(0, 0.08)
			f.Brain.Fatigue = math.max(0, f.Brain.Fatigue - 0.25)
		end
		return true
	end

	local win: Fighter = if winner == a.Id then a else b
	local lose: Fighter = if winner == a.Id then b else a
	local hit = if winner == a.Id then hitA else hitB
	local push = if winner == a.Id then dir else dir * -1
	local ability = (win.Action :: SimTypes.Action).Ability
	ActionControl.End(sim, lose, ActionControl.Reasons.Interrupted)
	lose.Motion = nil
	local forced = table.clone(hit)
	forced.Reaction = "Knockback"
	forced.Force = math.max(hit.Force or 0, 58)
	DamageService.ApplyHit(sim, win, lose, forced, {
		Ability = ability, Dir = push, Source = "Clash", Scale = 0.65,
	})
	return true
end

ClashService.WeightIndex = WEIGHT_INDEX

return ClashService
