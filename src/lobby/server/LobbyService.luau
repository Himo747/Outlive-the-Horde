--!strict
-- Stash moves, shop, loadout, and quests. Every action is re-checked here (station proximity,
-- item ownership, grid math, prices). The client only proposes.
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local Items = require(ReplicatedStorage.Shared.Items)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local Quests = require(ReplicatedStorage.Shared.Quests)
local RaidOutcome = require(ReplicatedStorage.Shared.RaidOutcome)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Slots = require(ReplicatedStorage.Shared.Slots)
local Util = require(ReplicatedStorage.Shared.Util)
local Notify = require(script.Parent.Notify)
local ProfileService = require(script.Parent.ProfileService)

local LobbyService = {}

local lastRequest: { [Player]: number } = {}
local at: { [Player]: string? } = {} -- "Stash" | "Shop" | "Bench" | "Quest" | "Queue"
local insureWanted: { [Player]: boolean } = {}

local function rate(player: Player, gap: number): boolean
	local now = os.clock()
	if now - (lastRequest[player] or 0) < gap then
		return false
	end
	lastRequest[player] = now
	return true
end

local function nearTag(player: Player, tag: string): BasePart?
	for _, inst in CollectionService:GetTagged(tag) do
		if
			inst:IsA("BasePart")
			and Util.playerNear(player, inst, Config.world(Config.InteractDistance + 4))
		then
			return inst
		end
	end
	return nil
end

local function removeGear(profile: ProfileSchema.Profile, instId: string): Grid.Entry?
	for i, e in profile.Gear do
		if e.InstId == instId then
			table.remove(profile.Gear, i)
			return e
		end
	end
	return nil
end

local function slotOf(profile: ProfileSchema.Profile, instId: string): string?
	for _, name in ProfileSchema.slotNames() do
		if (profile.Loadout :: any)[name] == instId then
			return name
		end
	end
	return nil
end

local function setSlot(profile: ProfileSchema.Profile, slot: string, instId: string?)
	local loadout: any = profile.Loadout
	loadout[slot] = instId
end

local function getSlot(profile: ProfileSchema.Profile, slot: string): string?
	local loadout: any = profile.Loadout
	return loadout[slot]
end

function LobbyService.wantsInsurance(player: Player): boolean
	return insureWanted[player] == true
end

function LobbyService.sendInsure(player: Player)
	local profile = ProfileService.get(player)
	local cost = if profile then RaidOutcome.insuranceCost(profile.Gear) else 0
	Remotes.get(Config.Remotes.Loadout)
		:FireClient(player, "Insure", insureWanted[player] == true, cost)
end

local function flushMail(player: Player)
	local profile = ProfileService.get(player)
	if not profile or #profile.Mail == 0 then
		return
	end
	local left = RaidOutcome.deposit(profile.Stash, {}, profile.Mail)
	local placed = #profile.Mail - #left
	profile.Mail = left
	if placed > 0 then
		Notify.to(player, ("Moved %d insured/mail item(s) into your stash"):format(placed))
		ProfileService.push(player)
		ProfileService.save(player, false)
	end
end

function LobbyService.advance(player: Player, event: string)
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local current = profile.Quests[Quests.TutorialId]
	if not current then
		return
	end
	local nextP = Quests.advance(current, event)
	if nextP.Step ~= current.Step or nextP.Done ~= current.Done then
		profile.Quests[Quests.TutorialId] = nextP
		if nextP.Done then
			profile.Cash += Quests.Defs.Tutorial_Welcome.RewardCash
			Notify.to(
				player,
				"Tutorial complete. +" .. Quests.Defs.Tutorial_Welcome.RewardCash .. " ₽"
			)
		end
		ProfileService.push(player)
		ProfileService.save(player, false)
	end
end

local function open(player: Player, kind: string)
	at[player] = kind
	if kind == "Stash" then
		flushMail(player)
	end
	Remotes.get(Config.Remotes.Open):FireClient(player, kind)
	if kind == "Stash" then
		LobbyService.advance(player, "Stash")
	elseif kind == "Quest" then
		LobbyService.advance(player, "Talk")
	elseif kind == "Bench" then
		LobbyService.sendInsure(player)
	end
end

local function stashMove(player: Player, instId: any, x: any, y: any, r: any)
	if at[player] ~= "Stash" and at[player] ~= "Bench" and at[player] ~= "Shop" then
		return
	end
	if
		type(instId) ~= "string"
		or not Util.isFiniteNumber(x)
		or not Util.isFiniteNumber(y)
		or not Util.isFiniteNumber(r)
	then
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local reason = Grid.place(profile.Stash, instId, x :: number, y :: number, r :: number)
	if reason then
		Notify.to(player, "Can't place there")
		ProfileService.push(player)
		return
	end
	ProfileService.push(player)
end

local function stashStack(player: Player, fromId: any, intoId: any)
	if type(fromId) ~= "string" or type(intoId) ~= "string" then
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local _, reason = Grid.stackInto(profile.Stash, fromId, intoId)
	if reason then
		Notify.to(player, "Can't stack those")
	end
	ProfileService.push(player)
