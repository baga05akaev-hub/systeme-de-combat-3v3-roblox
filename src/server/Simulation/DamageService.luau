--!strict
--[[
	Résolution des impacts : esquive, garde, parade, interception, critique, synergie, combo,
	bouclier, dégâts, réaction du corps. C'est le seul module qui modifie les points de vie.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Types = require(Shared.Types)
local Vec = require(Shared.Util.Vec)
local AbilityCompiler = require(script.Parent.AbilityCompiler)
local ComboService = require(script.Parent.ComboService)
local Events = require(script.Parent.Events)
local Reactions = require(script.Parent.Reactions)
local SimTypes = require(script.Parent.SimTypes)
local StateMachine = require(script.Parent.StateMachine)
local StatusEffectService = require(script.Parent.StatusEffectService)
local SynergyService = require(script.Parent.SynergyService)
local TeamCoordination = require(script.Parent.AI.TeamCoordination)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local DamageService = {}

local DAMAGE = CombatConfig.Damage
local ULTIMATE = CombatConfig.Ultimate
local FLAGS = Events.HitFlags
local LEVELS = AbilityCompiler.ReactionLevels
local WEIGHT_INDEX = { Light = 1, Medium = 2, Heavy = 3, Ultimate = 4 }

export type Context = {
	Ability: SimTypes.Ability,
	Dir: vector, -- direction de poussée
	Source: string, -- "Strike" | "Dash" | "Projectile" | "Area" | "Beam" | "Chain" | "Barrage" | "Zone"
	Single: boolean?, -- attaque visant une seule cible (interceptable)
	Scale: number?, -- multiplicateur supplémentaire
	Counter: boolean?,
	Buffed: boolean?,
	Redirected: boolean?,
}

local function gainUltimate(f: Fighter, amount: number)
	local action = f.Action
	if action and action.Ability.IsUltimate then
		return -- pas de recharge pendant l'ultime lui-même
	end
	f.Ultimate = math.min(ULTIMATE.Max, f.Ultimate + amount)
end
DamageService.GainUltimate = gainUltimate

function DamageService.Mitigation(victim: Fighter): number
	return DAMAGE.DefenseConstant / (DAMAGE.DefenseConstant + math.max(0, victim.Defense))
end

-- Dégâts attendus d'une puissance donnée, sans aléa (utilisé par l'IA).
function DamageService.Estimate(sim: Sim, attacker: Fighter, victim: Fighter, power: number): number
	return attacker.Attack * power * attacker.Mods.Attack * victim.Mods.DamageTaken
		* DamageService.Mitigation(victim) * sim.Scale * sim.Overtime
end

local function absorbWithShields(sim: Sim, victim: Fighter, amount: number): number
	for index = #victim.Shields, 1, -1 do
		if amount <= 0 then
			break
		end
		local shield = victim.Shields[index]
		local absorbed = math.min(shield.Amount, amount)
		shield.Amount -= absorbed
		amount -= absorbed
		local provider = sim.Fighters[shield.SourceId]
		if provider then
			provider.Record.Absorbed = (provider.Record.Absorbed or 0) + absorbed
			if victim.Health <= absorbed and provider ~= victim then
				sim.Moments.ShieldSave = { By = provider.Id, Ally = victim.Id, At = sim.Now }
			end
		end
		if shield.Amount <= 0.5 then
			table.remove(victim.Shields, index)
			Events.Emit(sim, "ShieldBreak", { V = victim.Id })
		end
	end
	return amount
end

local function loseHealth(sim: Sim, attacker: Fighter, victim: Fighter, amount: number)
	victim.Health -= amount
	attacker.Record.Damage = (attacker.Record.Damage or 0) + math.min(amount, amount + victim.Health)
	victim.Record.Taken = (victim.Record.Taken or 0) + amount
	local share = amount / victim.MaxHealth
	gainUltimate(attacker, share * ULTIMATE.PerDamageDealt)
	gainUltimate(victim, share * ULTIMATE.PerDamageTaken)
	victim.Brain.Grudge[attacker.Id] = sim.Now
	if victim.Health <= 0 then
		victim.Health = 0
		if victim.PendingDeath == nil then
			victim.PendingDeath = { By = attacker.Id }
		end
	elseif victim.Health / victim.MaxHealth < 0.35 then
		sim.Trigger(sim, "OnLowHealth", victim, { Attacker = attacker })
		for _, ally in sim.Teams[victim.Team].Members do
			if ally.Alive and ally ~= victim then
				sim.Trigger(sim, "OnAllyLow", ally, { Ally = victim })
			end
		end
	end
end

-- Un allié placé entre l'attaquant et la cible peut encaisser à sa place.
local function findInterceptor(sim: Sim, attacker: Fighter, victim: Fighter): Fighter?
	for _, ally in sim.Teams[victim.Team].Members do
		if ally ~= victim and ally.Alive and not StateMachine.IsDisabled(ally) then
			local guarding = ally.State == "Protect"
				or ally.State == "Guard"
				or StatusEffectService.Get(ally, "Guardian") ~= nil
			if guarding and Vec.distance2D(ally.Pos, victim.Pos) < 9 then
				local off, t = Vec.segmentDistance2D(ally.Pos, attacker.Pos, victim.Pos)
				if off < ally.Radius + 1.8 and t > 0.12 and t < 0.99 then
					return ally
				end
			end
		end
	end
	return nil
end

local function criticalChance(attacker: Fighter): number
	return attacker.CritChance
end

local function applyReaction(
	sim: Sim, attacker: Fighter, victim: Fighter, hit: Types.HitSpec, dir: vector,
	stunScale: number, blocked: boolean, minimum: string?
): (boolean, string)
	local kind = (hit.Reaction or "Flinch") :: string
	if minimum and (LEVELS[minimum] or 0) > (LEVELS[kind] or 0) then
		kind = minimum
	end
	local poiseDamage = hit.Poise or (DAMAGE.PoiseByWeight :: { [string]: number })[hit.Weight or "Light"] or 10
	victim.PoiseRegenAt = sim.Now + DAMAGE.PoiseRegenDelay

	if blocked then
		victim.Guard -= poiseDamage * 1.15
		if victim.Guard <= 0 then
			victim.Guard = CombatConfig.Damage.GuardMax * 0.6
			Events.Emit(sim, "GuardBreak", { V = victim.Id, By = attacker.Id })
			Reactions.Apply(sim, victim, "Stagger", dir, { Stun = 0.95, By = attacker })
			TeamCoordination.Open(sim, victim, attacker, "GuardBreak", 1.1)
			return true, "Stagger"
		end
		victim.Knock = dir * (12 / victim.Weight)
		return false, "None"
	end
	if victim.Mods.Unstoppable or kind == "None" then
		return false, "None"
	end

	victim.Poise -= poiseDamage
	if victim.Poise <= 0 then
		victim.Poise = victim.MaxPoise
		if (LEVELS[kind] or 0) < 2 then
			kind = "Stagger"
		end
	elseif kind == "Flinch" and victim.MaxPoise >= 55 and not victim.Airborne then
		return false, "None" -- un colosse ne bronche pas sous les petits coups
	end

	local action = victim.Action
	if action and action.Clock < action.Ability.LastStepAt and (LEVELS[kind] or 0) <= action.Ability.ArmorLevel then
		return false, "None"
	end

	-- Trop de coups en l'air : la cible retombe et ne peut plus être jonglée.
	local slammed = kind == "Slam"
	if victim.Airborne and not slammed and not ComboService.CanJuggle(victim) then
		victim.Knock = dir * 14
		return false, "None"
	end

	Reactions.Apply(sim, victim, kind, dir, {
		Force = hit.Force, Lift = hit.Lift, Stun = hit.Stun, StunScale = stunScale, By = attacker,
	})
	if kind == "Launch" then
		TeamCoordination.Open(sim, victim, attacker, "Airborne", 1.15)
		gainUltimate(attacker, ULTIMATE.PerControl)
	elseif kind == "Knockback" then
		TeamCoordination.Open(sim, victim, attacker, "Knocked", 0.8)
	elseif kind == "Stagger" and (hit.Weight == "Heavy" or hit.Weight == "Ultimate") then
		TeamCoordination.Open(sim, victim, attacker, "Staggered", 0.7)
	end
	return true, kind
end

-- Direction de projection : loin de l'attaquant, ou vers un allié prêt à enchaîner.
local function resolveDirection(sim: Sim, attacker: Fighter, victim: Fighter, hit: Types.HitSpec, dir: vector): vector
	if hit.Direction == "TowardCaster" then
		return Vec.direction2D(victim.Pos, attacker.Pos, dir)
	elseif hit.Direction == "Forward" then
		return Vec.forward(attacker.Yaw)
	elseif hit.Direction == "TowardAlly" or ((hit.Force or 0) >= 34 and attacker.Traits.Teamwork > 0.5) then
		-- Un mob coopératif dévie légèrement sa projection vers un partenaire disponible.
		local best, bestDot = nil :: Fighter?, 0.55
		for _, ally in sim.Teams[attacker.Team].Members do
			if ally ~= attacker and ally.Alive and not StateMachine.IsDisabled(ally) and ally.PreferredRange < 12 then
				local toAlly = Vec.direction2D(victim.Pos, ally.Pos, dir)
				local distance = Vec.distance2D(victim.Pos, ally.Pos)
				local alignment = vector.dot(toAlly, dir)
				if distance > 7 and distance < 34 and alignment > bestDot then
					best, bestDot = ally, alignment
				end
			end
		end
		if best then
			local toAlly = Vec.direction2D(victim.Pos, best.Pos, dir)
			return Vec.unit2D(dir * 0.45 + toAlly * 0.55, dir)
		end
	end
	return dir
end

--[[
	Point d'entrée unique d'un impact. Renvoie son issue :
	"Hit" | "Evaded" | "Blocked" | "Parried" | "Immune" | "None"
]]
function DamageService.ApplyHit(sim: Sim, attacker: Fighter, target: Fighter, hit: Types.HitSpec, ctx: Context): string
	local victim = target
	if not victim.Alive or victim.PendingDeath then
		return "None"
	end
	if victim.Untargetable or victim.Mods.Invulnerable then
		return "Immune"
	end
	if victim.InvulnerableUntil > sim.Now then
		if sim.Now - victim.DodgeAt < 0.5 then
			local perfect = sim.Now - victim.DodgeAt <= 0.085
			if perfect then
				victim.CounterUntil = sim.Now + 0.75
				victim.Brain.NextThink = math.min(victim.Brain.NextThink, sim.Now + 0.12)
				victim.Record.PerfectDodges = (victim.Record.PerfectDodges or 0) + 1
				sim.Trigger(sim, "OnDodge", victim, { Attacker = attacker })
			end
			victim.Record.Dodges = (victim.Record.Dodges or 0) + 1
			Events.Emit(sim, "Evade", { F = victim.Id, By = attacker.Id, Perfect = perfect })
			return "Evaded"
		end
		return "Immune"
	end

	-- Interception : le protecteur prend le coup à la place de l'allié.
	if ctx.Single and not ctx.Redirected and (ctx.Source == "Strike" or ctx.Source == "Projectile" or ctx.Source == "Dash") then
		local protector = findInterceptor(sim, attacker, victim)
		if protector then
			Events.Emit(sim, "Intercept", { F = protector.Id, V = victim.Id, By = attacker.Id })
			protector.Record.Intercepts = (protector.Record.Intercepts or 0) + 1
			gainUltimate(protector, ULTIMATE.PerAssist)
			sim.Moments.Intercept = { By = protector.Id, Ally = victim.Id, At = sim.Now }
			if protector.State ~= "Guard" and not protector.Action then
				StateMachine.Set(sim, protector, "Guard", 0.5)
				protector.GuardSince = sim.Now - 0.2
			end
			protector.Yaw = Vec.approachAngle(
				protector.Yaw, Vec.yawOf(Vec.direction2D(protector.Pos, attacker.Pos)), math.rad(120))
			ctx.Redirected = true
			victim = protector
		end
	end

	local dir = resolveDirection(sim, attacker, victim, hit, ctx.Dir)
	local flags = 0
	local fromSide = Vec.facingError(victim.Pos, victim.Yaw, attacker.Pos)
	local melee = ctx.Source == "Strike" or ctx.Source == "Dash"

	-- Garde et parade
	local blocked = false
	if victim.State == "Guard" and not hit.Unblockable and fromSide < math.rad(DAMAGE.BlockArc / 2) then
		if melee and sim.Now - victim.GuardSince <= DAMAGE.ParryWindow then
			victim.CounterUntil = sim.Now + 0.85
			victim.Brain.NextThink = math.min(victim.Brain.NextThink, sim.Now + 0.1)
			victim.Record.Parries = (victim.Record.Parries or 0) + 1
			gainUltimate(victim, ULTIMATE.PerAssist)
			Events.Emit(sim, "Hit", {
				A = attacker.Id, V = victim.Id, Amount = 0, Flags = FLAGS.Parried, Weight = WEIGHT_INDEX[hit.Weight or "Light"],
				Slot = ctx.Ability.Slot, Count = 0, Yaw = Vec.yawOf(dir), Reaction = 0,
			})
			local armored = attacker.Mods.Unstoppable
				or (attacker.Action ~= nil and (attacker.Action :: SimTypes.Action).Ability.ArmorLevel >= 4)
			if not armored then
				Reactions.Apply(sim, attacker, "Stagger", dir * -1, { Force = 24, Stun = 0.55, By = victim })
				TeamCoordination.Open(sim, attacker, victim, "Parried", 0.8)
			end
			sim.Trigger(sim, "OnParry", victim, { Attacker = attacker })
			return "Parried"
		end
		blocked = true
		flags += FLAGS.Blocked
	end

	-- Multiplicateurs
	local power = hit.Power * (ctx.Scale or 1)
	local synergyId, synergy = SynergyService.Evaluate(sim, attacker, victim, ctx.Ability, dir, ctx.Buffed)
	local multiplier = 1
	local minimumReaction: string? = nil
	if synergy and synergyId and not blocked then
		multiplier += synergy.Bonus
		flags += FLAGS.Synergy
		minimumReaction = synergy.Upgrade
		victim.SynergyAt[synergyId] = sim.Now
		Events.Emit(sim, "Synergy", { A = attacker.Id, V = victim.Id, Id = synergyId })
		attacker.Record.Synergies = (attacker.Record.Synergies or 0) + 1
	end
	if hit.Backstab and fromSide > math.rad(112) then
		multiplier *= hit.Backstab
		flags += FLAGS.Backstab
	end
	if hit.Execute then
		multiplier *= 1 + hit.Execute * (1 - victim.Health / victim.MaxHealth)
	end
	for _, passive in attacker.Passives do
		local bonuses = passive.Def.Effects.BonusVsStatus
		if bonuses then
			for id, bonus in bonuses do
				if StatusEffectService.Get(victim, id) then
					multiplier *= 1 + bonus
				end
			end
		end
	end
	if ctx.Counter then
		multiplier *= 1.2
		flags += FLAGS.Counter
	end
	if not blocked and sim.Rng:Chance(criticalChance(attacker)) then
		multiplier *= attacker.CritDamage
		flags += FLAGS.Crit
	end

	local airborne = victim.Airborne and victim.Pos.y > 1
	if airborne then
		flags += FLAGS.Airborne
	end
	local count, damageScale, stunScale = 0, 1, 1
	if not blocked then -- un coup bloqué ne fait pas partie d'un combo
		count, damageScale, stunScale = ComboService.Register(sim, attacker, victim, dir)
	end
	local amount = DamageService.Estimate(sim, attacker, victim, power) * multiplier * damageScale
	amount *= 1 + sim.Rng:Bell() * DAMAGE.Variance
	if blocked then
		amount *= 1 - DAMAGE.BlockReduction
	end

	-- Un gardien proche absorbe une part des dégâts de ses alliés.
	if not ctx.Redirected and not blocked then
		for _, ally in sim.Teams[victim.Team].Members do
			if ally ~= victim and ally.Alive and ally.Health > 1 and StatusEffectService.Get(ally, "Guardian")
				and Vec.distance2D(ally.Pos, victim.Pos) < 12 then
				local shared = math.min(amount * 0.3, ally.Health - 1)
				amount -= shared
				local taken = absorbWithShields(sim, ally, shared * DamageService.Mitigation(ally) / DamageService.Mitigation(victim))
				ally.Health = math.max(1, ally.Health - taken)
				ally.Record.Guarded = (ally.Record.Guarded or 0) + shared
				gainUltimate(ally, shared / victim.MaxHealth * ULTIMATE.PerDamageTaken)
				break
			end
		end
	end

	amount = math.max(1, amount)
	local afterShield = absorbWithShields(sim, victim, amount)
	if afterShield <= 0 then
		flags += FLAGS.Shielded
	end
	if not blocked then
		ComboService.AddDamage(victim, amount)
	end

	local reacted, reaction = applyReaction(sim, attacker, victim, hit, dir, stunScale, blocked, minimumReaction)
	if not reacted and not blocked then
		flags += FLAGS.Armored
	end
	if afterShield > 0 then
		loseHealth(sim, attacker, victim, afterShield)
	end
	if victim.PendingDeath then
		flags += FLAGS.Killing
	end

	Events.Emit(sim, "Hit", {
		A = attacker.Id, V = victim.Id, Amount = math.floor(amount + 0.5), Flags = flags,
		Weight = WEIGHT_INDEX[hit.Weight or "Light"], Slot = ctx.Ability.Slot, Count = count,
		Yaw = Vec.yawOf(dir), Reaction = LEVELS[reaction] or 0,
	})

	if synergy and synergyId and synergy.Consume and synergy.Needs.Status then
		for _, id in synergy.Needs.Status do
			StatusEffectService.Remove(sim, victim, id)
		end
	elseif not blocked then
		-- Un gel se brise au premier vrai coup (hors le coup qui l'a posé).
		local freeze = StatusEffectService.Get(victim, "Freeze")
		if freeze and (hit.Weight == "Heavy" or hit.Weight == "Ultimate") then
			StatusEffectService.Remove(sim, victim, "Freeze")
		end
	end
	if not blocked and not victim.PendingDeath then
		for _, spec in (hit.Statuses or {}) :: { Types.StatusSpec } do
			if StatusEffectService.Apply(sim, victim, attacker, spec) then
				if spec.Id == "Stun" or spec.Id == "Freeze" or spec.Id == "Root" then
					local active = StatusEffectService.Get(victim, spec.Id)
					local remaining = if active then active.Until - sim.Now else spec.Duration
					TeamCoordination.Open(sim, victim, attacker, spec.Id, remaining)
					gainUltimate(attacker, ULTIMATE.PerControl)
				end
			end
		end
	end
	if hit.Lifesteal and afterShield > 0 then
		DamageService.Heal(sim, attacker, attacker, afterShield * hit.Lifesteal, true)
	end
	sim.Trigger(sim, "OnHit", attacker, { Victim = victim, Ability = ctx.Ability, Dir = dir, Bonus = ctx.Source == "Passive" })
	return if blocked then "Blocked" else "Hit"
end

-- Dégâts sur la durée (brûlure, saignement, zones) : ni réaction, ni combo.
function DamageService.Periodic(sim: Sim, source: Fighter, victim: Fighter, power: number)
	if not victim.Alive or victim.PendingDeath or victim.Mods.Invulnerable or victim.Untargetable then
		return
	end
	local amount = math.max(1, DamageService.Estimate(sim, source, victim, power))
	local afterShield = absorbWithShields(sim, victim, amount)
	local flags = FLAGS.Periodic
	if afterShield > 0 then
		loseHealth(sim, source, victim, afterShield)
	else
		flags += FLAGS.Shielded
	end
	if victim.PendingDeath then
		flags += FLAGS.Killing
	end
	Events.Emit(sim, "Hit", {
		A = source.Id, V = victim.Id, Amount = math.floor(amount + 0.5), Flags = flags, Weight = 1,
		Slot = 0, Count = 0, Yaw = victim.Yaw, Reaction = 0,
	})
end

--[[
	Soin. "amount" est déjà en points de vie si "raw" ; sinon c'est un multiplicateur d'Attaque.
	Les soins répétés sur une même cible perdent en efficacité, et s'affaiblissent en prolongation :
	un soigneur prolonge le combat, il ne le rend pas interminable.
]]
function DamageService.Heal(sim: Sim, source: Fighter, target: Fighter, amount: number, raw: boolean?): number
	if not target.Alive or target.PendingDeath then
		return 0
	end
	local value = if raw then amount else amount * source.Attack * source.Mods.Attack * sim.Scale
	local ratio = target.Health / target.MaxHealth
	local clutch = ratio < 0.22
	for _, passive in source.Passives do
		local bonus = passive.Def.Effects.HealLowBonus
		if bonus and ratio < (passive.Def.Threshold or 0.3) then
			value *= 1 + bonus
		end
	end
	local late = math.max(0, sim.Now - sim.FightStart - CombatConfig.Battle.OvertimeStart)
	value *= math.max(0.25, 1 - late * CombatConfig.Battle.OvertimeHealDecayPerSecond)
	value *= (1 - target.HealFatigue) * target.Mods.HealTaken

	local healed = math.min(value, target.MaxHealth - target.Health)
	target.Health += healed
	if not raw then
		local weight = math.min(1, value / (target.MaxHealth * 0.12))
		target.HealFatigue = math.min(
			CombatConfig.Healing.MaxFatigue, target.HealFatigue + CombatConfig.Healing.FatiguePerHeal * weight)
	end
	if healed >= 1 then
		source.Record.Healing = (source.Record.Healing or 0) + healed
		gainUltimate(source, healed / target.MaxHealth * ULTIMATE.PerHeal)
		Events.Emit(sim, "Heal", {
			S = source.Id, V = target.Id, Amount = math.floor(healed + 0.5), Clutch = clutch and healed > target.MaxHealth * 0.06,
		})
		if clutch and source ~= target and healed > target.MaxHealth * 0.06 then
			sim.Moments.ClutchHeal = { By = source.Id, Ally = target.Id, At = sim.Now }
		end
	end
	return healed
end

function DamageService.Shield(sim: Sim, source: Fighter, target: Fighter, amount: number, duration: number)
	if not target.Alive or target.PendingDeath or amount <= 0 then
		return
	end
	-- Les boucliers ne s'empilent pas sans limite : au plus 35 % des PV max au total.
	local total = 0
	for _, shield in target.Shields do
		total += shield.Amount
	end
	local granted = math.min(amount, math.max(0, target.MaxHealth * 0.35 - total))
	if granted < 1 then
		return
	end
	table.insert(target.Shields, { Amount = granted, Until = sim.Now + duration, SourceId = source.Id })
	if source ~= target then
		gainUltimate(source, ULTIMATE.PerAssist)
	end
	Events.Emit(sim, "Shield", { S = source.Id, V = target.Id, Amount = math.floor(granted + 0.5), Duration = duration })
end

function DamageService.UpdateShields(sim: Sim, f: Fighter)
	for index = #f.Shields, 1, -1 do
		if sim.Now >= f.Shields[index].Until then
			table.remove(f.Shields, index)
			if #f.Shields == 0 then
				Events.Emit(sim, "ShieldEnd", { V = f.Id })
			end
		end
	end
end

function DamageService.ShieldTotal(f: Fighter): number
	local total = 0
	for _, shield in f.Shields do
		total += shield.Amount
	end
	return total
end

return DamageService
