--!strict
--[[
	Rend les modèles des mobs accessibles aux clients, qui les affichent eux-mêmes.
	Le modèle d'origine n'est jamais modifié ni déplacé : s'il n'est pas déjà visible des clients,
	une copie nettoyée (sans script) est placée dans ReplicatedStorage et réutilisée ensuite.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local ModelTools = require(ReplicatedStorage.Combat3v3.Util.ModelTools)

local ModelProvider = {}

local FOLDER = "Combat3v3Models"
local MAX_CACHED = 40

type Template = { Copy: Instance, Users: number, LastUse: number }
local templates: { [Instance]: Template } = {}
local counter = 0

local function container(): Instance
	local found = ReplicatedStorage:FindFirstChild(FOLDER)
	if found then
		return found
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	folder.Parent = ReplicatedStorage
	return folder
end

-- Oublie les copies inutilisées depuis le plus longtemps.
local function trim()
	local unused = {}
	local total = 0
	for source, template in templates do
		total += 1
		if template.Users <= 0 then
			table.insert(unused, source)
		end
	end
	table.sort(unused, function(a, b)
		return templates[a].LastUse < templates[b].LastUse
	end)
	for _, source in unused do
		if total <= MAX_CACHED then
			break
		end
		templates[source].Copy:Destroy()
		templates[source] = nil
		total -= 1
	end
end

local function makeTemplate(source: Instance): Template?
	local wasArchivable = source.Archivable
	source.Archivable = true
	local copy = source:Clone()
	source.Archivable = wasArchivable
	if not copy then
		return nil
	end
	ModelTools.Sanitize(copy)
	counter += 1
	copy.Name = `{source.Name}_{counter}`
	copy.Parent = container()
	return { Copy = copy, Users = 0, LastUse = os.clock() }
end

-- Renvoie une instance que les clients peuvent cloner, ou nil (mannequin temporaire).
function ModelProvider.Acquire(source: Instance?): Instance?
	if typeof(source) ~= "Instance" then
		return nil
	end
	local instance = source :: Instance
	if not (instance:IsA("Model") or instance:IsA("BasePart")) then
		warn(`[Combat3v3] "{instance:GetFullName()}" n'est ni un Model ni une Part : mannequin temporaire utilisé.`)
		return nil
	end
	if instance:IsDescendantOf(ReplicatedStorage) then
		return instance
	end
	local known: Template? = templates[instance]
	if known and known.Copy.Parent == nil then
		known = nil -- la copie a été supprimée par un autre script
	end
	local template = known or makeTemplate(instance)
	if not template then
		return nil
	end
	templates[instance] = template
	template.Users += 1
	template.LastUse = os.clock()
	return template.Copy
end

function ModelProvider.Release(source: Instance?)
	local template = if source then templates[source] else nil
	if template then
		template.Users -= 1
		template.LastUse = os.clock()
		if template.Users <= 0 and not (source :: Instance):IsDescendantOf(ServerStorage) then
			-- Mob pris directement dans le monde : inutile d'en garder une copie.
			template.Copy:Destroy()
			templates[source :: Instance] = nil
		end
		trim()
	end
end

return ModelProvider
