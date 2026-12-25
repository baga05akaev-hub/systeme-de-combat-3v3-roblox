--!strict
--[[
	Accès aux RemoteEvents du combat.
	  Stream  : serveur → client uniquement (présentation, images du combat, résultat)
	  Request : client → serveur, limité à des demandes d'affichage (passer, quitter, regarder).
	            Aucune demande ne transporte de valeur de combat : il n'y a rien à falsifier.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = {}
local FOLDER = "Combat3v3Remotes"

export type Pair = { Stream: RemoteEvent, Request: RemoteEvent }

function Remotes.Create(): Pair
	local found = ReplicatedStorage:FindFirstChild(FOLDER)
	local folder: Instance = found or Instance.new("Folder")
	if not found then
		folder.Name = FOLDER
		folder.Parent = ReplicatedStorage
	end
	local function ensure(name: string): RemoteEvent
		local existing = folder:FindFirstChild(name)
		if existing and existing:IsA("RemoteEvent") then
			return existing
		end
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		return remote
	end
	return { Stream = ensure("Stream"), Request = ensure("Request") }
end

function Remotes.Wait(): Pair
	local folder = ReplicatedStorage:WaitForChild(FOLDER)
	return {
		Stream = folder:WaitForChild("Stream") :: RemoteEvent,
		Request = folder:WaitForChild("Request") :: RemoteEvent,
	}
end

return Remotes
