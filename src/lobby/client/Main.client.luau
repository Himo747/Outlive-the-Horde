--!strict
-- Lobby client: first-person camera, toasts, quest tracker, party, and the station UIs
-- (stash grid, shop, gear-up, quartermaster). All mutations go through remotes.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Grid = require(ReplicatedStorage.Shared.Grid)
local Items = require(ReplicatedStorage.Shared.Items)
local ProfileSchema = require(ReplicatedStorage.Shared.ProfileSchema)
local Quests = require(ReplicatedStorage.Shared.Quests)
local DebugHud = require(ReplicatedStorage.Shared.DebugHud)
local InputUtil = require(ReplicatedStorage.Shared.InputUtil)
local MouseLock = require(ReplicatedStorage.Shared.MouseLock)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

local profile: ProfileSchema.Profile? = nil
local saveMode = "Memory"
local openKind: string? = nil
local insureOn = false
local insureCost = 0

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function round(o: GuiObject, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end

local function label(
	parent: Instance,
	text: string,
	size: UDim2,
	pos: UDim2,
	color: Color3,
	textSize: number,
	font: Enum.Font?
): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.Font = font or Enum.Font.Gotham
	l.TextSize = textSize
	l.TextColor3 = color
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.TextWrapped = true
	l.Text = text
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, color: Color3, size: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = color
	b.Size = size
	b.Font = Enum.Font.GothamBold
	b.TextSize = 14
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.AutoButtonColor = true
	round(b, 6)
	b.Parent = parent
	return b
end

-- ───────────────────────── HUD ─────────────────────────

local hud = Instance.new("ScreenGui")
hud.Name = "LobbyHud"
hud.ResetOnSpawn = false
hud.IgnoreGuiInset = false
hud.DisplayOrder = 5
hud.Parent = playerGui

local cashLabel = label(
	hud,
	"0 ₽",
	UDim2.fromOffset(240, 28),
	UDim2.new(1, -260, 0, 12),
	Color3.fromRGB(230, 220, 160),
	20,
	Enum.Font.GothamBold
)
cashLabel.TextXAlignment = Enum.TextXAlignment.Right

local questFrame = Instance.new("Frame")
questFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
questFrame.BackgroundTransparency = 0.25
questFrame.Position = UDim2.fromOffset(16, 12)
questFrame.Size = UDim2.fromOffset(340, 110)
round(questFrame, 8)
questFrame.Parent = hud
local questTitle = label(
	questFrame,
	"QUEST",
	UDim2.new(1, -16, 0, 20),
	UDim2.fromOffset(10, 8),
	Color3.fromRGB(200, 180, 100),
	14,
	Enum.Font.GothamBold
)
local questBody = label(
	questFrame,
	"",
	UDim2.new(1, -16, 1, -36),
	UDim2.fromOffset(10, 30),
	Color3.fromRGB(230, 230, 230),
	14
)

local toast = label(
	hud,
	"",
	UDim2.new(0.6, 0, 0, 28),
	UDim2.new(0.2, 0, 0, 128),
	Color3.fromRGB(255, 230, 160),
	18,
	Enum.Font.GothamMedium
)
toast.TextXAlignment = Enum.TextXAlignment.Center
toast.TextTransparency = 1

local partyFrame = Instance.new("Frame")
partyFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
partyFrame.BackgroundTransparency = 0.25
partyFrame.AnchorPoint = Vector2.new(1, 0)
partyFrame.Position = UDim2.new(1, -16, 0, 48)
partyFrame.Size = UDim2.fromOffset(240, 150)
round(partyFrame, 8)
partyFrame.Parent = hud
local partyLabel = label(
	partyFrame,
	"PARTY  (solo)",
	UDim2.new(1, -12, 0, 20),
	UDim2.fromOffset(8, 6),
	Color3.new(1, 1, 1),
	13,
	Enum.Font.GothamBold
)
local partyList = label(
	partyFrame,
	"",
	UDim2.new(1, -12, 0, 54),
	UDim2.fromOffset(8, 28),
	Color3.fromRGB(210, 210, 210),
	13
)
local inviteBox = Instance.new("TextBox")
inviteBox.Size = UDim2.new(1, -88, 0, 26)
inviteBox.Position = UDim2.fromOffset(8, 86)
inviteBox.BackgroundColor3 = Color3.fromRGB(40, 42, 48)
inviteBox.Font = Enum.Font.Gotham
inviteBox.TextSize = 13
inviteBox.TextColor3 = Color3.new(1, 1, 1)
inviteBox.PlaceholderText = "Player name"
inviteBox.Text = ""
inviteBox.ClearTextOnFocus = false
round(inviteBox, 4)
inviteBox.Parent = partyFrame
local inviteBtn =
	button(partyFrame, "Invite", Color3.fromRGB(50, 110, 80), UDim2.fromOffset(68, 26))
inviteBtn.Position = UDim2.new(1, -76, 0, 86)
inviteBtn.Activated:Connect(function()
	local name = inviteBox.Text
	if name ~= "" then
		Remotes.get(Config.Remotes.Party):FireServer("Invite", name)
	end
end)
local leaveBtn =
	button(partyFrame, "Leave party", Color3.fromRGB(110, 50, 50), UDim2.new(1, -16, 0, 24))
leaveBtn.Position = UDim2.fromOffset(8, 118)
leaveBtn.Activated:Connect(function()
	Remotes.get(Config.Remotes.Party):FireServer("Leave")
end)

local inviteBanner = Instance.new("Frame")
inviteBanner.Visible = false
inviteBanner.BackgroundColor3 = Color3.fromRGB(30, 32, 40)
inviteBanner.Position = UDim2.new(0.5, -180, 0, 160)
inviteBanner.Size = UDim2.fromOffset(360, 64)
inviteBanner.AnchorPoint = Vector2.new(0.5, 0)
round(inviteBanner, 8)
inviteBanner.Parent = hud
local inviteText = label(
	inviteBanner,
	"",
	UDim2.new(1, -150, 1, -8),
	UDim2.fromOffset(10, 8),
	Color3.new(1, 1, 1),
	14
)
local acceptBtn =
	button(inviteBanner, "Accept", Color3.fromRGB(40, 140, 80), UDim2.fromOffset(64, 32))
acceptBtn.Position = UDim2.new(1, -140, 0.5, -16)
local declineBtn =
	button(inviteBanner, "Decline", Color3.fromRGB(140, 50, 50), UDim2.fromOffset(64, 32))
declineBtn.Position = UDim2.new(1, -70, 0.5, -16)
acceptBtn.Activated:Connect(function()
	Remotes.get(Config.Remotes.Party):FireServer("Accept")
	inviteBanner.Visible = false
	MouseLock.set("Invite", false)
end)
declineBtn.Activated:Connect(function()
	Remotes.get(Config.Remotes.Party):FireServer("Decline")
	inviteBanner.Visible = false
	MouseLock.set("Invite", false)
end)

-- ───────────────────────── station panel ─────────────────────────

local ui = Instance.new("ScreenGui")
ui.Name = "StationGui"
ui.ResetOnSpawn = false
ui.DisplayOrder = 20
ui.Enabled = false
ui.Parent = playerGui

local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromScale(0.92, 0.86)
panel.BackgroundColor3 = Color3.fromRGB(28, 30, 34)
round(panel, 12)
panel.Parent = ui
local maxSize = Instance.new("UISizeConstraint")
maxSize.MaxSize = Vector2.new(1100, 720)
maxSize.Parent = panel

local title = label(
	panel,
	"STASH",
	UDim2.new(1, -80, 0, 28),
	UDim2.fromOffset(16, 10),
	Color3.new(1, 1, 1),
	22,
	Enum.Font.GothamBold
)
local closeBtn = button(panel, "X", Color3.fromRGB(150, 50, 50), UDim2.fromOffset(36, 28))
closeBtn.AnchorPoint = Vector2.new(1, 0)
closeBtn.Position = UDim2.new(1, -12, 0, 10)

local body = Instance.new("Frame")
body.BackgroundTransparency = 1
body.Position = UDim2.fromOffset(12, 46)
body.Size = UDim2.new(1, -24, 1, -58)
body.Parent = panel

local CELL = 32
local COL_BG = Color3.fromRGB(18, 20, 24)
local COL_CELL = Color3.fromRGB(42, 44, 50)

local gridFrame: ScrollingFrame
local sideFrame: Frame
local dragLayer: Frame
local dragging: { Entry: Grid.Entry, R: number, Offset: Vector2, From: string? }? = nil
local slotTiles: { [string]: GuiObject } = {}

local function clear(parent: Instance)
	for _, c in parent:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local closeContext = Instance.new("InputContext")
local rotateContext = Instance.new("InputContext")

local function close()
	if openKind then
		Remotes.get(Config.Remotes.Stash):FireServer("Close")
	end
	openKind = nil
	dragging = nil
	ui.Enabled = false
	closeContext.Enabled = false
	rotateContext.Enabled = false
	MouseLock.set("Station", false)
end
closeBtn.Activated:Connect(close)

closeContext.Name = "StationContext"
closeContext.Name = "StationContext"
closeContext.Priority = 2000
closeContext.Sink = true
closeContext.Enabled = false
local closeAction = Instance.new("InputAction")
closeAction.Name = "CloseStation"
closeAction.Type = Enum.InputActionType.Bool
closeAction.Parent = closeContext
local esc = Instance.new("InputBinding")
esc.Name = "Esc"
esc.KeyCode = Enum.KeyCode.Escape
esc.Parent = closeAction
InputUtil.parentContext(closeContext)
closeAction.Pressed:Connect(close)

rotateContext.Name = "StashRotateContext"
rotateContext.Priority = 2010
rotateContext.Sink = true
rotateContext.Enabled = false
local rotateAction = Instance.new("InputAction")
rotateAction.Name = "RotateItem"
rotateAction.Type = Enum.InputActionType.Bool
rotateAction.Parent = rotateContext
local rBind = Instance.new("InputBinding")
rBind.Name = "R"
rBind.KeyCode = Enum.KeyCode.R
rBind.Parent = rotateAction
InputUtil.parentContext(rotateContext)

local function cellAt(px: number, py: number, origin: Vector2): (number?, number?)
	local p = profile
	if not p then
		return nil, nil
	end
	local x = math.floor((px - origin.X) / CELL)
	local y = math.floor((py - origin.Y) / CELL)
	if x >= 0 and y >= 0 and x < p.Stash.W and y < p.Stash.H then
		return x, y
	end
	return nil, nil
end

local function paintGrid()
	clear(gridFrame)
	local p = profile
	if not p then
		return
	end
	gridFrame.CanvasSize = UDim2.fromOffset(p.Stash.W * CELL + 4, p.Stash.H * CELL + 4)
	for y = 0, p.Stash.H - 1 do
		for x = 0, p.Stash.W - 1 do
			local cell = Instance.new("Frame")
			cell.BackgroundColor3 = COL_CELL
			cell.BorderSizePixel = 0
			cell.Position = UDim2.fromOffset(x * CELL, y * CELL)
			cell.Size = UDim2.fromOffset(CELL - 1, CELL - 1)
			cell.ZIndex = 1
			cell.Parent = gridFrame
		end
	end
	for _, e in p.Stash.Items do
		local def = Items.get(e.DefId)
		if def then
			local w, h = Grid.size(def, e.R)
			local tile = Instance.new("TextButton")
			tile.Name = e.InstId
			tile.AutoButtonColor = false
			tile.BackgroundColor3 = rgb(def.Color)
			tile.TextColor3 = Color3.new(1, 1, 1)
			tile.Font = Enum.Font.GothamBold
			tile.TextSize = 11
			tile.TextWrapped = true
			tile.Text = if e.Count > 1 then `{def.Name}\n×{e.Count}` else def.Name
			tile.Position = UDim2.fromOffset(e.X * CELL, e.Y * CELL)
			tile.Size = UDim2.fromOffset(w * CELL - 1, h * CELL - 1)
			tile.ZIndex = 2
			round(tile, 3)
			tile.Parent = gridFrame
			tile.MouseButton1Down:Connect(function()
				dragging = { Entry = e, R = e.R, Offset = Vector2.zero }
			end)
			if openKind == "Shop" then
				tile.MouseButton2Click:Connect(function()
					Remotes.get(Config.Remotes.Shop):FireServer("Sell", e.InstId)
				end)
			elseif openKind == "Bench" then
				tile.MouseButton2Click:Connect(function()
					Remotes.get(Config.Remotes.Loadout):FireServer("Equip", e.InstId)
				end)
			end
		end
	end
end

local function paintSide()
	clear(sideFrame)
	slotTiles = {}
	local p = profile
	if not p then
		return
	end
	if openKind == "Shop" then
		label(
			sideFrame,
			"VENDOR  ·  click Buy, or right-click a stash item to sell",
			UDim2.new(1, -8, 0, 36),
			UDim2.fromOffset(4, 0),
			Color3.fromRGB(220, 220, 200),
			13
		)
		local list = Instance.new("ScrollingFrame")
		list.BackgroundTransparency = 1
		list.Position = UDim2.fromOffset(0, 40)
		list.Size = UDim2.new(1, 0, 1, -40)
		list.ScrollBarThickness = 6
		list.AutomaticCanvasSize = Enum.AutomaticSize.Y
		list.CanvasSize = UDim2.fromOffset(0, 0)
		list.BorderSizePixel = 0
		list.Parent = sideFrame
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 6)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = list
		for i, def in Items.shopList() do
			local row = Instance.new("Frame")
			row.BackgroundColor3 = Color3.fromRGB(40, 42, 48)
			row.Size = UDim2.new(1, -8, 0, 48)
			row.LayoutOrder = i
			round(row, 6)
			row.Parent = list
			label(
				row,
				`{def.Name}  ·  {def.W}×{def.H}`,
				UDim2.new(1, -100, 0, 22),
				UDim2.fromOffset(8, 4),
				Color3.new(1, 1, 1),
				14,
				Enum.Font.GothamMedium
			)
			label(
				row,
				def.Desc,
				UDim2.new(1, -100, 0, 18),
				UDim2.fromOffset(8, 24),
				Color3.fromRGB(180, 180, 180),
				11
			)
			local buy =
				button(row, `{def.Buy} ₽`, Color3.fromRGB(50, 120, 70), UDim2.fromOffset(84, 32))
			buy.AnchorPoint = Vector2.new(1, 0.5)
			buy.Position = UDim2.new(1, -8, 0.5, 0)
			buy.Activated:Connect(function()
				Remotes.get(Config.Remotes.Shop):FireServer("Buy", def.Id)
			end)
		end
	elseif openKind == "Bench" then
		label(
			sideFrame,
			"LOADOUT  ·  drag stash items onto a slot (or right-click). Click a slot to unequip.",
			UDim2.new(1, -8, 0, 36),
			UDim2.fromOffset(4, 0),
			Color3.fromRGB(220, 220, 200),
			13
		)
		-- Real equipment slots: Head, Chest, Backpack, two guns, 4 ammo, 4 meds/food.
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
		for _, row in layout do
			local slot: string = row[1]
			local instId = (p.Loadout :: any)[slot] :: string?
			local entry: Grid.Entry? = nil
			if instId then
				for _, e in p.Gear do
					if e.InstId == instId then
						entry = e
					end
				end
			end
			local def = if entry then Items.get(entry.DefId) else nil
			local tile = Instance.new("TextButton")
			tile.AutoButtonColor = false
			tile.Position = UDim2.fromOffset(4 + row[2], 40 + row[3])
			tile.Size = UDim2.fromOffset(row[4], 62)
			tile.Font = Enum.Font.GothamMedium
			tile.TextSize = 12
			tile.TextWrapped = true
			tile.TextColor3 = Color3.new(1, 1, 1)
			if def and entry then
				tile.Text = if entry.Count > 1 then `{def.Name}\n×{entry.Count}` else def.Name
				tile.BackgroundColor3 = rgb(def.Color)
			else
				tile.Text = ""
				tile.BackgroundColor3 = Color3.fromRGB(34, 36, 42)
			end
			round(tile, 5)
			local stroke = Instance.new("UIStroke")
			stroke.Color = Color3.fromRGB(100, 102, 110)
			stroke.Parent = tile
			tile.Parent = sideFrame
			slotTiles[slot] = tile
			label(
				tile,
				string.upper((string.gsub(slot, "%d", ""))),
				UDim2.new(1, -4, 0, 12),
				UDim2.fromOffset(4, 1),
				Color3.fromRGB(200, 200, 185),
				9
			)
			tile.MouseButton1Down:Connect(function()
				if entry then
					dragging = { Entry = entry, R = 0, Offset = Vector2.zero, From = slot }
				end
			end)
			tile.Activated:Connect(function()
				if instId then
					Remotes.get(Config.Remotes.Loadout):FireServer("Unequip", slot)
				end
			end)
		end
		local insure = button(
			sideFrame,
			if insureOn
				then ("Insurance ON  ·  %d ₽ (click to cancel)"):format(insureCost)
				else ("Insure loadout  ·  %d ₽"):format(insureCost),
			if insureOn then Color3.fromRGB(50, 90, 70) else Color3.fromRGB(50, 52, 58),
			UDim2.new(1, -8, 0, 32)
		)
		insure.Position = UDim2.new(0, 4, 1, -88)
		insure.Activated:Connect(function()
			Remotes.get(Config.Remotes.Loadout):FireServer("Insure")
		end)
		local confirm = button(
			sideFrame,
			"Confirm loadout",
			Color3.fromRGB(40, 130, 80),
			UDim2.new(1, -8, 0, 40)
		)
		confirm.Position = UDim2.new(0, 4, 1, -48)
		confirm.Activated:Connect(function()
			Remotes.get(Config.Remotes.Loadout):FireServer("Confirm")
		end)
	elseif openKind == "Quest" then
		local q = p.Quests[Quests.TutorialId]
		local def = Quests.def(Quests.TutorialId)
		if q and def then
			local step = def.Steps[q.Step]
			label(
				sideFrame,
				def.Title,
				UDim2.new(1, -8, 0, 28),
				UDim2.fromOffset(4, 8),
				Color3.fromRGB(220, 200, 120),
				20,
				Enum.Font.GothamBold
			)
			local bodyText = if q.Done
				then "You've done everything I asked. Now raid, loot a house, and extract alive."
				else (if step then step.Text else "")
			label(
				sideFrame,
				bodyText,
				UDim2.new(1, -16, 1, -50),
				UDim2.fromOffset(8, 44),
				Color3.fromRGB(230, 230, 230),
				16
			)
		end
	else
		label(
			sideFrame,
			"Drag items to move them. R rotates a held item. This stash stays in the lobby — only a confirmed loadout goes into a raid.",
			UDim2.new(1, -12, 1, -12),
			UDim2.fromOffset(8, 8),
			Color3.fromRGB(210, 210, 210),
			15
		)
	end
