--!strict
-- Raid loot window: container contents + carry grid. Take requests go to the server.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local MouseLock = require(ReplicatedStorage.Shared.MouseLock)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local LootClient = {}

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
	l.TextWrapped = true
	l.Size = size
	l.Position = pos
	l.Parent = parent
	return l
end

function LootClient.start()
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name = "ZE_Loot"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
	frame.BackgroundTransparency = 0.08
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.52)
	frame.Size = UDim2.fromOffset(560, 380)
	frame.Parent = gui
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

	local title = label(
		frame,
		"CONTAINER",
		UDim2.new(1, -80, 0, 28),
		UDim2.fromOffset(16, 10),
		Color3.fromRGB(220, 200, 120),
		20
	)
	local close = Instance.new("TextButton")
	close.Text = "Close"
	close.Font = Enum.Font.GothamMedium
	close.TextSize = 14
	close.TextColor3 = Color3.fromRGB(230, 230, 230)
	close.BackgroundColor3 = Color3.fromRGB(70, 50, 50)
	close.Size = UDim2.fromOffset(70, 28)
	close.Position = UDim2.new(1, -84, 0, 10)
	close.Parent = frame
	Instance.new("UICorner", close).CornerRadius = UDim.new(0, 6)

	local left = Instance.new("ScrollingFrame")
	left.Name = "Items"
	left.BackgroundColor3 = Color3.fromRGB(16, 18, 20)
	left.BackgroundTransparency = 0.2
	left.BorderSizePixel = 0
	left.Position = UDim2.fromOffset(12, 48)
	left.Size = UDim2.new(0.52, -16, 1, -60)
	left.CanvasSize = UDim2.new(0, 0, 0, 0)
	left.AutomaticCanvasSize = Enum.AutomaticSize.Y
	left.ScrollBarThickness = 6
	left.Parent = frame
	Instance.new("UICorner", left).CornerRadius = UDim.new(0, 6)
	local leftList = Instance.new("UIListLayout")
	leftList.Padding = UDim.new(0, 4)
	leftList.Parent = left
	leftList.SortOrder = Enum.SortOrder.LayoutOrder

	local rightTitle = label(
		frame,
		"PACK",
		UDim2.new(0.48, -20, 0, 20),
		UDim2.new(0.52, 8, 0, 48),
		Color3.fromRGB(180, 180, 180),
		14
	)
	local right = Instance.new("ScrollingFrame")
	right.Name = "Carry"
	right.BackgroundColor3 = Color3.fromRGB(16, 18, 20)
	right.BackgroundTransparency = 0.2
	right.BorderSizePixel = 0
	right.Position = UDim2.new(0.52, 8, 0, 72)
	right.Size = UDim2.new(0.48, -20, 1, -84)
	right.AutomaticCanvasSize = Enum.AutomaticSize.Y
	right.ScrollBarThickness = 6
	right.CanvasSize = UDim2.new()
	right.Parent = frame
	Instance.new("UICorner", right).CornerRadius = UDim.new(0, 6)
	local rightList = Instance.new("UIListLayout")
	rightList.Padding = UDim.new(0, 4)
	rightList.Parent = right

	local ctx = Instance.new("InputContext")
	ctx.Name = "ZE_LootContext"
	ctx.Priority = 2100
	ctx.Sink = true
	ctx.Enabled = false
	ctx.Parent = ReplicatedStorage
	local closeAction = Instance.new("InputAction")
	closeAction.Name = "CloseLoot"
	closeAction.Type = Enum.InputActionType.Bool
	closeAction.Parent = ctx
	local esc = Instance.new("InputBinding")
	esc.KeyCode = Enum.KeyCode.Escape
	esc.Parent = closeAction

	local function hide()
		gui.Enabled = false
		ctx.Enabled = false
		MouseLock.set("Loot", false)
		Remotes.get(Config.Remotes.Loot):FireServer("Close")
	end
	close.Activated:Connect(hide)
	closeAction.Pressed:Connect(hide)

	local function row(
		parent: Instance,
		text: string,
		color: Color3,
		onClick: (() -> ())?
	): TextButton
		local b = Instance.new("TextButton")
		b.BackgroundColor3 = Color3.fromRGB(40, 44, 48)
		b.Text = text
		b.TextColor3 = color
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 15
		b.TextXAlignment = Enum.TextXAlignment.Left
		b.Size = UDim2.new(1, -8, 0, 28)
		b.AutoButtonColor = onClick ~= nil
		b.Parent = parent
		Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)
		Instance.new("UIPadding", b).PaddingLeft = UDim.new(0, 8)
		if onClick then
			b.Activated:Connect(onClick)
		end
		return b
	end

	local function caption(e: any): string
		local def = Items.get(e.DefId)
		local name = if def then def.Name else tostring(e.DefId)
		local n = if type(e.Count) == "number" then e.Count else 1
		return if n > 1 then `{name}  ×{n}` else name
	end

	local function render(payload: any)
		for _, c in left:GetChildren() do
			if c:IsA("GuiButton") or c:IsA("TextLabel") then
				c:Destroy()
			end
		end
		for _, c in right:GetChildren() do
			if c:IsA("GuiButton") or c:IsA("TextLabel") then
				c:Destroy()
			end
		end
		title.Text =
			string.upper(if type(payload.Kind) == "string" then payload.Kind else "Container")
		local items = payload.Items
		if type(items) == "table" and #items > 0 then
			for _, e in items do
				if type(e) == "table" and type(e.InstId) == "string" then
					local id = e.InstId
					row(left, "Take  ·  " .. caption(e), Color3.fromRGB(230, 230, 200), function()
						Remotes.get(Config.Remotes.Loot):FireServer("Take", id)
					end)
				end
			end
		else
			label(
				left,
				if payload.Kind == "Zombie" then "Nothing found." else "Empty.",
				UDim2.new(1, -8, 0, 24),
				UDim2.fromOffset(4, 4),
				Color3.fromRGB(160, 160, 160),
				14
			)
		end
		local carry = payload.Carry
		local used, cap = 0, 0
		if type(carry) == "table" then
			cap = (carry.W or 0) * (carry.H or 0)
			if type(carry.Items) == "table" then
				for _, e in carry.Items do
					if type(e) == "table" then
						used += 1
						row(right, caption(e), Color3.fromRGB(200, 200, 190), nil)
					end
				end
			end
		end
		rightTitle.Text = if cap > 0 then `PACK  {used} stacks` else "PACK"
		gui.Enabled = true
		ctx.Enabled = true
		MouseLock.set("Loot", true)
	end

	Remotes.get(Config.Remotes.Loot).OnClientEvent:Connect(function(kind: unknown, payload: any)
		if kind == "Open" and type(payload) == "table" then
			render(payload)
		end
	end)
end

return LootClient
