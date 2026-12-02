--!strict
-- First-person (LockFirstPerson) locks the cursor at the center unless a
-- visible GuiButton.Modal is true (see Player.CameraMode / StarterPlayer docs).
-- Menus set a named reason; Left Alt also frees the cursor so lobby UI and
-- ProximityPrompts can be clicked. The camera stays first-person either way.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local InputUtil = require(script.Parent.InputUtil)

local MouseLock = {}

local reasons: { [string]: boolean } = {}
local altHeld = false
local started = false
local modal: TextButton? = nil
local hint: TextLabel? = nil

local function isFree(): boolean
	if altHeld then
		return true
	end
	for _ in reasons do
		return true
	end
	return false
end

local function apply()
	local free = isFree()
	local player = Players.LocalPlayer
	-- Stay in first person; Modal + MouseBehavior is what releases the cursor.
	player.CameraMode = Enum.CameraMode.LockFirstPerson
	UserInputService.MouseIconEnabled = free
	UserInputService.MouseBehavior = if free
		then Enum.MouseBehavior.Default
		else Enum.MouseBehavior.LockCenter
	if modal then
		modal.Visible = free
		modal.Modal = free
	end
	if hint then
		if free then
			hint.Text = if altHeld
				then "CURSOR FREE  ·  release Left Alt to look"
				else "CURSOR FREE  ·  close the menu to look"
			hint.Visible = true
		else
			hint.Text = "Hold Left Alt to use the cursor"
			hint.Visible = true
		end
	end
end

function MouseLock.isFree(): boolean
	return isFree()
end

function MouseLock.set(reason: string, open: boolean)
	if open then
		reasons[reason] = true
	else
		reasons[reason] = nil
	end
	if started then
		apply()
	end
end

function MouseLock.start()
	if started then
		return
	end
	started = true
	local player = Players.LocalPlayer
	player.CameraMode = Enum.CameraMode.LockFirstPerson

	local gui = Instance.new("ScreenGui")
	gui.Name = "ZE_MouseLock"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 80
	gui.Parent = player:WaitForChild("PlayerGui")

	-- Visible Modal button (docs require a visible GuiButton.Modal). A slim
	-- top chip, so it does not cover stash / vendor / loot clicks.
	local btn = Instance.new("TextButton")
	btn.Name = "ModalUnlock"
	btn.Modal = false
	btn.Visible = false
	btn.AutoButtonColor = false
	btn.Text = ""
	btn.BackgroundTransparency = 1
	btn.Size = UDim2.fromOffset(1, 1)
	btn.Position = UDim2.fromOffset(0, 0)
	btn.Parent = gui
	modal = btn

	local label = Instance.new("TextLabel")
	label.Name = "Hint"
	label.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
	label.BackgroundTransparency = 0.3
	label.TextColor3 = Color3.fromRGB(210, 210, 200)
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 14
	label.AnchorPoint = Vector2.new(1, 0)
	label.Position = UDim2.new(1, -12, 0, 8)
	label.Size = UDim2.fromOffset(340, 24)
	label.Text = "Hold Left Alt to use the cursor"
	label.Parent = gui
	Instance.new("UICorner", label).CornerRadius = UDim.new(0, 6)
	hint = label

	-- 1x1 Modal is easy to miss as "visible"; when free, also mark the hint
	-- as the modal surface by using a TextButton hint instead? Keep both:
	-- enlarge the modal to the hint's box so it is clearly visible.
	btn.Size = UDim2.fromOffset(340, 24)
	btn.AnchorPoint = Vector2.new(1, 0)
	btn.Position = UDim2.new(1, -12, 0, 8)
	btn.ZIndex = 0
	label.ZIndex = 1

	local ctx = Instance.new("InputContext")
	ctx.Name = "ZE_MouseUnlock"
	ctx.Priority = 4000
	ctx.Sink = false
	ctx.Enabled = true
	InputUtil.parentContext(ctx)
	local alt = Instance.new("InputAction")
	alt.Name = "FreeCursor"
	alt.Type = Enum.InputActionType.Bool
	alt.Parent = ctx
	local bind = Instance.new("InputBinding")
	bind.Name = "LeftAlt"
	bind.KeyCode = Enum.KeyCode.LeftAlt
	bind.Parent = alt
	alt.Pressed:Connect(function()
		altHeld = true
		apply()
	end)
	alt.Released:Connect(function()
		altHeld = false
		apply()
	end)
	UserInputService.InputBegan:Connect(function(input, sunk)
		if sunk or InputUtil.typing() then
			return
		end
		if input.KeyCode == Enum.KeyCode.LeftAlt then
			altHeld = true
			apply()
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.LeftAlt then
			altHeld = false
			apply()
		end
	end)

	apply()
end

return MouseLock
