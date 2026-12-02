--!strict
-- Lobby entry. Build the courtyard, then start services in dependency order.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AvatarScale = require(ReplicatedStorage.Shared.AvatarScale)
local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local LobbyService = require(script.Parent.LobbyService)
local MapBuilder = require(script.Parent.MapBuilder)
local PartyService = require(script.Parent.PartyService)
local ProfileService = require(script.Parent.ProfileService)
local QueueService = require(script.Parent.QueueService)

for _, name in Config.Remotes :: { [string]: string } do
	Remotes.get(name)
end

AvatarScale.start()
MapBuilder.build(workspace)
ProfileService.start()
LobbyService.start()
PartyService.start()
QueueService.start()
print("[ZE] lobby server started")
