--!strict
-- Queue pad: countdown starts only when someone already on the pad presses Start.
-- Squad members on the pad go together. Max Config.Queue.MaxPlayers.
-- Published places TeleportAsync to a reserved raid server; Studio (PlaceIds.Raid == 0)
-- runs the raid in-place on the far side of this same server.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local RaidOutcome = require(ReplicatedStorage.Shared.RaidOutcome)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Util = require(ReplicatedStorage.Shared.Util)
local LobbyService = require(script.Parent.LobbyService)
local Notify = require(script.Parent.Notify)
local PartyService = require(script.Parent.PartyService)
local ProfileService = require(script.Parent.ProfileService)
local CombatService = require(script.Parent.RaidModules.CombatService)
local DoorService = require(script.Parent.RaidModules.DoorService)
local LootService = require(script.Parent.RaidModules.LootService)
local ZombieService = require(script.Parent.RaidModules.ZombieService)
local InventoryService = require(script.Parent.RaidModules.InventoryService)
local RaidService = require(script.Parent.RaidModules.RaidService)
local SessionStore = require(script.Parent.RaidModules.SessionStore)

local QueueService = {}

local onPad: { [Player]: boolean } = {}
local counting = false
local remaining = 0
local launched = false

local function countdownLength(): number
	if RunService:IsStudio() then
		return Config.Queue.StudioCountdownSeconds
	end
	return Config.Queue.CountdownSeconds
end

local function useInPlace(): boolean
	return Config.PlaceIds.Raid == 0 or RunService:IsStudio()
end

local function membersOnPad(): { Player }
	local list = {}
	for player, yes in onPad do
		if yes and player.Parent and not RaidService.isInRaid(player) then
			table.insert(list, player)
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end

local function namesOf(players: { Player }): { string }
	local n = {}
	for _, p in players do
		table.insert(n, p.DisplayName)
	end
	return n
end

local function pushState()
	local list = membersOnPad()
	local payload = {
		Count = #list,
		Max = Config.Queue.MaxPlayers,
		Remaining = if counting then remaining else nil,
		Members = namesOf(list),
		InPlace = useInPlace(),
	}
	Remotes.get(Config.Remotes.Queue):FireAllClients("State", payload)
end

local function recover(player: Player, profile: ProfileSchema.Profile)
	if RaidService.isInRaid(player) then
		return
	end
	local flag = profile.Raid
	if not flag then
		LootService.trySettlePending(player, profile)
		-- Still try to flush mail into the stash.
		if #profile.Mail > 0 then
			profile.Mail = RaidOutcome.deposit(profile.Stash, {}, profile.Mail)
			ProfileService.push(player)
		end
		return
	end
	local session = SessionStore.read(flag.RaidId)
	local rec = if session then session.Players[SessionStore.uid(player.UserId)] else nil
	LootService.trySettlePending(player, profile)
	if rec == nil or rec.Status == "Pending" or rec.Status == "Recovered" then
		-- Teleport never started (or we already restored). Put the loadout back.
		if rec then
			profile.Gear = SessionStore.cloneGear(rec.Gear)
			profile.Loadout = rec.Loadout
			if rec.PaidInsurance > 0 then
				profile.Cash += rec.PaidInsurance
			end
			rec.Status = "Recovered"
			SessionStore.write(session :: SessionStore.Session)
		end
		profile.Raid = nil
		Notify.to(player, "The last raid didn't start — your loadout is back.")
		ProfileService.push(player)
		ProfileService.save(player, false)
		return
	end
	if rec.Status == "Extracted" or rec.Status == "Dead" then
		-- Commit should already have landed; just clear the flag if it stuck.
		profile.Raid = nil
		ProfileService.push(player)
		ProfileService.save(player, false)
		return
	end
	-- Mid-raid disconnect: treat as death with whatever was looted.
	local result = RaidOutcome.resolve(rec.Gear, rec.Insured, rec.Looted, "Death")
	profile.Mail = RaidOutcome.deposit(profile.Stash, profile.Mail, result.Returned)
	profile.Gear = {}
	profile.Loadout = ProfileSchema.emptyLoadout()
	profile.Stats.Deaths += 1
	profile.Stats.Raids += 1
	profile.Raid = nil
	profile.StashRevision += 1
	SessionStore.mark(flag.RaidId, player.UserId, "Dead", rec.Looted)
	Notify.to(
		player,
		if #result.Returned > 0
			then "You didn't make it back. Insured gear was returned."
			else "You didn't make it back. Brought gear is gone."
	)
	ProfileService.push(player)
	ProfileService.save(player, false)
