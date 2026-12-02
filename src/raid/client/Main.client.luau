--!strict
-- Raid client: first-person camera and the raid HUD (timer, extract hold).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatClient = require(ReplicatedStorage.Shared.CombatClient)
local RaidHud = require(ReplicatedStorage.Shared.RaidHud)

local player = Players.LocalPlayer
player.CameraMode = Enum.CameraMode.LockFirstPerson

RaidHud.start()
CombatClient.start()
require(ReplicatedStorage.Shared.LootClient).start()
print("[ZE] raid client started")
