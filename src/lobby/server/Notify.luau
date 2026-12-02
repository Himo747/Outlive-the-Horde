--!strict
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local Remotes = require(game:GetService("ReplicatedStorage").Shared.Remotes)

local Notify = {}

function Notify.to(player: Player, text: string)
	Remotes.get(Config.Remotes.Notify):FireClient(player, text)
end

function Notify.all(text: string)
	Remotes.get(Config.Remotes.Notify):FireAllClients(text)
end

return Notify
