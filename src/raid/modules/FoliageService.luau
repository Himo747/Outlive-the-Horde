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
			-- Pack meshes often use Box/Hull collision on the crown, and some packs
			-- ship a huge invisible bounding part. CollisionFidelity can't be changed
			-- at runtime (TriangleMeshPart is plugin-security / not scriptable live),
			-- so every visual part is made non-collidable. Trees get a cylinder later.
			d.Anchored = true
			d.Massless = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	pcall(function()
		(model :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
end

local function readOverride(model: Model): number?
	local raw = model:GetAttribute(Config.Foliage.TrunkAttribute)
	if type(raw) == "number" and raw == raw and raw > 0 then
		return raw
	end
	return nil
end

-- World-space diameter and length of a named trunk, or of a clearly-narrow base part.
-- Returns the best trunk part (for XZ) plus every non-hull part (for the lowest-band centroid).
local function detectTrunk(
	model: Model,
	bboxSize: Vector3
): (number?, number?, BasePart?, { FoliagePlan.Point })
	local named: { BasePart } = {}
	local points: { FoliagePlan.Point } = {}
	local crown = math.min(bboxSize.X, bboxSize.Z)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "TrunkCollider" then
			if FoliagePlan.isTrunkName(d.Name) then
				table.insert(named, d)
			end
			-- Skip full-tree hulls / crown meshes so they don't pull the centroid off the trunk.
			local span, _length = FoliagePlan.partSpan(d.Size.X, d.Size.Y, d.Size.Z)
			if span <= crown * 0.5 or FoliagePlan.isTrunkName(d.Name) then
				table.insert(points, { X = d.Position.X, Y = d.Position.Y, Z = d.Position.Z })
			end
		end
	end
	if #named > 0 then
		local diameter = math.huge
		local height = 0
		local part = named[1]
		local lowestY = math.huge
		for _, p in named do
			local dia, len = FoliagePlan.partSpan(p.Size.X, p.Size.Y, p.Size.Z)
			diameter = math.min(diameter, dia)
			height = math.max(height, len)
			if p.Position.Y < lowestY then
				lowestY = p.Position.Y
				part = p
			end
		end
		return diameter, height, part, points
	end
	return nil, nil, nil, points
end

-- Invisible anchored cylinder from the ground hit up the trunk. Walk/pathfinding/bullets
-- hit this; leaves do not. XZ is the named trunk or the lowest-parts centroid, not the crown.
local function addTrunkCollider(model: Model, ground: Vector3, scale: number)
	local cfg = Config.Foliage
	local bboxCf, bboxSize = model:GetBoundingBox()
	local diameter, trunkH, trunkPart, points = detectTrunk(model, bboxSize)
	local radius = FoliagePlan.trunkRadius({
		Override = readOverride(model),
		Scale = scale,
		BBoxX = bboxSize.X,
		BBoxZ = bboxSize.Z,
		TrunkDiameter = diameter,
		RadiusScale = cfg.TrunkRadiusScale,
		RadiusMin = cfg.TrunkRadiusMin,
		RadiusMax = cfg.TrunkRadiusMax,
	})
	local cap = math.max(cfg.TrunkHeightMax, cfg.TrunkHeightMin)
	local height = FoliagePlan.trunkHeight(bboxSize.Y, trunkH, cfg.TrunkHeightMin, cap)
	local bottomY = bboxCf.Position.Y - bboxSize.Y / 2
	local band = math.max(2, bboxSize.Y * 0.2)
	local x, z = ground.X, ground.Z
	if trunkPart then
		x = trunkPart.Position.X
		z = trunkPart.Position.Z
	else
		local cx, cz = FoliagePlan.lowestCentroid(points, bottomY, band)
		if cx ~= nil and cz ~= nil then
			x, z = cx, cz
		end
	end
	local col = Instance.new("Part")
	col.Name = "TrunkCollider"
	col.Shape = Enum.PartType.Cylinder
	col.Anchored = true
	col.Massless = true
	col.CanCollide = true
	col.CanQuery = true
	col.CanTouch = false
	col.CastShadow = false
	col.Transparency = if cfg.DebugColliders then 0.5 else 1
	col.Material = Enum.Material.SmoothPlastic
	col.Color = Color3.fromRGB(80, 70, 60)
	-- A Roblox cylinder is aligned to the X axis: Size.X is length, Y/Z are diameter.
	col.Size = Vector3.new(height, radius * 2, radius * 2)
	-- Sit on the ground raycast hit, not the pivot or bbox centre (those float on tall trees).
	col.CFrame = CFrame.new(x, ground.Y + height / 2, z) * CFrame.Angles(0, 0, math.pi / 2)
	col.Parent = model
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
			-- Folder name is a hint; anything taller than TreeMinHeight is a tree.
			-- Tall pines dumped in Bushes (or a mixed pack folder) used to get no collider.
			local _cf, size = clone:GetBoundingBox()
			local asTree = kind == "Tree"
				or FoliagePlan.isTreeHeight(size.Y, Config.Foliage.TreeMinHeight)
			if asTree then
				addTrunkCollider(clone, hit, scale)
			end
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
	if not Config.Foliage.PlaceInLobby then
		return
	end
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
