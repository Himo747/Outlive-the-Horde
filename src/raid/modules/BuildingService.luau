--!strict
-- Luke's building pack: finds "Lobby Building 1/2/3" and every "(interior)" Model under
-- ReplicatedStorage.Assets / ServerStorage.Assets (any subfolder except Foliage), places
-- clones (lobby: three around the courtyard; raid: along the cross roads), scans each raid
-- building's interior with raycasts, and fills it with loot crates scaled to floor area.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local BuildingPlan = require(ReplicatedStorage.Shared.BuildingPlan)
local Config = require(ReplicatedStorage.Shared.Config)
local FoliagePlan = require(ReplicatedStorage.Shared.FoliagePlan)
local RaidLayout = require(ReplicatedStorage.Shared.RaidLayout)

local BuildingService = {}

export type Found = { Lobby: { [number]: Model }, Interiors: { Model } }
export type Info = {
	Model: Model,
	Id: string,
	Size: Vector3, -- bbox size in the pivot's axes
	Off: Vector3, -- bbox centre relative to the pivot (pivot axes)
	Front: BuildingPlan.Side,
	FrontFromDoor: boolean,
	Upright: boolean,
}

-- ── Discovery ──

local function walk(inst: Instance, found: Found)
	for _, ch in inst:GetChildren() do
		if ch:IsA("Folder") and BuildingPlan.normName(ch.Name) == "foliage" then
			continue
		end
		if ch:IsA("Model") then
			local idx = BuildingPlan.lobbyIndex(ch.Name)
			if idx then
				if not found.Lobby[idx] then
					found.Lobby[idx] = ch
				end
				continue
			elseif BuildingPlan.isInterior(ch.Name) then
				table.insert(found.Interiors, ch)
				continue
			end
		end
		if ch:IsA("Folder") or ch:IsA("Model") then
			walk(ch, found)
		end
	end
end

function BuildingService.discover(label: string): Found
	local found: Found = { Lobby = {}, Interiors = {} }
	for _, svc in { ReplicatedStorage :: Instance, ServerStorage :: Instance } do
		local assets = svc:FindFirstChild("Assets")
		if assets then
			walk(assets, found)
		end
	end
	table.sort(found.Interiors, function(a, b)
		return a:GetFullName() < b:GetFullName()
	end)
	local names = {}
	for _, m in found.Interiors do
		table.insert(names, m.Name)
	end
	print(
		("[ZE] Buildings (%s): lobby 1=%s 2=%s 3=%s; %d interior model(s)%s"):format(
			label,
			if found.Lobby[1] then "yes" else "no",
			if found.Lobby[2] then "yes" else "no",
			if found.Lobby[3] then "yes" else "no",
			#found.Interiors,
			if #names > 0 then ": " .. table.concat(names, ", ") else ""
		)
	)
	return found
end

-- ── Measuring ──

function BuildingService.measure(model: Model, id: string): Info?
	local ok, cf, size = pcall(function()
		return model:GetBoundingBox()
	end)
	if not ok or size.X < 1 or size.Z < 1 then
		warn("[ZE] Buildings: " .. model:GetFullName() .. " has no parts to measure; skipped")
		return nil
	end
	local pivot = model:GetPivot()
	local off = pivot:PointToObjectSpace(cf.Position)
	local doors: { BuildingPlan.Point2 } = {}
	for _, d in model:GetDescendants() do
		local pos: Vector3? = nil
		if d:IsA("BasePart") and BuildingPlan.isDoorName(d.Name) then
			pos = d.Position
		elseif d:IsA("Model") and BuildingPlan.isDoorName(d.Name) then
			pos = d:GetPivot().Position
		end
		if pos then
			local l = pivot:PointToObjectSpace(pos) - off
			table.insert(doors, { X = l.X, Z = l.Z })
		end
	end
	local side: BuildingPlan.Side? = BuildingPlan.doorSide(doors, size.X / 2, size.Z / 2)
	local upright = pivot.UpVector.Y > 0.98
	if not upright then
		warn(
			"[ZE] Buildings: "
				.. model.Name
				.. "'s pivot is tilted; set its PrimaryPart/WorldPivot upright or it will be placed tilted"
		)
	end
	local front: BuildingPlan.Side = "-Z"
	if side then
		front = side
	end
	-- Studio override: a string attribute ZE_Front = "+X" | "-X" | "+Z" | "-Z" (door side).
	local attr = model:GetAttribute("ZE_Front")
	if attr == "+X" or attr == "-X" or attr == "+Z" or attr == "-Z" then
		front = attr :: BuildingPlan.Side
		side = front
	end
	return {
		Model = model,
		Id = id,
		Size = size,
		Off = off,
		Front = front,
		FrontFromDoor = side ~= nil,
		Upright = upright,
	}
