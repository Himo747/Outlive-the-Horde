--!strict
-- One raid per server (or one in-place raid in the Studio lobby fallback).
-- Timer, spread spawns, hold-to-extract, death bags, and stash commits.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local LobbyReturn = require(ReplicatedStorage.Shared.LobbyReturn)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local RaidOutcome = require(ReplicatedStorage.Shared.RaidOutcome)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SaveService = require(ReplicatedStorage.Shared.SaveService)
local Util = require(ReplicatedStorage.Shared.Util)
local FoliageService = require(script.Parent.FoliageService)
local RaidMap = require(script.Parent.RaidMap)
local SessionStore = require(script.Parent.SessionStore)

local RaidService = {}

export type Hooks = {
	getProfile: (Player) -> ProfileSchema.Profile?,
	push: (Player) -> (),
	save: (Player, boolean) -> boolean,
	advance: (Player, string) -> (),
	notify: (Player, string) -> (),
	lobbySpawn: () -> CFrame,
}

export type Member = {
	Player: Player,
	UserId: number,
	Gear: { Grid.Entry },
	Loadout: ProfileSchema.Loadout,
	Insured: { string },
	Status: "Alive" | "Dead" | "Extracted",
	HoldZone: string?,
	HoldT: number,
	Looted: { string },
	RaidId: string,
	Sandbox: boolean,
	PartyId: number,
	Carry: Grid.Bag?,
}

type Raid = {
	Id: string,
	Folder: Model,
	InPlace: boolean,
	EndsAt: number,
	Members: { [Player]: Member },
	Running: boolean,
}

local hooks: Hooks? = nil
local raid: Raid? = nil

function RaidService.configure(h: Hooks)
	hooks = h
end

function RaidService.isInRaid(player: Player): boolean
	local r = raid
	return r ~= nil and r.Members[player] ~= nil and r.Members[player].Status == "Alive"
end

function RaidService.isRunning(): boolean
	return raid ~= nil and raid.Running
end

function RaidService.getMember(player: Player): Member?
	local r = raid
	if not r then
		return nil
	end
	return r.Members[player]
end

function RaidService.getFolder(): Model?
	local r = raid
	return if r then r.Folder else nil
end

function RaidService.getHooks(): Hooks?
	return hooks
end

local function notify(player: Player, text: string)
	local h = hooks
	if h then
		h.notify(player, text)
	else
		Remotes.get(Config.Remotes.Notify):FireClient(player, text)
	end
end

function RaidService.tell(player: Player, text: string)
	notify(player, text)
end

function RaidService.advanceQuest(player: Player, event: string)
	local h = hooks
	if h then
		h.advance(player, event)
	end
end

function RaidService.getMemberByUserId(userId: number): Member?
	local r = raid
	if not r then
		return nil
	end
	for _, member in r.Members do
		if member.UserId == userId then
			return member
		end
	end
	return nil
end

local dropHandler: ((Member) -> ())? = nil
local closeHandler: ((string) -> ())? = nil

function RaidService.setLootHooks(drop: (Member) -> (), close: (string) -> ())
	dropHandler = drop
	closeHandler = close
end

local function pushHud(player: Player, payload: any)
	Remotes.get(Config.Remotes.Raid):FireClient(player, payload)
end

local function lobbyCf(): CFrame
	local h = hooks
	if h then
		return h.lobbySpawn()
	end
	return CFrame.new(0, 6, 0)
end

local function pivot(player: Player, cf: CFrame)
	local character = player.Character
	if character then
		character:PivotTo(cf)
	end
end

local function spawnParts(): { BasePart }
	local list = {}
	for _, inst in game:GetService("CollectionService"):GetTagged(Config.Tags.RaidSpawn) do
		if inst:IsA("BasePart") and raid and inst:IsDescendantOf(raid.Folder) then
			table.insert(list, inst)
		end
	end
	-- stable shuffle by raid id
	table.sort(list, function(a, b)
		return a.Name < b.Name
	end)
	return list
end

