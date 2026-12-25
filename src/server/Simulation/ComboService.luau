--!strict
--[[
	Suivi des combos et garde-fous.
	  - chaque coup d'un combo inflige un peu moins et étourdit un peu moins longtemps ;
	  - plusieurs alliés sur la même cible donnent un léger bonus (travail d'équipe) ;
	  - un mob privé de contrôle trop longtemps se libère dans une explosion d'aura.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Vec = require(Shared.Util.Vec)
local Events = require(script.Parent.Events)
local Reactions = require(script.Parent.Reactions)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)
local StatusEffectService = require(script.Parent.StatusEffectService)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local ComboService = {}
local COMBO, CONTROL = CombatConfig.Combo, CombatConfig.Control

function ComboService.NewState(): SimTypes.ComboState
	return {
		Count = 0, Juggle = 0, LastHitAt = -10, StartedAt = 0, Damage = 0,
		Contributors = {}, LastDirs = {}, Team = false,
	}
end

function ComboService.IsActive(sim: Sim, victim: Fighter): boolean
	return victim.Combo.Count > 0 and sim.Now - victim.Combo.LastHitAt <= COMBO.Window
end

local function finish(sim: Sim, victim: Fighter)
	local combo = victim.Combo
	if combo.Count >= 4 then
		local contributors = 0
		for _ in combo.Contributors do
			contributors += 1
		end
		Events.Emit(sim, "ComboEnd", { V = victim.Id, Count = combo.Count, Allies = contributors, Amount = combo.Damage })
	end
	victim.Combo = ComboService.NewState()
end

-- Enregistre un coup et renvoie les multiplicateurs à lui appliquer.
function ComboService.Register(sim: Sim, attacker: Fighter, victim: Fighter, dir: vector): (number, number, number)
	if victim.Combo.Count > 0 and not ComboService.IsActive(sim, victim) then
		finish(sim, victim)
	end
	local combo = victim.Combo
	if combo.Count == 0 then
		combo.StartedAt = sim.Now
	end
	combo.Count += 1
	if victim.Airborne then
		combo.Juggle += 1
	end
	combo.LastHitAt = sim.Now
	combo.Contributors[attacker.Id] = sim.Now
	combo.LastDirs[attacker.Id] = dir

	local others = 0
	for id, at in combo.Contributors do
		if id ~= attacker.Id and sim.Now - at <= COMBO.Window then
			others += 1
		end
	end
	combo.Team = others > 0

	local previous = combo.Count - 1
	local damageScale = math.max(COMBO.MinDamageScale, COMBO.DamageDecay ^ previous)
	if others > 0 then
		damageScale *= 1 + COMBO.TeamBonus
	end
	-- Pris à partie par plusieurs adversaires, un mob encaisse mais n'est pas ligoté sur place.
	local stunScale = math.max(COMBO.MinStunScale, COMBO.StunDecay ^ previous * COMBO.CrowdStunFactor ^ others)
	return combo.Count, damageScale, stunScale
end

function ComboService.AddDamage(victim: Fighter, amount: number)
	victim.Combo.Damage += amount
end

-- Deux alliés frappent-ils la cible depuis des côtés opposés ?
function ComboService.IsPincer(sim: Sim, attacker: Fighter, victim: Fighter, dir: vector): boolean
	local combo = victim.Combo
	for id, otherDir in combo.LastDirs do
		if id ~= attacker.Id and sim.Now - (combo.Contributors[id] or -10) < 0.75 then
			if vector.dot(otherDir, dir) < -0.35 then
				return true
			end
		end
	end
	return false
end

function ComboService.CanJuggle(victim: Fighter): boolean
	return victim.Combo.Juggle < COMBO.MaxJuggle
end

-- Libère un combattant enfermé trop longtemps.
local function release(sim: Sim, f: Fighter)
	StatusEffectService.Cleanse(sim, f, true)
	f.DisabledTime = 0
	f.Knock = vector.zero
	f.Slamming = false
	finish(sim, f)
	StateMachine.Release(sim, f, "Observe")
	StatusEffectService.Apply(sim, f, f, { Id = "Unstoppable", Duration = CONTROL.ReleaseImmunity })
	f.Brain.NextThink = sim.Now + 0.05

	local burst = sim.Now >= f.BurstReadyAt
	Events.Emit(sim, "Burst", { F = f.Id, Strong = burst })
	if not burst then
		return
	end
	f.BurstReadyAt = sim.Now + CONTROL.BurstCooldown
	f.InvulnerableUntil = math.max(f.InvulnerableUntil, sim.Now + CONTROL.BurstInvulnerable)
	for _, enemy in sim.Teams[3 - f.Team].Members do
		if enemy.Alive and not enemy.Untargetable and Vec.distance2D(enemy.Pos, f.Pos) <= CONTROL.BurstRadius then
			local action = enemy.Action
			local armored = enemy.Mods.Unstoppable or (action ~= nil and action.Ability.ArmorLevel >= 2)
			if not armored and enemy.State ~= "Launched" then
				Reactions.Apply(sim, enemy, "Knockback", Vec.direction2D(f.Pos, enemy.Pos), { Force = 46, By = f })
			end
		end
	end
end

function ComboService.Update(sim: Sim, f: Fighter, dt: number)
	if StateMachine.IsDisabled(f) then
		f.DisabledTime += dt
	else
		-- Décroissance lente : une suite de petits étourdissements rapprochés compte aussi.
		f.DisabledTime = math.max(0, f.DisabledTime - dt * 0.7)
	end
	f.Record.MaxDisabled = math.max(f.Record.MaxDisabled or 0, f.DisabledTime)

	local combo = f.Combo
	if combo.Count > 0 and not ComboService.IsActive(sim, f) then
		finish(sim, f)
	end
	local tooLong = f.DisabledTime >= CONTROL.MaxContinuousDisable
	local tooMany = combo.Count >= COMBO.MaxHits and StateMachine.IsDisabled(f)
	if (tooLong or tooMany) and f.Health > 0 then
		release(sim, f)
	end
end

return ComboService
