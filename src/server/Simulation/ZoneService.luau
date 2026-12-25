--!strict
--[[ Zones persistantes et explosions annoncées (marquage au sol, puis impact). ]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Combat3v3
local Types = require(Shared.Types)
local Vec = require(Shared.Util.Vec)
local Perception = require(script.Parent.AI.Perception)
local Arena = require(script.Parent.Arena)
local DamageService = require(script.Parent.DamageService)
local Events = require(script.Parent.Events)
local SimTypes = require(script.Parent.SimTypes)
local StatusEffectService = require(script.Parent.StatusEffectService)

type Sim = SimTypes.Sim
type Fighter = SimTypes.Fighter

local ZoneService = {}

function ZoneService.CreateZone(sim: Sim, owner: Fighter, ability: SimTypes.Ability, step: Types.Step, stepIndex: number, pos: vector)
	local clamped = Arena.Clamp(sim.Arena, Vec.flat(pos), 2)
	local zone: SimTypes.Zone = {
		Id = Events.NextId(sim),
		OwnerId = owner.Id,
		Team = owner.Team,
		Ability = ability,
		Step = step,
		Pos = clamped,
		Radius = step.Radius or 8,
		Until = sim.Now + (step.Duration or 3),
		NextTick = sim.Now + 0.1,
	}
	table.insert(sim.Zones, zone)
	Events.Emit(sim, "Zone", {
		Id = zone.Id, F = owner.Id, Slot = ability.Slot, Step = stepIndex, X = clamped.x, Z = clamped.z,
		Radius = zone.Radius, Duration = step.Duration or 3,
	})
end

local function strikeArea(sim: Sim, area: SimTypes.PendingArea)
	local owner = sim.Fighters[area.OwnerId]
	local hit = area.Step.Hit
	if not hit then
		return
	end
	local struck = 0
	for _, enemy in sim.Teams[3 - area.Team].Members do
		if enemy.Alive and not enemy.Untargetable then
			local distance = Vec.distance2D(enemy.Pos, area.Pos)
			if distance <= area.Radius + enemy.Radius * 0.4 and enemy.Pos.y < area.Radius * 0.9 then
				local result = DamageService.ApplyHit(sim, owner, enemy, hit, {
					Ability = area.Ability, Dir = Vec.direction2D(area.Pos, enemy.Pos, Vec.forward(owner.Yaw)), Source = "Area",
					Scale = 1 - 0.25 * math.clamp(distance / area.Radius, 0, 1), Buffed = area.Buffed,
				})
				if result == "Hit" or result == "Blocked" then
					struck += 1
				end
			end
		end
	end
	local action = owner.Action
	if action and action.Id == area.ActionId and struck > 0 then
		action.Connected = true
		action.Hits += struck
	end
end

-- Explosion immédiate (delay = 0) ou annoncée : les ennemis ont alors le temps de se disperser.
function ZoneService.CreateArea(
	sim: Sim, owner: Fighter, action: SimTypes.Action, step: Types.Step, stepIndex: number, pos: vector, delay: number
)
	local clamped = Arena.Clamp(sim.Arena, Vec.flat(pos), 1)
	local area: SimTypes.PendingArea = {
		OwnerId = owner.Id,
		Team = owner.Team,
		Ability = action.Ability,
		Step = step,
		Pos = clamped,
		Radius = step.Radius or 8,
		At = sim.Now + delay,
		Buffed = action.Buffed,
		ActionId = action.Id,
	}
	Events.Emit(sim, "Area", {
		F = owner.Id, Slot = action.Ability.Slot, Step = stepIndex, X = clamped.x, Z = clamped.z, Radius = area.Radius, Delay = delay,
	})
	if delay <= 0 then
		strikeArea(sim, area)
	else
		table.insert(sim.Pending, area)
		Perception.Announce(sim, owner, {
			Kind = "Area", Pos = clamped, Radius = area.Radius, ImpactAt = area.At,
			Power = if step.Hit then step.Hit.Power else 0.5, Unblockable = false, Life = 0.1,
		})
	end
end

function ZoneService.Update(sim: Sim, dt: number)
	for index = #sim.Pending, 1, -1 do
		local area = sim.Pending[index]
		if sim.Now >= area.At then
			table.remove(sim.Pending, index)
			strikeArea(sim, area)
		end
	end

	for index = #sim.Zones, 1, -1 do
		local zone = sim.Zones[index]
		local owner = sim.Fighters[zone.OwnerId]
		local enemySpec, allySpec = zone.Step.Enemy, zone.Step.Ally
		if enemySpec and enemySpec.Pull then
			for _, enemy in sim.Teams[3 - zone.Team].Members do
				local distance = Vec.distance2D(enemy.Pos, zone.Pos)
				if enemy.Alive and not enemy.Untargetable and not enemy.Mods.Unstoppable and distance < zone.Radius and distance > 1.5 then
					local pull = Vec.direction2D(enemy.Pos, zone.Pos) * (enemySpec.Pull * dt / enemy.Weight ^ 0.5)
					enemy.Pos += pull
				end
			end
		end
		if sim.Now >= zone.NextTick then
			zone.NextTick += zone.Step.Every or 0.5
			if enemySpec then
				for _, enemy in sim.Teams[3 - zone.Team].Members do
					if enemy.Alive and not enemy.Untargetable and enemy.Pos.y < 5
						and Vec.distance2D(enemy.Pos, zone.Pos) <= zone.Radius then
						if enemySpec.Power and enemySpec.Power > 0 then
							DamageService.Periodic(sim, owner, enemy, enemySpec.Power)
						end
						for _, spec in (enemySpec.Statuses or {}) :: { Types.StatusSpec } do
							StatusEffectService.Apply(sim, enemy, owner, spec)
						end
					end
				end
			end
			if allySpec then
				for _, ally in sim.Teams[zone.Team].Members do
					if ally.Alive and Vec.distance2D(ally.Pos, zone.Pos) <= zone.Radius then
						if allySpec.Heal and ally.Health < ally.MaxHealth then
							DamageService.Heal(sim, owner, ally, allySpec.Heal)
						end
						for _, spec in (allySpec.Statuses or {}) :: { Types.StatusSpec } do
							StatusEffectService.Apply(sim, ally, owner, spec)
						end
					end
				end
			end
		end
		if sim.Now >= zone.Until then
			table.remove(sim.Zones, index)
		end
	end
end

-- Zone adverse dangereuse à cet endroit ? (utilisé par l'IA pour se déplacer)
function ZoneService.HazardAt(sim: Sim, teamId: number, pos: vector, margin: number): SimTypes.Zone?
	for _, zone in sim.Zones do
		if zone.Team ~= teamId and zone.Step.Enemy and Vec.distance2D(pos, zone.Pos) < zone.Radius + margin then
			return zone
		end
	end
	return nil
end

return ZoneService
