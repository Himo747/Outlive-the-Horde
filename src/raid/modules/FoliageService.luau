--!strict
-- Clones a user-supplied foliage pack into forest/park zones. Looks in
-- ReplicatedStorage.Assets.Foliage and ServerStorage.Assets.Foliage (Trees / Bushes).
-- If the pack is missing or empty, places nothing and prints one hint.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local FoliagePlan = require(ReplicatedStorage.Shared.FoliagePlan)

local FoliageService = {}

local hinted = false

local function hintOnce()
	if hinted then
		return
	end
	hinted = true
	print(
		"[ZE] No foliage pack found. Drop tree Models in ReplicatedStorage.Assets.Foliage (Trees / Bushes subfolders) or ServerStorage.Assets.Foliage, then save the place. See START-HERE.md."
	)
end

local function collectFrom(root: Instance?, trees: { Model }, bushes: { Model })
	if not root then
		return
	end
	local function take(folder: Instance, list: { Model })
		for _, ch in folder:GetDescendants() do
			if ch:IsA("Model") then
				-- Only take the outermost model (skip nested sub-models of a tree).
				local parent = ch.Parent
				if parent == folder or (parent and parent:IsA("Folder")) then
					table.insert(list, ch)
				end
			end
		end
	end
	local gotNamed = false
	for _, ch in root:GetChildren() do
		local name = string.lower(ch.Name)
		if name == "trees" or name == "tree" then
			take(ch, trees)
			gotNamed = true
		elseif name == "bushes" or name == "bush" or name == "shrubs" or name == "shrub" then
			take(ch, bushes)
			gotNamed = true
		end
	end
	if not gotNamed then
		for _, ch in root:GetChildren() do
			if ch:IsA("Model") then
				table.insert(trees, ch)
			elseif ch:IsA("Folder") then
				take(ch, trees)
			end
		end
	end
end

local function templates(): ({ Model }, { Model })
	local trees: { Model } = {}
	local bushes: { Model } = {}
	local rs = ReplicatedStorage:FindFirstChild("Assets")
	local rsFoliage = if rs
		then rs:FindFirstChild("Foliage")
		else ReplicatedStorage:FindFirstChild("Foliage")
	collectFrom(rsFoliage, trees, bushes)
	local ss = ServerStorage:FindFirstChild("Assets")
	local ssFoliage = if ss
		then ss:FindFirstChild("Foliage")
		else ServerStorage:FindFirstChild("Foliage")
	collectFrom(ssFoliage, trees, bushes)
	return trees, bushes
end

local function pick(list: { Model }, rand: () -> number): Model
	return list[math.clamp(math.ceil(rand() * #list), 1, #list)]
end

local function stripAndAnchor(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.Massless = true
		end
	end
	pcall(function()
		(model :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
end

-- Plant so the bounding-box bottom sits on the hit point, regardless of Pivot/PrimaryPart.
local function plant(model: Model, hit: Vector3, yaw: number, scale: number)
	local s = math.clamp(scale, 0.2, 4)
	if math.abs(s - 1) > 0.01 then
		model:ScaleTo(s)
	end
	local bboxCf, bboxSize = model:GetBoundingBox()
	local pivot = model:GetPivot()
	local bottomY = bboxCf.Position.Y - bboxSize.Y / 2
	local lift = pivot.Position.Y - bottomY
	model:PivotTo(CFrame.new(hit.X, hit.Y + lift, hit.Z) * CFrame.Angles(0, yaw, 0))
end

local function groundAt(x: number, z: number, ignore: { Instance }): Vector3?
	local height = Config.world(Config.Foliage.GroundRayHeight)
	local depth = Config.world(Config.Foliage.GroundRayDepth)
	local origin = Vector3.new(x, height, z)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(origin, Vector3.new(0, -depth, 0), params)
	if not hit then
		return nil
	end
	-- Skip walls, windows, and nearly vertical surfaces.
	if hit.Normal.Y < 0.7 then
		return nil
	end
	local inst = hit.Instance
	if inst.Name == "Window" or inst.Name == "DoorLeaf" or inst.Name == "Lintel" then
		return nil
	end
	return hit.Position
end

local function placeKind(
	parent: Instance,
	kind: string,
	points: { FoliagePlan.Vec },
	models: { Model },
	origin: Vector3,
	rand: () -> number,
	scaleMin: number,
	scaleMax: number,
	ignore: { Instance }
): number
	local placed = 0
	for i, p in points do
		local worldX = origin.X + Config.world(p.X)
		local worldZ = origin.Z + Config.world(p.Z)
		local hit = groundAt(worldX, worldZ, ignore)
		if hit then
			local clone = pick(models, rand):Clone()
			clone.Name = kind .. i
			stripAndAnchor(clone)
			clone.Parent = parent
			local scale = scaleMin + rand() * (scaleMax - scaleMin)
			local yaw = rand() * math.pi * 2
			plant(clone, hit, yaw, scale)
			placed += 1
		end
	end
	return placed
end

local function run(
	parent: Instance,
	origin: Vector3,
	seed: string,
	zones: { FoliagePlan.Rect },
	blockers: FoliagePlan.Blockers,
	treeBudget: number,
	bushBudget: number
)
	local trees, bushes = templates()
	if #trees == 0 and #bushes == 0 then
		hintOnce()
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "Foliage"
	folder.Parent = parent
	local ignore: { Instance } = { folder }
	local rand = FoliagePlan.rng(FoliagePlan.hash(seed))
	local cfg = Config.Foliage
	local nTrees, nBushes = 0, 0
	if #trees > 0 then
		local pts = FoliagePlan.sample(zones, blockers, cfg.TreeSpacing, treeBudget, rand)
		nTrees = placeKind(
			folder,
			"Tree",
			pts,
			trees,
			origin,
			rand,
			cfg.TreeScaleMin,
			cfg.TreeScaleMax,
			ignore
		)
	end
	if #bushes > 0 then
		local pts = FoliagePlan.sample(zones, blockers, cfg.BushSpacing, bushBudget, rand)
		nBushes = placeKind(
			folder,
			"Bush",
			pts,
			bushes,
			origin,
			rand,
			cfg.BushScaleMin,
			cfg.BushScaleMax,
			ignore
		)
	end
	print(("[ZE] foliage: placed %d tree(s), %d bush(es)"):format(nTrees, nBushes))
end

function FoliageService.placeLobby(parent: Instance)
	local cfg = Config.Foliage
	run(
		parent,
		Vector3.zero,
		"lobby",
		FoliagePlan.LobbyZones,
		FoliagePlan.lobbyBlockers(cfg.ExcludeBuilding, cfg.ExcludeLobbyPad),
		cfg.LobbyMaxTrees,
		cfg.LobbyMaxBushes
	)
end

function FoliageService.placeRaid(parent: Instance, origin: Vector3, raidId: string)
	local cfg = Config.Foliage
	run(
		parent,
		origin,
		"raid:" .. raidId,
		FoliagePlan.RaidZones,
		FoliagePlan.raidBlockers(
			cfg.ExcludeRoad,
			cfg.ExcludeBuilding,
			cfg.ExcludeExtract,
			cfg.ExcludeSpawn
		),
		cfg.MaxTrees,
		cfg.MaxBushes
	)
end

return FoliageService