end

-- Sample points (relative to the bbox centre, pivot axes) across every part's
-- footprint, so an L made of two big rectangles still leaves its notch empty.
local function footprintPoints(info: Info): { BuildingPlan.Point2 }
	local pivot = info.Model:GetPivot()
	local pts: { BuildingPlan.Point2 } = {}
	for _, d in info.Model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then
			local s = d.Size
			for _, fx in { -0.8, 0, 0.8 } do
				for _, fz in { -0.8, 0, 0.8 } do
					local w = d.CFrame:PointToWorldSpace(Vector3.new(s.X * fx / 2, 0, s.Z * fz / 2))
					local l = pivot:PointToObjectSpace(w) - info.Off
					table.insert(pts, { X = l.X, Z = l.Z })
				end
			end
		end
	end
	return pts
end

-- ── Placing ──

local function place(
	info: Info,
	x: number,
	z: number,
	yaw: number,
	groundY: number,
	parent: Instance
): Model
	local clone = info.Model:Clone()
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true -- pathfinding sees anchored collidable parts as obstacles
		end
	end
	clone:SetAttribute("ZE_Building", true)
	local target = CFrame.new(x, groundY, z)
		* CFrame.Angles(0, yaw, 0)
		* CFrame.new(-info.Off.X, 0, -info.Off.Z)
	clone:PivotTo(target)
	local cf, size = clone:GetBoundingBox()
	local bottom = cf.Position.Y - size.Y / 2
	clone:PivotTo(clone:GetPivot() + Vector3.new(0, groundY - bottom, 0))
	clone.Parent = parent
	return clone
end

-- Invisible volume used by LootService's "player is inside this house" check.
local function addInteriorVolume(clone: Model)
	local cf, size = clone:GetBoundingBox()
	local vol = Instance.new("Part")
	vol.Name = "InteriorVolume"
	vol.Anchored = true
	vol.CanCollide = false
	vol.CanQuery = false
	vol.CanTouch = false
	vol.CastShadow = false
	vol.Transparency = 1
	vol.Size = Vector3.new(math.max(1, size.X - 2), size.Y, math.max(1, size.Z - 2))
	vol.CFrame = cf
	vol.Parent = clone
end

-- ── Interior scan ──

type Wall = { DX: number, DZ: number, Dist: number }
export type Scan = {
	Cells: { BuildingPlan.Cell },
	Area: number,
	Walls: { [BuildingPlan.Cell]: Wall },
}

local function doorParts(clone: Model): { Vector3 }
	local out: { Vector3 } = {}
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") and BuildingPlan.isDoorName(d.Name) then
			table.insert(out, d.Position)
		end
	end
	return out
end

