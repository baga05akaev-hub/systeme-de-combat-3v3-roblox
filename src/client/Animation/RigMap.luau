--!strict
--[[
	Reconnaît le squelette d'un modèle (R15, R6, Motor6D personnalisés, AnimationConstraint, Bones)
	et le prépare pour l'affichage : racine ancrée, tout le reste rattaché, aucune collision.

	Chaque articulation reconnue reçoit un nom commun (RightShoulder, LeftKnee…). Les poses
	s'expriment dans les axes du corps ; "Basis" convertit vers les axes propres à l'articulation,
	ce qui rend les mêmes animations valables pour tous les rigs.
]]
local RigMap = {}

export type Joint = { Item: any, Basis: CFrame, Inverse: CFrame }
export type Rig = {
	Kind: string, -- "Humanoid" | "Static"
	Model: Model,
	Root: BasePart,
	Joints: { [string]: Joint },
	ExtraLegs: { { Joint: Joint, Phase: number } },
	Parts: { BasePart },
	HipHeight: number, -- du sol au centre de la racine
	Height: number,
	Width: number,
	Thickness: number,
	UpperLeg: number,
	LowerLeg: number,
	FootHeight: number,
	HasElbows: boolean,
	HasWaist: boolean,
	Head: BasePart?,
	Torso: BasePart,
	RightHand: BasePart?,
	LeftHand: BasePart?,
	Transparency: { [BasePart]: number },
}

type Link = { Item: any, Part0: BasePart, Part1: BasePart, C0: CFrame, C1: CFrame }

---------------------------------------------------------------------------------------------------
-- Reconnaissance des noms
---------------------------------------------------------------------------------------------------
local function sideOf(name: string): string?
	local lower = string.lower(name)
	if string.find(lower, "left") then
		return "Left"
	elseif string.find(lower, "right") then
		return "Right"
	elseif string.find(name, "^[Ll][%s_%.%-]?%u") or string.find(name, "[%s_%.%-][Ll]$") or string.find(name, "%l[L]$") then
		return "Left"
	elseif string.find(name, "^[Rr][%s_%.%-]?%u") or string.find(name, "[%s_%.%-][Rr]$") or string.find(name, "%l[R]$") then
		return "Right"
	end
	return nil
end

-- Du plus précis au plus général : { fragment, articulation, priorité, latéralisée }
local PATTERNS: { { any } } = {
	{ "head", "Neck", 2, false }, { "neck", "Neck", 1, false },
	{ "hand", "Wrist", 2, true }, { "wrist", "Wrist", 3, true }, { "fist", "Wrist", 1, true },
	{ "lowerarm", "Elbow", 3, true }, { "forearm", "Elbow", 3, true }, { "elbow", "Elbow", 3, true },
	{ "upperarm", "Shoulder", 4, true }, { "arm", "Shoulder", 3, true }, { "shoulder", "Shoulder", 2, true },
	{ "foot", "Ankle", 2, true }, { "ankle", "Ankle", 3, true },
	{ "lowerleg", "Knee", 3, true }, { "shin", "Knee", 3, true }, { "calf", "Knee", 3, true }, { "knee", "Knee", 3, true },
	{ "upperleg", "Hip", 4, true }, { "upleg", "Hip", 4, true }, { "thigh", "Hip", 4, true }, { "leg", "Hip", 2, true }, { "hip", "Hip", 3, true },
	{ "uppertorso", "Waist", 4, false }, { "waist", "Waist", 4, false }, { "chest", "Waist", 2, false }, { "spine", "Waist", 3, false }, { "upperbody", "Waist", 3, false },
	{ "lowertorso", "Root", 4, false }, { "rootjoint", "Root", 4, false }, { "pelvis", "Root", 3, false }, { "hips", "Root", 3, false },
	{ "torso", "Root", 2, false }, { "root", "Root", 2, false }, { "body", "Root", 1, false },
}

local function recognize(name: string): (string?, number)
	local flat = string.gsub(string.lower(name), "[^%a]", "")
	local side = sideOf(name)
	for _, entry in PATTERNS do
		if string.find(flat, entry[1], 1, true) then
			if entry[4] then
				if side then
					return side .. entry[2], entry[3]
				end
			elseif not (entry[1] == "hips" and side) then
				return entry[2], entry[3]
			end
		end
	end
	return nil, 0
end
RigMap.Recognize = recognize

---------------------------------------------------------------------------------------------------
-- Préparation du modèle
---------------------------------------------------------------------------------------------------
local function findRoot(model: Model): BasePart?
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local named = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("RootPart")
	if named and named:IsA("BasePart") then
		return named
	end
	if model.PrimaryPart then
		return model.PrimaryPart
	end
	if humanoid and humanoid.RootPart then
		return humanoid.RootPart
	end
	local best: BasePart?, volume = nil, 0
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") then
			local size = item.Size.X * item.Size.Y * item.Size.Z
			if size > volume then
				best, volume = item, size
			end
		end
	end
	return best
