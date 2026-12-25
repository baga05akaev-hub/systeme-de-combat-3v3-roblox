--!strict
--[[
	Préparation d'une copie de modèle pour le combat. S'applique toujours à une copie, jamais au
	modèle d'origine : retire les scripts, mais conserve les animations qu'ils contenaient.
]]
local AnimationConfig = require(script.Parent.Parent.Config.AnimationConfig)

local ModelTools = {}

local STANDARD: { [string]: string } = { idle = "Idle", walk = "Walk", run = "Run" } -- noms du script Animate de Roblox

local function animationFolder(model: Instance): Instance
	for _, name in AnimationConfig.ModelFolders do
		local folder = model:FindFirstChild(name)
		if folder then
			return folder
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = AnimationConfig.ModelFolders[1]
	folder.Parent = model
	return folder
end

function ModelTools.Sanitize(model: Instance)
	local animate = model:FindFirstChild("Animate")
	if animate then
		for source, clip in STANDARD do
			local holder = animate:FindFirstChild(source)
			local animation = holder and holder:FindFirstChildOfClass("Animation")
			if animation and animation.AnimationId ~= "" then
				local folder = animationFolder(model)
				if not folder:FindFirstChild(clip) then
					local copy = Instance.new("Animation")
					copy.Name = clip
					copy.AnimationId = animation.AnimationId
					copy.Parent = folder
				end
			end
		end
	end
	for _, item in model:GetDescendants() do
		if item:IsA("LuaSourceContainer") or item:IsA("ProximityPrompt") or item:IsA("ClickDetector") or item:IsA("BodyMover") then
			item:Destroy()
		end
	end
end

return ModelTools
