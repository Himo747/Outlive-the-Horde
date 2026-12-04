--!strict
-- Pure foliage placement (unit-tested): zones, exclusion, Poisson-disk sampling,
-- and a deterministic seed. The server module raycasts these points onto the ground.
local RaidLayout = require(script.Parent.RaidLayout)

local FoliagePlan = {}

export type Vec = { X: number, Z: number }
export type Rect = { X0: number, X1: number, Z0: number, Z1: number }
export type Box = { X: number, Z: number, SX: number, SZ: number, Yaw: number }
export type Blockers = { Rects: { Rect }, Boxes: { Box } }

-- Four woodland quadrants around the cross roads (authored studs, raid origin).
FoliagePlan.RaidZones = {
	{ X0 = -210, X1 = -18, Z0 = -210, Z1 = -18 },
	{ X0 = 18, X1 = 210, Z0 = -210, Z1 = -18 },
	{ X0 = -210, X1 = -18, Z0 = 18, Z1 = 210 },
	{ X0 = 18, X1 = 210, Z0 = 18, Z1 = 210 },
} :: { Rect }

-- Open courtyard between the panel blocks (authored studs, lobby origin).
FoliagePlan.LobbyZones = {
	{ X0 = -50, X1 = 50, Z0 = -45, Z1 = 50 },
} :: { Rect }

function FoliagePlan.hash(s: string): number
	-- 32-bit mix that stays inside exact integer range (2^53).
	local h = 2166136261
	for i = 1, #s do
		h = (h + string.byte(s, i)) % 4294967296
		h = (h * 16777619) % 4294967296
	end
	h = h % 2147483647
	if h == 0 then
		h = 1
	end
	return h
end

-- Park-Miller LCG; returns values in (0, 1].
function FoliagePlan.rng(seed: number): () -> number
	local s = math.floor(math.abs(seed)) % 2147483647
	if s == 0 then
		s = 1
	end
	return function()
		s = (s * 48271) % 2147483647
		return s / 2147483647
	end
end

function FoliagePlan.inRect(x: number, z: number, r: Rect): boolean
	return x >= r.X0 and x <= r.X1 and z >= r.Z0 and z <= r.Z1
end

function FoliagePlan.inBox(x: number, z: number, b: Box, margin: number): boolean
	local dx, dz = x - b.X, z - b.Z
	local c, s = math.cos(-b.Yaw), math.sin(-b.Yaw)
	local lx, lz = dx * c - dz * s, dx * s + dz * c
	return math.abs(lx) <= b.SX / 2 + margin and math.abs(lz) <= b.SZ / 2 + margin
end

function FoliagePlan.blocked(x: number, z: number, blockers: Blockers): boolean
	for _, r in blockers.Rects do
		if FoliagePlan.inRect(x, z, r) then
			return true
		end
	end
	for _, b in blockers.Boxes do
		if FoliagePlan.inBox(x, z, b, 0) then
			return true
		end
	end
	return false
end

local function inflate(x0: number, x1: number, z0: number, z1: number, m: number): Rect
	return { X0 = x0 - m, X1 = x1 + m, Z0 = z0 - m, Z1 = z1 + m }
end

function FoliagePlan.raidBlockers(
	marginRoad: number,
	marginBuilding: number,
	marginExtract: number,
	marginSpawn: number,
	houses: { Box }?
): Blockers
	-- Cross roads are 16 authored studs wide, centred on the origin axes.
	local half = 8 + marginRoad
	local size = RaidLayout.Size
	local rects: { Rect } = {
		inflate(size.X0, size.X1, -half, half, 0),
		inflate(-half, half, size.Z0, size.Z1, 0),
	}
	local boxes: { Box } = {}
	local list: { Box } = houses or (RaidLayout.Houses :: any)
	for _, h in list do
		table.insert(boxes, {
			X = h.X,
			Z = h.Z,
			SX = h.SX + marginBuilding * 2,
			SZ = h.SZ + marginBuilding * 2,
			Yaw = h.Yaw,
		})
	end
	for _, ex in RaidLayout.Extracts do
		table.insert(boxes, {
			X = ex.X,
			Z = ex.Z,
			SX = ex.SX + marginExtract * 2,
			SZ = ex.SZ + marginExtract * 2,
			Yaw = 0,
		})
	end
	for _, s in RaidLayout.Spawns do
		local pad = marginSpawn * 2
		table.insert(boxes, { X = s.X, Z = s.Z, SX = pad, SZ = pad, Yaw = 0 })
	end
	return { Rects = rects, Boxes = boxes }
