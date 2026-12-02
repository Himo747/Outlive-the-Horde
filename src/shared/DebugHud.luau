--!strict
-- F3 overlay so a Studio playtest can show which client modules started and
-- what the zombies are doing, without relying only on the Output window.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Config = require(script.Parent.Config)
local InputUtil = require(script.Parent.InputUtil)

local DebugHud = {}

local loaded: { [string]: string } = {}
local lastInput = "—"
local visible = false
local started = false

function DebugHud.mark(name: string, ok: boolean, err: string?)
	if ok then
		loaded[name] = "OK"
		print("[ZE] module started:", name)
	else
		loaded[name] = "FAIL  " .. (err or "error")
		warn("[ZE] module FAILED:", name, err)
	end
end

function DebugHud.noteInput(text: string)
	lastInput = text
	print("[ZE] input:", text)
end

function DebugHud.run(name: string, fn: () -> ())
	local ok, err = pcall(function(): any
		fn()
		return nil
	end)
	DebugHud.mark(name, ok, if ok then nil else tostring(err))
end

function DebugHud.start()
	if started then
		return
	end
	started = true
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name = "ZE_DebugHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 100
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")

	local label = Instance.new("TextLabel")
	label.BackgroundColor3 = Color3.fromRGB(10, 12, 14)
	label.BackgroundTransparency = 0.2
	label.TextColor3 = Color3.fromRGB(210, 230, 200)
	label.Font = Enum.Font.Code
	label.TextSize = 14
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.TextWrapped = true
	label.Position = UDim2.fromOffset(12, 44)
	label.Size = UDim2.fromOffset(520, 360)
	label.Parent = gui
	Instance.new("UICorner", label).CornerRadius = UDim.new(0, 6)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingTop = UDim.new(0, 8)
	pad.Parent = label

	local function paint()
		if not visible then
			return
		end
		local lines = { "ZE DEBUG  (F3 to hide)", "Modules:" }
		local names = {}
		for n in loaded do
			table.insert(names, n)
		end
		table.sort(names)
		for _, n in names do
			table.insert(lines, "  " .. n .. "  " .. loaded[n])
		end
		table.insert(lines, "InRaid attr  " .. tostring(player:GetAttribute("ZE_InRaid")))
		table.insert(lines, "Last input   " .. lastInput)
		table.insert(lines, "Zombies:")
		local n = 0
		for _, inst in CollectionService:GetTagged(Config.Tags.Zombie) do
			if inst:IsA("Model") and inst.Parent then
				n += 1
				if n <= 8 then
					local root = inst:FindFirstChild("HumanoidRootPart")
					local ai = tostring(inst:GetAttribute("ZE_AI") or "?")
					local dist = "—"
					local my = player.Character
						and player.Character:FindFirstChild("HumanoidRootPart")
					if root and root:IsA("BasePart") and my and my:IsA("BasePart") then
						dist = string.format("%.0f", (root.Position - my.Position).Magnitude)
					end
					table.insert(lines, ("  %s  ai=%s  dist=%s"):format(inst.Name, ai, dist))
				end
			end
		end
		table.insert(lines, "count " .. tostring(n) .. (if n == 0 then "  (none in world)" else ""))
		label.Text = table.concat(lines, "\n")
	end

	local function toggle()
		if InputUtil.typing() then
			return
		end
		visible = not visible
		gui.Enabled = visible
		paint()
		print("[ZE] debug overlay", if visible then "ON" else "OFF")
	end

	UserInputService.InputBegan:Connect(function(input, _sunk)
		if input.KeyCode == Enum.KeyCode.F3 and not InputUtil.typing() then
			toggle()
		end
	end)

	task.spawn(function()
		while gui.Parent do
			if visible then
				paint()
			end
			task.wait(0.25)
		end
	end)
end

return DebugHud
