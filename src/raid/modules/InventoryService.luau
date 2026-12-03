--!strict
-- In-raid inventory: move items in the carry grid, drop them, use meds.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local Items = require(ReplicatedStorage.Shared.Items)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Slots = require(ReplicatedStorage.Shared.Slots)
local Util = require(ReplicatedStorage.Shared.Util)
local CombatService = require(script.Parent.CombatService)
local RaidService = require(script.Parent.RaidService)

local InventoryService = {}

type Heal = { Until: number, PerTick: number, Left: number }

local healing: { [Player]: Heal } = {}
local hooked = false

local function encumber(player: Player, member: RaidService.Member)
	local n = 0
	if member.Carry then
		n = #member.Carry.Items
	end
	player:SetAttribute("ZE_Encumbered", n >= 4)
end

local function snapshot(member: RaidService.Member): any
	return {
		Gear = member.Gear,
		Carry = member.Carry,
		Loadout = member.Loadout,
		Healing = healing[member.Player] ~= nil,
	}
end

function InventoryService.push(player: Player)
	local member = RaidService.getMember(player)
	if not member then
		return
	end
	if member.Carry == nil then
		-- LootService.initCarry should have run; still send empty pockets.
		local w, h = Items.carrySize(nil)
		member.Carry = { W = w, H = h, Items = {} }
	end
	encumber(player, member)
	Remotes.get(Config.Remotes.RaidInv):FireClient(player, "State", snapshot(member))
end

local function findInCarry(member: RaidService.Member, instId: string): Grid.Entry?
	if member.Carry then
		return Grid.find(member.Carry, instId)
	end
	return nil
end

local function findInGear(member: RaidService.Member, instId: string): (Grid.Entry?, number?)
	for i, e in member.Gear do
		if e.InstId == instId then
			return e, i
		end
	end
	return nil, nil
end

local function dropPart(member: RaidService.Member, entry: Grid.Entry)
	local root = Util.getRoot(member.Player)
	if not root then
		return
	end
	-- Parent outside the scaled raid model so ScaleTo is not applied.
	local holder = workspace:FindFirstChild("ZE_Runtime")
	if not (holder and holder:IsA("Folder")) then
		local f = Instance.new("Folder")
		f.Name = "ZE_Runtime"
		f.Parent = workspace
		holder = f
	end
	local parent: Instance = holder
	local part = Instance.new("Part")
	part.Name = "Drop"
	part.Anchored = true
	part.Size = Vector3.new(1.2, 0.5, 0.8)
	part.CFrame = CFrame.new(root.Position + root.CFrame.LookVector * 3 + Vector3.new(0, 0.3, 0))
	part.Color = Color3.fromRGB(90, 80, 50)
	part.Material = Enum.Material.Wood
	part:AddTag(Config.Tags.Loot)
	part:SetAttribute("LootKind", "Crate")
	part.Parent = parent
	part:SetAttribute("ZE_DropInst", entry.InstId)
	local dropDef = Items.get(entry.DefId)
	Util.billboard(part, if dropDef then dropDef.Name else "Item", Vector3.new(0, 2, 0))
	-- LootService binds tags; stash the item on an attribute table via a child.
	local data = Instance.new("StringValue")
	data.Name = "DropData"
	data.Value = HttpService:JSONEncode({
		InstId = entry.InstId,
		DefId = entry.DefId,
		X = 0,
		Y = 0,
		R = entry.R,
		Count = entry.Count,
	})
	data.Parent = part
end

local function slotId(member: RaidService.Member, slot: string): string?
	return (member.Loadout :: any)[slot]
end

local function setSlot(member: RaidService.Member, slot: string, id: string?)
	(member.Loadout :: any)[slot] = id
end

-- Put an entry into the pack at the wanted cell if it fits, else anywhere it fits.
local function putInCarry(
	member: RaidService.Member,
	e: Grid.Entry,
	x: number?,
	y: number?,
	r: number?
): boolean
	local carry = member.Carry
	local def = Items.get(e.DefId)
	if not carry or not def then
		return false
	end
	if x ~= nil and y ~= nil and r ~= nil then
		e.X, e.Y, e.R = x, y, if r == 1 then 1 else 0
		if Grid.add(carry, e) == nil then
			table.insert(carry.Items, e)
			return true
		end
	end
	local ax, ay, ar = Grid.anyFit(carry, def, nil)
	if ax ~= nil and ay ~= nil and ar ~= nil then
		e.X, e.Y, e.R = ax, ay, ar
		if Grid.add(carry, e) == nil then
			table.insert(carry.Items, e)
			return true
		end
	end
	return false