end

function FoliagePlan.lobbyBlockers(marginBuilding: number, marginPad: number): Blockers
	-- Panel blocks: yaw 0 means SX along X; yaw pi/2 swaps the footprint on the ground.
	local blocks: { Box } = {
		{ X = 0, Z = -62, SX = 90, SZ = 18, Yaw = 0 },
		{ X = 10, Z = 70, SX = 70, SZ = 16, Yaw = 0 },
		{ X = -70, Z = 0, SX = 70, SZ = 16, Yaw = math.pi / 2 },
		{ X = 72, Z = 8, SX = 60, SZ = 16, Yaw = math.pi / 2 },
	}
	local pads: { Box } = {
		{ X = -22, Z = -6, SX = 8, SZ = 6, Yaw = 0 }, -- stash
		{ X = 22, Z = -8, SX = 8, SZ = 6, Yaw = 0 }, -- kiosk
		{ X = -22, Z = 16, SX = 8, SZ = 3.2, Yaw = 0 }, -- bench
		{ X = 24, Z = 28, SX = 18, SZ = 18, Yaw = 0 }, -- queue pad
		{ X = 0, Z = 6, SX = 8, SZ = 8, Yaw = 0 }, -- spawn
		{ X = 0, Z = 40, SX = 12, SZ = 4, Yaw = 0 }, -- playground frame
	}
	local boxes: { Box } = {}
	for _, b in blocks do
		table.insert(boxes, {
			X = b.X,
			Z = b.Z,
			SX = b.SX + marginBuilding * 2,
			SZ = b.SZ + marginBuilding * 2,
			Yaw = b.Yaw,
		})
	end
	for _, b in pads do
		table.insert(boxes, {
			X = b.X,
			Z = b.Z,
			SX = b.SX + marginPad * 2,
			SZ = b.SZ + marginPad * 2,
			Yaw = b.Yaw,
		})
	end
	return { Rects = {}, Boxes = boxes }
end

local function area(r: Rect): number
	local w, d = r.X1 - r.X0, r.Z1 - r.Z0
	if w <= 0 or d <= 0 then
		return 0
	end
	return w * d
end

local function inZones(x: number, z: number, zones: { Rect }): boolean
	for _, r in zones do
		if FoliagePlan.inRect(x, z, r) then
			return true
		end
	end
	return false
end

-- Poisson-disk (dart throwing with a grid). Returns up to `budget` points.
function FoliagePlan.sample(
	zones: { Rect },
	blockers: Blockers,
	minDist: number,
	budget: number,
	rand: () -> number
): { Vec }
	local out: { Vec } = {}
	if budget <= 0 or minDist <= 0 or #zones == 0 then
		return out
	end
	local weights = {}
	local total = 0
	for i, r in zones do
		local a = area(r)
		weights[i] = a
		total += a
	end
	if total <= 0 then
		return out
	end
	local cell = minDist / math.sqrt(2)
	local grid: { [string]: { Vec } } = {}
	local function key(x: number, z: number): string
		return `{math.floor(x / cell)},{math.floor(z / cell)}`
	end
	local function farEnough(x: number, z: number): boolean
		local gx, gz = math.floor(x / cell), math.floor(z / cell)
		for ix = gx - 2, gx + 2 do
			for iz = gz - 2, gz + 2 do
				local bucket = grid[`{ix},{iz}`]
				if bucket then
					for _, p in bucket do
						local dx, dz = p.X - x, p.Z - z
						if dx * dx + dz * dz < minDist * minDist then
							return false
						end
					end
				end
			end
		end
		return true
	end
	local attempts = 0
	local maxAttempts = math.max(budget * 40, 80)
	while #out < budget and attempts < maxAttempts do
		attempts += 1
		local pick = rand() * total
		local zone = zones[1]
		local acc = 0
		for i, r in zones do
			acc += weights[i]
			if pick <= acc then
				zone = r
				break
			end
		end
		local x = zone.X0 + rand() * (zone.X1 - zone.X0)
		local z = zone.Z0 + rand() * (zone.Z1 - zone.Z0)
		if inZones(x, z, zones) and not FoliagePlan.blocked(x, z, blockers) and farEnough(x, z) then
			local p = { X = x, Z = z }
			table.insert(out, p)
			local k = key(x, z)
			local bucket = grid[k]
			if bucket then
				table.insert(bucket, p)
			else
				grid[k] = { p }
			end
		end
	end
	return out