function BuildingService.scan(clone: Model): Scan
	local cfg = Config.Buildings
	local cf, size = clone:GetBoundingBox()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { clone }
	local step = math.max(1.5, cfg.ScanStep)
	local hx, hz = size.X / 2, size.Z / 2
	local topY = cf.Position.Y + size.Y / 2 + 1
	local doors = doorParts(clone)
	local right, look = cf.RightVector, cf.LookVector
	local dirs = {
		{ V = Vector3.new(right.X, 0, right.Z).Unit, Axis = "X", Sign = 1 },
		{ V = Vector3.new(-right.X, 0, -right.Z).Unit, Axis = "X", Sign = -1 },
		{ V = Vector3.new(-look.X, 0, -look.Z).Unit, Axis = "Z", Sign = 1 },
		{ V = Vector3.new(look.X, 0, look.Z).Unit, Axis = "Z", Sign = -1 },
	}
	type Raw = { I: number, J: number, LX: number, LZ: number, P: Vector3 }
	local raw: { Raw } = {}
	local heights: { [string]: { number } } = {}
	local ni = math.max(1, math.floor(size.X / step))
	local nj = math.max(1, math.floor(size.Z / step))
	for i = 1, ni do
		local lx = -hx + (i - 0.5) * (size.X / ni)
		for j = 1, nj do
			local lz = -hz + (j - 0.5) * (size.Z / nj)
			local p = cf:PointToWorldSpace(Vector3.new(lx, 0, lz))
			local origin = Vector3.new(p.X, topY, p.Z)
			local bottomY = cf.Position.Y - size.Y / 2 - 1
			local floors = 0
			for _ = 1, 16 do
				local len = origin.Y - bottomY
				if len <= 0.1 then
					break
				end
				local hit = Workspace:Raycast(origin, Vector3.new(0, -len, 0), params)
				if not hit then
					break
				end
				if hit.Normal.Y > 0.7 then
					local up = Workspace:Raycast(
						hit.Position + Vector3.new(0, 0.05, 0),
						Vector3.new(0, size.Y + 2, 0),
						params
					)
					if up and up.Distance >= cfg.MinClearance then
						table.insert(raw, { I = i, J = j, LX = lx, LZ = lz, P = hit.Position })
						local key = i .. "," .. j
						local list = heights[key] or {}
						table.insert(list, hit.Position.Y)
						heights[key] = list
						floors += 1
						if floors >= cfg.MaxFloors then
							break
						end
					end
				end
				-- Continue from just inside this surface; a ray that starts inside a part ignores it.
				origin = Vector3.new(p.X, hit.Position.Y - 0.05, p.Z)
			end
		end
	end
	local function near(i: number, j: number, y: number): boolean
		local list = heights[i .. "," .. j]
		if not list then
			return false
		end
		for _, h in list do
			if math.abs(h - y) < 0.4 then
				return true
			end
		end
		return false
	end
	local cells: { BuildingPlan.Cell } = {}
	local walls: { [BuildingPlan.Cell]: Wall } = {}
	local area = 0
	for _, r in raw do
		local y = r.P.Y
		local flat = 0
		for _, o in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			if near(r.I + o[1], r.J + o[2], y) then
				flat += 1
			end
		end
		if flat < 2 then
			continue -- stair treads, sills, odd ledges
		end
		area += (size.X / ni) * (size.Z / nj)
		-- Doorways / open gaps: a clear line out to the bbox edge at head height.
		local blockedByOpening = false
		local eye = Vector3.new(r.P.X, y + 3, r.P.Z)
		for _, d in dirs do
			local toEdge = if d.Axis == "X" then hx - d.Sign * r.LX else hz - d.Sign * r.LZ
			if toEdge < cfg.DoorClear then
				local hit = Workspace:Raycast(eye, d.V * (toEdge + 2), params)
				if not hit then
					blockedByOpening = true
					break
				end
			end
		end
		if not blockedByOpening then
			for _, dp in doors do
				if (Vector3.new(dp.X, y, dp.Z) - r.P).Magnitude < cfg.DoorClear then
					blockedByOpening = true
					break
				end
			end
		end
		if blockedByOpening then
			continue
		end
		local best: Wall? = nil
		local low = Vector3.new(r.P.X, y + 1, r.P.Z)
		for _, d in dirs do
			local hit = Workspace:Raycast(low, d.V * (step * 1.2), params)
			if hit and (best == nil or hit.Distance < best.Dist) then
				best = { DX = d.V.X, DZ = d.V.Z, Dist = hit.Distance }
			end
		end
		local cell: BuildingPlan.Cell = { X = r.P.X, Y = y, Z = r.P.Z, Wall = best ~= nil }
		table.insert(cells, cell)
		if best then
			walls[cell] = best
		end
	end
	return { Cells = cells, Area = area, Walls = walls }
end

-- ── Crates ──

local CRATE_ORDER = { "Crate", "Cabinet", "WeaponBox", "Safe" }
local CRATE_LOOK: { [string]: { Size: Vector3, Color: Color3, Material: Enum.Material } } = {
	Crate = {
		Size = Vector3.new(2.2, 1.4, 1.6),
		Color = Color3.fromRGB(80, 68, 50),
		Material = Enum.Material.WoodPlanks,
	},
	Cabinet = {
		Size = Vector3.new(3.2, 3.2, 1.0),
		Color = Color3.fromRGB(70, 64, 56),
		Material = Enum.Material.WoodPlanks,
	},
	WeaponBox = {
		Size = Vector3.new(3.0, 1.2, 1.2),
		Color = Color3.fromRGB(62, 70, 54),
		Material = Enum.Material.Metal,
	},
	Safe = {
		Size = Vector3.new(1.4, 1.6, 1.4),
		Color = Color3.fromRGB(50, 52, 56),
		Material = Enum.Material.Metal,
	},
}

local function crateFits(crate: BasePart, clone: Model): boolean
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Include
	op.FilterDescendantsInstances = { clone }
	return #Workspace:GetPartsInPart(crate, op) == 0
end

