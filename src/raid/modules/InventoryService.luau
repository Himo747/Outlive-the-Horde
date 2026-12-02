--!strict
-- In-raid inventory: move items in the carry grid, drop them, use meds.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local Items = require(ReplicatedStorage.Shared.Items)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Util = require(ReplicatedStorage.Shared.Util)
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
		or type(x) ~= "number"
		or type(y) ~= "number"
		or type(r) ~= "number"
	then
		return
	end
	local err = Grid.place(member.Carry, instId, x, y, r)
	if err then
		RaidService.tell(player, "Can't place there")
	end
	InventoryService.push(player)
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
		-- Don't allow dropping the active equipped gun/armor/bag from this panel
		-- unless it's a loose ammo/meds stack in Gear that isn't a slot.
		local ge, idx = findInGear(member, instId)
		if ge and idx then
			local def = Items.get(ge.DefId)
			if
				def
				and (def.Slot == "Ammo" or def.Slot == "Meds" or def.Slot == "None")
				and member.Loadout.Ammo ~= instId
				and member.Loadout.Meds ~= instId
			then
				table.remove(member.Gear, idx)
				e = ge
			end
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
	InventoryService.push(player)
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
	local e = findInCarry(member, instId)
	local from = "carry"
	if not e then
		e = findInGear(member, instId)
		from = "gear"
	end
	if not e then
		return
	end
	local def = Items.get(e.DefId)
	if not def or def.Slot ~= "Meds" or not def.Heal then
		RaidService.tell(player, "That's not a med")
		return
	end
	e.Count -= 1
	if e.Count <= 0 then
		if from == "carry" and member.Carry then
			Grid.remove(member.Carry, instId)
		else
			for i, ge in member.Gear do
				if ge.InstId == instId then
					table.remove(member.Gear, i)
					break
				end
			end
			if member.Loadout.Meds == instId then
				member.Loadout.Meds = nil
			end
		end
	end
	startHeal(player, def)
	RaidService.tell(player, "Using " .. def.Name)
	InventoryService.push(player)
end

function InventoryService.start()
	if hooked then
		return
	end
	hooked = true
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
			elseif action == "Use" then
				useMed(player, a)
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
