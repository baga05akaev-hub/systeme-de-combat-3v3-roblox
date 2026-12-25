--!strict
--[[
	Prépare une capacité pour le moteur : à partir de sa chronologie, calcule ce que l'IA et les
	services ont besoin de savoir (premier impact, puissance attendue, rayon, type de menace…).
	Tu n'as donc rien de plus à renseigner quand tu crées une capacité.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Combat3v3.Types)
local StatusDefinitions = require(ReplicatedStorage.Combat3v3.Config.StatusDefinitions)
local SimTypes = require(script.Parent.SimTypes)

local AbilityCompiler = {}

AbilityCompiler.ArmorLevels = { None = 0, Light = 1, Heavy = 2, Full = 4 }
AbilityCompiler.ReactionLevels = { None = 0, Flinch = 1, Stagger = 2, Knockback = 3, Launch = 3, Slam = 3 }

local function controls(statuses: { Types.StatusSpec }?): boolean
	for _, spec in (statuses or {}) :: { Types.StatusSpec } do
		local def = StatusDefinitions[spec.Id]
		if def and (def.Category == "HardCC" or def.Category == "SoftCC") then
			return true
		end
	end
	return false
end

function AbilityCompiler.Compile(id: string, def: Types.AbilityDef, slot: number, mobElement: string): SimTypes.Ability
	local tags: { [string]: boolean } = { [def.Kind] = true }
	for _, tag in (def.Tags or {}) :: { string } do
		tags[tag] = true
	end

	local impactAt, lastStepAt = math.huge, 0
	local power, radius, heal, shield = 0, 0, 0, 0
	local threatKind, reaction, isControl = "None", "None", false

	local function consider(hit: Types.HitSpec?, factor: number)
		if hit then
			power += hit.Power * factor
			isControl = isControl or controls(hit.Statuses)
			local level = AbilityCompiler.ReactionLevels[hit.Reaction or "Flinch"] or 1
			if level > (AbilityCompiler.ReactionLevels[reaction] or 0) then
				reaction = hit.Reaction or "Flinch"
			end
		end
	end

	for _, step in def.Steps do
		local ends = step.At
		local count = step.Count or 1
		if step.Do == "Strike" then
			impactAt = math.min(impactAt, step.At)
			threatKind = "Melee"
			consider(step.Hit, 1)
		elseif step.Do == "Dash" then
			ends += (step.Distance or 20) / (step.Speed or 80)
			if step.Hit then
				impactAt = math.min(impactAt, step.At + 0.12)
				threatKind = "Charge"
				consider(step.Hit, 1)
			end
		elseif step.Do == "Leap" then
			ends += step.Duration or 0.5
		elseif step.Do == "Projectile" then
			ends += (count - 1) * (step.Interval or 0)
			impactAt = math.min(impactAt, step.At)
			threatKind = "Projectile"
			consider(step.Hit, if count > 1 then 0.6 * count else 1)
			if step.Explode then
				consider(step.Explode.Hit, 0.8)
				radius = math.max(radius, step.Explode.Radius)
			end
		elseif step.Do == "Area" then
			ends += (count - 1) * (step.Interval or 0)
			impactAt = math.min(impactAt, step.At + (step.Delay or 0))
			if step.Hit then
				if threatKind == "None" then
					threatKind = "Area"
				end
				consider(step.Hit, if count > 1 then math.min(count, 2.5) * 0.7 else 1)
				radius = math.max(radius, step.Radius or 8)
			end
		elseif step.Do == "Zone" then
			local ticks = (step.Duration or 3) / (step.Every or 0.5)
			radius = math.max(radius, step.Radius or 8)
			if step.Enemy then
				power += (step.Enemy.Power or 0) * ticks * 0.5
				isControl = isControl or controls(step.Enemy.Statuses) or (step.Enemy.Pull or 0) > 0
				impactAt = math.min(impactAt, step.At)
				if threatKind == "None" then
					threatKind = "Area"
				end
			end
			if step.Ally then
				heal += (step.Ally.Heal or 0) * ticks * 0.75
			end
		elseif step.Do == "Beam" or step.Do == "Chain" then
			impactAt = math.min(impactAt, step.At)
			threatKind = "Beam"
			consider(step.Hit, if step.Do == "Chain" then 1.5 else 1)
		elseif step.Do == "Barrage" then
			ends += count * (step.Interval or 0.15) + 0.2
			impactAt = math.min(impactAt, step.At)
			threatKind = "Barrage"
			consider(step.Hit, count)
			consider(step.Final, 1)
		elseif step.Do == "Heal" then
			heal += step.Power or 0
		elseif step.Do == "Shield" then
			shield += step.Power or 0
		end
		lastStepAt = math.max(lastStepAt, ends)
	end

	local ai: any = def.AI or {}
	return {
		Id = id,
		Slot = slot,
		Def = def,
		Element = if def.Element == nil or def.Element == "Inherit" then mobElement else def.Element,
		Tags = tags,
		Kind = def.Kind,
		IsUltimate = def.Kind == "Ultimate",
		IsMelee = tags.Melee == true,
		IsArea = tags.AoE == true,
		MinRange = def.Range[1] or 0,
		MaxRange = def.Range[2] or 0,
		Energy = def.Energy or 0,
		ImpactAt = if impactAt == math.huge then def.Windup else impactAt,
		LastStepAt = math.min(lastStepAt, def.Duration),
		ExpectedPower = power,
		Radius = radius,
		SafeDistance = ai.SafeDistance or 0,
		Weight = ai.Weight or 1,
		ArmorLevel = AbilityCompiler.ArmorLevels[def.Armor or "None"] or 0,
		ThreatKind = threatKind,
		Reaction = reaction,
		Controls = isControl,
		HealPower = heal,
		ShieldPower = shield,
	}
end

return AbilityCompiler