end

-- Point le plus bas d'une boîte, dans l'espace de la racine.
local function lowest(cframe: CFrame, size: Vector3): number
	local _, y, _, _, _, _, r10, r11, r12 = cframe:GetComponents()
	return y - (math.abs(r10) * size.X + math.abs(r11) * size.Y + math.abs(r12) * size.Z) / 2
end

local function highest(cframe: CFrame, size: Vector3): number
	local _, y, _, _, _, _, r10, r11, r12 = cframe:GetComponents()
	return y + (math.abs(r10) * size.X + math.abs(r11) * size.Y + math.abs(r12) * size.Z) / 2
end

local function collect(model: Model): ({ BasePart }, { Link }, { Bone })
	local parts: { BasePart }, links: { Link }, bones: { Bone } = {}, {}, {}
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") then
			table.insert(parts, item)
		elseif item:IsA("Bone") then
			table.insert(bones, item)
		elseif item:IsA("JointInstance") then
			local joint: any = item
			if joint.Part0 and joint.Part1 then
				table.insert(links, { Item = item, Part0 = joint.Part0, Part1 = joint.Part1, C0 = joint.C0, C1 = joint.C1 })
			end
		elseif item:IsA("AnimationConstraint") or item:IsA("RigidConstraint") then
			local constraint: any = item
			local a: Attachment?, b: Attachment? = constraint.Attachment0, constraint.Attachment1
			if a and b and a.Parent and b.Parent and a.Parent:IsA("BasePart") and b.Parent:IsA("BasePart") then
				table.insert(links, { Item = item, Part0 = a.Parent, Part1 = b.Parent, C0 = a.CFrame, C1 = b.CFrame })
			end
		elseif item:IsA("WeldConstraint") then
			if item.Part0 and item.Part1 then
				local offset = item.Part0.CFrame:ToObjectSpace(item.Part1.CFrame)
				table.insert(links, { Item = item, Part0 = item.Part0, Part1 = item.Part1, C0 = offset, C1 = CFrame.identity })
			end
		end
	end
	return parts, links, bones
end

