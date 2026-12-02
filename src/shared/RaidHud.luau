--!strict
-- Shared lobby/raid HUD: queue countdown + raid timer / extract progress.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local RaidHud = {}

local function bind(parent: Instance, className: string, props: { [string]: any }): Instance
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return inst
end

function RaidHud.start()
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name = "ZE_RaidHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = player:WaitForChild("PlayerGui")

	local queue = bind(gui, "TextLabel", {
		Name = "Queue",
		BackgroundColor3 = Color3.fromRGB(20, 22, 26),
		BackgroundTransparency = 0.25,
		TextColor3 = Color3.fromRGB(230, 230, 200),
		Font = Enum.Font.GothamMedium,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(420, 36),
		Visible = false,
		Text = "",
	}) :: TextLabel
	Instance.new("UICorner", queue).CornerRadius = UDim.new(0, 8)

	local timer = bind(gui, "TextLabel", {
		Name = "Timer",
		BackgroundColor3 = Color3.fromRGB(20, 22, 26),
		BackgroundTransparency = 0.25,
		TextColor3 = Color3.fromRGB(230, 230, 200),
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(220, 40),
		Visible = false,
		Text = "30:00",
	}) :: TextLabel
	Instance.new("UICorner", timer).CornerRadius = UDim.new(0, 8)

	local extract = bind(gui, "Frame", {
		Name = "Extract",
		BackgroundColor3 = Color3.fromRGB(20, 40, 28),
		BackgroundTransparency = 0.2,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -40),
		Size = UDim2.fromOffset(320, 54),
		Visible = false,
	}) :: Frame
	Instance.new("UICorner", extract).CornerRadius = UDim.new(0, 8)
	local extractLabel = bind(extract, "TextLabel", {
		BackgroundTransparency = 1,
		TextColor3 = Color3.fromRGB(200, 230, 200),
		Font = Enum.Font.GothamMedium,
		TextSize = 16,
		Position = UDim2.fromOffset(8, 4),
		Size = UDim2.new(1, -16, 0, 20),
		Text = "EXTRACT",
	}) :: TextLabel
	local barBg = bind(extract, "Frame", {
		BackgroundColor3 = Color3.fromRGB(30, 40, 32),
		Position = UDim2.fromOffset(8, 28),
		Size = UDim2.new(1, -16, 0, 16),
	}) :: Frame
	Instance.new("UICorner", barBg).CornerRadius = UDim.new(0, 4)
	local bar = bind(barBg, "Frame", {
		BackgroundColor3 = Color3.fromRGB(80, 180, 100),
		Size = UDim2.fromScale(0, 1),
	}) :: Frame
	Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 4)

	local ended = bind(gui, "TextLabel", {
		Name = "Ended",
		BackgroundColor3 = Color3.fromRGB(20, 22, 26),
		BackgroundTransparency = 0.15,
		TextColor3 = Color3.fromRGB(240, 230, 200),
		Font = Enum.Font.GothamBold,
		TextSize = 28,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromOffset(520, 64),
		Visible = false,
		Text = "",
	}) :: TextLabel
	Instance.new("UICorner", ended).CornerRadius = UDim.new(0, 8)

	local function fmt(sec: number): string
		local s = math.max(0, math.floor(sec))
		return string.format("%d:%02d", math.floor(s / 60), s % 60)
	end

	Remotes.get(Config.Remotes.Queue).OnClientEvent:Connect(function(kind: unknown, payload: any)
		if kind ~= "State" or type(payload) ~= "table" then
			return
		end
		local count = payload.Count
		local max = payload.Max
		local rem = payload.Remaining
		if type(rem) == "number" then
			queue.Visible = true
			timer.Visible = false
			queue.Text = ("QUEUE  %d/%d  ·  raid starts in %s"):format(
				if type(count) == "number" then count else 0,
				if type(max) == "number" then max else 20,
				fmt(rem)
			)
		elseif type(count) == "number" and count > 0 then
			queue.Visible = true
			queue.Text = ("QUEUE  %d/%d  ·  press Start on the pad"):format(
				count,
				if type(max) == "number" then max else 20
			)
		else
			queue.Visible = false
		end
	end)

	Remotes.get(Config.Remotes.Raid).OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		if payload.Phase == "Ended" then
			timer.Visible = false
			extract.Visible = false
			queue.Visible = false
			ended.Visible = true
			local reason = payload.Reason
			ended.Text = if reason == "Extract"
				then "EXTRACTED"
				elseif reason == "Timeout" then "RAID OVER"
				else "YOU DIED"
			task.delay(4, function()
				ended.Visible = false
			end)
			return
		end
		if payload.Phase == "Raid" then
			queue.Visible = false
			ended.Visible = false
			timer.Visible = true
			if type(payload.Remaining) == "number" then
				timer.Text = fmt(payload.Remaining)
			end
			local ex = payload.Extract
			if type(ex) == "table" and type(ex.Progress) == "number" then
				extract.Visible = true
				extractLabel.Text = "EXTRACT  ·  "
					.. (if type(ex.Name) == "string" then ex.Name else "zone")
				bar.Size = UDim2.fromScale(math.clamp(ex.Progress, 0, 1), 1)
			else
				extract.Visible = false
			end
		end
	end)
end

return RaidHud
