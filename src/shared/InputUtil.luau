--!strict
-- Runtime InputContexts must live under the local player (PlayerGui), not
-- ReplicatedStorage. A context created on the client in ReplicatedStorage is
-- easy to miss, and leftover Enabled+Sink contexts in the lobby can swallow
-- keys like R (the stash rotate binding).
local Players = game:GetService("Players")

local InputUtil = {}

function InputUtil.folder(): Folder
	local player = Players.LocalPlayer
	local gui = player:WaitForChild("PlayerGui")
	local existing = gui:FindFirstChild("ZE_Inputs")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "ZE_Inputs"
	folder.Parent = gui
	return folder
end

function InputUtil.parentContext(ctx: InputContext)
	ctx.Parent = InputUtil.folder()
end

function InputUtil.action(parent: Instance, name: string, key: Enum.KeyCode): InputAction
	local a = Instance.new("InputAction")
	a.Name = name
	a.Type = Enum.InputActionType.Bool
	a.Parent = parent
	local b = Instance.new("InputBinding")
	b.Name = name .. "Bind"
	b.KeyCode = key
	b.Parent = a
	return a
end

function InputUtil.typing(): boolean
	return game:GetService("UserInputService"):GetFocusedTextBox() ~= nil
end

-- Tab is eaten by the CoreGui player list until this succeeds. Retry until it sticks.
function InputUtil.disablePlayerList()
	task.spawn(function()
		local starter = game:GetService("StarterGui")
		for _ = 1, 40 do
			local ok = pcall(function()
				starter:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
			end)
			local off = false
			pcall(function()
				off = starter:GetCoreGuiEnabled(Enum.CoreGuiType.PlayerList) == false
			end)
			if ok and off then
				return
			end
			task.wait(0.2)
		end
		warn("[ZE] could not disable CoreGui PlayerList; Tab may still be eaten")
	end)
end

return InputUtil