local function insideExtract(player: Player): string?
	local root = Util.getRoot(player)
	if not root or not raid then
		return nil
	end
	for _, inst in game:GetService("CollectionService"):GetTagged(Config.Tags.Extract) do
		if inst:IsA("BasePart") and inst:IsDescendantOf(raid.Folder) then
			local rel = inst.CFrame:PointToObjectSpace(root.Position)
			if
				math.abs(rel.X) <= inst.Size.X / 2 + 2
				and math.abs(rel.Z) <= inst.Size.Z / 2 + 2
				and math.abs(rel.Y) <= 8
			then
				local name = inst:GetAttribute("ExtractName")
				return if type(name) == "string" then name else inst.Name
			end
		end
	end
	return nil
end

local function applyOutcome(profile: ProfileSchema.Profile, member: Member, kind: RaidOutcome.Kind)
	if kind == "Extract" then
		profile.Gear = SessionStore.cloneGear(member.Gear) :: { Grid.Entry }
		profile.Loadout = member.Loadout
		if member.Carry and #member.Carry.Items > 0 then
			profile.Mail = RaidOutcome.deposit(profile.Stash, profile.Mail, member.Carry.Items)
		end
		profile.PendingInsurance = nil
		profile.Stats.Extracts += 1
	else
		-- Insurance is settled when the raid closes (body bags can still be looted).
		profile.Gear = {}
		profile.Loadout = ProfileSchema.emptyLoadout()
		if kind == "Death" or kind == "Timeout" then
			profile.Stats.Deaths += 1
			if #member.Insured > 0 then
				profile.PendingInsurance = { RaidId = member.RaidId }
			else
				profile.PendingInsurance = nil
			end
		end
	end
	profile.Stats.Raids += 1
	profile.Raid = nil
	profile.StashRevision += 1
end

local beforeCommit: ((Member, RaidOutcome.Kind) -> ())? = nil

function RaidService.setBeforeCommit(fn: (Member, RaidOutcome.Kind) -> ())
	beforeCommit = fn
end

local function openAndCommit(member: Member, kind: RaidOutcome.Kind)
	local pre = beforeCommit
	if pre then
		pre(member, kind)
	end
	local h = hooks
	if h and not member.Sandbox then
		local profile = h.getProfile(member.Player)
		if profile then
			applyOutcome(profile, member, kind)
			h.push(member.Player)
			h.save(member.Player, false)
			if kind == "Extract" then
				h.advance(member.Player, "Extract")
			end
		end
		return
	end
	if member.Sandbox then
		return
	end
	-- Published raid place: open the profile just long enough to commit.
	local session = SaveService.open(
		"u_" .. tostring(member.UserId),
		ProfileSchema.default(),
		ProfileSchema.sanitize
	)
	applyOutcome(session.Data, member, kind)
	SaveService.commit(session, session.Data, true)
end

local function waitAppearance(player: Player, timeout: number)
	local started = os.clock()
	while player.Parent and not player:HasAppearanceLoaded() and os.clock() - started < timeout do
		task.wait(0.1)
	end
end

-- Stand the character on the lobby floor with every raid-time physics state cleared.
local function placeInLobby(player: Player)
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (character and hum and root and root:IsA("BasePart")) or hum.Health <= 0 then
		return
	end
	root.Anchored = false
	hum.PlatformStand = false
	hum.Sit = false
	local target = lobbyCf()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local hit =
		workspace:Raycast(target.Position + Vector3.new(0, 3, 0), Vector3.new(0, -60, 0), params)
	local cf = target
	if hit then
		local y = LobbyReturn.rootHeight(hit.Position.Y, hum.HipHeight, root.Size.Y) + 0.15
		cf = CFrame.new(target.Position.X, y, target.Position.Z) * target.Rotation
	end
	character:PivotTo(cf)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	hum:ChangeState(Enum.HumanoidStateType.GettingUp)
	print(
		("[ZE] returned %s to lobby at %s (hip %.2f)"):format(
			player.Name,
			tostring(cf.Position),
			hum.HipHeight
		)
	)
end

-- Dead: load a brand-new character at the lobby SpawnLocation (not a pivot of the engine's
-- half-built respawn), wait for the avatar to finish, then settle it on the floor.
local function respawnInLobby(player: Player)
	local spawnLocation = workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if spawnLocation then
		player.RespawnLocation = spawnLocation
	end
	local ok, err = pcall(function()
		player:LoadCharacterAsync()
	end)
	if not ok then
		warn("[ZE] LoadCharacterAsync failed:", err)
	end
	if player.Parent then
		waitAppearance(player, 6)
		placeInLobby(player)
	end
end