end

local function rebuild()
	local p = profile
	if not p or not openKind then
		return
	end
	title.Text = if openKind == "Shop"
		then "VENDOR"
		elseif openKind == "Bench" then "GEAR UP"
		elseif openKind == "Quest" then "QUARTERMASTER"
		else "STASH"
	cashLabel.Text = `{p.Cash} ₽`
	if openKind ~= "Quest" then
		gridFrame.Visible = true
		sideFrame.Size = UDim2.new(0.42, -8, 1, 0)
		sideFrame.Position = UDim2.new(0.58, 8, 0, 0)
		paintGrid()
	else
		gridFrame.Visible = false
		sideFrame.Size = UDim2.fromScale(1, 1)
		sideFrame.Position = UDim2.fromScale(0, 0)
	end
	paintSide()
end

local function refreshHud()
	local p = profile
	if not p then
		return
	end
	cashLabel.Text = `{p.Cash} ₽` .. (if saveMode == "Memory" then "  ·  not saved" else "")
	local q = p.Quests[Quests.TutorialId]
	local def = Quests.def(Quests.TutorialId)
	if q and def then
		questTitle.Text = if q.Done
			then "QUEST  ·  complete"
			else `QUEST  ·  {q.Step}/{#def.Steps}`
		local step = def.Steps[q.Step]
		questBody.Text = if q.Done
			then "Tutorial finished. Raid, loot, extract."
			else (if step then step.Text else "")
	end
