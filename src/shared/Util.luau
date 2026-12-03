--!strict
local CollectionService = game:GetService("CollectionService")

local Util = {}

function Util.isFiniteNumber(n: unknown): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

function Util.getRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

function Util.playerNear(player: Player, part: BasePart, maxDistance: number): boolean
	local root = Util.getRoot(player)
	if not root then
		return false
	end
	return (root.Position - part.Position).Magnitude <= maxDistance
end

function Util.bindTag(tag: string, onAdded: (Instance) -> (), onRemoved: ((Instance) -> ())?)
	for _, inst in CollectionService:GetTagged(tag) do
		task.spawn(onAdded, inst)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(onAdded)
	if onRemoved then
		CollectionService:GetInstanceRemovedSignal(tag):Connect(onRemoved)
	end
end

function Util.firstTagged(tag: string): BasePart?
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsA("BasePart") then
			return inst
		end
	end
	return nil
end

function Util.billboard(parent: BasePart, text: string, offset: Vector3): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(200, 28)
	gui.StudsOffsetWorldSpace = offset
	gui.AlwaysOnTop = false
	gui.MaxDistance = 40
	gui.Adornee = parent
	gui.Parent = parent
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(20, 22, 24)
	label.BackgroundTransparency = 0.3
	label.TextColor3 = Color3.fromRGB(230, 230, 230)
	label.Font = Enum.Font.GothamMedium
	label.TextScaled = true
	label.Text = text
	label.Parent = gui
	return label
end

function Util.prompt(
	parent: BasePart,
	object: string,
	action: string,
	hold: number,
	distance: number,
	requireLos: boolean?
): ProximityPrompt
	local pp = Instance.new("ProximityPrompt")
	pp.ObjectText = object
	pp.ActionText = action
	pp.HoldDuration = hold
	pp.MaxActivationDistance = distance
	pp.RequiresLineOfSight = requireLos == true
	pp.Parent = parent
	return pp
end

return Util
