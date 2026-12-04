--!strict
-- Clones a user-supplied foliage pack into forest/park zones, and also installs
-- trunk barriers on tall foliage already sitting in Workspace (hand-placed packs).
-- Looks in ReplicatedStorage.Assets.Foliage and ServerStorage.Assets.Foliage.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local FoliagePlan = require(ReplicatedStorage.Shared.FoliagePlan)
local Util = require(ReplicatedStorage.Shared.Util)

local FoliageService = {}

local COLLIDER_NAME = "TrunkCollider"
local hinted = false
local processed: { [Model]: boolean } = {}

local function hintOnce()
	if hinted then
		return
	end
	hinted = true
	print(
		"[ZE] No foliage pack found. Drop tree Models in ReplicatedStorage.Assets.Foliage (Trees / Bushes subfolders) or ServerStorage.Assets.Foliage, then save the place. See START-HERE.md."
	)
end

local function hasOwnParts(model: Model): boolean
	for _, ch in model:GetChildren() do
		if ch:IsA("BasePart") then
			return true
		end
	end
	return false
end

-- A pack is often Folder > PackModel > Tree1, Tree2. If the container has no parts
-- of its own, use the child trees. If a tree has its own trunk part plus a Branches
-- sub-model, keep the parent as one unit.
local function unitsOf(model: Model): { Model }
	local childModels: { Model } = {}
	for _, ch in model:GetChildren() do
		if ch:IsA("Model") then
			table.insert(childModels, ch)
		end
	end
	if #childModels == 0 then
		return { model }
	end
	if hasOwnParts(model) then
		return { model }
	end
	local out: { Model } = {}
	for _, ch in childModels do
		for _, u in unitsOf(ch) do
			table.insert(out, u)
		end
	end
	if #out == 0 then
		return { model }
	end
	return out
end

local function collectUnits(root: Instance, list: { Model })
	if root:IsA("Model") then
		for _, u in unitsOf(root) do
			table.insert(list, u)
		end
		return
	end
	for _, ch in root:GetChildren() do
		if ch:IsA("Model") then
			for _, u in unitsOf(ch) do
				table.insert(list, u)
			end
		elseif ch:IsA("Folder") then
			collectUnits(ch, list)
		end
	end
end

local function collectFrom(root: Instance?, trees: { Model }, bushes: { Model })
	if not root then
		return
	end
	local treeFolders: { Instance } = {}
	local bushFolders: { Instance } = {}
	local function findNamed(inst: Instance)
		local n = string.lower(inst.Name)
		if inst ~= root and (inst:IsA("Folder") or inst:IsA("Model")) then
			if n == "trees" or n == "tree" then
				table.insert(treeFolders, inst)
			elseif n == "bushes" or n == "bush" or n == "shrubs" or n == "shrub" then
				table.insert(bushFolders, inst)
			end
		end
		for _, ch in inst:GetChildren() do
			findNamed(ch)
		end
	end
	findNamed(root)
	if #treeFolders > 0 or #bushFolders > 0 then
		for _, folder in treeFolders do
			collectUnits(folder, trees)
		end
		for _, folder in bushFolders do
			collectUnits(folder, bushes)
		end
		return
	end
	collectUnits(root, trees)
end

local function templates(): ({ Model }, { Model }, { [string]: boolean })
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
	local names: { [string]: boolean } = {}
	for _, m in trees do
		names[m.Name] = true
	end
	for _, m in bushes do
		names[m.Name] = true
	end
	return trees, bushes, names
end

