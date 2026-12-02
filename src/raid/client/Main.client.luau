--!strict
-- Raid client: first-person camera and the raid HUD (timer, extract hold).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatClient = require(ReplicatedStorage.Shared.CombatClient)
local MouseLock = require(ReplicatedStorage.Shared.MouseLock)
local RaidHud = require(ReplicatedStorage.Shared.RaidHud)

MouseLock.start()

RaidHud.start()
CombatClient.start()
require(ReplicatedStorage.Shared.LootClient).start()
require(ReplicatedStorage.Shared.RaidInvClient).start()
print("[ZE] raid client started")