end

local function launch(players: { Player })
	if launched or #players == 0 then
		return
	end
	launched = true
	counting = false
	local raidId = HttpService:GenerateGUID(false)
	local records: { [Player]: SessionStore.PlayerRecord } = {}
	local sessionPlayers: { [string]: SessionStore.PlayerRecord } = {}

	for _, player in players do
		local profile = ProfileService.get(player)
		if not profile then
			continue
		end
		local loadout = {
			Backpack = profile.Loadout.Backpack,
			Armor = profile.Loadout.Armor,
			Clothing = profile.Loadout.Clothing,
			Primary = profile.Loadout.Primary,
			Secondary = profile.Loadout.Secondary,
			Ammo = profile.Loadout.Ammo,
			Meds = profile.Loadout.Meds,
		}
		local gear = SessionStore.cloneGear(profile.Gear)
		local cost = RaidOutcome.insuranceCost(gear)
		local insured: { string } = {}
		local paid = 0
		if LobbyService.wantsInsurance(player) and cost > 0 then
			if profile.Cash >= cost then
				profile.Cash -= cost
				paid = cost
				insured = RaidOutcome.insuredIds(gear)
				Notify.to(player, "Insurance paid: " .. cost .. " ₽")
			else
				Notify.to(player, "Not enough roubles for insurance — going in uninsured")
			end
		end
		profile.Gear = {}
		profile.Loadout = ProfileSchema.emptyLoadout()
		profile.Raid = { RaidId = raidId, StartedAt = os.time(), Insured = insured }
		profile.StashRevision += 1
		LobbyService.advance(player, "Raid")
		local rec: SessionStore.PlayerRecord = {
			UserId = player.UserId,
			Gear = gear,
			Loadout = loadout,
			Insured = insured,
			PaidInsurance = paid,
			Status = "Pending",
			Looted = {},
			StashRevision = profile.StashRevision,
			PartyId = PartyService.getLeaderId(player),
		}
		records[player] = rec
		sessionPlayers[SessionStore.uid(player.UserId)] = rec
		ProfileService.push(player)
	end

	local session: SessionStore.Session = {
		RaidId = raidId,
		Status = "Pending",
		ReservedServerId = nil,
		StartedAt = os.time(),
		Players = sessionPlayers,
	}
	SessionStore.write(session)

	if useInPlace() then
		session.Status = "Active"
		SessionStore.write(session)
		for _, player in players do
			ProfileService.save(player, false)
		end
		Notify.all("Raid starting (Studio in-place). Walk the town and hold a green extract.")
		RaidService.begin(players, { RaidId = raidId, InPlace = true, Records = records })
		CombatService.armRaid()
		LootService.armRaid()
		InventoryService.start()
		ZombieService.armRaid()
		launched = false
		pushState()
		return
	end

	-- Published Universe: release profiles, then TeleportAsync to a reserved server.
	local reservedId = HttpService:GenerateGUID(false)
	session.ReservedServerId = reservedId
	session.Status = "Active"
	SessionStore.write(session)
	for _, player in players do
		ProfileService.releaseForTeleport(player)
	end
	local options = Instance.new("TeleportOptions")
	options.ReservedServerId = reservedId
	options:SetTeleportData({ RaidId = raidId })
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(Config.PlaceIds.Raid, players, options)
	end)
	if not ok then
		warn("[ZE] TeleportAsync failed:", err)
		for _, player in players do
			ProfileService.reopen(player)
		end
		Notify.all("Teleport failed — loadouts were returned. Try again.")
	end
	launched = false
	pushState()