end

local function shopBuy(player: Player, defId: any)
	if at[player] ~= "Shop" then
		return
	end
	if type(defId) ~= "string" then
		return
	end
	local def = Items.get(defId)
	if not def or def.Buy <= 0 then
		Notify.to(player, "The vendor doesn't sell that")
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	if profile.Cash < def.Buy then
		Notify.to(player, "Not enough roubles")
		return
	end
	local x, y, r = Grid.anyFit(profile.Stash, def, nil)
	if x == nil or y == nil or r == nil then
		Notify.to(player, "No room in the stash")
		return
	end
	local count = 1
	if def.Id == "Ammo9x18" or def.Id == "Ammo762x39" then
		count = def.StackMax
	end
	local entry: Grid.Entry = {
		InstId = HttpService:GenerateGUID(false),
		DefId = def.Id,
		X = x,
		Y = y,
		R = r,
		Count = count,
	}
	if Grid.add(profile.Stash, entry) then
		Notify.to(player, "No room in the stash")
		return
	end
	table.insert(profile.Stash.Items, entry)
	profile.Cash -= def.Buy
	Notify.to(player, ("Bought %s  −%d ₽"):format(def.Name, def.Buy))
	LobbyService.advance(player, "Shop")
	ProfileService.push(player)
	ProfileService.save(player, false)
end

local function shopSell(player: Player, instId: any)
	if at[player] ~= "Shop" then
		return
	end
	if type(instId) ~= "string" then
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	if slotOf(profile, instId) then
		Notify.to(player, "Unequip it first")
		return
	end
	local e = Grid.find(profile.Stash, instId)
	if not e then
		Notify.to(player, "That's not in your stash")
		return
	end
	local def = Items.get(e.DefId)
	if not def then
		return
	end
	local payout = def.Sell * e.Count
	Grid.remove(profile.Stash, instId)
	profile.Cash += payout
	Notify.to(player, ("Sold %s  +%d ₽"):format(def.Name, payout))
	ProfileService.push(player)
	ProfileService.save(player, false)
end

local function equip(player: Player, instId: any, slotArg: any)
	if at[player] ~= "Bench" then
		return
	end
	if type(instId) ~= "string" then
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local e = Grid.find(profile.Stash, instId)
	if not e then
		Notify.to(player, "That item isn't in the stash")
		return
	end
	local def = Items.get(e.DefId)
	if not def or def.Slot == "None" then
		Notify.to(player, "You can't equip that")
		return
	end
	-- Server-side slot-type validation: the client may only name a slot the item fits.
	local slot: string? = nil
	if slotArg == nil then
		slot = Slots.pick(profile.Loadout :: any, def)
	elseif Slots.isSlot(slotArg) and Slots.accepts(slotArg, def) then
		slot = slotArg :: string
	end
	if not slot then
		Notify.to(player, "That doesn't fit there")
		ProfileService.push(player)
		return
	end
	local currentId = getSlot(profile, slot)
	Grid.remove(profile.Stash, instId)
	if currentId then
		local cur = removeGear(profile, currentId)
		setSlot(profile, slot, nil)
		if cur then
			local other = Items.get(cur.DefId)
			if not other then
				return
			end
			local x, y, r = Grid.anyFit(profile.Stash, other, nil)
			if x == nil or y == nil or r == nil then
				table.insert(profile.Gear, cur)
				setSlot(profile, slot, currentId)
				local bx, by, br = Grid.anyFit(profile.Stash, def, nil)
				if bx and by and br then
					e.X, e.Y, e.R = bx, by, br
					table.insert(profile.Stash.Items, e)
				end
				Notify.to(player, "No room to swap — free a cell first")
				ProfileService.push(player)
				return
			end
			cur.X, cur.Y, cur.R = x, y, r
			table.insert(profile.Stash.Items, cur)
		end
	end
	table.insert(profile.Gear, e)
	setSlot(profile, slot, instId)
	Notify.to(player, "Equipped " .. def.Name)
	ProfileService.push(player)
end

local function unequip(player: Player, slot: any)
	if at[player] ~= "Bench" then
		return
	end
	if type(slot) ~= "string" or not Slots.isSlot(slot) then
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local instId = getSlot(profile, slot)
	if not instId then
		return
	end
	local e = removeGear(profile, instId)
	if not e then
		setSlot(profile, slot, nil)
		ProfileService.push(player)
		return
	end
	local def = Items.get(e.DefId)
	if not def then
		return
	end
	local x, y, r = Grid.anyFit(profile.Stash, def, nil)
	if x == nil or y == nil or r == nil then
		table.insert(profile.Gear, e)
		Notify.to(player, "No room in the stash")
		ProfileService.push(player)
		return
	end
	e.X, e.Y, e.R = x, y, r
	table.insert(profile.Stash.Items, e)
	setSlot(profile, slot, nil)
	ProfileService.push(player)
end