local function returnToLobby(player: Player)
	player:SetAttribute("ZE_InRaid", false)
	player:SetAttribute("ZE_Stance", "Stand")
	local r = raid
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local plan = LobbyReturn.plan({
		InPlace = r ~= nil and r.InPlace,
		Studio = RunService:IsStudio(),
		LobbyPlaceKnown = Config.PlaceIds.Lobby ~= 0,
		Dead = hum == nil or hum.Health <= 0,
	})
	if plan == "Teleport" then
		local options = Instance.new("TeleportOptions")
		local ok = pcall(function()
			TeleportService:TeleportAsync(Config.PlaceIds.Lobby, { player }, options)
		end)
		if not ok then
			task.spawn(respawnInLobby, player)
		end
	elseif plan == "Respawn" then
		task.spawn(respawnInLobby, player)
	else
		placeInLobby(player)
	end
end

local function maybeClose()
	local r = raid
	if not r then
		return
	end
	for _, member in r.Members do
		if member.Status == "Alive" then
			return
		end
	end
	r.Running = false
	if closeHandler then
		closeHandler(r.Id)
	end
	-- Leave the map up for a moment so extracts don't pop the world instantly, then clear in-place.
	task.delay(4, function()
		if raid == r and not r.Running then
			RaidMap.destroy(r.Folder)
			raid = nil
		end
	end)
end

local function finish(member: Member, kind: RaidOutcome.Kind, message: string)
	if member.Status ~= "Alive" then
		return
	end
	if kind == "Extract" then
		member.Status = "Extracted"
		SessionStore.mark(member.RaidId, member.UserId, "Extracted", member.Looted)
	else
		member.Status = "Dead"
		SessionStore.mark(member.RaidId, member.UserId, "Dead", member.Looted)
	end
	openAndCommit(member, kind)
	notify(member.Player, message)
	pushHud(member.Player, { Phase = "Ended", Reason = kind, Remaining = 0 })
	returnToLobby(member.Player)
	maybeClose()
end

local function dropBag(member: Member)
	if dropHandler then
		dropHandler(member)
		return
	end
	local r = raid
	local root = Util.getRoot(member.Player)
	if not r or not root then
		return
	end
	local bag = Instance.new("Part")
	bag.Name = "BodyBag"
	bag.Anchored = true
	bag.Size = Vector3.new(3, 0.8, 1.6)
	bag.CFrame = CFrame.new(root.Position + Vector3.new(0, 0.4, 0))
	bag.Color = Color3.fromRGB(50, 50, 48)
	bag.Material = Enum.Material.Fabric
	bag:AddTag(Config.Tags.BodyBag)
	bag.Parent = r.Folder
	Util.billboard(bag, "GEAR", Vector3.new(0, 2, 0))
end

local function hookDeath(member: Member)
	local function bind(character: Model)
		local hum = character:WaitForChild("Humanoid", 8)
		if not hum or not hum:IsA("Humanoid") then
			return
		end
		local lastHp = hum.Health
		hum.HealthChanged:Connect(function(hp: number)
			local prev = lastHp
			lastHp = hp
			if member.Status == "Alive" and member.HoldT > 0 and hp < prev - 0.5 then
				member.HoldT = 0
				notify(member.Player, "Extract cancelled — you took damage")
			end
		end)
		hum.Died:Connect(function()
			if member.Status ~= "Alive" then
				return
			end
			dropBag(member)
			task.delay(1.5, function()
				finish(
					member,
					"Death",
					if #member.Insured > 0
						then "You died. Insured gear returns after the raid if nobody loots your body."
						else "You died. The gear you brought is gone."
				)
			end)
		end)
	end
	if member.Player.Character then
		task.spawn(bind, member.Player.Character)
	end
	member.Player.CharacterAdded:Connect(bind)
end

local function hudPayload(member: Member, remaining: number): any
	local extract = nil
	if member.HoldZone then
		extract = {
			Name = member.HoldZone,
			Progress = math.clamp(member.HoldT / Config.Raid.ExtractHoldSeconds, 0, 1),
		}
	end
	return {
		Phase = "Raid",
		Remaining = remaining,
		Extract = extract,
	}
end