end

gridFrame = Instance.new("ScrollingFrame")
gridFrame.BackgroundColor3 = COL_BG
gridFrame.BorderSizePixel = 0
gridFrame.Size = UDim2.new(0.58, -8, 1, 0)
gridFrame.ScrollBarThickness = 6
gridFrame.CanvasSize = UDim2.fromOffset(0, 0)
gridFrame.Parent = body
round(gridFrame, 6)
sideFrame = Instance.new("Frame")
sideFrame.BackgroundTransparency = 1
sideFrame.Position = UDim2.new(0.58, 8, 0, 0)
sideFrame.Size = UDim2.new(0.42, -8, 1, 0)
sideFrame.Parent = body
dragLayer = Instance.new("Frame")
dragLayer.BackgroundTransparency = 1
dragLayer.Size = UDim2.fromScale(1, 1)
dragLayer.ZIndex = 10
dragLayer.Visible = false
dragLayer.Parent = ui
local ghost = Instance.new("Frame")
ghost.BackgroundColor3 = Color3.fromRGB(80, 180, 100)
ghost.BackgroundTransparency = 0.35
ghost.BorderSizePixel = 0
ghost.ZIndex = 11
round(ghost, 3)
ghost.Parent = dragLayer

rotateAction.Pressed:Connect(function()
	if dragging then
		dragging.R = (dragging.R + 1) % 2
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
		dragLayer.Visible = true
		local def = Items.get(dragging.Entry.DefId)
		if def then
			local w, h = Grid.size(def, dragging.R)
			ghost.Size = UDim2.fromOffset(w * CELL, h * CELL)
			local loc = UserInputService:GetMouseLocation()
			local inset = game:GetService("GuiService"):GetGuiInset()
			ghost.Position = UDim2.fromOffset(loc.X - inset.X, loc.Y - inset.Y)
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if not dragging or input.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end
	local held = dragging
	dragging = nil
	dragLayer.Visible = false
	local p = profile
	if not p or not openKind then
		return
	end
	local loc = UserInputService:GetMouseLocation()
	-- Convert to gridFrame space
	local inset = game:GetService("GuiService"):GetGuiInset()
	if openKind == "Bench" then
		local mouse = Vector2.new(loc.X - inset.X, loc.Y - inset.Y)
		for slotName, tile in slotTiles do
			local pos, size = tile.AbsolutePosition, tile.AbsoluteSize
			if
				tile.Parent
				and mouse.X >= pos.X
				and mouse.X <= pos.X + size.X
				and mouse.Y >= pos.Y
				and mouse.Y <= pos.Y + size.Y
			then
				if held.From then
					if held.From ~= slotName then
						Remotes.get(Config.Remotes.Loadout):FireServer("Slot", held.From, slotName)
					end
				else
					Remotes.get(Config.Remotes.Loadout)
						:FireServer("Equip", held.Entry.InstId, slotName)
				end
				return
			end
		end
	end
	local abs = gridFrame.AbsolutePosition
	local scroll = Vector2.new(gridFrame.CanvasPosition.X, gridFrame.CanvasPosition.Y)
	local x, y = cellAt(loc.X - inset.X, loc.Y - inset.Y + scroll.Y, Vector2.new(abs.X, abs.Y))
	if held.From then
		-- Dragged out of a slot onto the stash grid: take it off.
		if x ~= nil and y ~= nil then
			Remotes.get(Config.Remotes.Loadout):FireServer("Unequip", held.From)
		end
		return
	end
	if x ~= nil and y ~= nil then
		-- If the target cell belongs to a same-def stack, try stacking.
		local target: Grid.Entry? = nil
		for _, e in p.Stash.Items do
			if e.InstId ~= held.Entry.InstId then
				local def = Items.get(e.DefId)
				if def then
					local w, h = Grid.size(def, e.R)
					if
						x >= e.X
						and y >= e.Y
						and x < e.X + w
						and y < e.Y + h
						and e.DefId == held.Entry.DefId
						and def.StackMax > 1
					then
						target = e
						break
					end
				end
			end
		end
		if target then
			Remotes.get(Config.Remotes.Stash):FireServer("Stack", held.Entry.InstId, target.InstId)
		else
			Remotes.get(Config.Remotes.Stash):FireServer("Move", held.Entry.InstId, x, y, held.R)
		end
	end
end)