function BuildingService.fillCrates(clone: Model, scan: Scan, rand: () -> number): number
	local cfg = Config.Buildings
	local want =
		BuildingPlan.crateCount(scan.Area, cfg.AreaPerCrate, cfg.CratesMin, cfg.CratesMax, rand())
	if want <= 0 then
		return 0
	end
	local spots = BuildingPlan.pickSpots(scan.Cells, want * 4, cfg.CrateSpacing, 4, rand)
	local scale = Config.World.Scale
	local staging = clone.Parent or Workspace
	local placed = 0
	for _, cell in spots do
		if placed >= want then
			break
		end
		local kind = BuildingPlan.weightedPick(cfg.CrateKinds :: any, CRATE_ORDER, rand())
		local look = CRATE_LOOK[kind] or CRATE_LOOK.Crate
		local size = look.Size * scale
		local wall = scan.Walls[cell]
		local pos = Vector3.new(cell.X, cell.Y + size.Y / 2 + 0.05, cell.Z)
		local cf: CFrame
		if wall then
			local dir = Vector3.new(wall.DX, 0, wall.DZ)
			pos += dir * math.max(0, wall.Dist - size.Z / 2 - 0.15)
			cf = CFrame.lookAt(pos, pos - dir) -- back against the wall, front to the room
		else
			cf = CFrame.new(pos) * CFrame.Angles(0, rand() * math.pi * 2, 0)
		end
		local p = Instance.new("Part")
		p.Name = kind
		p.Anchored = true
		p.CanTouch = false
		p.Size = size
		p.CFrame = cf
		p.Color = look.Color
		p.Material = look.Material
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = staging -- must be in the world for GetPartsInPart
		if crateFits(p, clone) then
			p.Parent = clone
			p:AddTag(Config.Tags.Loot)
			p:SetAttribute("LootKind", kind)
			placed += 1
		else
			p:Destroy()
		end
	end
	return placed
end

-- ── Raid ──

local function raidBlockers(): BuildingPlan.Blockers
	local cfg = Config.Buildings
	local s = Config.World.Scale
	local boxes: { BuildingPlan.OBB } = {}
	for _, ex in RaidLayout.Extracts do
		table.insert(
			boxes,
			BuildingPlan.box(
				ex.X * s,
				ex.Z * s,
				ex.SX * s + cfg.ExtractMargin * 2,
				ex.SZ * s + cfg.ExtractMargin * 2,
				0
			)
		)
	end
	local circles: { BuildingPlan.Circle } = {}
	for _, sp in RaidLayout.Spawns do
		table.insert(circles, { X = sp.X * s, Z = sp.Z * s, R = cfg.SpawnRadius })
	end
	for _, zs in RaidLayout.ZombieSpawns do
		table.insert(circles, { X = zs.X * s, Z = zs.Z * s, R = cfg.ZombieSpawnRadius })
	end
	-- Range dummies near the crossroads.
	for _, d in { { 8, 8 }, { -8, 12 }, { 14, -6 } } do
		table.insert(circles, { X = d[1] * s, Z = d[2] * s, R = 4 })
	end
	return { Boxes = boxes, Circles = circles }
end

