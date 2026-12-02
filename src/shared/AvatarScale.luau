--!strict
-- Keep player avatars in the classic-to-humanoid height band (about 5–6.5 studs)
-- so a tall UGC package cannot dwarf the greybox. Avatar Settings in Studio
-- are not Rojo-serializable; this clamp is the runtime equivalent.
-- Uses Humanoid:ApplyDescriptionAsync (not the deprecated ApplyDescription).
local Players = game:GetService("Players")

local Config = require(script.Parent.Config)

local AvatarScale = {}

local function bodyHeight(character: Model, humanoid: Humanoid): number?
	local head = character:FindFirstChild("Head")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (head and head:IsA("BasePart") and root and root:IsA("BasePart")) then
		return nil
	end
	local top = head.Position.Y + head.Size.Y / 2
	local bottom = root.Position.Y - humanoid.HipHeight
	local h = top - bottom
	if h < 2 or h > 30 then
		return nil
	end
	return h
end

function AvatarScale.clamp(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		return
	end
	local height = bodyHeight(character, humanoid)
	if not height then
		return
	end
	local minH = Config.World.AvatarMinHeight
	local maxH = Config.World.AvatarMaxHeight
	if height >= minH and height <= maxH then
		return
	end
	local factor = Config.World.AvatarTargetHeight / height
	local ok, desc = pcall(function()
		return humanoid:GetAppliedDescription()
	end)
	if not ok or not desc then
		return
	end
	desc.HeightScale *= factor
	desc.WidthScale *= factor
	desc.DepthScale *= factor
	pcall(function()
		humanoid:ApplyDescriptionAsync(desc)
	end)
end

function AvatarScale.start()
	local function hook(player: Player)
		local function onCharacter(character: Model)
			task.defer(function()
				if character.Parent then
					local humanoid = character:WaitForChild("Humanoid", 8)
					if humanoid then
						character:WaitForChild("Head", 8)
						AvatarScale.clamp(character)
					end
				end
			end)
		end
		player.CharacterAdded:Connect(onCharacter)
		player.CharacterAppearanceLoaded:Connect(onCharacter)
		if player.Character then
			onCharacter(player.Character)
		end
	end
	Players.PlayerAdded:Connect(hook)
	for _, player in Players:GetPlayers() do
		task.spawn(hook, player)
	end
end

return AvatarScale
