--!strict
-- Raid place entry. When Place IDs are published, this server loads the
-- RaidSession (never trust teleport data for items). In Studio, with no
-- session, it starts a sandbox raid so the greybox can be walked.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AvatarScale = require(ReplicatedStorage.Shared.AvatarScale)
local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local CombatService = require(script.Parent.RaidModules.CombatService)
local DoorService = require(script.Parent.RaidModules.DoorService)
local LootService = require(script.Parent.RaidModules.LootService)
local ZombieService = require(script.Parent.RaidModules.ZombieService)
local InventoryService = require(script.Parent.RaidModules.InventoryService)
local LayoutService = require(script.Parent.RaidModules.LayoutService)
local RaidService = require(script.Parent.RaidModules.RaidService)
local SessionStore = require(script.Parent.RaidModules.SessionStore)

for _, name in Config.Remotes :: { [string]: string } do
	Remotes.get(name)
end

-- The edit-mode placement guides (Workspace.Layout.Guides) are Studio-only.
LayoutService.hideGuides()

local function hintRaidId(player: Player): string?
	local ok, data = pcall(function()
		return player:GetJoinData()
	end)
	if not ok or type(data) ~= "table" then
		return nil
	end
	local td = (data :: any).TeleportData
	if type(td) == "table" and type(td.RaidId) == "string" and #td.RaidId <= 64 then
		return td.RaidId
	end
	return nil
end

local started = false

local function startFromSession(raidId: string, players: { Player }): boolean
	if started then
		return true
	end
	local session = SessionStore.read(raidId)
	if not session then
		return false
	end
	local records = {}
	local present = {}
	for _, player in players do
		local rec = session.Players[SessionStore.uid(player.UserId)]
		if rec then
			records[player] = rec
			table.insert(present, player)
		end
	end
	if #present == 0 then
		return false
	end
	started = true
	session.Status = "Active"
	SessionStore.write(session)
	RaidService.begin(present, { RaidId = raidId, InPlace = false, Records = records })
	CombatService.armRaid()
	LootService.armRaid()
	InventoryService.armRaid()
	InventoryService.start()
	ZombieService.armRaid()
	return true
end

local function startSandbox()
	if started then
		return
	end
	started = true
	print("[ZE] raid sandbox (no RaidSession). Extract/death will not write a lobby profile.")
	RaidService.beginSandbox(Players:GetPlayers(), false)
	CombatService.armRaid()
	LootService.armRaid()
	InventoryService.armRaid()
	InventoryService.start()
	ZombieService.armRaid()
end

AvatarScale.start()
CombatService.start()
LootService.start()
DoorService.start()
InventoryService.start()
ZombieService.start()

task.spawn(function()
	-- Give arriving teleports a moment to show up, then decide.
	local deadline = os.clock() + 8
	while os.clock() < deadline and #Players:GetPlayers() == 0 do
		task.wait(0.2)
	end
	task.wait(1)
	local players = Players:GetPlayers()
	local raidId: string? = nil
	for _, player in players do
		local id = hintRaidId(player)
		if id then
			raidId = id
			break
		end
	end
	if raidId and startFromSession(raidId, players) then
		print("[ZE] raid server started from session", raidId)
		return
	end
	if RunService:IsStudio() or Config.PlaceIds.Raid == 0 or #players > 0 then
		startSandbox()
		return
	end
	print("[ZE] raid server idle: no session, no players")
end)

Players.PlayerAdded:Connect(function(player: Player)
	if started then
		-- Late joiner: only admit if they belong to the live session (reconnect).
		return
	end
	local id = hintRaidId(player)
	if id then
		task.wait(0.5)
		startFromSession(id, Players:GetPlayers())
	end
end)

print("[ZE] raid server started")
