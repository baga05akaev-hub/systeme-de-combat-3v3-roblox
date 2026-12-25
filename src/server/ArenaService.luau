--!strict
--[[
	Choix du lieu du combat.
	  - rien de précisé : arène privée, construite uniquement chez les spectateurs. Des dizaines de
	    combats peuvent donc avoir lieu « au même endroit » sans se gêner ;
	  - une Part, un Model ou une table : combat dans ta map ;
	  - une Part/un Model portant le tag "Combat3v3Arena" : réservé puis libéré automatiquement
	    quand StartBattle reçoit Arena = "Map".
	Attributs facultatifs sur l'instance : Radius (nombre), Shape ("Circle" ou "Box").
	Les Parts enfants portant l'attribut Obstacle = true sont contournées par les mobs.
]]
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CombatConfig = require(ReplicatedStorage.Combat3v3.Config.CombatConfig)
local Types = require(ReplicatedStorage.Combat3v3.Types)

local ArenaService = {}

export type Placement = {
	CFrame: CFrame, -- centre de l'arène, au niveau du sol
	Spec: Types.ArenaSpec,
	Private: boolean,
	Instance: Instance?,
}

local TAG = "Combat3v3Arena"
local MINIMUM = 26
local occupied: { [Instance]: boolean } = {}

local function clampSize(value: number): number
	return math.clamp(value, MINIMUM, CombatConfig.Service.MaxArenaRadius)
end

function ArenaService.Private(): Placement
	local at = CombatConfig.Service.PrivateArena
	return { CFrame = CFrame.new(at.X, at.Y, at.Z), Spec = { Shape = "Circle", Radius = 52 }, Private = true }
end

local function fromInstance(instance: Instance): Placement?
	local cframe: CFrame, size: Vector3
	if instance:IsA("BasePart") then
		cframe, size = instance.CFrame, instance.Size
		if instance:IsA("Part") and instance.Shape == Enum.PartType.Cylinder then
			-- L'axe d'un cylindre Roblox est X : on le remet à plat.
			size = Vector3.new(size.Z, size.X, size.Z)
		end
	elseif instance:IsA("Model") then
		cframe, size = instance:GetBoundingBox()
	else
		return nil
	end
	-- Sol horizontal, au sommet de l'instance ; seule l'orientation autour de la verticale est gardée.
	local _, yaw = cframe:ToOrientation()
	local top = instance:GetAttribute("GroundOffset")
	local height = if type(top) == "number" then top else size.Y / 2
	local ground = CFrame.new(cframe.Position + Vector3.new(0, height, 0)) * CFrame.Angles(0, yaw, 0)
	local shape = instance:GetAttribute("Shape")
	local radius = instance:GetAttribute("Radius")
	local spec: Types.ArenaSpec = { Shape = "Circle" }
	if shape == "Box" then
		spec.Shape = "Box"
		spec.HalfX, spec.HalfZ = clampSize(size.X / 2 - 2), clampSize(size.Z / 2 - 2)
	else
		spec.Radius = clampSize(if type(radius) == "number" then radius else math.min(size.X, size.Z) / 2 - 2)
	end
	local obstacles = {}
	for _, item in instance:GetDescendants() do
		if item:IsA("BasePart") and item:GetAttribute("Obstacle") == true then
			local offset = ground:PointToObjectSpace(item.Position)
			table.insert(obstacles, { X = offset.X, Z = offset.Z, Radius = math.max(item.Size.X, item.Size.Z) / 2 })
		end
	end
	spec.Obstacles = obstacles
	return { CFrame = ground, Spec = spec, Private = false, Instance = instance }
end

-- "choice" : nil, "Map", Instance, CFrame ou { CFrame = …, Radius = …, Shape = …, HalfX = …, HalfZ = …, Obstacles = … }
function ArenaService.Acquire(choice: any): Placement
	local kind = typeof(choice)
	if choice == "Map" then
		for _, instance in CollectionService:GetTagged(TAG) do
			if not occupied[instance] and instance:IsDescendantOf(workspace) then
				local placement = fromInstance(instance)
				if placement then
					occupied[instance] = true
					return placement
				end
			end
		end
	elseif kind == "Instance" then
		local placement = fromInstance(choice)
		if placement then
			occupied[choice] = true
			return placement
		end
	elseif kind == "CFrame" then
		return { CFrame = choice, Spec = { Shape = "Circle", Radius = 52 }, Private = false }
	elseif kind == "table" and typeof(choice.CFrame) == "CFrame" then
		return {
			CFrame = choice.CFrame,
			Spec = if choice.Shape == "Box"
				then { Shape = "Box", HalfX = clampSize(choice.HalfX or 45), HalfZ = clampSize(choice.HalfZ or 45), Obstacles = choice.Obstacles }
				else { Shape = "Circle", Radius = clampSize(choice.Radius or 52), Obstacles = choice.Obstacles },
			Private = false,
		}
	end
	return ArenaService.Private()
end

function ArenaService.Release(placement: Placement)
	if placement.Instance then
		occupied[placement.Instance] = nil
	end
end

return ArenaService