function RaidService.begin(
	players: { Player },
	opts: {
		RaidId: string,
		InPlace: boolean,
		Records: { [Player]: SessionStore.PlayerRecord },
		Sandbox: boolean?,
	}
)
	if raid and raid.Running then
		return
	end
	-- Buildings first, then trees, so foliage keeps clear of the building footprints.
	local folder, buildingBoxes = RaidMap.build(workspace, opts.InPlace, opts.RaidId)
	FoliageService.placeRaid(folder, RaidMap.origin(opts.InPlace), opts.RaidId, buildingBoxes)
	local now = os.clock()
	local r: Raid = {
		Id = opts.RaidId,
		Folder = folder,
		InPlace = opts.InPlace,
		EndsAt = now + Config.Raid.DurationSeconds,
		Members = {},
		Running = true,
	}
	raid = r
	local points = spawnParts()
	for i, player in players do
		local rec = opts.Records[player]
		local member: Member = {
			Player = player,
			UserId = player.UserId,
			Gear = if rec then SessionStore.cloneGear(rec.Gear) :: { Grid.Entry } else {},
			Loadout = if rec then rec.Loadout else ProfileSchema.emptyLoadout(),
			Insured = if rec then rec.Insured else {},
			Status = "Alive",
			HoldZone = nil,
			HoldT = 0,
			Looted = {},
			RaidId = opts.RaidId,
			Sandbox = opts.Sandbox == true,
			PartyId = if rec then rec.PartyId else player.UserId,
			Carry = nil,
		}
		r.Members[player] = member
		player:SetAttribute("ZE_InRaid", true)
		local spawn = points[((i - 1) % math.max(#points, 1)) + 1]
		local cf = if spawn
			then spawn.CFrame + Vector3.new(0, 4, 0)
			else CFrame.new(RaidMap.origin(opts.InPlace) + Vector3.new(0, 6, 0))
		task.defer(function()
			if player.Character then
				pivot(player, cf)
			else
				player.CharacterAdded:Once(function()
					task.defer(function()
						pivot(player, cf)
					end)
				end)
			end
		end)
		hookDeath(member)
		SessionStore.mark(opts.RaidId, player.UserId, "Raiding", nil)
		notify(player, "Raid started. Extract at a green zone. You have 30 minutes.")
		pushHud(player, hudPayload(member, Config.Raid.DurationSeconds))
	end

	task.spawn(function()
		local last = os.clock()
		while raid == r and r.Running do
			task.wait(0.25)
			local t = os.clock()
			local dt = t - last
			last = t
			local remaining = math.max(0, math.ceil(r.EndsAt - t))
			for player, member in r.Members do
				if member.Status == "Alive" then
					local zone = insideExtract(player)
					if zone then
						if member.HoldZone == zone then
							member.HoldT += dt
						else
							member.HoldZone = zone
							member.HoldT = 0
						end
						if member.HoldT >= Config.Raid.ExtractHoldSeconds then
							finish(
								member,
								"Extract",
								"Extracted. Your loadout and loot are back in the lobby."
							)
						end
					else
						member.HoldZone = nil
						member.HoldT = 0
					end
					if member.Status == "Alive" then
						pushHud(player, hudPayload(member, remaining))
					end
				end
			end
			if remaining <= 0 then
				for _, member in r.Members do
					if member.Status == "Alive" then
						dropBag(member)
						finish(member, "Timeout", "The raid ended. You didn't extract.")
					end
				end
				break
			end
		end
	end)
end

function RaidService.onLeaving(player: Player)
	local r = raid
	if not r then
		return
	end
	local member = r.Members[player]
	if member and member.Status == "Alive" then
		-- Disconnect mid-raid: treat as a death (body unlooted) so insurance can fire on this session.
		finish(member, "Death", "You left the raid.")
	end
end

function RaidService.beginSandbox(players: { Player }, inPlace: boolean)
	local id = "sandbox-" .. tostring(os.time())
	local records: { [Player]: SessionStore.PlayerRecord } = {}
	for _, player in players do
		records[player] = {
			UserId = player.UserId,
			Gear = {},
			Loadout = ProfileSchema.emptyLoadout(),
			Insured = {},
			PaidInsurance = 0,
			Status = "Pending",
			Looted = {},
			StashRevision = 0,
			PartyId = player.UserId,
		}
	end
	RaidService.begin(
		players,
		{ RaidId = id, InPlace = inPlace, Records = records, Sandbox = true }
	)
end

return RaidService