end

local function beginCountdown(starter: Player)
	if counting or launched or RaidService.isRunning() then
		return
	end
	if not onPad[starter] then
		Notify.to(starter, "Stand on the yellow pad to start the countdown")
		return
	end
	local list = membersOnPad()
	if #list == 0 then
		return
	end
	if #list > Config.Queue.MaxPlayers then
		Notify.to(starter, "The pad is full (max " .. Config.Queue.MaxPlayers .. ")")
		return
	end
	-- Party members not on the pad stay behind (they are told).
	for _, member in PartyService.getMembers(starter) do
		if member ~= starter and not onPad[member] then
			Notify.to(starter, member.DisplayName .. " is not on the pad and will stay behind")
			Notify.to(member, "Your party started a raid without you — walk to the pad next time")
		end
	end
	counting = true
	remaining = countdownLength()
	local label = if useInPlace() then " (Studio: in-place raid)" else ""
	Notify.all("Raid countdown started: " .. remaining .. "s" .. label)
	pushState()
	task.spawn(function()
		while counting and remaining > 0 do
			task.wait(1)
			if not counting then
				return
			end
			remaining -= 1
			local current = membersOnPad()
			if #current == 0 then
				counting = false
				Notify.all("Countdown cancelled — the pad is empty")
				pushState()
				return
			end
			pushState()
		end
		if counting then
			counting = false
			local current = membersOnPad()
			while #current > Config.Queue.MaxPlayers do
				table.remove(current)
			end
			launch(current)
		end
	end)
end

function QueueService.start()
	Remotes.get(Config.Remotes.Queue)
	Remotes.get(Config.Remotes.Raid)
	CombatService.start()
	LootService.start()
	DoorService.start()
	InventoryService.start()
	ZombieService.start()

	RaidService.configure({
		getProfile = ProfileService.get,
		push = ProfileService.push,
		save = ProfileService.save,
		advance = function(player: Player, event: string)
			LobbyService.advance(player, event)
		end,
		notify = Notify.to,
		lobbySpawn = function()
			local spawn = Util.firstTagged(Config.Tags.Spawn)
			if spawn then
				return spawn.CFrame + Vector3.new(0, 4, 0)
			end
			return CFrame.new(0, 6, 6)
		end,
	})

	Util.bindTag(Config.Tags.QueuePad, function(inst: Instance)
		if not inst:IsA("BasePart") then
			return
		end
		local pp = inst:FindFirstChildOfClass("ProximityPrompt")
		if not pp then
			return
		end
		pp.Triggered:Connect(function(player: Player)
			beginCountdown(player)
		end)
	end)

	Remotes.get(Config.Remotes.Queue).OnServerEvent
		:Connect(function(player: Player, action: unknown)
			if action == "Start" then
				beginCountdown(player)
			end
		end)

	TeleportService.TeleportInitFailed:Connect(function(player, _, message)
		Notify.to(player, "Teleport failed: " .. tostring(message))
		if not ProfileService.get(player) then
			ProfileService.reopen(player)
		end
	end)

	ProfileService.onOpened(recover)
	ProfileService.beforeRelease(function(player, _profile)
		RaidService.onLeaving(player)
	end)

	task.spawn(function()
		while true do
			task.wait(0.5)
			local pad = Util.firstTagged(Config.Tags.QueuePad)
			if pad then
				for _, player in Players:GetPlayers() do
					if RaidService.isInRaid(player) then
						onPad[player] = false
					else
						local here = Util.playerNear(player, pad, Config.world(12))
						onPad[player] = here
						LobbyService.markQueue(player, here)
					end
				end
			end
			-- Don't spam the remote every 0.5s unless the count changed; the
			-- countdown loop already pushes. A quiet refresh is still useful.
			if not counting then
				pushState()
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(5)
			for _, player in Players:GetPlayers() do
				local profile = ProfileService.get(player)
				if profile and profile.PendingInsurance then
					LootService.trySettlePending(player, profile)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		onPad[player] = nil
	end)
end

return QueueService