end

-- Clamp and swap a default range, optionally overridden by per-model attributes.
function FoliagePlan.scaleRange(
	defaultMin: number,
	defaultMax: number,
	attrMin: number?,
	attrMax: number?
): (number, number)
	local lo = if type(attrMin) == "number"
			and attrMin == attrMin
			and attrMin > 0
		then attrMin
		else defaultMin
	local hi = if type(attrMax) == "number"
			and attrMax == attrMax
			and attrMax > 0
		then attrMax
		else defaultMax
	if lo > hi then
		lo, hi = hi, lo
	end
	lo = math.clamp(lo, 0.2, 4)
	hi = math.clamp(hi, 0.2, 4)
	if lo > hi then
		lo, hi = hi, lo
	end
	return lo, hi
end

-- Average of two uniform samples: a triangular distribution peaked at the midpoint,
-- so most trees are mid-sized and a few are very small or very large.
function FoliagePlan.scaleBetween(lo: number, hi: number, u1: number, u2: number): number
	local a = math.clamp(u1, 0, 1)
	local b = math.clamp(u2, 0, 1)
	return lo + (a + b) * 0.5 * (hi - lo)
end

-- Two small lean angles in radians, each in [-maxDegrees, maxDegrees].
function FoliagePlan.tiltRadians(u1: number, u2: number, maxDegrees: number): (number, number)
	local cap = math.rad(math.max(maxDegrees, 0))
	local a = math.clamp(u1, 0, 1)
	local b = math.clamp(u2, 0, 1)
	return (a * 2 - 1) * cap, (b * 2 - 1) * cap
end

-- Names used to pick a real trunk out of a pack model (case-insensitive).
function FoliagePlan.isTrunkName(name: string): boolean
	local n = string.lower(name)
	return string.find(n, "trunk", 1, true) ~= nil
		or string.find(n, "log", 1, true) ~= nil
		or string.find(n, "stem", 1, true) ~= nil
		or string.find(n, "bole", 1, true) ~= nil
end

export type TrunkInput = {
	Override: number?, -- ZE_TrunkRadius in the pack model's own units (scale 1)
	Scale: number,
	BBoxX: number, -- world-size bounding box after ScaleTo
	BBoxZ: number,
	Fraction: number, -- of max(bboxX, bboxZ)
	RadiusMin: number,
	RadiusMax: number,
}

-- Deterministic radius from the post-scale bbox. A named trunk part is used
-- only for centering, never to shrink the radius (a thin Trunk mesh under a
-- wide canopy would otherwise let players walk through the visual bole).
function FoliagePlan.bboxTrunkRadius(
	bboxX: number,
	bboxZ: number,
	fraction: number,
	minR: number,
	maxR: number
): number
	local span = math.max(bboxX, bboxZ)
	if span < 0 then
		span = 0
	end
	if fraction < 0 then
		fraction = 0
	end
	return math.clamp(span * fraction, minR, maxR)
end