-- Places the "(interior)" buildings. Returns foliage keep-out boxes in authored studs,
-- or nil when the pack has no interior models (the caller then builds the greybox houses).
function BuildingService.placeRaid(
	parent: Instance,
	origin: Vector3,
	raidId: string,
	groundY: number,
	found: Found
): { FoliagePlan.Box }?
	local cfg = Config.Buildings
	if #found.Interiors == 0 then
		return nil
	end
	local infos: { [string]: Info } = {}
	local footprints: { BuildingPlan.Footprint } = {}
	local seen: { [string]: number } = {}
	for _, m in found.Interiors do
		local n = (seen[m.Name] or 0) + 1
		seen[m.Name] = n
		local id = if n > 1 then m.Name .. " #" .. n else m.Name
		local info = BuildingService.measure(m, id)
		if info then
			infos[id] = info
			table.insert(
				footprints,
				{ Id = id, SX = info.Size.X, SZ = info.Size.Z, Front = info.Front }
			)
		end
	end
	local s = Config.World.Scale
	local rand = FoliagePlan.rng(FoliagePlan.hash("buildings:" .. raidId))
	local placements, skipped = BuildingPlan.frontage(footprints, {
		Half = RaidLayout.Size.X1 * s - cfg.FenceInset,
		RoadHalf = 8 * s,
		Setback = cfg.Setback,
		Gap = cfg.Gap,
		IntersectionClear = cfg.IntersectionClear,
		Step = cfg.Step,
		Max = cfg.RaidMax,
		AllowRepeats = cfg.AllowRepeats,
		Blockers = raidBlockers(),
		BlockMargin = 0,
	}, rand)
	local boxes: { FoliagePlan.Box } = {}
	local distinct: { [string]: boolean } = {}
	local totalCrates = 0
	for i, pl in placements do
		local info = infos[pl.Id]
		local clone = place(info, origin.X + pl.X, origin.Z + pl.Z, pl.Yaw, groundY, parent)
		clone.Name = info.Model.Name .. "_" .. i
		addInteriorVolume(clone)
		local scan = BuildingService.scan(clone)
		local crates = BuildingService.fillCrates(clone, scan, rand)
		totalCrates += crates
		distinct[pl.Id] = true
		print(
			("[ZE] Buildings: %s interior ~%d sq studs over %d cells, %d crate(s), front %s%s"):format(
				clone.Name,
				math.floor(scan.Area + 0.5),
				#scan.Cells,
				crates,
				info.Front,
				if info.FrontFromDoor then " (door)" else " (default -Z)"
			)
		)
		table.insert(boxes, {
			X = pl.X / s,
			Z = pl.Z / s,
			SX = pl.Box.HX * 2 / s,
			SZ = pl.Box.HZ * 2 / s,
			Yaw = pl.Yaw,
		})
	end
	local nDistinct = 0
	for _ in distinct do
		nDistinct += 1
	end
	print(
		("[ZE] Buildings: raid placed %d (%d of %d models), %d crates%s"):format(
			#placements,
			nDistinct,
			#footprints,
			totalCrates,
			if #skipped > 0 then "; skipped (no room): " .. table.concat(skipped, ", ") else ""
		)
	)
	return boxes
end

-- ── Lobby ──

-- Places Lobby Building 1 (east), 2 (south) and 3 (the L, north-west corner).
-- Returns which ones were placed and the lot half size needed to hold them.
function BuildingService.placeLobby(
	parent: Instance,
	groundY: number,
	found: Found
): ({ [number]: boolean }, number)
	local cfg = Config.Buildings
	local infos: { [number]: Info } = {}
	for i = 1, 3 do
		local m = found.Lobby[i]
		if m then
			local info = BuildingService.measure(m, "Lobby Building " .. i)
			if info then
				infos[i] = info
			end
		end
	end
	local corner: { SX: number, SZ: number, Yaw: number }? = nil
	if infos[3] then
		local info = infos[3]
		local qx, qz = BuildingPlan.emptyQuadrant(footprintPoints(info))
		local yaw = 0
		local forced = info.Model:GetAttribute("ZE_Yaw")
		if type(forced) == "number" then
			-- Studio override in degrees, snapped to 90.
			yaw = math.rad(math.floor(forced / 90 + 0.5) * 90)
		elseif qx and qz then
			yaw = BuildingPlan.elbowYaw(qx, qz, -1, -1)
		else
			warn(
				"[ZE] Buildings: could not tell which way Lobby Building 3's L opens; set a number attribute ZE_Yaw (0/90/180/270) on it"
			)
		end
		corner = { SX = info.Size.X, SZ = info.Size.Z, Yaw = yaw }
	end
	local function fp(i: number): BuildingPlan.Footprint?
		local info = infos[i]
		if not info then
			return nil
		end
		return { Id = info.Id, SX = info.Size.X, SZ = info.Size.Z, Front = info.Front }
	end
	local out = BuildingPlan.lobby({
		Half = Config.world(90),
		Inset = cfg.LobbyInset,
		Gap = cfg.LobbyGap,
		KeepOut = cfg.LobbyKeepOut,
		Corner = corner,
		East = fp(1),
		South = fp(2),
	})
	local placed: { [number]: boolean } = {}
	local function put(i: number, pl: BuildingPlan.Placement?)
		local info = infos[i]
		if pl and info then
			local clone = place(info, pl.X, pl.Z, pl.Yaw, groundY, parent)
			clone.Name = "LobbyBuilding" .. i
			placed[i] = true
			print(
				("[ZE] Buildings: Lobby Building %d at (%.0f, %.0f) yaw %d, %.0fx%.0f studs"):format(
					i,
					pl.X,
					pl.Z,
					math.floor(math.deg(pl.Yaw) + 0.5),
					info.Size.X,
					info.Size.Z
				)
			)
		end
	end
	put(3, out.Corner)
	put(1, out.East)
	put(2, out.South)
	return placed, out.Half
end

return BuildingService