-- Drag one equipped item onto another slot (swaps when both items fit the other's slot).
local function moveSlot(player: Player, from: any, to: any)
	if at[player] ~= "Bench" or not Slots.isSlot(from) or not Slots.isSlot(to) or from == to then
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	local fromId = getSlot(profile, from :: string)
	local toId = getSlot(profile, to :: string)
	if not fromId then
		return
	end
	local function defIn(id: string?): Items.Def?
		if not id then
			return nil
		end
		for _, e in profile.Gear do
			if e.InstId == id then
				return Items.get(e.DefId)
			end
		end
		return nil
	end
	local fromDef = defIn(fromId)
	local toDef = defIn(toId)
	if not Slots.accepts(to, fromDef) or (toDef ~= nil and not Slots.accepts(from, toDef)) then
		Notify.to(player, "That doesn't fit there")
		ProfileService.push(player)
		return
	end
	setSlot(profile, to :: string, fromId)
	setSlot(profile, from :: string, toId)
	ProfileService.push(player)
end

local function confirmLoadout(player: Player)
	if at[player] ~= "Bench" then
		return
	end
	local profile = ProfileService.get(player)
	if not profile then
		return
	end
	if not profile.Loadout.Backpack then
		Notify.to(player, "Equip a backpack first — you'll need it in a raid")
		return
	end
	Notify.to(player, "Loadout ready. Walk to the queue pad when you want to raid.")
	LobbyService.advance(player, "Loadout")
	ProfileService.save(player, false)
end

function LobbyService.markQueue(player: Player, onPad: boolean)
	if onPad then
		at[player] = "Queue"
		LobbyService.advance(player, "Queue")
	elseif at[player] == "Queue" then
		at[player] = nil
	end
end

function LobbyService.start()
	for _, name in Config.Remotes :: { [string]: string } do
		Remotes.get(name)
	end

	local function hook(tag: string, kind: string)
		Util.bindTag(tag, function(inst: Instance)
			if not inst:IsA("BasePart") then
				return
			end
			local pp = inst:FindFirstChildOfClass("ProximityPrompt")
			if not pp then
				return
			end
			pp.Triggered:Connect(function(player: Player)
				if not Util.playerNear(player, inst, Config.world(Config.InteractDistance + 4)) then
					return
				end
				if kind == "Queue" then
					LobbyService.markQueue(player, true)
					return
				end
				open(player, kind)
			end)
		end)
	end
	hook(Config.Tags.Stash, "Stash")
	hook(Config.Tags.Shop, "Shop")
	hook(Config.Tags.QuestGiver, "Quest")
	hook(Config.Tags.Bench, "Bench")
	hook(Config.Tags.QueuePad, "Queue")

	Remotes.get(Config.Remotes.Stash).OnServerEvent:Connect(
		function(player: Player, action: unknown, a: unknown, b: unknown, c: unknown, d: unknown)
			if not rate(player, 0.05) then
				return
			end
			if action == "Move" then
				stashMove(player, a, b, c, d)
			elseif action == "Stack" then
				stashStack(player, a, b)
			elseif action == "Close" then
				at[player] = nil
			elseif action == "OpenInv" then
				-- Tab / I / G in the lobby: open stash and set session so Grid moves are legal.
				if player:GetAttribute("ZE_InRaid") ~= true then
					open(player, "Stash")
				end
			end
		end
	)
	Remotes.get(Config.Remotes.Shop).OnServerEvent
		:Connect(function(player: Player, action: unknown, arg: unknown)
			if not rate(player, 0.2) then
				return
			end
			if action == "Buy" then
				shopBuy(player, arg)
			elseif action == "Sell" then
				shopSell(player, arg)
			end
		end)
	Remotes.get(Config.Remotes.Loadout).OnServerEvent
		:Connect(function(player: Player, action: unknown, arg: unknown, arg2: unknown)
			if not rate(player, 0.15) then
				return
			end
			if action == "Equip" then
				equip(player, arg, arg2)
			elseif action == "Slot" then
				moveSlot(player, arg, arg2)
			elseif action == "Unequip" then
				unequip(player, arg)
			elseif action == "Confirm" then
				confirmLoadout(player)
			elseif action == "Insure" then
				insureWanted[player] = not insureWanted[player]
				LobbyService.sendInsure(player)
				Notify.to(
					player,
					if insureWanted[player]
						then "Insurance on — you'll pay the premium when the raid starts"
						else "Insurance off"
				)
			end
			if
				action == "Equip"
				or action == "Slot"
				or action == "Unequip"
				or action == "Confirm"
				or action == "Insure"
			then
				LobbyService.sendInsure(player)
			end
		end)
	Remotes.get(Config.Remotes.Quest).OnServerEvent
		:Connect(function(player: Player, action: unknown)
			if action == "Talk" and nearTag(player, Config.Tags.QuestGiver) then
				open(player, "Quest")
			end
		end)

	Players.PlayerRemoving:Connect(function(player: Player)
		lastRequest[player] = nil
		at[player] = nil
		insureWanted[player] = nil
	end)
end

return LobbyService
