--!strict
-- Server-authoritative hinged doors. Players open them with E; zombies bash
-- a closed door after a short delay. Tweened CFrame replicates to all clients.
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Audio = require(ReplicatedStorage.Shared.Audio)
local Config = require(ReplicatedStorage.Shared.Config)
local Sounds = require(ReplicatedStorage.Shared.Sounds)
local Util = require(ReplicatedStorage.Shared.Util)

local DoorService = {}

type Door = {
	Model: Model,
	Leaf: BasePart,
	Hinge: BasePart,
	Open: boolean,
	Busy: boolean,
	BashAt: number?,
	-- Every part of the door in the hinge's frame while closed. Captured on first use so a
	-- ScaleTo after tagging doesn't leave stale offsets. Hand-built doors have one part (the
	-- leaf); converted pack doors can have several (panel, handle, ...).
	Rel: { { Part: BasePart, Cf: CFrame } }?,
	HingeCf: CFrame?,
}

local doors: { [Model]: Door } = {}
local hooked = false

local function leafOf(model: Model): (BasePart?, BasePart?)
	local leaf = model:FindFirstChild("DoorLeaf")
	local hinge = model:FindFirstChild("DoorHinge")
	if leaf and leaf:IsA("BasePart") and hinge and hinge:IsA("BasePart") then
		return leaf, hinge
	end
	return nil, nil
end

local function play(leaf: BasePart, bash: boolean)
	local id = if bash then Sounds.DoorBash else Sounds.Door
	Audio.playAt(leaf.Position, id, { Volume = 0.7, Min = 8, Max = 70 })
end

local function ensure(model: Model): Door?
	local existing = doors[model]
	if existing then
		return existing
	end
	local leaf, hinge = leafOf(model)
	if not leaf or not hinge then
		return nil
	end
	local door: Door = {
		Model = model,
		Leaf = leaf,
		Hinge = hinge,
		Open = leaf:GetAttribute("ZE_Open") == true,
		Busy = false,
		BashAt = nil,
		Rel = nil,
		HingeCf = nil,
	}
	doors[model] = door
	if not leaf:FindFirstChildOfClass("ProximityPrompt") then
		Util.prompt(
			leaf,
			"Door",
			if door.Open then "Close" else "Open",
			0.15,
			Config.world(Config.Door.PromptDistance),
			true
		)
	end
	return door
end

local function capture(door: Door)
	if door.Rel then
		return
	end
	local hingeCf = door.Hinge.CFrame
	local rel = {}
	for _, d in door.Model:GetDescendants() do
		if d:IsA("BasePart") and d ~= door.Hinge then
			table.insert(rel, { Part = d, Cf = hingeCf:ToObjectSpace(d.CFrame) })
		end
	end
	door.HingeCf = hingeCf
	door.Rel = rel
end

-- t = 0 closed, 1 fully open. The leaf swings about the hinge's Y axis.
local function pose(door: Door, t: number)
	local hingeCf = door.HingeCf
	local rel = door.Rel
	if not hingeCf or not rel then
		return
	end
	local swing = hingeCf * CFrame.Angles(0, math.rad(-Config.Door.OpenAngle) * t, 0)
	for _, r in rel do
		r.Part.CFrame = swing * r.Cf
	end
end

function DoorService.setOpen(model: Model, wantOpen: boolean, bash: boolean?)
	local door = ensure(model)
	if not door or door.Busy or door.Open == wantOpen then
		return
	end
	capture(door)
	door.Busy = true
	door.BashAt = nil
	local alpha = Instance.new("NumberValue")
	alpha.Name = "DoorSwing"
	alpha.Value = if wantOpen then 0 else 1
	alpha.Parent = door.Model
	alpha.Changed:Connect(function(v: number)
		pose(door, v)
	end)
	local info =
		TweenInfo.new(Config.Door.SwingSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local tween = TweenService:Create(alpha, info, { Value = if wantOpen then 1 else 0 })
	play(door.Leaf, bash == true)
	tween:Play()
	tween.Completed:Once(function()
		pose(door, if wantOpen then 1 else 0)
		alpha:Destroy()
		door.Open = wantOpen
		door.Busy = false
		door.Leaf:SetAttribute("ZE_Open", wantOpen)
		local pp = door.Leaf:FindFirstChildOfClass("ProximityPrompt")
		if pp then
			pp.ActionText = if wantOpen then "Close" else "Open"
		end
	end)
end

function DoorService.toggle(model: Model)
	local door = ensure(model)
	if not door then
		return
	end
	DoorService.setOpen(model, not door.Open, false)
end

function DoorService.isOpen(model: Model): boolean
	local door = doors[model]
	if door then
		return door.Open
	end
	local leaf = model:FindFirstChild("DoorLeaf")
	return leaf ~= nil and leaf:GetAttribute("ZE_Open") == true
end

-- Called by zombie AI when a walker is stuck or pathing into a building.
-- Starts a bash timer on the nearest closed door; opens it once the delay elapses.
function DoorService.bashNear(position: Vector3, now: number): boolean
	local best: Door? = nil
	local bestD = Config.world(Config.Door.PromptDistance + 2)
	for _, door in doors do
		if not door.Open and not door.Busy then
			local d = (door.Leaf.Position - position).Magnitude
			if d < bestD then
				best = door
				bestD = d
			end
		end
	end
	if not best then
		return false
	end
	if best.BashAt == nil then
		best.BashAt = now
		return true
	end
	if now - best.BashAt >= Config.Door.BashDelay then
		DoorService.setOpen(best.Model, true, true)
		return true
	end
	return true
end

function DoorService.start()
	if hooked then
		return
	end
	hooked = true
	Util.bindTag(Config.Tags.Door, function(inst: Instance)
		if not inst:IsA("Model") then
			return
		end
		local model = inst
		local door = ensure(model)
		if not door then
			return
		end
		local pp = door.Leaf:FindFirstChildOfClass("ProximityPrompt")
		if pp then
			pp.Triggered:Connect(function(player: Player)
				if
					not Util.playerNear(
						player,
						door.Leaf,
						Config.world(Config.Door.PromptDistance + 2)
					)
				then
					return
				end
				DoorService.toggle(model)
			end)
		end
	end, function(inst: Instance)
		if inst:IsA("Model") then
			doors[inst] = nil
		end
	end)
end

function DoorService.reset()
	doors = {}
end

return DoorService