function FoliagePlan.trunkRadius(input: TrunkInput): number
	local override = input.Override
	if type(override) == "number" and override == override and override > 0 then
		return math.clamp(override * input.Scale, input.RadiusMin, input.RadiusMax)
	end
	return FoliagePlan.bboxTrunkRadius(
		input.BBoxX,
		input.BBoxZ,
		input.Fraction,
		input.RadiusMin,
		input.RadiusMax
	)
end

-- Probe may enlarge the radius, never shrink it, and must not move the centre.
function FoliagePlan.refineRadius(base: number, measured: number?, maxR: number): number
	if type(measured) == "number" and measured == measured and measured > base then
		if measured > maxR then
			return maxR
		end
		return measured
	end
	return base
end

-- XZ centre: named trunk part if present, otherwise the model's bbox centre,
-- then pack-local offsets already rotated into world XZ.
function FoliagePlan.trunkCenter(
	bboxCX: number,
	bboxCZ: number,
	trunkX: number?,
	trunkZ: number?,
	offsetX: number?,
	offsetZ: number?
): (number, number)
	local x = bboxCX
	local z = bboxCZ
	if type(trunkX) == "number" and type(trunkZ) == "number" then
		x, z = trunkX, trunkZ
	end
	return x + (offsetX or 0), z + (offsetZ or 0)
end

-- Bottom sits `sink` studs below the ground hit; top is ground + min(bbox, maxH).
function FoliagePlan.trunkSpan(
	groundY: number,
	bboxHeight: number,
	sink: number,
	maxH: number
): (number, number, number)
	local top = groundY + math.min(math.max(bboxHeight, 0), maxH)
	local bottom = groundY - math.max(sink, 0)
	if top < bottom + 1 then
		top = bottom + 1
	end
	return bottom, top, top - bottom
end

function FoliagePlan.isTrunkColliderPart(name: string, attr: any): boolean
	return name == "TrunkCollider" or attr == true
end

-- Pure stand-in for the descendant CanCollide=false pass, so a test can prove
-- the TrunkCollider is not stripped along with the visual meshes.
export type StripPart = { Name: string, Attr: any, CanCollide: boolean }

function FoliagePlan.applyVisualStrip(parts: { StripPart }): { StripPart }
	local out: { StripPart } = {}
	for _, p in parts do
		local collide = p.CanCollide
		if not FoliagePlan.isTrunkColliderPart(p.Name, p.Attr) then
			collide = false
		end
		table.insert(out, { Name = p.Name, Attr = p.Attr, CanCollide = collide })
	end
	return out
end

function FoliagePlan.isTreeHeight(worldHeight: number, threshold: number): boolean
	return worldHeight >= threshold
end

-- A trunk's length is its longest axis; the diameter is the larger of the other two
-- (so a MeshPart stored as (40, 2, 2) or (2, 2, 40) is not treated as 40 studs wide).
function FoliagePlan.partSpan(sx: number, sy: number, sz: number): (number, number)
	local a, b, c = sx, sy, sz
	if a < b then
		a, b = b, a
	end
	if a < c then
		a, c = c, a
	end
	-- a is the longest (length); b, c are the cross-section
	return math.max(b, c), a
end

export type Point = { X: number, Y: number, Z: number }

-- XZ centroid of parts in the lowest band of the tree (not the bbox/crown centre).
-- `band` is how far above `bottomY` still counts as the base. Returns nil if none.
function FoliagePlan.lowestCentroid(
	parts: { Point },
	bottomY: number,
	band: number
): (number?, number?)
	local sx, sz, n = 0, 0, 0
	local best: Point? = nil
	local bestY = math.huge
	for _, p in parts do
		if p.Y < bestY then
			bestY = p.Y
			best = p
		end
		if p.Y <= bottomY + band then
			sx += p.X
			sz += p.Z
			n += 1
		end
	end
	if n > 0 then
		return sx / n, sz / n
	end
	if best then
		return best.X, best.Z
	end
	return nil, nil