end

local function gearOf(member: RaidService.Member, instId: string): (Grid.Entry?, number?)
	return findInGear(member, instId)
end

local function changed(player: Player)
	CombatService.refresh(player)
	InventoryService.push(player)
end

-- Pack -> pack move, or slot -> pack (unequip into a chosen cell).
local function move(player: Player, payload: any)
	local member = RaidService.getMember(player)
	if not member or not RaidService.isInRaid(player) or not member.Carry then
		return
	end
	if type(payload) ~= "table" then
		return
	end
	local instId, x, y, r = payload.InstId, payload.X, payload.Y, payload.R
	if
		type(instId) ~= "string"
		or not Util.isFiniteNumber(x)
		or not Util.isFiniteNumber(y)
		or not Util.isFiniteNumber(r)
	then
		return
	end
	local slot = Slots.slotOf(member.Loadout :: any, instId)
	if slot == nil then
		local err = Grid.place(member.Carry, instId, x, y, r)
		if err then
			RaidService.tell(player, "Can't place there")
		end
		InventoryService.push(player)
		return
	end
	if slot == "Backpack" then
		RaidService.tell(player, "You can't take your backpack off mid-raid")
		InventoryService.push(player)
		return
	end
	local e, idx = gearOf(member, instId)
	if not e or not idx then
		return
	end
	table.remove(member.Gear, idx)
	setSlot(member, slot, nil)
	if not putInCarry(member, e, x, y, r) then
		table.insert(member.Gear, e)
		setSlot(member, slot, instId)
		RaidService.tell(player, "No room in your pack")
		InventoryService.push(player)
		return
	end
	changed(player)
end

-- Pack/slot -> slot. The server checks the slot type; a wrong-type request is refused.
local function equipSlot(player: Player, payload: any)
	local member = RaidService.getMember(player)
	if not member or not RaidService.isInRaid(player) or not member.Carry then
		return
	end
	if type(payload) ~= "table" then
		return
	end
	local instId, slot = payload.InstId, payload.Slot
	if type(instId) ~= "string" or not Slots.isSlot(slot) then
		return
	end
	local target = slot :: string
	if target == "Backpack" then
		RaidService.tell(player, "You can't change your backpack mid-raid")
		InventoryService.push(player)
		return
	end
	local fromSlot = Slots.slotOf(member.Loadout :: any, instId)
	if fromSlot == target then
		return
	end
	if fromSlot == "Backpack" then
		RaidService.tell(player, "You can't take your backpack off mid-raid")
		InventoryService.push(player)
		return
	end
	local occupantId = slotId(member, target)
	if fromSlot then
		-- slot -> slot (swap when both fit)
		local e = gearOf(member, instId)
		local occupant = if occupantId then gearOf(member, occupantId) else nil
		if
			not e
			or not Slots.accepts(target, Items.get(e.DefId))
			or (occupant ~= nil and not Slots.accepts(fromSlot, Items.get(occupant.DefId)))
		then
			RaidService.tell(player, "That doesn't fit there")
			InventoryService.push(player)
			return
		end
		setSlot(member, target, instId)
		setSlot(member, fromSlot, occupantId)
		changed(player)
		return
	end
	local carry = member.Carry
	local e = Grid.find(carry, instId)
	if not e or not Slots.accepts(target, Items.get(e.DefId)) then
		RaidService.tell(player, "That doesn't fit there")
		InventoryService.push(player)
		return
	end
	Grid.remove(carry, instId)
	if occupantId then
		local oe, oi = gearOf(member, occupantId)
		if oe and oi then
			table.remove(member.Gear, oi)
			setSlot(member, target, nil)
			if not putInCarry(member, oe, e.X, e.Y, e.R) then
				table.insert(member.Gear, oe)
				setSlot(member, target, occupantId)
				table.insert(carry.Items, e)
				RaidService.tell(player, "No room in your pack to swap")
				InventoryService.push(player)
				return
			end
		end
	end
	e.X, e.Y, e.R = 0, 0, 0
	table.insert(member.Gear, e)
	setSlot(member, target, instId)
	changed(player)
end

