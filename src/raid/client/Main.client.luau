--!strict
-- Raid client: first-person camera and the raid HUD (timer, extract hold).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DebugHud = require(ReplicatedStorage.Shared.DebugHud)

DebugHud.start()
DebugHud.run("MouseLock", function()
	require(ReplicatedStorage.Shared.MouseLock).start()
end)
DebugHud.run("RaidHud", function()
	require(ReplicatedStorage.Shared.RaidHud).start()
end)
DebugHud.run("CombatClient", function()
	require(ReplicatedStorage.Shared.CombatClient).start()
end)
DebugHud.run("LootClient", function()
	require(ReplicatedStorage.Shared.LootClient).start()
end)
DebugHud.run("RaidInvClient", function()
	require(ReplicatedStorage.Shared.RaidInvClient).start()
end)
print("[ZE] raid client started — F3 debug overlay, Tab inventory, R reload, C crouch, Z prone")
