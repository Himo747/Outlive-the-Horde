--!strict
-- Tab is the primary inventory key in the lobby (stash) and in a raid (pack panel).
-- I and G are backups. The CoreGui player list is disabled so Tab isn't eaten.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local Items = require(ReplicatedStorage.Shared.Items)
local DebugHud = require(ReplicatedStorage.Shared.DebugHud)
local InputUtil = require(ReplicatedStorage.Shared.InputUtil)
local InventoryOpen = require(ReplicatedStorage.Shared.InventoryOpen)
local MouseLock = require(ReplicatedStorage.Shared.MouseLock)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local RaidInvClient = {}

export type LobbyHook = {
	isOpen: () -> boolean,
	requestOpen: () -> (),
	close: () -> (),
}

local lobbyHook: LobbyHook? = nil

function RaidInvClient.bindLobby(hook: LobbyHook)
	lobbyHook = hook
end

local CELL = 32

local function label(
	parent: Instance,
	text: string,
	size: UDim2,
	pos: UDim2,
	color: Color3,
	textSize: number
): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextColor3 = color
	l.Font = Enum.Font.GothamMedium
	l.TextSize = textSize
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = size
	l.Position = pos
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, color: Color3, size: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Text = text
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 13
	b.TextColor3 = Color3.fromRGB(230, 230, 230)
	b.BackgroundColor3 = color
	b.AutoButtonColor = true
	b.Size = size
	b.Parent = parent
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
	return b
end