local function show(kind: string)
	openKind = kind
	ui.Enabled = true
	MouseLock.set("Station", true)
	closeContext.Enabled = true
	rotateContext.Enabled = kind ~= "Quest"
	rebuild()
end

Remotes.get(Config.Remotes.Profile).OnClientEvent:Connect(function(data: any, mode: any)
	if type(data) == "table" then
		profile = data :: ProfileSchema.Profile
		saveMode = if type(mode) == "string" then mode else "Memory"
		refreshHud()
		if openKind then
			rebuild()
		end
	end
end)
Remotes.get(Config.Remotes.Open).OnClientEvent:Connect(function(kind: unknown)
	if type(kind) == "string" then
		show(kind)
	end
end)
Remotes.get(Config.Remotes.Notify).OnClientEvent:Connect(function(text: unknown)
	if type(text) ~= "string" then
		return
	end
	toast.Text = text
	toast.TextTransparency = 0
	task.delay(3, function()
		if toast.Text == text then
			toast.TextTransparency = 1
		end
	end)
end)
Remotes.get(Config.Remotes.Party).OnClientEvent:Connect(function(kind: unknown, a: any, _b: any)
	if kind == "State" then
		if type(a) == "table" and type(a.Members) == "table" then
			partyLabel.Text = if #a.Members > 1
				then `PARTY  ({#a.Members}/{Config.Party.MaxSize})`
				else "PARTY  (solo)"
			local lines = {}
			for _, m in a.Members do
				local mark = if m.UserId == a.Leader then "★ " else "  "
				table.insert(lines, mark .. tostring(m.Name))
			end
			partyList.Text = table.concat(lines, "\n")
		else
			partyLabel.Text = "PARTY  (solo)"
			partyList.Text = player.DisplayName
		end
	elseif kind == "Invite" and type(a) == "string" then
		inviteText.Text = a .. " invited you to a party."
		inviteBanner.Visible = true
		MouseLock.set("Invite", true)
	end
end)

