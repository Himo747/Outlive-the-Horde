--!strict
-- Server-rolled containers and lootable body bags. Items only move into a
-- player's carry grid if they fit; extract deposits the carry into the stash.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local Items = require(ReplicatedStorage.Shared.Items)
local LootTables = require(ReplicatedStorage.Shared.LootTables)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local RaidOutcome = require(ReplicatedStorage.Shared.RaidOutcome)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SaveService = require(ReplicatedStorage.Shared.SaveService)
local Util = require(ReplicatedStorage.Shared.Util)
local RaidService = require(script.Parent.RaidService)
local SessionStore = require(script.Parent.SessionStore)

local LootService = {}

type Box = {
	Part: BasePart,
	Kind: string,
	Items: { Grid.Entry },
	Rolled: boolean,
	OwnerUserId: number?, -- body bags
	RaidId: string?,
}

local boxes: { [BasePart]: Box } = {}
local openAt: { [Player]: BasePart? } = {}
local hooked = false
local rng = Random.new()

local function newId(): string
	return HttpService:GenerateGUID(false)
end

local function kindOf(part: BasePart): string
	local k = part:GetAttribute("LootKind")
	if
		type(k) == "string"
		and (
			k == "Crate"
			or k == "Cabinet"
			or k == "Safe"
			or k == "WeaponBox"
			or k == "Body"
			or k == "Zombie"
		)
	then
		return k
	end
	if part:HasTag(Config.Tags.BodyBag) then
		return "Body"
	end
	return "Crate"
end

local function emptyCarry(member: RaidService.Member): Grid.Bag
	local defId: string? = nil
	if member.Loadout.Backpack then
		for _, e in member.Gear do
			if e.InstId == member.Loadout.Backpack then
				defId = e.DefId
				break
			end
		end
	end
	local w, h = Items.carrySize(defId)
	return { W = w, H = h, Items = {} }
end

local function wirePrompt(part: BasePart)
	if part:FindFirstChildOfClass("ProximityPrompt") then
		return
	end
	local kind = kindOf(part)
	local label = if part:HasTag(Config.Tags.BodyBag)
		then "Body bag"
		elseif kind == "Zombie" then "Body"
		else kind
	-- Corpses skip the client line-of-sight test (their own limbs would block it); the
	-- server still checks distance in canAccess.
	local prompt = Util.prompt(
		part,
		label,
		"Search",
		Config.Loot.SearchHold,
		Config.world(Config.Loot.MaxDistance),
		kind ~= "Zombie"
	)
	prompt.Enabled = true
	Util.billboard(part, string.upper(label), Vector3.new(0, 2.2, 0))
end

local function ensure(part: BasePart): Box
	local existing = boxes[part]
	if existing then
		return existing
	end
	local box: Box = {
		Part = part,
		Kind = kindOf(part),
		Items = {},
		Rolled = part:HasTag(Config.Tags.BodyBag), -- bodies are filled, not rolled
		OwnerUserId = nil,
		RaidId = nil,
	}
	local drop = part:FindFirstChild("DropData")
	if drop and drop:IsA("StringValue") and drop.Value ~= "" then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(drop.Value)
		end)
		if ok and type(decoded) == "table" and type(decoded.DefId) == "string" then
			local entry: Grid.Entry = {
				InstId = if type(decoded.InstId) == "string"
					then decoded.InstId
					else HttpService:GenerateGUID(false),
				DefId = decoded.DefId,
				X = 0,
				Y = 0,
				R = if type(decoded.R) == "number" then decoded.R else 0,
				Count = if type(decoded.Count) == "number" then decoded.Count else 1,
			}
			box.Items = { entry }
			box.Rolled = true
		end
	end
	boxes[part] = box
	wirePrompt(part)
	return box
end

