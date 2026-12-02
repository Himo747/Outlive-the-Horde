--!strict
-- Named RemoteEvents under ReplicatedStorage.Remotes. Created on first get (server) or waited (client).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

local folder: Folder? = nil

local function isServer(): boolean
	return RunService:IsServer()
end

local function getFolder(): Folder
	if folder and folder.Parent then
		return folder
	end
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing and existing:IsA("Folder") then
		folder = existing
		return existing
	end
	if not isServer() then
		local waited = ReplicatedStorage:WaitForChild("Remotes", 10)
		if waited and waited:IsA("Folder") then
			folder = waited
			return waited
		end
	end
	local f = Instance.new("Folder")
	f.Name = "Remotes"
	f.Parent = ReplicatedStorage
	folder = f
	return f
end

function Remotes.get(name: string): RemoteEvent
	local parent = getFolder()
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	if not isServer() then
		local waited = parent:WaitForChild(name, 10)
		if waited and waited:IsA("RemoteEvent") then
			return waited
		end
	end
	local ev = Instance.new("RemoteEvent")
	ev.Name = name
	ev.Parent = parent
	return ev
end

return Remotes