Remotes.get(Config.Remotes.Loadout).OnClientEvent
	:Connect(function(kind: unknown, on: unknown, cost: unknown)
		if kind == "Insure" then
			insureOn = on == true
			insureCost = if type(cost) == "number" then cost else 0
			if openKind == "Bench" then
				rebuild()
			end
		end
	end)

partyList.Text = player.DisplayName
DebugHud.start()
DebugHud.run("MouseLock", MouseLock.start)
DebugHud.run("RaidHud", function()
	require(ReplicatedStorage.Shared.RaidHud).start()
end)
DebugHud.run("LobbyMusic", function()
	require(ReplicatedStorage.Shared.LobbyMusic).start()
end)
DebugHud.run("CombatClient", function()
	require(ReplicatedStorage.Shared.CombatClient).start()
end)
DebugHud.run("LootClient", function()
	require(ReplicatedStorage.Shared.LootClient).start()
end)
local RaidInvClient = require(ReplicatedStorage.Shared.RaidInvClient)
DebugHud.run("RaidInvClient", function()
	RaidInvClient.start()
end)
RaidInvClient.bindLobby({
	isOpen = function()
		return openKind ~= nil
	end,
	requestOpen = function()
		Remotes.get(Config.Remotes.Stash):FireServer("OpenInv")
	end,
	close = close,
})
print(
	"[ZE] lobby client started — F3 debug overlay, Tab inventory, Shift sprint, C crouch, Z prone"
)