local function rollBox(box: Box)
	if box.Rolled then
		return
	end
	box.Rolled = true
	local drops = LootTables.roll(box.Kind, function()
		return rng:NextNumber()
	end)
	local seen: { [string]: boolean } = {}
	-- Place into a virtual grid just so items have legal X,Y; the UI is a list.
	local bag: Grid.Bag = { W = 8, H = 8, Items = {} }
	for _, drop in drops do
		local def = Items.get(drop.DefId)
		if def then
			local x, y, r = Grid.anyFit(bag, def, nil)
			if x and y and r then
				local e: Grid.Entry = {
					InstId = "loot_" .. newId(),
					DefId = drop.DefId,
					X = x,
					Y = y,
					R = r,
					Count = drop.Count,
				}
				if Grid.add(bag, e) == nil then
					table.insert(bag.Items, e)
					table.insert(box.Items, e)
					seen[e.InstId] = true
				end
			end
		end
	end
end

local function snapshot(box: Box, member: RaidService.Member): any
	return {
		Kind = box.Kind,
		Items = box.Items,
		Carry = member.Carry,
	}
end

local function pushOpen(player: Player, box: Box, member: RaidService.Member)
	Remotes.get(Config.Remotes.Loot):FireClient(player, "Open", snapshot(box, member))
end

local function interiorVolume(part: BasePart): BasePart?
	local cur: Instance? = part
	while cur do
		if cur:IsA("Model") then
			local vol = cur:FindFirstChild("InteriorVolume")
			if vol and vol:IsA("BasePart") then
				return vol
			end
		end
		cur = cur.Parent
	end
	return nil
end

local function insideVolume(vol: BasePart, worldPos: Vector3): boolean
	local localPos = vol.CFrame:PointToObjectSpace(worldPos)
	local half = vol.Size / 2
	return math.abs(localPos.X) <= half.X
		and math.abs(localPos.Y) <= half.Y
		and math.abs(localPos.Z) <= half.Z
end

local function hasLineOfSight(player: Player, part: BasePart): boolean
	local character = player.Character
	if not character then
		return false
	end
	local head = character:FindFirstChild("Head") or Util.getRoot(player)
	if not (head and head:IsA("BasePart")) then
		return false
	end
	local delta = part.Position - head.Position
	if delta.Magnitude < 0.5 then
		return true
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local hit = Workspace:Raycast(head.Position, delta, params)
	if not hit then
		return true
	end
	return hit.Instance == part or hit.Instance:IsDescendantOf(part)
end

local function canAccess(player: Player, part: BasePart): boolean
	if not Util.playerNear(player, part, Config.world(Config.Loot.MaxDistance + 1)) then
		return false
	end
	if kindOf(part) == "Zombie" then
		return true
	end
	local vol = interiorVolume(part)
	local root = Util.getRoot(player)
	if vol and root and insideVolume(vol, root.Position) then
		return true
	end
	return hasLineOfSight(player, part)
end

local function markLooted(ownerUserId: number, instId: string, raidId: string)
	local member = RaidService.getMemberByUserId(ownerUserId)
	if member then
		if not table.find(member.Looted, instId) then
			table.insert(member.Looted, instId)
		end
		SessionStore.mark(member.RaidId, member.UserId, "Dead", member.Looted)
		return
	end
	local session = SessionStore.read(raidId)
	if session then
		local rec = session.Players[SessionStore.uid(ownerUserId)]
		if rec then
			if not table.find(rec.Looted, instId) then
				table.insert(rec.Looted, instId)
			end
			SessionStore.mark(raidId, ownerUserId, rec.Status, rec.Looted)
		end
	end
end

