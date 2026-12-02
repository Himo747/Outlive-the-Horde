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

return InputUtil