function RigMap.Prepare(model: Model): Rig?
	local root = findRoot(model)
	if not root then
		return nil
	end
	local parts, links, bones = collect(model)

	-- Pose de repos de chaque pièce par rapport à la racine, en parcourant les articulations.
	local rest: { [BasePart]: CFrame } = { [root] = CFrame.identity }
	local edges: { [BasePart]: { Link } } = {}
	for _, link in links do
		edges[link.Part0] = edges[link.Part0] or {}
		edges[link.Part1] = edges[link.Part1] or {}
		table.insert(edges[link.Part0], link)
		table.insert(edges[link.Part1], link)
	end
	local parentOf: { [Link]: BasePart } = {}
	local queue = { root }
	while #queue > 0 do
		local part = table.remove(queue, 1) :: BasePart
		local around: { Link } = edges[part] or {}
		for _, link in around do
			local other = if link.Part0 == part then link.Part1 else link.Part0
			if not rest[other] then
				local forward = link.C0 * link.C1:Inverse()
				rest[other] = rest[part] * (if link.Part0 == part then forward else forward:Inverse())
				parentOf[link] = part
				table.insert(queue, other)
			end
		end
	end

	-- Une pièce sans attache suivrait mal : on la soude à la racine, à sa place actuelle.
	for _, part in parts do
		if not rest[part] then
			rest[part] = root.CFrame:ToObjectSpace(part.CFrame)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = part
			weld.Parent = part
		end
	end

	local rig: Rig = {
		Kind = "Static", Model = model, Root = root, Joints = {}, ExtraLegs = {}, Parts = parts, HipHeight = 3, Height = 5,
		Width = 2, Thickness = 1, UpperLeg = 1, LowerLeg = 1, FootHeight = 0.3, HasElbows = false, HasWaist = false,
		Head = nil, Torso = root, RightHand = nil, LeftHand = nil, Transparency = {},
	}

	-- Articulations animables
	local priority: { [string]: number } = {}
	local jointPart: { [string]: BasePart } = {}
	local function register(name: string?, score: number, item: any, basis: CFrame, part: BasePart?)
		if not name then
			return
		end
		local joint: Joint = { Item = item, Basis = basis, Inverse = basis:Inverse() }
		if (priority[name] or 0) >= score then
			if string.find(name, "Hip$") then
				-- Créature à plus de deux pattes : les autres pattes marchent en opposition.
				table.insert(rig.ExtraLegs, { Joint = joint, Phase = if string.find(name, "^Left") then math.pi else 0 })
			end
			return
		end
		priority[name] = score
		rig.Joints[name] = joint
		if part then
			jointPart[name] = part
		end
	end
	for _, link in links do
		local item = link.Item
		if (item:IsA("Motor6D") or item:IsA("AnimationConstraint")) and parentOf[link] == link.Part0 then
			local name, score = recognize(item.Name)
			if not name then
				name, score = recognize(link.Part1.Name)
			end
			register(name, score, item, (rest[link.Part0] * link.C0).Rotation, link.Part1)
		end
	end
	if #bones > 0 then
		local function restOfBone(bone: Instance): CFrame
			local parent = bone.Parent
			if parent and parent:IsA("Bone") then
				return restOfBone(parent) * (bone :: Bone).CFrame
			elseif parent and parent:IsA("BasePart") then
				return (rest[parent] or CFrame.identity) * (bone :: Bone).CFrame
			end
			return (bone :: Bone).CFrame
		end
		local longLegs = false -- nomenclature "UpLeg / Leg" : la jambe simple est alors le tibia
		for _, bone in bones do
			longLegs = longLegs or string.find(string.lower(bone.Name), "upleg") ~= nil
		end
		for _, bone in bones do
			local name, score = recognize(bone.Name)
			local lower = string.lower(bone.Name)
			if name and longLegs and string.find(name, "Hip$") and not string.find(lower, "upleg") and string.find(lower, "leg") then
				name = string.gsub(name, "Hip$", "Knee")
			end
			register(name, score, bone, restOfBone(bone).Rotation, nil)
		end
	end

	-- Mesures
	local joints = rig.Joints
	local legParts: { BasePart } = {}
	for _, name in { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" } do
		if jointPart[name] then
			table.insert(legParts, jointPart[name])
		end
	end
	local bottom: number, top: number = math.huge, -math.huge
	local left: number, right: number, front: number, back: number = 0, 0, 0, 0
	local supports: { BasePart } = if #legParts > 0 then legParts else parts
	for _, part in supports do
		bottom = math.min(bottom, lowest(rest[part], part.Size))
	end
	for _, part in parts do
		if part.Transparency < 1 or part == jointPart.Neck then
			top = math.max(top, highest(rest[part], part.Size))
			local at = rest[part].Position
			left = math.min(left, at.X)
			right = math.max(right, at.X)
			front = math.min(front, at.Z)
			back = math.max(back, at.Z)
		end
	end
	if bottom == math.huge then
		bottom = -root.Size.Y / 2
	end
	if top == -math.huge then
		top = root.Size.Y / 2
	end
	rig.HipHeight = math.max(0.1, -bottom)
	rig.Height = math.max(1, top - bottom)
	rig.Width = math.max(1, right - left)
	local torso = jointPart.Waist or jointPart.Root
	rig.Torso = torso or root
	rig.Thickness = if torso then math.min(torso.Size.X, torso.Size.Y, torso.Size.Z) else math.max(1, back - front)
	rig.Head = jointPart.Neck
	rig.RightHand = jointPart.RightWrist or jointPart.RightElbow or jointPart.RightShoulder
	rig.LeftHand = jointPart.LeftWrist or jointPart.LeftElbow or jointPart.LeftShoulder
	rig.HasElbows = joints.RightElbow ~= nil
	rig.HasWaist = joints.Waist ~= nil
	if joints.RightShoulder and joints.LeftShoulder and joints.RightHip and joints.LeftHip then
		rig.Kind = "Humanoid"
		local hipPart, kneePart, footPart = jointPart.RightHip, jointPart.RightKnee, jointPart.RightAnkle
		if hipPart and kneePart then
			rig.UpperLeg = math.max(0.1, rest[hipPart].Position.Y - rest[kneePart].Position.Y)
			rig.FootHeight = if footPart then footPart.Size.Y else 0
			rig.LowerLeg = math.max(0.1, rest[kneePart].Position.Y - bottom - rig.FootHeight + kneePart.Size.Y / 2)
		elseif hipPart then
			rig.UpperLeg, rig.LowerLeg, rig.FootHeight = hipPart.Size.Y, 0, 0
		else
			rig.UpperLeg, rig.LowerLeg, rig.FootHeight = rig.HipHeight * 0.45, rig.HipHeight * 0.45, rig.HipHeight * 0.1
		end
	end

	-- Affichage seulement : aucune interaction avec la physique du jeu.
	for _, part in parts do
		rig.Transparency[part] = part.Transparency
		part.Anchored = part == root
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Massless = true
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.BreakJointsOnDeath = false
		humanoid.RequiresNeck = false
		humanoid.AutoRotate = false
		humanoid.EvaluateStateMachine = false
	end
	return rig
end

return RigMap