local function drop(player: Player, instId: any)
	local member = RaidService.getMember(player)
	if not member or not RaidService.isInRaid(player) or type(instId) ~= "string" then
		return
	end
	local e: Grid.Entry? = nil
	if member.Carry then
		e = Grid.remove(member.Carry, instId)
	end
	if not e then
		local slot = Slots.slotOf(member.Loadout :: any, instId)
		if slot == "Backpack" then
			RaidService.tell(player, "You can't drop your backpack mid-raid")
			InventoryService.push(player)
			return
		end
		local ge, idx = gearOf(member, instId)
		if slot and ge and idx then
			table.remove(member.Gear, idx)
			setSlot(member, slot, nil)
			e = ge
		end
	end
	if not e then
		RaidService.tell(player, "Can't drop that")
		InventoryService.push(player)
		return
	end
	dropPart(member, e)
	local dropped = Items.get(e.DefId)
	RaidService.tell(player, "Dropped " .. (if dropped then dropped.Name else "item"))
	changed(player)
end

local function startHeal(player: Player, def: Items.Def)
	local amount = def.Heal or 20
	local seconds = def.HealSeconds or 3
	healing[player] = {
		Until = os.clock() + seconds,
		PerTick = amount / seconds,
		Left = amount,
	}
end

local function useMed(player: Player, instId: any)
	local member = RaidService.getMember(player)
	if not member or not RaidService.isInRaid(player) or type(instId) ~= "string" then
		return
	end
	if healing[player] then
		RaidService.tell(player, "Already using a med")
		return
	end
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return
	end
	local e = findInCarry(member, instId)
	local slot: string? = nil
	if not e then
		slot = Slots.slotOf(member.Loadout :: any, instId)
		if slot and Slots.kind(slot) == "Meds" then
			e = findInGear(member, instId)
		end
	end
	if not e then
		return
	end
	local def = Items.get(e.DefId)
	if not def or def.Slot ~= "Meds" or not def.Heal then
		RaidService.tell(player, "That's not a med")
		return
	end
	if hum.Health >= hum.MaxHealth then
		RaidService.tell(player, "You're already at full health")
		return
	end
	e.Count -= 1
	if e.Count <= 0 then
		if slot == nil and member.Carry then
			Grid.remove(member.Carry, instId)
		else
			for i, ge in member.Gear do
				if ge.InstId == instId then
					table.remove(member.Gear, i)
					break
				end
			end
			if slot then
				setSlot(member, slot, nil)
			end
		end
	end
	startHeal(player, def)
	RaidService.tell(player, "Using " .. def.Name)
	InventoryService.push(player)
end

local function useSlot(player: Player, slot: any)
	local member = RaidService.getMember(player)
	if not member or not Slots.isSlot(slot) or Slots.kind(slot :: string) ~= "Meds" then
		return
	end
	local id = slotId(member, slot :: string)
	if id then
		useMed(player, id)
	end
end

-- Send every raider their starting pack/slots (meds HUD) once carries exist.
function InventoryService.armRaid()
	for _, player in Players:GetPlayers() do
		if RaidService.isInRaid(player) then
			InventoryService.push(player)
		end
	end
end

function InventoryService.start()
	if hooked then
		return
	end
	hooked = true
	CombatService.setGearListener(InventoryService.push)
	Remotes.get(Config.Remotes.RaidInv)
	Remotes.get(Config.Remotes.RaidInv).OnServerEvent
		:Connect(function(player: Player, action: unknown, a: unknown)
			if not RaidService.isInRaid(player) then
				return
			end
			if action == "Open" or action == "State" then
				InventoryService.push(player)
			elseif action == "Move" then
				move(player, a)
			elseif action == "Drop" then
				drop(player, a)
			elseif action == "Slot" then
				equipSlot(player, a)
			elseif action == "Use" then
				useMed(player, a)
			elseif action == "UseSlot" then
				useSlot(player, a)
			end
		end)
	game:GetService("RunService").Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		for player, heal in healing do
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if not hum or hum.Health <= 0 or not RaidService.isInRaid(player) then
				healing[player] = nil
				continue
			end
			local step = heal.PerTick * dt
			if step > heal.Left then
				step = heal.Left
			end
			hum.Health = math.min(hum.MaxHealth, hum.Health + step)
			heal.Left -= step
			if heal.Left <= 0 or now >= heal.Until then
				healing[player] = nil
				InventoryService.push(player)
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		healing[player] = nil
	end)
end

return InventoryService
