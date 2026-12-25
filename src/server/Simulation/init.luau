--!strict
--[[
	Simulation d'un combat, à pas fixe et sans aucune Instance Roblox.

	Tout ce qui décide du résultat se passe ici, côté serveur. Le même combat peut être rejoué à
	l'identique avec la même graine. Comme rien n'est rendu, un combat coûte très peu : plusieurs
	dizaines peuvent tourner en même temps.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local CombatConfig = require(Shared.Config.CombatConfig)
local Types = require(Shared.Types)
local Rng = require(Shared.Util.Rng)
local Vec = require(Shared.Util.Vec)
local AbilityService = require(script.AbilityService)
local ActionControl = require(script.ActionControl)
local MobAI = require(script.AI.MobAI)
local Perception = require(script.AI.Perception)
local TeamCoordination = require(script.AI.TeamCoordination)
local Arena = require(script.Arena)
local ComboService = require(script.ComboService)
local DamageService = require(script.DamageService)
local Events = require(script.Events)
local Fighter = require(script.Fighter)
local MomentDetector = require(script.MomentDetector)
local MovementController = require(script.MovementController)
local PassiveService = require(script.PassiveService)
local ProjectileService = require(script.ProjectileService)
local Scheduler = require(script.Scheduler)
local SimTypes = require(script.SimTypes)
local StateMachine = require(script.StateMachine)
local StatusEffectService = require(script.StatusEffectService)
local ZoneService = require(script.ZoneService)

type Sim = SimTypes.Sim

local Simulation = {}

export type Options = {
	Seed: number,
	Teams: { { Types.FighterSetup } }, -- exactement deux équipes de 1 à 3 combattants
	Arena: Types.ArenaSpec?,
	IntroDuration: number?,
	TimeLimit: number?,
}

-- Facteur commun aux deux équipes : garde un rythme agréable quelle que soit l'échelle de stats.
local function pacingScale(teams: { { Types.FighterSetup } }): number
	local pacing = CombatConfig.Pacing
	if not pacing.AutoScale then
		return pacing.DamageMultiplier
	end
	local health, attack, count = 0, 0, 0
	local constant = CombatConfig.Damage.DefenseConstant
	for _, team in teams do
		for _, setup in team do
			health += setup.Stats.Health * (constant + setup.Stats.Defense) / constant
			attack += setup.Stats.Attack
			count += 1
		end
	end
	if count == 0 or attack <= 0 then
		return pacing.DamageMultiplier
	end
	local ratio = health / attack / pacing.ReferenceHealthPerAttack
	return math.clamp(ratio, pacing.MinScale, pacing.MaxScale) * pacing.DamageMultiplier
end

-- Formation de départ : les robustes au centre et devant, les fragiles derrière.
local function formation(team: { Types.FighterSetup }): { [number]: vector }
	local RoleDefinitions = require(Shared.Config.RoleDefinitions)
	local order = {}
	for index in team do
		table.insert(order, index)
	end
	local function priority(index: number): number
		local role = RoleDefinitions[team[index].Roles[1]]
		return role.PreferredRange - team[index].Weight * 2
	end
	table.sort(order, function(a, b)
		local pa, pb = priority(a), priority(b)
		return if pa ~= pb then pa < pb else a < b
	end)
	local lanes = if #team == 3 then { 0, -12, 12 } elseif #team == 2 then { -7, 7 } else { 0 }
	local spots = {}
	for rank, index in order do
		local ranged = RoleDefinitions[team[index].Roles[1]].PreferredRange > 12
		spots[index] = vector.create(if ranged then 7 else 0, 0, lanes[rank])
	end
	return spots
end

function Simulation.new(options: Options): Sim
	local intro = options.IntroDuration or CombatConfig.Battle.IntroDuration
	local sim: Sim = {
		Now = 0, Tick = 0, Dt = 1 / CombatConfig.Simulation.TickRate,
		Rng = Rng.new(options.Seed),
		Arena = Arena.new(options.Arena or { Shape = "Circle", Radius = 52 }),
		Fighters = {},
		Teams = { TeamCoordination.new(1), TeamCoordination.new(2) },
		Projectiles = {}, Zones = {}, Pending = {}, Struggles = {}, Threats = {}, Events = {},
		NextId = 0,
		Phase = "Intro",
		FightStart = intro,
		PhaseUntil = intro,
		Scale = pacingScale(options.Teams),
		Overtime = 1,
		Result = nil,
		Trigger = PassiveService.Trigger,
		Moments = { TimeLimit = options.TimeLimit or CombatConfig.Battle.TimeLimit },
		Counters = {},
	}
	local spacing = CombatConfig.Battle.StartSpacing
	local limit = if sim.Arena.Circle then sim.Arena.Radius else sim.Arena.HalfX
	spacing = math.min(spacing, limit - 12)
	for teamId = 1, 2 do
		local side = if teamId == 1 then -1 else 1
		local spots = formation(options.Teams[teamId])
		for slot, setup in options.Teams[teamId] do
			local spot = spots[slot]
			local pos = Arena.Clamp(sim.Arena, vector.create(side * (spacing + spot.x), 0, spot.z), 3)
			local yaw = Vec.yawOf(vector.create(-side, 0, 0))
			local f = Fighter.new(sim, setup, #sim.Fighters + 1, teamId, slot, pos, yaw)
			table.insert(sim.Fighters, f)
			table.insert(sim.Teams[teamId].Members, f)
		end
	end
	Events.Emit(sim, "Phase", { Name = "Intro", Winner = 0 })
	return sim
end

local function onStatusTick(sim: Sim, f: SimTypes.Fighter, status: SimTypes.StatusInstance, damage: number?, heal: number?)
	local source = sim.Fighters[status.SourceId]
	if damage then
		DamageService.Periodic(sim, source, f, damage * status.Stacks)
	end
	if heal then
		DamageService.Heal(sim, source, f, heal)
	end
end

local function recover(sim: Sim, f: SimTypes.Fighter, dt: number)
	local config = CombatConfig
	f.Energy = math.min(config.Energy.Max, f.Energy + config.Energy.RegenPerSecond * dt)
	if not (f.Action and f.Action.Ability.IsUltimate) then
		f.Ultimate = math.min(config.Ultimate.Max, f.Ultimate + config.Ultimate.PassivePerSecond * dt)
	end
	f.HealFatigue = math.max(0, f.HealFatigue - config.Healing.FatigueRecoveryPerSecond * dt)
	if sim.Now >= f.PoiseRegenAt then
		f.Poise = math.min(f.MaxPoise, f.Poise + config.Damage.PoiseRegenPerSecond * dt)
	end
	if f.State ~= "Guard" then
		f.Guard = math.min(config.Damage.GuardMax, f.Guard + config.Damage.GuardRegenPerSecond * dt)
	end
end

-- Sortie des états subis (étourdissement, chute, projection).
local function updateReactions(sim: Sim, f: SimTypes.Fighter)
	if not StateMachine.Involuntary[f.State] or sim.Now < f.StateUntil then
		return
	end
	if f.State == "Downed" then
		-- Relevé : courte invulnérabilité, pour ne pas être matraqué au sol
		StateMachine.Release(sim, f, "Observe")
		f.InvulnerableUntil = math.max(f.InvulnerableUntil, sim.Now + CombatConfig.Reactions.GetUpInvulnerable)
		f.Combo.Juggle = 0
		f.Brain.NextThink = sim.Now + sim.Rng:Range(0.12, 0.3)
	elseif f.State == "Stunned" or f.State == "Launched" then
		if f.Mods.CannotAct then
			-- Le contrôle dur est encore actif (ex. gelé pendant la chute)
			f.State = "Stunned"
			f.StateUntil = sim.Now + 0.05
			return
		end
		StateMachine.Release(sim, f, "Observe")
		f.Brain.NextThink = math.min(f.Brain.NextThink, sim.Now + sim.Rng:Range(0.05, 0.16))
	end
end

local function processDeaths(sim: Sim)
	for _, f in sim.Fighters do
		local pending = f.PendingDeath
		if pending and f.Alive then
			f.Alive = false
			f.Health = 0
			ActionControl.End(sim, f, ActionControl.Reasons.Death)
			f.Motion = nil
			f.State = "Eliminated"
			f.StateSince = sim.Now
			f.StateUntil = math.huge
			f.Statuses = {}
			f.Shields = {}
			f.Untargetable = false
			StatusEffectService.Recompute(f)
			f.Record.DiedAt = sim.Now - sim.FightStart
			local killer = sim.Fighters[pending.By]
			Events.Emit(sim, "Death", { F = f.Id, By = pending.By })
			if killer and killer.Team ~= f.Team then
				killer.Record.Kills = (killer.Record.Kills or 0) + 1
				DamageService.GainUltimate(killer, 10)
				sim.Trigger(sim, "OnKill", killer, { Victim = f })
				for id, at in f.Combo.Contributors do
					if id ~= killer.Id and sim.Now - at < 5 then
						local helper = sim.Fighters[id]
						helper.Record.Assists = (helper.Record.Assists or 0) + 1
					end
				end
			end
			for _, team in sim.Teams do
				team.Openings[f.Id] = nil
				team.Peel[f.Id] = nil
			end
			local allyDown = CombatConfig.Battle.AllyDown
			for _, ally in sim.Teams[f.Team].Members do
				if ally.Alive and not ally.PendingDeath then
					DamageService.GainUltimate(ally, allyDown.Ultimate)
					ally.Energy = math.min(CombatConfig.Energy.Max, ally.Energy + allyDown.Energy)
					StatusEffectService.Apply(sim, ally, ally, { Id = "Resolve", Duration = allyDown.ResolveDuration })
				end
			end
			-- Les survivants réévaluent la situation, chacun à son rythme.
			for _, other in sim.Fighters do
				if other.Alive then
					other.Brain.NextThink = math.min(other.Brain.NextThink, sim.Now + sim.Rng:Range(0.1, 0.4))
				end
			end
		end
	end
end

local function finish(sim: Sim, winner: number, reason: string)
	local survivors: { { number } } = { {}, {} }
	local fighters: { { [string]: any } } = {}
	for _, f in sim.Fighters do
		if f.Alive then
			table.insert(survivors[f.Team], f.Id)
		end
		local entry: { [string]: any } = {
			Id = f.Id, Team = f.Team, Slot = f.Slot, MobId = f.Setup.MobId, Name = f.Name, Alive = f.Alive,
			HealthRatio = f.Health / f.MaxHealth, Stats = table.clone(f.Record),
		}
		table.insert(fighters, entry)
	end
	sim.Result = {
		Winner = winner, Reason = reason, Duration = sim.Now - sim.FightStart, Survivors = survivors, Fighters = fighters,
	}
	-- Marque le coup décisif pour la caméra.
	if reason == "Elimination" then
		for index = #sim.Events, 1, -1 do
			local event = sim.Events[index]
			if event.T < sim.Now - 1e-6 then
				break
			end
			if event.K == "Hit" and bit32.band(event.Flags, Events.HitFlags.Killing) > 0 then
				event.Flags += Events.HitFlags.Final
				Events.Emit(sim, "Moment", { Kind = "FinalBlow", F = event.A, O = event.V })
				break
			end
		end
	end
	sim.Phase = "Outro"
	sim.PhaseUntil = sim.Now + CombatConfig.Battle.OutroDuration
	sim.Pending, sim.Zones, sim.Struggles, sim.Threats = {}, {}, {}, {}
	for _, projectile in table.clone(sim.Projectiles) do
		projectile.Step = table.clone(projectile.Step)
		projectile.Step.Explode = nil
		ProjectileService.End(sim, projectile, ProjectileService.EndReasons.Expired)
	end
	Scheduler.Clear(sim)
	for _, f in sim.Fighters do
		if f.Alive then
			ActionControl.End(sim, f, ActionControl.Reasons.Cancelled)
			f.Motion = nil
			f.Brain.Planned = nil
			MovementController.Hold(f)
			f.FaceId = 0
			f.Statuses = {}
			StatusEffectService.Recompute(f)
		end
	end
	Events.Emit(sim, "Phase", { Name = "Outro", Winner = winner })
end

local function checkEnd(sim: Sim)
	local alive1, alive2 = TeamCoordination.Alive(sim, 1), TeamCoordination.Alive(sim, 2)
	if alive1 == 0 and alive2 == 0 then
		finish(sim, 0, "DoubleKO")
	elseif alive1 == 0 then
		finish(sim, 2, "Elimination")
	elseif alive2 == 0 then
		finish(sim, 1, "Elimination")
	elseif sim.Now - sim.FightStart >= sim.Moments.TimeLimit then
		-- Limite de temps : l'équipe qui a conservé la plus grande part de ses PV l'emporte.
		local share = { 0, 0 }
		for teamId = 1, 2 do
			local current, maximum = 0, 0
			for _, f in sim.Teams[teamId].Members do
				current += if f.Alive then f.Health else 0
				maximum += f.MaxHealth
			end
			share[teamId] = current / maximum
		end
		local gap = share[1] - share[2]
		if math.abs(gap) <= CombatConfig.Battle.DrawMargin then
			finish(sim, 0, "TimeLimit")
		else
			finish(sim, if gap > 0 then 1 else 2, "TimeLimit")
		end
	end
end

-- Avance le combat d'un pas. À appeler TickRate fois par seconde.
function Simulation.Step(sim: Sim)
	local dt = sim.Dt
	sim.Tick += 1
	sim.Now = sim.Tick * dt
	local firstEvent = #sim.Events + 1

	if sim.Phase == "Intro" then
		if sim.Now >= sim.PhaseUntil then
			sim.Phase = "Fight"
			sim.FightStart = sim.Now
			Events.Emit(sim, "Phase", { Name = "Fight", Winner = 0 })
			for _, f in sim.Fighters do
				StateMachine.Release(sim, f, "Observe")
				-- Chacun s'élance avec un très léger décalage.
				f.Brain.NextThink = sim.Now + sim.Rng:Range(0, 0.22)
			end
		end
		return
	elseif sim.Phase == "Outro" then
		for _, f in sim.Fighters do
			MovementController.Update(sim, f, dt)
			if f.Alive and not f.Airborne and sim.Now >= f.StateSince + 0.6 then
				local winner = (sim.Result :: Types.BattleResult).Winner
				local state = if winner == f.Team then "Victory" else "Defeat"
				if f.State ~= state then
					StateMachine.Release(sim, f, state)
				end
			end
		end
		MovementController.Separate(sim, dt)
		if sim.Now >= sim.PhaseUntil then
			sim.Phase = "Done"
		end
		return
	elseif sim.Phase ~= "Fight" then
		return
	end

	local elapsed = sim.Now - sim.FightStart
	if elapsed > CombatConfig.Battle.OvertimeStart then
		if not sim.Moments.OvertimeAnnounced then
			sim.Moments.OvertimeAnnounced = true
			Events.Emit(sim, "Phase", { Name = "Overtime", Winner = 0 })
		end
		sim.Overtime = 1 + (elapsed - CombatConfig.Battle.OvertimeStart) * CombatConfig.Battle.OvertimeDamagePerSecond
	end

	Perception.Update(sim)
	Scheduler.Update(sim)
	for _, f in sim.Fighters do
		if f.Alive then
			StatusEffectService.Update(sim, f, onStatusTick)
			DamageService.UpdateShields(sim, f)
			recover(sim, f, dt)
			updateReactions(sim, f)
			ComboService.Update(sim, f, dt)
		end
	end
	-- Alterner l'ordre d'évaluation évite d'avantager systématiquement une équipe.
	local count = #sim.Fighters
	local forward = sim.Tick % 2 == 0
	for step = 1, count do
		MobAI.Update(sim, sim.Fighters[if forward then step else count + 1 - step], dt)
	end
	for step = 1, count do
		local f = sim.Fighters[if forward then step else count + 1 - step]
		if f.Alive then
			AbilityService.Update(sim, f, dt)
		end
	end
	for step = 1, count do
		MovementController.Update(sim, sim.Fighters[if forward then step else count + 1 - step], dt)
	end
	ProjectileService.Update(sim, dt)
	ZoneService.Update(sim, dt)
	MovementController.Separate(sim, dt)

	-- Les éliminations sont traitées ensemble : deux mobs peuvent donc s'éliminer mutuellement.
	processDeaths(sim)
	MomentDetector.Update(sim, firstEvent)
	checkEnd(sim)
end

-- Retire et renvoie les évènements produits depuis le dernier appel.
function Simulation.DrainEvents(sim: Sim): { SimTypes.Event }
	local events = sim.Events
	sim.Events = {}
	return events
end

return Simulation