local function pick(list: { Model }, rand: () -> number): Model
	return list[math.clamp(math.ceil(rand() * #list), 1, #list)]
end

local function stripVisualCollision(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			if FoliagePlan.isTrunkColliderPart(d.Name, d:GetAttribute("ZE_TrunkCollider")) then
				-- Never let a later (or re-run) visual pass disable the barrier.
				d.Anchored = true
				d.CanCollide = true
				d.CanQuery = true
				d.CanTouch = false
			else
				-- Pack meshes often use Box/Hull collision on the crown. CollisionFidelity
				-- can't be changed at runtime, so visual parts are non-collidable.
				d.Anchored = true
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
			end
		end
	end
	pcall(function()
		(model :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
end

local function readNumberAttr(model: Model, name: string, positiveOnly: boolean): number?
	local raw = model:GetAttribute(name)
	if type(raw) == "number" and raw == raw then
		if positiveOnly and raw <= 0 then
			return nil
		end
		return raw
	end
	return nil
end

local function readOverride(model: Model): number?
	return readNumberAttr(model, Config.Foliage.TrunkAttribute, true)
end

local function worldOffset(model: Model, scale: number): (number, number)
	local cfg = Config.Foliage
	local ox = (readNumberAttr(model, cfg.TrunkOffsetXAttribute, false) or 0) * scale
	local oz = (readNumberAttr(model, cfg.TrunkOffsetZAttribute, false) or 0) * scale
	if ox == 0 and oz == 0 then
		return 0, 0
	end
	local world = model:GetPivot():VectorToWorldSpace(Vector3.new(ox, 0, oz))
	return world.X, world.Z
end

local function detectTrunk(
	model: Model,
	bboxSize: Vector3
): (number?, number?, BasePart?, { FoliagePlan.Point })
	local named: { BasePart } = {}
	local points: { FoliagePlan.Point } = {}
	local crown = math.min(bboxSize.X, bboxSize.Z)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= COLLIDER_NAME then
			if FoliagePlan.isTrunkName(d.Name) then
				table.insert(named, d)
			end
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

-- Anchored Block in the Default collision group, sitting on the ground hit.
-- A Block avoids Cylinder axis mistakes and is reliable against players.
local function isFoliageObstacle(inst: Instance): boolean
	if
		inst.Name == COLLIDER_NAME
		or inst.Name == "ColliderTest"
		or inst:GetAttribute("ZE_TrunkCollider") == true
	then
		return true
	end
	local cur: Instance? = inst
	while cur and cur ~= Workspace do
		if cur:IsA("Model") then
			local m = cur :: Model
			if
				processed[m]
				or m:FindFirstChild(COLLIDER_NAME)
				or FoliagePlan.isFoliageName(m.Name)
			then
				return true
			end
		elseif cur:IsA("Folder") and string.lower(cur.Name) == "foliage" then
			return true
		end
		cur = cur.Parent
	end
	return false
end

-- Skip already-processed trees, other foliage, and colliders so the ground
-- point is real terrain, not a canopy or a neighbouring TrunkCollider.
local function groundAt(x: number, z: number, ignore: { Instance }): Vector3?
	local list: { Instance } = {}
	for _, inst in ignore do
		table.insert(list, inst)
	end
	local top = Config.world(Config.Foliage.GroundRayHeight)
	local bottom = top - Config.world(Config.Foliage.GroundRayDepth)
	local y = top
	for _ = 1, 12 do
		if y <= bottom + 0.5 then
			return nil
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = list
		local hit = Workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, bottom - y, 0), params)
		if not hit then
			return nil
		end
		local inst = hit.Instance
		if isFoliageObstacle(inst) then
			local skip: Instance = inst:FindFirstAncestorOfClass("Model") or inst
			table.insert(list, skip)
		elseif
			hit.Normal.Y < 0.7
			or inst.Name == "Window"
			or inst.Name == "DoorLeaf"
			or inst.Name == "Lintel"
		then
			table.insert(list, inst)
			y = hit.Position.Y - 0.05
		else
			return hit.Position
		end
	end
	return nil
end

local function clearColliders(model: Model)
	for _, d in model:GetChildren() do
		if
			d:IsA("BasePart")
			and (d.Name == COLLIDER_NAME or d:GetAttribute("ZE_TrunkCollider") == true)
		then
			d:Destroy()
		end
	end
end

-- After ScaleTo/PivotTo (or on an already-placed Workspace tree): horizontal
-- rays against the tree's own parts at 1/3/5 studs. Visuals have CanQuery=false
-- (and CanCollide=false); docs say spatial queries never include CanQuery=false
-- parts, so we flip CanQuery on for the probes only. Rays use the part's
-- CollisionFidelity (Box/Hull/Default), not the rendered triangles.
local function measureSilhouette(
	model: Model,
	ground: Vector3,
	guessX: number,
	guessZ: number
): (number?, number?, number?)
	local cfg = Config.Foliage
	local _cf, bboxSize = model:GetBoundingBox()
	local reach = math.max(cfg.TrunkProbeReach, math.max(bboxSize.X, bboxSize.Z) / 2 + 4)
	local saved: { [BasePart]: boolean } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= COLLIDER_NAME then
			saved[d] = d.CanQuery
			d.CanQuery = true
		end
	end
	local hits: { FoliagePlan.Point } = {}
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { model }
	local dirs = cfg.TrunkProbeDirections
	if type(dirs) ~= "number" or dirs < 4 then
		dirs = 8
	end
	local heights = cfg.TrunkProbeHeights
	if type(heights) ~= "table" then
		heights = { 1, 3, 5 }
	end
	for _, hy in heights do
		local y = ground.Y + hy
		for i = 1, dirs do
			local ang = ((i - 1) / dirs) * math.pi * 2
			local ox, oz = math.cos(ang), math.sin(ang)
			local origin = Vector3.new(guessX + ox * reach, y, guessZ + oz * reach)
			local dir = Vector3.new(-ox * reach * 2, 0, -oz * reach * 2)
			local hit = Workspace:Raycast(origin, dir, params)
			if hit and hit.Instance.Name ~= COLLIDER_NAME then
				table.insert(hits, { X = hit.Position.X, Y = hit.Position.Y, Z = hit.Position.Z })
			end
		end
	end
	for part, query in saved do
		if part.Parent then
			part.CanQuery = query
		end
	end
	if #hits < cfg.TrunkProbeMinHits then
		return nil, nil, nil
	end
	return FoliagePlan.trunkFromHits(hits)
end

local radii: { number } = {}

local function resetRadii()
	table.clear(radii)
end

local function rememberRadius(radius: number)
	table.insert(radii, radius)
end

local function printRadiusSummary()
	if #radii == 0 then
		print("[ZE] Foliage collider sizes: min/avg/max radius n/a (none)")
		return
	end
	local mn, mx, sum = math.huge, 0, 0
	for _, r in radii do
		mn = math.min(mn, r)
		mx = math.max(mx, r)
		sum += r
	end
	print(
		("[ZE] Foliage collider sizes: min/avg/max radius %.2f / %.2f / %.2f"):format(
			mn,
			sum / #radii,
			mx
		)
	)
end

-- Re-assert after every placement pass in case a descendant loop or pack
-- script flipped CanCollide back to false.
local function assertColliders(root: Instance)
	for _, d in root:GetDescendants() do
		if
			d:IsA("BasePart")
			and FoliagePlan.isTrunkColliderPart(d.Name, d:GetAttribute("ZE_TrunkCollider"))
		then
			d.Anchored = true
			d.CanCollide = true
			d.CanQuery = true
			d.CanTouch = false
			pcall(function()
				d.CollisionGroup = "Default"
			end)
		end
	end
end

local function addTrunkCollider(model: Model, ground: Vector3, scale: number): boolean
	clearColliders(model)
	local cfg = Config.Foliage
	local bboxCf, bboxSize = model:GetBoundingBox()
	local _diameter, _trunkH, trunkPart, _points = detectTrunk(model, bboxSize)
	local offX, offZ = worldOffset(model, scale)
	local trunkX: number? = nil
	local trunkZ: number? = nil
	if trunkPart then
		trunkX = trunkPart.Position.X
		trunkZ = trunkPart.Position.Z
	end
	local x, z =
		FoliagePlan.trunkCenter(bboxCf.Position.X, bboxCf.Position.Z, trunkX, trunkZ, offX, offZ)
	local base = FoliagePlan.trunkRadius({
		Override = readOverride(model),
		Scale = scale,
		BBoxX = bboxSize.X,
		BBoxZ = bboxSize.Z,
		Fraction = cfg.TrunkFraction,
		RadiusMin = cfg.TrunkRadiusMin,
		RadiusMax = cfg.TrunkRadiusMax,
	})
	-- Probe is optional refinement only: larger radius, never smaller, never a new centre.
	local _mx, _mz, measured = measureSilhouette(model, ground, x, z)
	local radius = FoliagePlan.refineRadius(base, measured, cfg.TrunkRadiusMax)
	local bottomY, topY, height =
		FoliagePlan.trunkSpan(ground.Y, bboxSize.Y, cfg.TrunkSink, cfg.TrunkHeightMax)
	local col = Instance.new("Part")
	col.Name = COLLIDER_NAME
	-- Block, not Cylinder: a Roblox Cylinder's axis is X, and a missed 90° rotation
	-- would lay the barrier on its side so a player could walk under it.
	col.Shape = Enum.PartType.Block
	col.Size = Vector3.new(radius * 2, height, radius * 2)
	col.CFrame = CFrame.new(x, bottomY + height / 2, z)
	col.Anchored = true
	col.Massless = false
	col.CanCollide = true
	col.CanQuery = true
	col.CanTouch = false
	col.CastShadow = false
	col.Transparency = if cfg.DebugColliders then 0.5 else 1
	col.Material = Enum.Material.SmoothPlastic
	col.Color = Color3.fromRGB(80, 70, 60)
	col:SetAttribute("ZE_TrunkCollider", true)
	pcall(function()
		col.CollisionGroup = "Default"
	end)
	col.Parent = model
	-- A later strip or a pack script must not be able to disable this. Re-assert
	-- after parenting, and skip this part in stripVisualCollision.
	col.Anchored = true
	col.CanCollide = true
	col.CanQuery = true
	pcall(function()
		col.CollisionGroup = "Default"
	end)
	rememberRadius(radius)
	local pivot = model:GetPivot().Position
	if cfg.DebugColliders then
		print(
			("[ZE] Foliage debug: %s radius=%.2f centerOffset=(%.2f, %.2f) bottomY=%.2f topY=%.2f bbox=%.1fx%.1fx%.1f%s"):format(
				model:GetFullName(),
				radius,
				x - pivot.X,
				z - pivot.Z,
				bottomY,
				topY,
				bboxSize.X,
				bboxSize.Y,
				bboxSize.Z,
				if measured and measured > base then " (probe enlarged)" else ""
			)
		)
	end
	if col.Parent ~= model or not col.CanCollide or not col.Anchored then
		warn(
			("[ZE] Foliage: collider failed on %s (parented=%s canCollide=%s anchored=%s)"):format(
				model:GetFullName(),
				tostring(col.Parent == model),
				tostring(col.CanCollide),
				tostring(col.Anchored)
			)
		)
		return false
	end
	processed[model] = true
	return true
end

local function plant(
	model: Model,
	hit: Vector3,
	yaw: number,
	scale: number,
	tiltX: number,
	tiltZ: number
)
	local s = math.clamp(scale, 0.2, 4)
	if math.abs(s - 1) > 0.01 then
		model:ScaleTo(s)
	end
	-- Rotate first (yaw + a slight lean), then snap the post-rotation bbox to the ground
	-- so a tilted tree does not float or bury its collider.
	model:PivotTo(CFrame.new(hit.X, hit.Y, hit.Z) * CFrame.Angles(tiltX, yaw, tiltZ))
	local bboxCf, bboxSize = model:GetBoundingBox()
	local pivot = model:GetPivot()
	local bottomY = bboxCf.Position.Y - bboxSize.Y / 2
	model:PivotTo(pivot + Vector3.new(0, hit.Y - bottomY, 0))
end

local function alreadyHasCollider(model: Model): boolean
	if processed[model] then
		return true
	end
	return false
end

local function ancestorHasCollider(model: Model): boolean
	local cur: Instance? = model.Parent
	while cur and cur ~= Workspace do
		if cur:IsA("Model") then
			local m = cur :: Model
			if processed[m] or m:FindFirstChild(COLLIDER_NAME) then
				return true
			end
		end
		cur = cur.Parent
	end
	return false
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
): (number, number)
	local placed, colliders = 0, 0
	for i, p in points do
		local worldX = origin.X + Config.world(p.X)
		local worldZ = origin.Z + Config.world(p.Z)
		local hit = groundAt(worldX, worldZ, ignore)
		if hit then
			local template = pick(models, rand)
			local clone = template:Clone()
			clone.Name = kind .. i
			stripVisualCollision(clone)
			clone.Parent = parent
			local lo, hi = FoliagePlan.scaleRange(
				scaleMin,
				scaleMax,
				readNumberAttr(template, Config.Foliage.ScaleMinAttribute, true),
				readNumberAttr(template, Config.Foliage.ScaleMaxAttribute, true)
			)
			local scale = FoliagePlan.scaleBetween(lo, hi, rand(), rand())
			local yaw = rand() * math.pi * 2
			local tiltX, tiltZ = FoliagePlan.tiltRadians(rand(), rand(), Config.Foliage.TiltMax)
			plant(clone, hit, yaw, scale, tiltX, tiltZ)
			local _cf, size = clone:GetBoundingBox()
			local asTree = kind == "Tree"
				or FoliagePlan.isTreeHeight(size.Y, Config.Foliage.TreeMinHeight)
			if asTree then
				local ok, added = pcall(addTrunkCollider, clone, hit, scale)
				if ok and added then
					colliders += 1
				elseif not ok then
					warn("[ZE] Foliage: collider failed on", clone:GetFullName(), added)
				end
			end
			placed += 1
		end
	end
	return placed, colliders
end

local function hasZeTag(inst: Instance): boolean
	for _, raw in Config.Tags do
		local tag = raw :: string
		if inst:HasTag(tag) then
			return true
		end
	end
	for _, d in inst:GetDescendants() do
		for _, raw in Config.Tags do
			local tag = raw :: string
			if d:HasTag(tag) then
				return true
			end
		end
	end
	return false
end

local function ancestorProtected(inst: Instance): boolean
	local cur: Instance? = inst
	while cur and cur ~= Workspace do
		if cur:IsA("Model") and cur:FindFirstChildOfClass("Humanoid") then
			return true
		end
		-- Greybox containers we must not touch. Do not treat the Raid/Lobby
		-- root models as protected — pack trees may be parented under them.
		local n = string.lower(cur.Name)
		if n == "houses" or n == "blocks" or n == "extracts" or n == "spawns" then
			return true
		end
		cur = cur.Parent
	end
	return false
end

local function inFoliageFolder(inst: Instance): boolean
	local cur: Instance? = inst
	while cur and cur ~= Workspace do
		if FoliagePlan.isFoliageFolderName(cur.Name) then
			return true
		end
		cur = cur.Parent
	end
	return false
end

local function isCharacter(model: Model): boolean
	if model:FindFirstChildOfClass("Humanoid") then
		return true
	end
	if Players:GetPlayerFromCharacter(model) then
		return true
	end
	return false
end

-- Buildings Luke placed by hand (Workspace.Layout.*) are never trees.
local function inLayout(inst: Instance): boolean
	local layout = Workspace:FindFirstChild("Layout")
	return layout ~= nil and inst:IsDescendantOf(layout)
end

local function isProtectedModel(model: Model): boolean
	if inLayout(model) then
		return true
	end
	local cur: Instance? = model
	while cur and cur ~= Workspace do
		if cur:GetAttribute("ZE_Building") == true then
			return true
		end
		cur = cur.Parent
	end
	if FoliagePlan.isProtectedName(model.Name) then
		return true
	end
	if isCharacter(model) then
		return true
	end
	if hasZeTag(model) then
		return true
	end
	if ancestorProtected(model) then
		return true
	end
	return false
end

local function hasMeshPart(model: Model): boolean
	for _, d in model:GetDescendants() do
		if d:IsA("MeshPart") or d:IsA("UnionOperation") then
			return true
		end
	end
	return false
end

local function hasCollidablePart(model: Model): boolean
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.CanCollide and d.Name ~= COLLIDER_NAME then
			return true
		end
	end
	return false
end

local function shouldProcessWorkspace(model: Model, packNames: { [string]: boolean }): boolean
	if alreadyHasCollider(model) or ancestorHasCollider(model) or isProtectedModel(model) then
		return false
	end
	-- Our own clones live in a Foliage folder we created; skip if already processed,
	-- but unprocessed pack trees in a Workspace Foliage/Trees folder should be kept.
	if inFoliageFolder(model) or FoliagePlan.isFoliageName(model.Name) or packNames[model.Name] then
		return true
	end
	if not hasMeshPart(model) then
		return false
	end
	local ok, _cf, size = pcall(function()
		return model:GetBoundingBox()
	end)
	if not ok or typeof(size) ~= "Vector3" then
		return false
	end
	local minH = Config.Foliage.TreeMinHeight
	if FoliagePlan.looksLikeTree(size.X, size.Y, size.Z, minH) and hasCollidablePart(model) then
		return true
	end
	-- Walk-through decoration: tall foliage-named already handled; tall mesh with no
	-- collision still counts if it looks like a tree.
	if
		FoliagePlan.looksLikeTree(size.X, size.Y, size.Z, minH)
		and FoliagePlan.isFoliageName(model.Name)
	then
		return true
	end
	return false
end

function FoliageService.processWorkspace(packNames: { [string]: boolean }?): number
	local names = packNames or {}
	local count = 0
	local seen: { [Model]: boolean } = {}
	local function consider(model: Model)
		if seen[model] then
			return
		end
		seen[model] = true
		-- Flatten nested pack models sitting in the world.
		local units = unitsOf(model)
		if #units == 1 and units[1] == model then
			if not shouldProcessWorkspace(model, names) then
				return
			end
			local bboxCf, bboxSize = model:GetBoundingBox()
			local gx, gz = bboxCf.Position.X, bboxCf.Position.Z
			local hit = groundAt(gx, gz, { model })
			local ground = hit or Vector3.new(gx, bboxCf.Position.Y - bboxSize.Y / 2, gz)
			stripVisualCollision(model)
			local ok, added = pcall(addTrunkCollider, model, ground, 1)
			if ok and added then
				count += 1
			elseif not ok then
				warn("[ZE] Foliage: collider failed on", model:GetFullName(), added)
			end
			return
		end
		for _, u in units do
			consider(u)
		end
	end
	for _, inst in Workspace:GetDescendants() do
		if inst:IsA("Model") then
			consider(inst)
		end
	end
	return count
end

local function addVerifier(parent: Instance, origin: Vector3)
	local x = origin.X + Config.world(18)
	local z = origin.Z + Config.world(-18)
	local hit = groundAt(x, z, { parent })
	local y = if hit then hit.Y else origin.Y
	local col = Instance.new("Part")
	col.Name = "ColliderTest"
	col.Shape = Enum.PartType.Block
	col.Size = Vector3.new(2, 12, 2)
	col.CFrame = CFrame.new(x, y + 6, z)
	col.Anchored = true
	col.CanCollide = true
	col.CanQuery = true
	col.CanTouch = false
	col.CastShadow = false
	col.Transparency = 0.25
	col.Color = Color3.fromRGB(220, 120, 40)
	col.Material = Enum.Material.SmoothPlastic
	pcall(function()
		col.CollisionGroup = "Default"
	end)
	col:SetAttribute("ZE_TrunkCollider", true)
	col.Parent = parent
	Util.billboard(col, "COLLIDER TEST  ·  walk into this", Vector3.new(0, 8, 0))
end

local function run(
	parent: Instance,
	origin: Vector3,
	seed: string,
	zones: { FoliagePlan.Rect },
	blockers: FoliagePlan.Blockers,
	treeBudget: number,
	bushBudget: number,
	withVerifier: boolean
)
	resetRadii()
	local trees, bushes, packNames = templates()
	local nTrees, nBushes, nColliders = 0, 0, 0
	if #trees == 0 and #bushes == 0 then
		hintOnce()
	else
		local folder = Instance.new("Folder")
		folder.Name = "Foliage"
		folder.Parent = parent
		local ignore: { Instance } = { folder }
		local rand = FoliagePlan.rng(FoliagePlan.hash(seed))
		local cfg = Config.Foliage
		if #trees > 0 then
			local pts = FoliagePlan.sample(zones, blockers, cfg.TreeSpacing, treeBudget, rand)
			local placed, cols = placeKind(
				folder,
				"Tree",
				pts,
				trees,
				origin,
				rand,
				cfg.ScaleMin,
				cfg.ScaleMax,
				ignore
			)
			nTrees = placed
			nColliders += cols
		end
		if #bushes > 0 then
			local pts = FoliagePlan.sample(zones, blockers, cfg.BushSpacing, bushBudget, rand)
			local placed, cols = placeKind(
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
			nBushes = placed
			nColliders += cols
		end
	end
	if withVerifier then
		addVerifier(parent, origin)
	end
	local nWorkspace = FoliageService.processWorkspace(packNames)
	nColliders += nWorkspace
	assertColliders(parent)
	print(
		("[ZE] Foliage: placed %d trees, %d colliders, %d bushes; workspace trees processed %d"):format(
			nTrees,
			nColliders,
			nBushes,
			nWorkspace
		)
	)
	printRadiusSummary()
end

function FoliageService.placeLobby(parent: Instance)
	-- Never scatter new trees in the lobby; still barrier any pack trees already there.
	resetRadii()
	local nWorkspace = FoliageService.processWorkspace()
	assertColliders(parent)
	print(
		("[ZE] Foliage: placed 0 trees, %d colliders, 0 bushes; workspace trees processed %d"):format(
			nWorkspace,
			nWorkspace
		)
	)
	printRadiusSummary()
end

-- `houses` (authored studs) replaces the greybox house list when Luke's buildings were placed.
function FoliageService.placeRaid(
	parent: Instance,
	origin: Vector3,
	raidId: string,
	houses: { FoliagePlan.Box }?
)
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
			cfg.ExcludeSpawn,
			houses
		),
		cfg.MaxTrees,
		cfg.MaxBushes,
		true
	)
end

return FoliageService