function LootService.initCarry(player: Player)
	local member = RaidService.getMember(player)
	if not member then
		return
	end
	local carry: Grid.Bag = member.Carry or emptyCarry(member)
	member.Carry = carry
	-- Sandbox raids start with empty gear; put a bandage and kit in the pack so meds can be tested.
	if member.Sandbox and #carry.Items == 0 then
		for _, defId in { "Bandage", "Medkit" } do
			local def = Items.get(defId)
			if def then
				local x, y, r = Grid.anyFit(carry, def, nil)
				if x and y and r ~= nil then
					local e: Grid.Entry = {
						InstId = newId(),
						DefId = defId,
						X = x,
						Y = y,
						R = r,
						Count = def.StackMax,
					}
					if Grid.add(carry, e) == nil then
						table.insert(carry.Items, e)
					end
				end
			end
		end
	end
	member.Player:SetAttribute("ZE_Encumbered", #carry.Items >= 4)
end

function LootService.dropBody(member: RaidService.Member)
	local rFolder = RaidService.getFolder()
	local root = Util.getRoot(member.Player)
	if not rFolder or not root then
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
	bag:SetAttribute("LootKind", "Body")
	bag.Parent = rFolder
	local box = ensure(bag)
	box.Rolled = true
	box.OwnerUserId = member.UserId
	box.RaidId = member.RaidId
	box.Items = {}
	for _, e in member.Gear do
		table.insert(box.Items, RaidOutcome.cloneEntry(e))
	end
	if member.Carry then
		for _, e in member.Carry.Items do
			table.insert(box.Items, RaidOutcome.cloneEntry(e))
		end
		member.Carry.Items = {}
	end
	Util.billboard(bag, "BODY", Vector3.new(0, 2, 0))
end

local function applyInsurance(profile: ProfileSchema.Profile, rec: SessionStore.PlayerRecord)
	if rec.InsuranceSettled then
		return 0
	end
	local result = RaidOutcome.resolve(rec.Gear, rec.Insured, rec.Looted, "Death")
	profile.Mail = RaidOutcome.deposit(profile.Stash, profile.Mail, result.Returned)
	rec.InsuranceSettled = true
	profile.PendingInsurance = nil
	return #result.Returned
end

function LootService.settlePlayer(userId: number, raidId: string): number
	local session = SessionStore.read(raidId)
	if not session then
		return 0
	end
	local rec = session.Players[SessionStore.uid(userId)]
	if not rec or rec.InsuranceSettled or #rec.Insured == 0 then
		if rec then
			rec.InsuranceSettled = true
			SessionStore.write(session)
		end
		return 0
	end
	-- Prefer a live profile (in-place, still in this server).
	local player = Players:GetPlayerByUserId(userId)
	local hooks = RaidService.getHooks()
	if player and hooks then
		local profile = hooks.getProfile(player)
		if profile then
			local n = applyInsurance(profile, rec)
			SessionStore.write(session)
			hooks.push(player)
			hooks.save(player, false)
			if n > 0 then
				hooks.notify(player, ("Insurance returned %d item(s) to your stash"):format(n))
			end
			return n
		end
	end
	-- Published: write into the profile store (lobby should have released).
	local slot =
		SaveService.open("u_" .. tostring(userId), ProfileSchema.default(), ProfileSchema.sanitize)
	local n = applyInsurance(slot.Data, rec)
	SaveService.commit(slot, slot.Data, true)
	SessionStore.write(session)
	return n
end

function LootService.settleRaid(raidId: string)
	local session = SessionStore.read(raidId)
	if not session then
		return
	end
	for _, rec in session.Players do
		if rec.Status == "Dead" and not rec.InsuranceSettled then
			LootService.settlePlayer(rec.UserId, raidId)
		end
	end
	session.Status = "Closed"
	SessionStore.write(session)
end

function LootService.trySettlePending(player: Player, profile: ProfileSchema.Profile)
	local pending = profile.PendingInsurance
	if not pending then
		return
	end
	local session = SessionStore.read(pending.RaidId)
	if not session or session.Status ~= "Closed" then
		return
	end
	LootService.settlePlayer(player.UserId, pending.RaidId)
end

local function take(player: Player, instId: any)
	if type(instId) ~= "string" then
		return
	end
	local member = RaidService.getMember(player)
	if not member or member.Status ~= "Alive" then
		return
	end
	if member.Carry == nil then
		member.Carry = emptyCarry(member)
	end
	local part = openAt[player]
	if not part or not canAccess(player, part) then
		return
	end
	local box = boxes[part]
	if not box then
		return
	end
	local item: Grid.Entry? = nil
	local index = 0
	for i, e in box.Items do
		if e.InstId == instId then
			item = e
			index = i
			break
		end
	end
	if not item then
		return
	end
	local def = Items.get(item.DefId)
	if not def then
		return
	end
	local carry = member.Carry
	if not carry then
		return
	end
	local x, y, r = Grid.anyFit(carry, def, nil)
	if x == nil or y == nil or r == nil then
		RaidService.tell(player, "No room in your pack")
		return
	end
	local e = RaidOutcome.cloneEntry(item)
	e.X, e.Y, e.R = x, y, r
	if Grid.add(carry, e) ~= nil then
		RaidService.tell(player, "No room in your pack")
		return
	end
	table.insert(carry.Items, e)
	table.remove(box.Items, index)
	if box.OwnerUserId and box.RaidId then
		markLooted(box.OwnerUserId, instId, box.RaidId)
	end
	RaidService.advanceQuest(player, "Loot")
	if box.Kind == "Zombie" and #box.Items == 0 then
		box.Part:SetAttribute("ZE_LootDone", true) -- emptied by hand: tidy up soon
	end
	pushOpen(player, box, member)
end

function LootService.start()
	if hooked then
		return
	end
	hooked = true
	Remotes.get(Config.Remotes.Loot)
	Util.bindTag(Config.Tags.Loot, function(inst: Instance)
		if inst:IsA("BasePart") then
			ensure(inst)
			local pp = inst:FindFirstChildOfClass("ProximityPrompt")
			if pp then
				pp.Triggered:Connect(function(player: Player)
					if not RaidService.isInRaid(player) or not canAccess(player, inst) then
						return
					end
					local member = RaidService.getMember(player)
					if not member then
						return
					end
					if member.Carry == nil then
						member.Carry = emptyCarry(member)
					end
					local box = ensure(inst)
					rollBox(box)
					openAt[player] = inst
					RaidService.advanceQuest(player, "Loot")
					if box.Kind == "Zombie" and #box.Items == 0 then
						RaidService.tell(player, "Nothing found")
					end
					print(
						("[ZE] %s searched a %s (%d item(s))"):format(
							player.Name,
							box.Kind,
							#box.Items
						)
					)
					pushOpen(player, box, member)
				end)
			end
		end
	end, function(inst: Instance)
		if inst:IsA("BasePart") then
			boxes[inst] = nil
		end
	end)
	Util.bindTag(Config.Tags.BodyBag, function(inst: Instance)
		if inst:IsA("BasePart") then
			ensure(inst)
			local pp = inst:FindFirstChildOfClass("ProximityPrompt")
			if pp then
				pp.Triggered:Connect(function(player: Player)
					if not RaidService.isInRaid(player) or not canAccess(player, inst) then
						return
					end
					local member = RaidService.getMember(player)
					if not member then
						return
					end
					if member.Carry == nil then
						member.Carry = emptyCarry(member)
					end
					openAt[player] = inst
					pushOpen(player, ensure(inst), member)
				end)
			end
		end
	end)
	Remotes.get(Config.Remotes.Loot).OnServerEvent
		:Connect(function(player: Player, action: unknown, arg: unknown)
			if action == "Take" then
				take(player, arg)
			elseif action == "Close" then
				openAt[player] = nil
			end
		end)
	Players.PlayerRemoving:Connect(function(player)
		openAt[player] = nil
	end)
	RaidService.setLootHooks(LootService.dropBody, LootService.settleRaid)
end

function LootService.armRaid()
	for _, player in Players:GetPlayers() do
		if RaidService.isInRaid(player) then
			LootService.initCarry(player)
		end
	end
	-- Prompts on crates already built with the map (bindTag catches existing).
end

function LootService.reset()
	boxes = {}
	openAt = {}
end

return LootService
