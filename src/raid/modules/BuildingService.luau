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
export type Doorway = {
	X: number, -- on the outer wall plane, relative to the geometry's AABB centre
	Z: number,
	NX: number, -- outward normal
	NZ: number,
	Sill: number, -- floor level of the opening, relative to the centre's Y
	W: number,
	H: number,
}
export type Info = {
	Model: Model,
	Id: string,
	Size: Vector3, -- AABB of the solid parts, template axes
	Center: Vector3,
	Pivot: CFrame,
	Off: Vector3, -- AABB centre minus the pivot position
	BaseRel: number, -- Y (relative to the centre) that rests on the ground
	Front: BuildingPlan.Side,
	FrontReason: string,
	Doorways: { Doorway },
	Notch: BuildingPlan.Notch?,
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

-- ── Geometry helpers (axis-aligned; buildings are only ever yawed by multiples of 90) ──

local SKIP_NAMES: { [string]: boolean } = {
	InteriorVolume = true,
	DoorHinge = true,
	TrunkCollider = true,
}

-- A part that counts as building geometry: not an invisible helper volume.
local function solid(d: Instance): BasePart?
	if not d:IsA("BasePart") then
		return nil
	end
	if SKIP_NAMES[d.Name] then
		return nil
	end
	if d.Transparency >= 1 and not d.CanCollide then
		return nil
	end
	return d
end

local function partHalf(p: BasePart): Vector3
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = p.CFrame:GetComponents()
	local s = p.Size
	return Vector3.new(
		(math.abs(r00) * s.X + math.abs(r01) * s.Y + math.abs(r02) * s.Z) / 2,
		(math.abs(r10) * s.X + math.abs(r11) * s.Y + math.abs(r12) * s.Z) / 2,
		(math.abs(r20) * s.X + math.abs(r21) * s.Y + math.abs(r22) * s.Z) / 2
	)
end

-- World AABB (min, max) of a model's solid parts: the real geometry, not the pivot and not
-- invisible trigger volumes.
local function bounds(root: Instance): (Vector3?, Vector3?)
	local lo = Vector3.new(math.huge, math.huge, math.huge)
	local hi = Vector3.new(-math.huge, -math.huge, -math.huge)
	local any = false
	for _, d in root:GetDescendants() do
		local p = solid(d)
		if p then
			local h = partHalf(p)
			lo = lo:Min(p.Position - h)
			hi = hi:Max(p.Position + h)
			any = true
		end
	end
	if not any then
		return nil, nil
	end
	return lo, hi
end

local function inDoorNamed(d: Instance, root: Instance): boolean
	local cur: Instance? = d
	while cur and cur ~= root do
		if BuildingPlan.isDoorName(cur.Name) then
			return true
		end
		cur = cur.Parent
	end
	return false
end

-- ── Measuring (on a throw-away copy parked high above the map) ──

local PROBE_CENTER = Vector3.new(0, 4000, 0)
local SIDES: { { Side: BuildingPlan.Side, NX: number, NZ: number } } = {
	{ Side = "+X", NX = 1, NZ = 0 },
	{ Side = "-X", NX = -1, NZ = 0 },
	{ Side = "+Z", NX = 0, NZ = 1 },
	{ Side = "-Z", NX = 0, NZ = -1 },
}

type Probe = {
	Doorways: { Doorway },
	Scores: { [string]: BuildingPlan.SideScore },
	Notch: BuildingPlan.Notch?,
}

-- Coordinates in the result are relative to the geometry's AABB centre, in the template's
-- own axes: x/z horizontal, y up. `size` is that AABB's size.
local function probeShape(probe: Model, size: Vector3, wantNotch: boolean): Probe
	local cfg = Config.Buildings
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { probe }
	local pc = PROBE_CENTER
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	local bottomY = pc.Y - hy
	local step = cfg.ProbeStep
	local doorways: { Doorway } = {}
	local scores: { [string]: BuildingPlan.SideScore } = {}
	for _, s in SIDES do
		local hn = if s.NX ~= 0 then hx else hz
		local ha = if s.NX ~= 0 then hz else hx
		local ax, az = BuildingPlan.alongOf(s.NX, s.NZ)
		local reach = 2 * hn + 4
		local dir = Vector3.new(-s.NX * reach, 0, -s.NZ * reach)
		local count = math.floor(2 * ha / step) + 1
		local profile: { number } = {}
		for i = 1, count do
			local t = -ha + (i - 1) * step
			local o = Vector3.new(
				pc.X + s.NX * (hn + 2) + ax * t,
				bottomY + cfg.DoorRowA,
				pc.Z + s.NZ * (hn + 2) + az * t
			)
			local hit = Workspace:Raycast(o, dir, params)
			profile[i] = if hit then hit.Distance else reach
		end
		local found = 0
		for _, gap in
			BuildingPlan.profileGaps(profile, step, cfg.DoorMinW, cfg.DoorMaxW, cfg.DoorDepth)
		do
			local t = -ha + ((gap.I0 + gap.I1) / 2 - 1) * step
			local width = (gap.I1 - gap.I0 + 1) * step
			local px = pc.X + s.NX * (hn + 2 - gap.Wall) + ax * t
			local pz = pc.Z + s.NZ * (hn + 2 - gap.Wall) + az * t
			local ix, iz = px - s.NX * 0.5, pz - s.NZ * 0.5 -- inside the opening
			local rowB = Vector3.new(
				pc.X + s.NX * (hn + 2) + ax * t,
				bottomY + cfg.DoorRowB,
				pc.Z + s.NZ * (hn + 2) + az * t
			)
			local hb = Workspace:Raycast(rowB, dir, params)
			if not hb or hb.Distance >= gap.Wall + cfg.DoorDepth * 0.8 then
				local start = Vector3.new(ix, bottomY + cfg.DoorRowB, iz)
				local down =
					Workspace:Raycast(start, Vector3.new(0, -(cfg.DoorRowB + 1), 0), params)
				local up = Workspace:Raycast(start, Vector3.new(0, 14, 0), params)
				local sill = if down then down.Position.Y else bottomY
				if (not down or down.Normal.Y > 0.5) and up then
					local h = up.Position.Y - sill
					if
						h >= cfg.DoorMinH
						and h <= cfg.DoorMaxH
						and sill - bottomY <= cfg.SillMax
					then
						found += 1
						table.insert(doorways, {
							X = px - pc.X,
							Z = pz - pc.Z,
							NX = s.NX,
							NZ = s.NZ,
							Sill = sill - pc.Y,
							W = math.max(2.2, width - 0.3),
							H = h,
						})
					end
				end
			end
		end
		scores[s.Side] = { Doors = 0, Openings = found, Detail = 0, Length = 2 * ha }
	end
	while #doorways > cfg.DoorsMax do
		table.remove(doorways)
	end
	-- Named door parts and window/balcony/yard clutter near each side.
	for _, d in probe:GetDescendants() do
		local p = solid(d)
		if p then
			local c = p.Position - pc
			local he = partHalf(p)
			local maxDim = math.max(p.Size.X, p.Size.Y, p.Size.Z)
			local isDoor = inDoorNamed(p, probe)
			local bonus = if BuildingPlan.isDetailName(p.Name) then 2 else 0
			local low = if (p.Position.Y - he.Y) - bottomY < 3 then 2 else 0
			for _, s in SIDES do
				local hn = if s.NX ~= 0 then hx else hz
				local outer = s.NX * c.X + s.NZ * c.Z + (if s.NX ~= 0 then he.X else he.Z)
				local dist = hn - outer
				local sc = scores[s.Side]
				if isDoor and dist <= 6 and low > 0 then
					sc.Doors += 1
				end
				if dist <= 2.5 and maxDim <= 10 then
					sc.Detail += 1 + bonus + low
				end
			end
		end
	end
	local notch: BuildingPlan.Notch? = nil
	if wantNotch then
		local nx = math.clamp(math.ceil(size.X / 3), 4, 48)
		local nz = math.clamp(math.ceil(size.Z / 3), 4, 48)
		local occ: { { boolean } } = {}
		for i = 1, nx do
			local col: { boolean } = {}
			for j = 1, nz do
				local o = Vector3.new(
					pc.X - hx + (i - 0.5) * size.X / nx,
					pc.Y + hy + 2,
					pc.Z - hz + (j - 0.5) * size.Z / nz
				)
				col[j] = Workspace:Raycast(o, Vector3.new(0, -(size.Y + 4), 0), params) ~= nil
			end
			occ[i] = col
		end
		notch = BuildingPlan.notch(occ, nx, nz, size.X, size.Z, 0.12)
	end
	return { Doorways = doorways, Scores = scores, Notch = notch }
end

function BuildingService.measure(model: Model, id: string, wantNotch: boolean): Info?
	local lo, hi = bounds(model)
	if not lo or not hi or hi.X - lo.X < 1 or hi.Z - lo.Z < 1 then
		warn("[ZE] Buildings: " .. model:GetFullName() .. " has no parts to measure; skipped")
		return nil
	end
	local size = hi - lo
	local center = (lo + hi) / 2
	local pivot = model:GetPivot()
	-- Park a copy high above the map (translation only, so its axes stay the template's)
	-- and ray-probe it: doorways, which facade has the entrances, the L's notch.
	local probe = model:Clone()
	for _, d in probe:GetDescendants() do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanQuery = solid(d) ~= nil
		end
	end
	probe:PivotTo(probe:GetPivot() + (PROBE_CENTER - center))
	probe.Parent = Workspace
	local ok, res = pcall(probeShape, probe, size, wantNotch)
	probe:Destroy()
	local shape: Probe = if ok then res else { Doorways = {}, Scores = {}, Notch = nil }
	if not ok then
		warn("[ZE] Buildings: probing " .. id .. " failed: " .. tostring(res))
	end
	local front: BuildingPlan.Side = "-Z"
	local reason = "default -Z"
	if next(shape.Scores) ~= nil then
		front, reason = BuildingPlan.frontSide(shape.Scores, "-Z")
	end
	-- Studio override: a string attribute ZE_Front = "+X" | "-X" | "+Z" | "-Z" (entrance side).
	local attr = model:GetAttribute("ZE_Front")
	if attr == "+X" or attr == "-X" or attr == "+Z" or attr == "-Z" then
		front = attr :: BuildingPlan.Side
		reason = "ZE_Front attribute"
	end
	local sills: { number } = {}
	for _, dw in shape.Doorways do
		table.insert(sills, dw.Sill)
	end
	local baseRel = BuildingPlan.baseLevel(-size.Y / 2, sills, Config.Buildings.FoundationMax)
	local sc = {}
	for _, s in SIDES do
		local v = shape.Scores[s.Side]
		if v then
			table.insert(
				sc,
				("%s d%d o%d w%d L%.0f"):format(s.Side, v.Doors, v.Openings, v.Detail, v.Length)
			)
		end
	end
	print(
		("[ZE] Buildings: %s %.0fx%.0fx%.0f studs, front %s (%s) [%s], %d doorway(s), sinks %.1f below its lowest part%s"):format(
			id,
			size.X,
			size.Y,
			size.Z,
			front,
			reason,
			table.concat(sc, "; "),
			#shape.Doorways,
			baseRel + size.Y / 2,
			if shape.Notch
				then (" , L notch %s%s %.0fx%.0f"):format(
					if shape.Notch.QX > 0 then "+X" else "-X",
					if shape.Notch.QZ > 0 then "+Z" else "-Z",
					shape.Notch.W,
					shape.Notch.D
				)
				else ""
		)
	)
	return {
		Model = model,
		Id = id,
		Size = size,
		Center = center,
		Pivot = pivot,
		Off = center - pivot.Position,
		BaseRel = baseRel,
		Front = front,
		FrontReason = reason,
		Doorways = shape.Doorways,
		Notch = shape.Notch,
	}
end

-- ── Ground ──

-- Lowers/raises nothing: it finds the ground under a footprint with a grid of downward
-- rays (ignoring every placed building) and returns the height to stand on. Uneven
-- Terrain is filled up to the highest point so nothing floats.
local function groundFor(box: BuildingPlan.OBB, fallback: number, exclude: { Instance }): number
	local cfg = Config.Buildings
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	local ex, ez = BuildingPlan.extents(box)
	local n = math.max(2, cfg.GroundSamples)
	local hits: { number } = {}
	local terrain = false
	for i = 1, n do
		for j = 1, n do
			local fx = ((i - 1) / (n - 1)) * 2 - 1
			local fz = ((j - 1) / (n - 1)) * 2 - 1
			local o = Vector3.new(box.X + fx * ex * 0.9, fallback + 40, box.Z + fz * ez * 0.9)
			local hit = Workspace:Raycast(o, Vector3.new(0, -120, 0), params)
			if hit and hit.Normal.Y > 0.5 then
				table.insert(hits, hit.Position.Y)
				if hit.Instance:IsA("Terrain") then
					terrain = true
				end
			end
		end
	end
	if #hits == 0 then
		return fallback
	end
	local target, fill, lo, hi = BuildingPlan.groundTarget(hits, terrain)
	if fill and cfg.FillTerrain then
		local depth = (target - lo) + 4
		local ok = pcall(function()
			Workspace.Terrain:FillBlock(
				CFrame.new(box.X, target - depth / 2, box.Z),
				Vector3.new(ex * 2 + 4, depth, ez * 2 + 4),
				Enum.Material.Ground
			)
		end)
		print(
			("[ZE] Buildings: uneven terrain %.1f..%.1f studs under a footprint at (%.0f, %.0f); %s"):format(
				lo,
				hi,
				box.X,
				box.Z,
				if ok then "filled up to the high point" else "could not fill"
			)
		)
	elseif hi - lo > 1.5 then
		print(
			("[ZE] Buildings: ground varies %.1f..%.1f under (%.0f, %.0f); standing on the median"):format(
				lo,
				hi,
				box.X,
				box.Z
			)
		)
	end
	return target
end

-- ── Placing ──

-- Puts a clone with its AABB centred on (x, z), yawed by `yaw` (multiple of 90), so its
-- ground-contact level sits on the ground under the footprint. Only yaw is ever applied,
-- so a building can't end up tilted. Returns the clone, its AABB centre, the ground Y.
local function place(
	info: Info,
	x: number,
	z: number,
	yaw: number,
	fallbackGround: number,
	parent: Instance
): (Model, Vector3, number)
	local ground =
		groundFor(BuildingPlan.box(x, z, info.Size.X, info.Size.Z, yaw), fallbackGround, { parent })
	local clone = info.Model:Clone()
	for _, d in clone:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true -- pathfinding sees anchored collidable parts as obstacles
		end
	end
	clone:SetAttribute("ZE_Building", true)
	local ox, oz = BuildingPlan.rot(info.Off.X, info.Off.Z, yaw)
	local pivot = info.Pivot
	clone:PivotTo(
		CFrame.new(x - ox, pivot.Position.Y, z - oz) * CFrame.Angles(0, yaw, 0) * pivot.Rotation
	)
	local lo, hi = bounds(clone)
	local cenY = if lo and hi then (lo.Y + hi.Y) / 2 else info.Center.Y
	local shift = ground - (cenY + info.BaseRel)
	clone:PivotTo(clone:GetPivot() + Vector3.new(0, shift, 0))
	clone.Parent = parent
	return clone, Vector3.new(x, cenY + shift, z), ground
end

-- ── Doors ──

local DOOR_WOOD = Color3.fromRGB(96, 78, 60)

local function makeHinge(parent: Instance, cf: CFrame, w: number, h: number): BasePart
	local hinge = Instance.new("Part")
	hinge.Name = "DoorHinge"
	hinge.Size = Vector3.new(0.2, h, 0.2)
	hinge.CFrame = cf * CFrame.new(-w / 2, 0, 0)
	hinge.Anchored = true
	hinge.Transparency = 1
	hinge.CanCollide = false
	hinge.CanQuery = false
	hinge.CanTouch = false
	hinge.Parent = parent
	return hinge
end

-- cf: centre of the closed leaf; right = hinge -> latch, back = outward normal. The leaf
-- swings out about the hinge edge (DoorService opens by rotating -OpenAngle about hinge Y).
local function buildDoor(clone: Model, cf: CFrame, w: number, h: number)
	local model = Instance.new("Model")
	model.Name = "ZE_Door"
	local hinge = makeHinge(model, cf, w, h)
	local leaf = Instance.new("Part")
	leaf.Name = "DoorLeaf"
	leaf.Size = Vector3.new(w, h, 0.3)
	leaf.CFrame = hinge.CFrame * CFrame.new(w / 2, 0, 0)
	leaf.Color = DOOR_WOOD
	leaf.Material = Enum.Material.WoodPlanks
	leaf.Anchored = true
	leaf.CanCollide = true
	leaf:SetAttribute("ZE_Open", false)
	leaf.Parent = model
	model.PrimaryPart = leaf
	model.Parent = clone
	model:AddTag(Config.Tags.Door)
end

-- +1 / -1 along `axis` ("X" or "Z"): which way is outside the building at a door.
-- A roof overhead means inside; open sky means outside; else the longer free run wins.
local function outwardSign(clone: Model, mid: Vector3, axis: string, center: Vector3): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { clone }
	local function vec(s: number): Vector3
		return if axis == "X" then Vector3.new(s, 0, 0) else Vector3.new(0, 0, s)
	end
	local covered: { [number]: boolean } = {}
	local run: { [number]: number } = {}
	for _, s in { 1, -1 } do
		covered[s] = Workspace:Raycast(mid + vec(s) * 1.5, Vector3.new(0, 40, 0), params) ~= nil
		local hit = Workspace:Raycast(mid + vec(s) * 0.5, vec(s) * 25, params)
		run[s] = if hit then hit.Distance else 25
	end
	if covered[1] ~= covered[-1] then
		return if covered[1] then -1 else 1
	end
	if math.abs(run[1] - run[-1]) > 1 then
		return if run[1] > run[-1] then 1 else -1
	end
	local d = if axis == "X" then mid.X - center.X else mid.Z - center.Z
	return if d >= 0 then 1 else -1
end

-- Turns the pack's own door parts/models (named Door, Entrance, ...) that stand at ground
-- level into working hinged doors. Returns the centres of the doors it converted.
type Cand = { Parts: { BasePart }, Source: Instance }

local function convertDoors(clone: Model, center: Vector3, groundY: number): { Vector3 }
	local cfg = Config.Buildings
	local cands: { Cand } = {}
	local claimed: { [Instance]: boolean } = {}
	for _, d in clone:GetDescendants() do
		if d:IsA("Model") and not claimed[d] and BuildingPlan.isDoorLeafName(d.Name) then
			local parts: { BasePart } = {}
			for _, p in d:GetDescendants() do
				if p:IsA("BasePart") then
					claimed[p] = true
					table.insert(parts, p)
				end
			end
			claimed[d] = true
			if #parts > 0 then
				local cand: Cand = { Parts = parts, Source = d }
				table.insert(cands, cand)
			end
		end
	end
	for _, d in clone:GetDescendants() do
		if
			d:IsA("BasePart")
			and not claimed[d]
			and d.Transparency < 0.95
			and BuildingPlan.isDoorLeafName(d.Name)
		then
			claimed[d] = true
			local cand: Cand = { Parts = { d }, Source = d }
			table.insert(cands, cand)
		end
	end
	local centres: { Vector3 } = {}
	for _, c in cands do
		local lo = Vector3.new(math.huge, math.huge, math.huge)
		local hi = Vector3.new(-math.huge, -math.huge, -math.huge)
		local leaf = c.Parts[1]
		local leafVol = -1
		for _, p in c.Parts do
			local h = partHalf(p)
			lo = lo:Min(p.Position - h)
			hi = hi:Max(p.Position + h)
			local vol = p.Size.X * p.Size.Y * p.Size.Z
			if vol > leafVol then
				leaf, leafVol = p, vol
			end
		end
		local size = hi - lo
		local h, w, t, axis = BuildingPlan.doorShape(size.X, size.Y, size.Z)
		if not BuildingPlan.doorSized(h, w, t) or lo.Y - groundY > cfg.SillMax + 1 then
			continue -- not a ground-level door-sized leaf (balcony door, big wall panel, ...)
		end
		local mid = (lo + hi) / 2
		local s = outwardSign(clone, mid, axis, center)
		local nx = if axis == "X" then s else 0
		local nz = if axis == "Z" then s else 0
		local ax, az = BuildingPlan.alongOf(nx, nz)
		local cf =
			CFrame.fromMatrix(mid, Vector3.new(ax, 0, az), Vector3.yAxis, Vector3.new(nx, 0, nz))
		local model = Instance.new("Model")
		model.Name = "ZE_Door"
		makeHinge(model, cf, w, h)
		for _, p in c.Parts do
			p.Anchored = true
			p.CanCollide = true
			p.CanQuery = true
			p.Parent = model
		end
		leaf.Name = "DoorLeaf"
		leaf:SetAttribute("ZE_Open", false)
		model.PrimaryPart = leaf
		model.Parent = clone
		model:AddTag(Config.Tags.Door)
		if c.Source:IsA("Model") and not c.Source:FindFirstChildWhichIsA("BasePart", true) then
			c.Source:Destroy()
		end
		table.insert(centres, mid)
	end
	return centres
end

-- Working doors for one placed building: its own door parts become hinged doors; every
-- ray-detected ground-level doorway that has no door yet gets a new door panel.
-- Returns (converted, cut).
function BuildingService.installDoors(
	clone: Model,
	info: Info,
	center: Vector3,
	yaw: number,
	groundY: number
): (number, number)
	local existing = convertDoors(clone, center, groundY)
	local cut = 0
	for _, dw in info.Doorways do
		local rx, rz = BuildingPlan.rot(dw.X, dw.Z, yaw)
		local nx, nz = BuildingPlan.rot(dw.NX, dw.NZ, yaw)
		nx, nz = math.floor(nx + 0.5), math.floor(nz + 0.5)
		local px, pz = center.X + rx, center.Z + rz
		local dup = false
		for _, e in existing do
			if (e.X - px) ^ 2 + (e.Z - pz) ^ 2 < Config.Buildings.DoorOutsideSlack ^ 2 then
				dup = true
			end
		end
		if not dup then
			local h = math.min(dw.H, 9) - 0.15
			local sill = center.Y + dw.Sill + 0.05
			local mid = Vector3.new(px - nx * 0.25, sill + h / 2, pz - nz * 0.25)
			local ax, az = BuildingPlan.alongOf(nx, nz)
			buildDoor(
				clone,
				CFrame.fromMatrix(
					mid,
					Vector3.new(ax, 0, az),
					Vector3.yAxis,
					Vector3.new(nx, 0, nz)
				),
				dw.W,
				h
			)
			cut += 1
		end
	end
	return #existing, cut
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
		local info = BuildingService.measure(m, id, false)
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
	local totalDoors = 0
	for i, pl in placements do
		local info = infos[pl.Id]
		local clone, center, ground =
			place(info, origin.X + pl.X, origin.Z + pl.Z, pl.Yaw, groundY, parent)
		clone.Name = info.Model.Name .. "_" .. i
		local converted, cut = BuildingService.installDoors(clone, info, center, pl.Yaw, ground)
		addInteriorVolume(clone)
		local scan = BuildingService.scan(clone)
		local crates = BuildingService.fillCrates(clone, scan, rand)
		totalCrates += crates
		totalDoors += converted + cut
		distinct[pl.Id] = true
		print(
			("[ZE] Buildings: %s ground %.2f, doors %d (%d from the pack, %d cut into doorways), interior ~%d sq studs over %d cells, %d crate(s), front %s (%s)"):format(
				clone.Name,
				ground,
				converted + cut,
				converted,
				cut,
				math.floor(scan.Area + 0.5),
				#scan.Cells,
				crates,
				info.Front,
				info.FrontReason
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
		("[ZE] Buildings: raid placed %d (%d of %d models), %d crates, %d doors%s"):format(
			#placements,
			nDistinct,
			#footprints,
			totalCrates,
			totalDoors,
			if #skipped > 0 then "; skipped (no room): " .. table.concat(skipped, ", ") else ""
		)
	)
	return boxes
end

-- ── Lobby ──

-- Places Lobby Building 1 (east), 2 (south) and 3 (the L, north-west corner) around the
-- courtyard. Returns which ones were placed and the box that holds them and the stations.
function BuildingService.placeLobby(
	parent: Instance,
	groundY: number,
	found: Found
): ({ [number]: boolean }, BuildingPlan.Rect)
	local cfg = Config.Buildings
	local infos: { [number]: Info } = {}
	for i = 1, 3 do
		local m = found.Lobby[i]
		if m then
			local info = BuildingService.measure(m, "Lobby Building " .. i, i == 3)
			if info then
				infos[i] = info
			end
		end
	end
	local corner: { SX: number, SZ: number, Notch: BuildingPlan.Notch?, Yaw: number? }? = nil
	if infos[3] then
		local info = infos[3]
		local forced = info.Model:GetAttribute("ZE_Yaw")
		local yaw: number? = nil
		if type(forced) == "number" then
			-- Studio override in degrees, snapped to 90.
			yaw = math.rad(math.floor(forced / 90 + 0.5) * 90)
			print("[ZE] Buildings: Lobby Building 3 yaw from its ZE_Yaw attribute")
		elseif not info.Notch then
			warn(
				"[ZE] Buildings: could not find Lobby Building 3's L notch; set a number attribute ZE_Yaw (0/90/180/270) on it"
			)
		end
		corner = { SX = info.Size.X, SZ = info.Size.Z, Notch = info.Notch, Yaw = yaw }
	end
	local function fp(i: number): BuildingPlan.Footprint?
		local info = infos[i]
		if not info then
			return nil
		end
		return { Id = info.Id, SX = info.Size.X, SZ = info.Size.Z, Front = info.Front }
	end
	local st, gap = cfg.LobbyStations, cfg.LobbyStationGap
	local out = BuildingPlan.lobby({
		KeepOut = { X0 = st.X0 - gap, X1 = st.X1 + gap, Z0 = st.Z0 - gap, Z1 = st.Z1 + gap },
		Gap = cfg.LobbyGap,
		Corner = corner,
		East = fp(1),
		South = fp(2),
	})
	local placed: { [number]: boolean } = {}
	local function put(i: number, pl: BuildingPlan.Placement?)
		local info = infos[i]
		if pl and info then
			local clone, center, ground = place(info, pl.X, pl.Z, pl.Yaw, groundY, parent)
			clone.Name = "LobbyBuilding" .. i
			local converted, cut = BuildingService.installDoors(clone, info, center, pl.Yaw, ground)
			placed[i] = true
			local why = if i == 3
				then (if info.Notch then "inner corner toward the courtyard" else "no notch found")
				else ("%s facade faces the courtyard"):format(info.Front)
			print(
				("[ZE] Buildings: Lobby Building %d at (%.0f, %.0f) yaw %d (%s; front chosen by %s), %.0fx%.0f studs, ground %.2f, doors %d (%d from the pack, %d cut)"):format(
					i,
					pl.X,
					pl.Z,
					math.floor(math.deg(pl.Yaw) + 0.5),
					why,
					info.FrontReason,
					info.Size.X,
					info.Size.Z,
					ground,
					converted + cut,
					converted,
					cut
				)
			)
		end
	end
	put(3, out.Corner)
	put(1, out.East)
	put(2, out.South)
	return placed, out.Bounds
end

return BuildingService
