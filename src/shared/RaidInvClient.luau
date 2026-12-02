--!strict
-- In-raid gear / backpack panel. Tab or I toggles it and frees the mouse.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local Items = require(ReplicatedStorage.Shared.Items)
local DebugHud = require(ReplicatedStorage.Shared.DebugHud)
local InputUtil = require(ReplicatedStorage.Shared.InputUtil)
local MouseLock = require(ReplicatedStorage.Shared.MouseLock)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local RaidInvClient = {}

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
	frame.Size = UDim2.fromOffset(620, 400)
	frame.Parent = gui
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

	label(
		frame,
		"GEAR  /  PACK",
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
	slots.Size = UDim2.new(0.42, -16, 1, -60)
	slots.Parent = frame

	local gridHold = Instance.new("Frame")
	gridHold.BackgroundColor3 = Color3.fromRGB(16, 18, 20)
	gridHold.Position = UDim2.new(0.42, 4, 0, 48)
	gridHold.Size = UDim2.new(0.58, -16, 1, -100)
	gridHold.Parent = frame
	Instance.new("UICorner", gridHold).CornerRadius = UDim.new(0, 6)

	local hint = label(
		frame,
		"Click a pack item to pick it up, click a cell to place. Use / Drop below.",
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

	local function show()
		if not inRaidNow() then
			return
		end
		open = true
		gui.Enabled = true
		MouseLock.set("Inventory", true)
		Remotes.get(Config.Remotes.RaidInv):FireServer("Open")
	end

	local function toggle()
		if open then
			hide()
		else
			show()
		end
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
		if not inRaidNow() or InputUtil.typing() then
			return
		end
		DebugHud.noteInput("Inventory " .. source)
		toggle()
	end
	bind("InvTab", Enum.KeyCode.Tab).Pressed:Connect(function()
		requestToggle("IAS Tab")
	end)
	bind("InvI", Enum.KeyCode.I).Pressed:Connect(function()
		requestToggle("IAS I")
	end)
	bind("InvG", Enum.KeyCode.G).Pressed:Connect(function()
		requestToggle("IAS G")
	end)
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	end)
	-- UIS fallback: Tab is often sunk by the CoreGui player list; I and G are primary.
	UserInputService.InputBegan:Connect(function(input, _sunk)
		if
			input.KeyCode == Enum.KeyCode.I
			or input.KeyCode == Enum.KeyCode.G
			or input.KeyCode == Enum.KeyCode.Tab
		then
			requestToggle("UIS " .. input.KeyCode.Name)
		end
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
		local function nameOf(instId: any): string
			if type(instId) ~= "string" then
				return "—"
			end
			for _, e in gear do
				if e.InstId == instId then
					local def = Items.get(e.DefId)
					local n = if def then def.Name else e.DefId
					if e.Count and e.Count > 1 then
						return `{n}  ×{e.Count}`
					end
					return n
				end
			end
			return "—"
		end
		local names = {
			{ "Primary", loadout.Primary },
			{ "Secondary", loadout.Secondary },
			{ "Armor", loadout.Armor },
			{ "Backpack", loadout.Backpack },
			{ "Ammo", loadout.Ammo },
			{ "Meds", loadout.Meds },
		}
		for i, row in names do
			label(
				slots,
				row[1] .. "   " .. nameOf(row[2]),
				UDim2.new(1, 0, 0, 28),
				UDim2.fromOffset(0, (i - 1) * 32),
				Color3.fromRGB(210, 210, 200),
				15
			)
		end
		if state.Healing then
			label(
				slots,
				"Healing…",
				UDim2.new(1, 0, 0, 22),
				UDim2.fromOffset(0, 200),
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

	Remotes.get(Config.Remotes.RaidInv).OnClientEvent:Connect(function(kind: unknown, payload: any)
		if kind == "State" and type(payload) == "table" then
			state = payload
			if open then
				paint()
			end
		end
	end)

	player:GetAttributeChangedSignal("ZE_InRaid"):Connect(function()
		if not inRaidNow() and open then
			hide()
		end
	end)
end

return RaidInvClient
