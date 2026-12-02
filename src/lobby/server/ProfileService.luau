--!strict
-- Per-player profile: open on join (session lock), autosave, release on leave.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SaveService = require(script.Parent.SaveService)

local ProfileService = {}

type Slot = { Session: SaveService.Session, Profile: ProfileSchema.Profile }

local slots: { [Player]: Slot } = {}

local function keyOf(userId: number): string
	return "u_" .. tostring(userId)
end

local function snapshot(profile: ProfileSchema.Profile): any
	-- Plain tables only, for the wire and the DataStore.
	return {
		Cash = profile.Cash,
		Stash = { W = profile.Stash.W, H = profile.Stash.H, Items = profile.Stash.Items },
		Gear = profile.Gear,
		Loadout = profile.Loadout,
		Quests = profile.Quests,
		Stats = profile.Stats,
		SchemaVersion = profile.SchemaVersion,
		Raid = profile.Raid,
	}
end

function ProfileService.get(player: Player): ProfileSchema.Profile?
	local slot = slots[player]
	return if slot then slot.Profile else nil
end

function ProfileService.push(player: Player)
	local slot = slots[player]
	if not slot then
		return
	end
	Remotes.get(Config.Remotes.Profile)
		:FireClient(player, snapshot(slot.Profile), SaveService.getMode())
end

function ProfileService.save(player: Player, release: boolean): boolean
	local slot = slots[player]
	if not slot then
		return false
	end
	return SaveService.commit(slot.Session, snapshot(slot.Profile), release)
end

local function onAdded(player: Player)
	local session =
		SaveService.open(keyOf(player.UserId), ProfileSchema.default(), ProfileSchema.sanitize)
	slots[player] = { Session = session, Profile = session.Data }
	ProfileService.push(player)
end

local function onRemoving(player: Player)
	ProfileService.save(player, true)
	slots[player] = nil
end

function ProfileService.start()
	Remotes.get(Config.Remotes.Profile)
	Players.PlayerAdded:Connect(onAdded)
	Players.PlayerRemoving:Connect(onRemoving)
	for _, p in Players:GetPlayers() do
		task.spawn(onAdded, p)
	end
	task.spawn(function()
		while true do
			task.wait(Config.Save.AutosaveSeconds)
			for player in slots do
				ProfileService.save(player, false)
			end
		end
	end)
	game:BindToClose(function()
		for player in slots do
			ProfileService.save(player, true)
		end
	end)
end

return ProfileService