end

function FoliagePlan.trunkHeight(
	treeHeight: number,
	trunkHeight: number?,
	minH: number,
	maxH: number
): number
	local h: number
	if type(trunkHeight) == "number" and trunkHeight == trunkHeight and trunkHeight > 0 then
		h = trunkHeight
	else
		h = math.max(minH, treeHeight * 0.35)
	end
	-- Always at least minH (12 studs) so a walking player hits it, even on a tall thin tree.
	if h < minH then
		h = minH
	end
	if h > maxH then
		h = maxH
	end
	return h
end

-- Whole-word-ish match so "Street" is not a tree.
local FOLIAGE_WORDS = {
	"tree",
	"trees",
	"pine",
	"pines",
	"oak",
	"oaks",
	"birch",
	"fir",
	"spruce",
	"poplar",
	"cedar",
	"maple",
	"willow",
	"bush",
	"bushes",
	"shrub",
	"shrubs",
	"foliage",
	"forest",
	"palm",
	"cypress",
	"larch",
	"beech",
	"sequoia",
	"redwood",
	"juniper",
	"elm",
}

function FoliagePlan.isFoliageName(name: string): boolean
	-- Split camelCase / digits / underscores so "TallPine01" becomes "tall pine 01"
	-- and "StreetLamp" becomes "street lamp" (does not contain the word "tree").
	local spaced = string.lower(
		(
			string.gsub(
				string.gsub(string.gsub(name, "(%l)(%u)", "%1 %2"), "(%d+)", " %1 "),
				"[_%-%./]+",
				" "
			)
		)
	)
	for _, word in FOLIAGE_WORDS do
		if string.find(spaced, "%f[%a]" .. word .. "%f[%A]") then
			return true
		end
	end
	return false
end

local PROTECTED_NAMES = {
	lobby = true,
	raid = true,
	houses = true,
	blocks = true,
	extracts = true,
	spawns = true,
	dacha = true,
	panel = true,
	shop = true,
	kiosk = true,
	vendor = true,
	quartermaster = true,
	camera = true,
	terrain = true,
	northblock = true,
	southblock = true,
	westblock = true,
	eastblock = true,
}

function FoliagePlan.isProtectedName(name: string): boolean
	if string.sub(name, 1, 3) == "ZE_" or string.sub(name, 1, 3) == "ze_" then
		return true
	end
	return PROTECTED_NAMES[string.lower(name)] == true
end

function FoliagePlan.isFoliageFolderName(name: string): boolean
	local n = string.lower(name)
	return n == "foliage"
		or n == "trees"
		or n == "tree"
		or n == "bushes"
		or n == "bush"
		or n == "shrubs"
		or n == "shrub"
		or n == "forest"
		or n == "treepack"
		or n == "tree pack"
		or n == "treemodels"
end

-- Tall and not much wider than tall (buildings are usually wider). Used only as a fallback.
function FoliagePlan.looksLikeTree(
	sizeX: number,
	sizeY: number,
	sizeZ: number,
	minHeight: number
): boolean
	local width = math.max(sizeX, sizeZ)
	return sizeY >= minHeight and sizeY >= width * 0.8
end

-- Hits are world XZ points where inward horizontal rays first touch the trunk.
-- Centre is the centroid; radius is the furthest hit (the silhouette).
function FoliagePlan.trunkFromHits(hits: { Point }): (number?, number?, number?)
	if #hits < 3 then
		return nil, nil, nil
	end
	local sx, sz = 0, 0
	for _, h in hits do
		sx += h.X
		sz += h.Z
	end
	local cx, cz = sx / #hits, sz / #hits
	local maxR = 0
	for _, h in hits do
		local dx, dz = h.X - cx, h.Z - cz
		local r = math.sqrt(dx * dx + dz * dz)
		if r > maxR then
			maxR = r
		end
	end
	if maxR <= 0 then
		return nil, nil, nil
	end
	return cx, cz, maxR
end

return table.freeze(FoliagePlan)