function RaidInvClient.start()
	local player = Players.LocalPlayer
	local open = false
	local state: any =
		{ Gear = {}, Carry = { W = 2, H = 2, Items = {} }, Loadout = {}, Healing = false }

	local gui = Instance.new("ScreenGui")
	gui.Name = "ZE_RaidInv"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Enabled = false
	gui.DisplayOrder = 40
	gui.Parent = player:WaitForChild("PlayerGui")

	local frame = Instance.new("Frame")
	frame.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
	frame.BackgroundTransparency = 0.08
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.52)
	frame.Size = UDim2.fromOffset(720, 400)
	frame.Parent = gui
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

	label(
		frame,
		"CHARACTER  /  PACK",
		UDim2.new(1, -100, 0, 28),
		UDim2.fromOffset(16, 10),
		Color3.fromRGB(220, 200, 120),
		20
	)
	local close = button(frame, "Close", Color3.fromRGB(70, 50, 50), UDim2.fromOffset(70, 28))
	close.Position = UDim2.new(1, -84, 0, 10)

	local slots = Instance.new("Frame")
	slots.BackgroundTransparency = 1
	slots.Position = UDim2.fromOffset(12, 48)
	slots.Size = UDim2.fromOffset(300, 270)
	slots.Parent = frame

	local gridHold = Instance.new("Frame")
	gridHold.BackgroundColor3 = Color3.fromRGB(16, 18, 20)
	gridHold.Position = UDim2.fromOffset(324, 48)
	gridHold.Size = UDim2.new(1, -336, 1, -100)
	gridHold.Parent = frame
	Instance.new("UICorner", gridHold).CornerRadius = UDim.new(0, 6)

	local hint = label(
		frame,
		"Click an item, then a slot or pack cell to move it. Use / Drop below. 3-6 use meds.",
		UDim2.new(1, -24, 0, 18),
		UDim2.new(0, 12, 1, -44),
		Color3.fromRGB(160, 160, 150),
		13
	)
	local useBtn = button(frame, "Use med", Color3.fromRGB(40, 100, 70), UDim2.fromOffset(90, 28))
	useBtn.Position = UDim2.new(1, -200, 1, -40)
	local dropBtn = button(frame, "Drop", Color3.fromRGB(90, 60, 40), UDim2.fromOffset(80, 28))
	dropBtn.Position = UDim2.new(1, -100, 1, -40)

	local selected: string? = nil

	local function inRaidNow(): boolean
		return player:GetAttribute("ZE_InRaid") == true
	end

	local function hide()
		open = false
		gui.Enabled = false
		selected = nil
		MouseLock.set("Inventory", false)
	end

	local toastGui = Instance.new("ScreenGui")
	toastGui.Name = "ZE_InvToast"
	toastGui.ResetOnSpawn = false
	toastGui.IgnoreGuiInset = true
	toastGui.DisplayOrder = 60
	toastGui.Parent = player:WaitForChild("PlayerGui")
	local toast = Instance.new("TextLabel")
	toast.BackgroundTransparency = 1
	toast.Font = Enum.Font.GothamMedium
	toast.TextSize = 18
	toast.TextColor3 = Color3.fromRGB(230, 220, 160)
	toast.AnchorPoint = Vector2.new(0.5, 0)
	toast.Position = UDim2.fromScale(0.5, 0.14)
	toast.Size = UDim2.fromOffset(420, 28)
	toast.Text = ""
	toast.TextTransparency = 1
	toast.Parent = toastGui

	local function announce(text: string)
		print("[ZE]", text)
		toast.Text = text
		toast.TextTransparency = 0
		task.delay(1.6, function()
			if toast.Text == text then
				toast.TextTransparency = 1
			end
		end)
	end

	local function show()
		open = true
		gui.Enabled = true
		MouseLock.set("Inventory", true)
		Remotes.get(Config.Remotes.RaidInv):FireServer("Open")
	end

	close.Activated:Connect(hide)

	local closeCtx = Instance.new("InputContext")
	closeCtx.Name = "ZE_RaidInv"
	closeCtx.Priority = 2500
	closeCtx.Sink = false
	closeCtx.Enabled = true
	InputUtil.parentContext(closeCtx)
	local function bind(name: string, key: Enum.KeyCode): InputAction
		local a = Instance.new("InputAction")
		a.Name = name
		a.Type = Enum.InputActionType.Bool
		a.Parent = closeCtx
		local b = Instance.new("InputBinding")
		b.Name = name .. "Bind"
		b.KeyCode = key
		b.Parent = a
		return a
	end
	local function requestToggle(source: string)
		local hook = lobbyHook
		local decision = InventoryOpen.decide({
			Typing = InputUtil.typing(),
			InRaid = inRaidNow(),
			RaidOpen = open,
			LobbyOpen = if hook then hook.isOpen() else false,
		})
		if decision == "ignore" then
			return
		end
		DebugHud.noteInput("Inventory " .. source .. " -> " .. decision)
		if decision == "raid-show" then
			show()
			announce("Inventory opened")
		elseif decision == "raid-hide" then
			hide()
		elseif decision == "lobby-show" then
			announce("Inventory opened")
			if hook then
				hook.requestOpen()
			end
		elseif decision == "lobby-hide" then
			if hook then
				hook.close()
			end
		end
	end
	-- I/G backups may also fire from IAS; Tab is bound only on UserInputService
	-- so the CoreGui player list can't swallow it after we disable that GUI.
	bind("InvI", Enum.KeyCode.I).Pressed:Connect(function()
		requestToggle("IAS I")
	end)
	bind("InvG", Enum.KeyCode.G).Pressed:Connect(function()
		requestToggle("IAS G")
	end)
	InputUtil.disablePlayerList()
	UserInputService.InputBegan:Connect(function(input, _gameProcessed)
		if not InventoryOpen.isInventoryKey(input.KeyCode.Name) then
			return
		end
		-- Ignore gameProcessed except when a TextBox has focus (handled in decide).
		requestToggle("UIS " .. input.KeyCode.Name)
	end)

	local function paint()
		for _, ch in slots:GetChildren() do
			if not ch:IsA("UICorner") then
				ch:Destroy()
			end
		end
		for _, ch in gridHold:GetChildren() do
			ch:Destroy()
		end
		local loadout = state.Loadout or {}
		local gear = state.Gear or {}
		local function entryOf(instId: any): any
			if type(instId) ~= "string" then
				return nil
			end
			for _, e in gear do
				if e.InstId == instId then
					return e
				end
			end
			return nil
		end
		-- name, x, y, width
		local layout: { { any } } = {
			{ "Head", 0, 0, 96 },
			{ "Chest", 100, 0, 96 },
			{ "Backpack", 200, 0, 96 },
			{ "Primary", 0, 66, 146 },
			{ "Secondary", 150, 66, 146 },
			{ "Ammo1", 0, 132, 71 },
			{ "Ammo2", 75, 132, 71 },
			{ "Ammo3", 150, 132, 71 },
			{ "Ammo4", 225, 132, 71 },
			{ "Med1", 0, 198, 71 },
			{ "Med2", 75, 198, 71 },
			{ "Med3", 150, 198, 71 },
			{ "Med4", 225, 198, 71 },
		}
		local medKeys = { Med1 = "3", Med2 = "4", Med3 = "5", Med4 = "6" }
		for _, row in layout do
			local slotName: string = row[1]
			local instId = loadout[slotName]
			local e = entryOf(instId)
			local def = if e then Items.get(e.DefId) else nil
			local tile = Instance.new("TextButton")
			tile.AutoButtonColor = false
			tile.Position = UDim2.fromOffset(row[2], row[3])
			tile.Size = UDim2.fromOffset(row[4], 62)
			tile.Font = Enum.Font.GothamMedium
			tile.TextSize = 11
			tile.TextWrapped = true
			tile.TextColor3 = Color3.fromRGB(235, 235, 225)
			local caption = if def
				then (if e.Count > 1 then `{def.Name}\n×{e.Count}` else def.Name)
				else ""
			tile.Text = caption
			if def then
				tile.BackgroundColor3 = Color3.fromRGB(def.Color[1], def.Color[2], def.Color[3])
			else
				tile.BackgroundColor3 = Color3.fromRGB(34, 36, 42)
			end
			if instId ~= nil and instId == selected then
				tile.BackgroundColor3 = Color3.fromRGB(180, 160, 80)
			end
			Instance.new("UICorner", tile).CornerRadius = UDim.new(0, 5)
			local stroke = Instance.new("UIStroke")
			stroke.Color = Color3.fromRGB(90, 92, 100)
			stroke.Thickness = 1
			stroke.Parent = tile
			tile.Parent = slots
			local tag = label(
				tile,
				string.upper((string.gsub(slotName, "%d", "")))
					.. (if medKeys[slotName] then "  [" .. medKeys[slotName] .. "]" else ""),
				UDim2.new(1, -4, 0, 12),
				UDim2.fromOffset(4, 1),
				Color3.fromRGB(190, 190, 175),
				9
			)
			tag.TextTransparency = 0.15
			tag.ZIndex = 3
			tile.Activated:Connect(function()
				if selected and selected ~= instId then
					Remotes.get(Config.Remotes.RaidInv)
						:FireServer("Slot", { InstId = selected, Slot = slotName })
					selected = nil
				elseif instId then
					selected = instId :: string
					hint.Text = (if def then def.Name else "Item")
						.. (
							if def and def.Slot == "Meds"
								then "  —  Use med, or Drop. Right-click uses it."
								else "  —  click a slot or pack cell to move, or Drop"
						)
					paint()
				end
			end)
			tile.MouseButton2Click:Connect(function()
				if instId and medKeys[slotName] then
					Remotes.get(Config.Remotes.RaidInv):FireServer("UseSlot", slotName)
				end
			end)
		end
		if state.Healing then
			label(
				slots,
				"Healing…",
				UDim2.new(1, 0, 0, 22),
				UDim2.fromOffset(0, 268),
				Color3.fromRGB(120, 200, 130),
				14
			)
		end

		local carry = state.Carry
		if type(carry) ~= "table" or type(carry.W) ~= "number" then
			return
		end
		for y = 0, carry.H - 1 do
			for x = 0, carry.W - 1 do
				local cell = Instance.new("TextButton")
				cell.Text = ""
				cell.AutoButtonColor = true
				cell.BackgroundColor3 = Color3.fromRGB(42, 44, 50)
				cell.Position = UDim2.fromOffset(8 + x * CELL, 8 + y * CELL)
				cell.Size = UDim2.fromOffset(CELL - 1, CELL - 1)
				cell.Parent = gridHold
				local cx, cy = x, y
				cell.Activated:Connect(function()
					if selected then
						Remotes.get(Config.Remotes.RaidInv)
							:FireServer("Move", { InstId = selected, X = cx, Y = cy, R = 0 })
						selected = nil
					end
				end)
			end
		end
		for _, e in carry.Items or {} do
			local def = Items.get(e.DefId)
			if def then
				local w, h = Grid.size(def, e.R)
				local tile = Instance.new("TextButton")
				tile.Text = if e.Count > 1 then `{def.Name} ×{e.Count}` else def.Name
				tile.TextWrapped = true
				tile.TextSize = 11
				tile.Font = Enum.Font.GothamMedium
				tile.TextColor3 = Color3.fromRGB(230, 230, 220)
				tile.BackgroundColor3 = Color3.fromRGB(def.Color[1], def.Color[2], def.Color[3])
				tile.Position = UDim2.fromOffset(8 + e.X * CELL, 8 + e.Y * CELL)
				tile.Size = UDim2.fromOffset(w * CELL - 1, h * CELL - 1)
				tile.ZIndex = 2
				tile.Parent = gridHold
				if e.InstId == selected then
					tile.BackgroundColor3 = Color3.fromRGB(180, 160, 80)
				end
				local id = e.InstId
				tile.Activated:Connect(function()
					selected = id
					hint.Text = def.Name
						.. (
							if def.Slot == "Meds"
								then "  —  Use med or Drop"
								else "  —  click a cell or Drop"
						)
					paint()
				end)
			end
		end
	end

	useBtn.Activated:Connect(function()
		if selected then
			Remotes.get(Config.Remotes.RaidInv):FireServer("Use", selected)
		end
	end)
	dropBtn.Activated:Connect(function()
		if selected then
			Remotes.get(Config.Remotes.RaidInv):FireServer("Drop", selected)
			selected = nil
		end
	end)

	-- Meds HUD: slots 3-6 use the med in that slot (server validates and runs the heal timer).
	local medGui = Instance.new("ScreenGui")
	medGui.Name = "ZE_MedHud"
	medGui.ResetOnSpawn = false
	medGui.IgnoreGuiInset = true
	medGui.DisplayOrder = 30
	medGui.Parent = player:WaitForChild("PlayerGui")
	local medText = Instance.new("TextLabel")
	medText.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
	medText.BackgroundTransparency = 0.3
	medText.Font = Enum.Font.GothamMedium
	medText.TextSize = 14
	medText.TextColor3 = Color3.fromRGB(215, 225, 215)
	medText.TextXAlignment = Enum.TextXAlignment.Left
	medText.AnchorPoint = Vector2.new(0, 1)
	medText.Position = UDim2.new(0, 20, 1, -24)
	medText.Size = UDim2.fromOffset(300, 74)
	medText.Visible = false
	medText.Parent = medGui
	Instance.new("UICorner", medText).CornerRadius = UDim.new(0, 8)
	Instance.new("UIPadding", medText).PaddingLeft = UDim.new(0, 10)
	local MED_SLOTS = { "Med1", "Med2", "Med3", "Med4" }
	local function refreshMeds()
		if not inRaidNow() then
			medText.Visible = false
			return
		end
		local loadout = state.Loadout or {}
		local lines = {}
		for i, slotName in MED_SLOTS do
			local id = loadout[slotName]
			local text = "—"
			for _, e in state.Gear or {} do
				if e.InstId == id then
					local def = Items.get(e.DefId)
					text = (if def then def.Name else "?")
						.. (if e.Count > 1 then ` ×{e.Count}` else "")
				end
			end
			table.insert(lines, `{i + 2}  {text}`)
		end
		medText.Text = `MEDS / FOOD{if state.Healing then "  (using…)" else ""}\n{table.concat(
			lines,
			"   ",
			1,
			2
		)}\n{table.concat(lines, "   ", 3, 4)}`
		medText.Visible = true
	end
	local medKeyOf: { [Enum.KeyCode]: string } = {
		[Enum.KeyCode.Three] = "Med1",
		[Enum.KeyCode.Four] = "Med2",
		[Enum.KeyCode.Five] = "Med3",
		[Enum.KeyCode.Six] = "Med4",
	}
	UserInputService.InputBegan:Connect(function(input, _sunk)
		local slotName = medKeyOf[input.KeyCode]
		if not slotName or not inRaidNow() or InputUtil.typing() then
			return
		end
		DebugHud.noteInput("Use " .. slotName)
		Remotes.get(Config.Remotes.RaidInv):FireServer("UseSlot", slotName)
	end)

	Remotes.get(Config.Remotes.RaidInv).OnClientEvent:Connect(function(kind: unknown, payload: any)
		if kind == "State" and type(payload) == "table" then
			state = payload
			refreshMeds()
			if open then
				paint()
			end
		end
	end)

	player:GetAttributeChangedSignal("ZE_InRaid"):Connect(function()
		if not inRaidNow() and open then
			hide()
		end
		refreshMeds()
	end)
end

return RaidInvClient
