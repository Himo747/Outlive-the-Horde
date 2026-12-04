--!strict
-- Pure building placement (unit-tested, no engine types): asset-name matching,
-- 2D oriented-box overlap, road-frontage lots for the raid, the three-building
-- lobby layout (L-shaped corner), and crate counts from interior floor area.
-- All coordinates are world studs relative to the map origin, X/Z on the ground.
-- Yaw follows CFrame.Angles(0, yaw, 0): a local (x, z) maps to
-- (x*cos + z*sin, -x*sin + z*cos). Building yaws are multiples of 90 degrees.
local BuildingPlan = {}

export type Side = "+X" | "-X" | "+Z" | "-Z"
export type OBB = { X: number, Z: number, HX: number, HZ: number, Yaw: number }
export type Circle = { X: number, Z: number, R: number }
export type Rect = { X0: number, X1: number, Z0: number, Z1: number }
export type Blockers = { Boxes: { OBB }, Circles: { Circle } }
export type Footprint = { Id: string, SX: number, SZ: number, Front: Side }
export type Placement = { Id: string, X: number, Z: number, Yaw: number, Box: OBB }
export type Point2 = { X: number, Z: number }

local HALF_PI = math.pi / 2
BuildingPlan.Yaws = { 0, HALF_PI, math.pi, 3 * HALF_PI }

-- ── Names ──

-- Lowercase, collapse runs of space/underscore/dash, tidy "( interior )".
function BuildingPlan.normName(name: string): string
	local s = string.lower(name)
	s = (string.gsub(s, "[%s_%-]+", " "))
	s = (string.gsub(s, "%(%s*", "("))
	s = (string.gsub(s, "%s*%)", ")"))
	s = (string.gsub(s, "^%s+", ""))
	s = (string.gsub(s, "%s+$", ""))
	return s
end

-- "Lobby Building 3", "lobby_building3", "LobbyBuilding 2" -> 3 / 3 / 2.
function BuildingPlan.lobbyIndex(name: string): number?
	local n = BuildingPlan.normName(name)
	local d = string.match(n, "lobby ?buildings? ?#?(%d+)")
	if d then
		return tonumber(d)
	end
	return nil
end

function BuildingPlan.isInterior(name: string): boolean
	return string.find(BuildingPlan.normName(name), "(interior)", 1, true) ~= nil
end

function BuildingPlan.isDoorName(name: string): boolean
	local n = BuildingPlan.normName(name)
	if string.find(n, "indoor", 1, true) then
		return false
	end
	return string.find(n, "door", 1, true) ~= nil
		or string.find(n, "entrance", 1, true) ~= nil
		or string.find(n, "entry", 1, true) ~= nil
end

-- ── Geometry ──

function BuildingPlan.rot(x: number, z: number, yaw: number): (number, number)
	local c, s = math.cos(yaw), math.sin(yaw)
	return x * c + z * s, -x * s + z * c
end

function BuildingPlan.sideVec(side: Side): (number, number)
	if side == "+X" then
		return 1, 0
	elseif side == "-X" then
		return -1, 0
	elseif side == "+Z" then
		return 0, 1
	end
	return 0, -1
end

-- The 90-degree yaw that turns the local `side` to point along (dx, dz).
function BuildingPlan.yawToFace(side: Side, dx: number, dz: number): number
	local sx, sz = BuildingPlan.sideVec(side)
	local best, bestDot = 0, -math.huge
	for _, yaw in BuildingPlan.Yaws do
		local wx, wz = BuildingPlan.rot(sx, sz, yaw)
		local d = wx * dx + wz * dz
		if d > bestDot + 1e-9 then
			best, bestDot = yaw, d
		end
	end
	return best
end

function BuildingPlan.box(x: number, z: number, sx: number, sz: number, yaw: number): OBB
	return { X = x, Z = z, HX = sx / 2, HZ = sz / 2, Yaw = yaw }
end

-- World axis-aligned half extents of an oriented box.
function BuildingPlan.extents(o: OBB): (number, number)
	local c, s = math.abs(math.cos(o.Yaw)), math.abs(math.sin(o.Yaw))
	return o.HX * c + o.HZ * s, o.HX * s + o.HZ * c
end

local function axes(o: OBB): { Point2 }
	local ax, az = BuildingPlan.rot(1, 0, o.Yaw)
	local bx, bz = BuildingPlan.rot(0, 1, o.Yaw)
	return { { X = ax, Z = az }, { X = bx, Z = bz } }
end

local function radius(o: OBB, ux: number, uz: number): number
	local list = axes(o)
	return o.HX * math.abs(list[1].X * ux + list[1].Z * uz)
		+ o.HZ * math.abs(list[2].X * ux + list[2].Z * uz)
end

-- Separating-axis test. True when the boxes overlap or are closer than `margin`.
function BuildingPlan.overlap(a: OBB, b: OBB, margin: number): boolean
	local dx, dz = b.X - a.X, b.Z - a.Z
	local all = axes(a)
	for _, u in axes(b) do
		table.insert(all, u)
	end
	for _, u in all do
		local dist = math.abs(dx * u.X + dz * u.Z)
		if dist >= radius(a, u.X, u.Z) + radius(b, u.X, u.Z) + margin then
			return false
		end
	end
	return true
end

function BuildingPlan.circleHits(c: Circle, o: OBB, margin: number): boolean
	local lx, lz = BuildingPlan.rot(c.X - o.X, c.Z - o.Z, -o.Yaw)
	local px = math.clamp(lx, -o.HX, o.HX)
	local pz = math.clamp(lz, -o.HZ, o.HZ)
	local ddx, ddz = lx - px, lz - pz
	local r = c.R + margin
	return ddx * ddx + ddz * ddz < r * r
end

function BuildingPlan.inSquare(o: OBB, half: number): boolean
	local ex, ez = BuildingPlan.extents(o)
	return o.X - ex >= -half and o.X + ex <= half and o.Z - ez >= -half and o.Z + ez <= half
end

function BuildingPlan.hitsRect(o: OBB, r: Rect, margin: number): boolean
	local cx, cz = (r.X0 + r.X1) / 2, (r.Z0 + r.Z1) / 2
	return BuildingPlan.overlap(o, BuildingPlan.box(cx, cz, r.X1 - r.X0, r.Z1 - r.Z0, 0), margin)
end

function BuildingPlan.blocked(o: OBB, blockers: Blockers, margin: number): boolean
	for _, b in blockers.Boxes do
		if BuildingPlan.overlap(o, b, margin) then
			return true
		end
	end
	for _, c in blockers.Circles do
		if BuildingPlan.circleHits(c, o, margin) then
			return true
		end
	end
	return false
end

-- Door side from door-named parts (positions relative to the bbox centre, in the
-- model's local axes). The most exterior door wins. Nil if there are none.
function BuildingPlan.doorSide(points: { Point2 }, hx: number, hz: number): Side?
	local best: Point2? = nil
	local bestEdge = -math.huge
	for _, p in points do
		local e = math.max(math.abs(p.X) / math.max(hx, 1e-3), math.abs(p.Z) / math.max(hz, 1e-3))
		if e > bestEdge then
			best, bestEdge = p, e
		end
	end
	if not best then
		return nil
	end
	local nx = math.abs(best.X) / math.max(hx, 1e-3)
	local nz = math.abs(best.Z) / math.max(hz, 1e-3)
	if nx > nz then
		return if best.X > 0 then "+X" else "-X"
	end
	return if best.Z > 0 then "+Z" else "-Z"
end

-- ── Deterministic helpers ──

function BuildingPlan.shuffle<T>(list: { T }, rand: () -> number): { T }
	local out = table.clone(list)
	for i = #out, 2, -1 do
		local j = math.clamp(math.floor(rand() * i) + 1, 1, i)
		out[i], out[j] = out[j], out[i]
	end
	return out
end

-- ── Raid: road frontage ──

export type FrontageOpts = {
	Half: number, -- usable half size of the square map (inside the fence)
	RoadHalf: number, -- half width of each cross road
	Setback: number, -- between the road edge and a building front
	Gap: number, -- min clear gap between two buildings
	IntersectionClear: number, -- keep the crossing open
	Step: number, -- how far to slide when nothing fits
	Max: number, -- total building cap (repeats included)
	AllowRepeats: boolean,
	Blockers: Blockers,
	BlockMargin: number,
}

type Lane = { AX: number, AZ: number, NX: number, NZ: number }

local function lanes(): { Lane }
	return {
		{ AX = 1, AZ = 0, NX = 0, NZ = -1 },
		{ AX = 1, AZ = 0, NX = 0, NZ = 1 },
		{ AX = -1, AZ = 0, NX = 0, NZ = -1 },
		{ AX = -1, AZ = 0, NX = 0, NZ = 1 },
		{ AX = 0, AZ = 1, NX = 1, NZ = 0 },
		{ AX = 0, AZ = 1, NX = -1, NZ = 0 },
		{ AX = 0, AZ = -1, NX = 1, NZ = 0 },
		{ AX = 0, AZ = -1, NX = -1, NZ = 0 },
	}
end

-- Try one footprint at road distance `t` on a lane. Returns the box and its length along the road.
local function fitAt(fp: Footprint, lane: Lane, t: number, o: FrontageOpts): (OBB, number, number)
	local yaw = BuildingPlan.yawToFace(fp.Front, -lane.NX, -lane.NZ)
	local probe = BuildingPlan.box(0, 0, fp.SX, fp.SZ, yaw)
	local ex, ez = BuildingPlan.extents(probe)
	local along = if lane.AX ~= 0 then ex * 2 else ez * 2
	local depth = if lane.AX ~= 0 then ez * 2 else ex * 2
	local a = t + along / 2
	local n = o.RoadHalf + o.Setback + depth / 2
	local box =
		BuildingPlan.box(lane.AX * a + lane.NX * n, lane.AZ * a + lane.NZ * n, fp.SX, fp.SZ, yaw)
	return box, along, yaw
end

-- Lay buildings along both sides of the cross roads, fronts facing the road.
-- Every distinct footprint gets a chance first; repeats only fill leftover frontage.
-- Returns the placements and the ids that never fit (to log as skipped).
function BuildingPlan.frontage(
	footprints: { Footprint },
	o: FrontageOpts,
	rand: () -> number
): ({ Placement }, { string })
	local out: { Placement } = {}
	if #footprints == 0 or o.Max <= 0 then
		local skipped = {}
		for _, fp in footprints do
			table.insert(skipped, fp.Id)
		end
		return out, skipped
	end
	local pending = BuildingPlan.shuffle(footprints, rand)
	local placedIds: { [string]: boolean } = {}
	local boxes: { OBB } = {}
	local function free(box: OBB): boolean
		if not BuildingPlan.inSquare(box, o.Half) then
			return false
		end
		for _, b in boxes do
			if BuildingPlan.overlap(box, b, o.Gap) then
				return false
			end
		end
		return not BuildingPlan.blocked(box, o.Blockers, o.BlockMargin)
	end
	for _, lane in BuildingPlan.shuffle(lanes(), rand) do
		local t = o.RoadHalf + o.IntersectionClear
		while t < o.Half and #out < o.Max do
			local candidates: { Footprint } = {}
			for _, fp in pending do
				table.insert(candidates, fp)
			end
			if o.AllowRepeats then
				for _, fp in BuildingPlan.shuffle(footprints, rand) do
					if placedIds[fp.Id] then
						table.insert(candidates, fp)
					end
				end
			end
			local done = false
			for _, fp in candidates do
				local box, along, yaw = fitAt(fp, lane, t, o)
				if t + along <= o.Half and free(box) then
					table.insert(out, { Id = fp.Id, X = box.X, Z = box.Z, Yaw = yaw, Box = box })
					table.insert(boxes, box)
					placedIds[fp.Id] = true
					local idx = table.find(pending, fp)
					if idx then
						table.remove(pending, idx)
					end
					t += along + o.Gap
					done = true
					break
				end
			end
			if not done then
				if #candidates == 0 then
					break
				end
				t += o.Step
			end
		end
	end
	local skipped: { string } = {}
	for _, fp in pending do
		table.insert(skipped, fp.Id)
	end
	return out, skipped
end

-- ── Lobby: three buildings, the L in the north-west corner ──

-- Points are sample positions of the building's parts relative to its bbox centre
-- (local axes). Returns the sign of the emptiest quadrant (the inside of the L),
-- or nil when no quadrant is clearly emptier than the others.
function BuildingPlan.emptyQuadrant(points: { Point2 }): (number?, number?)
	local counts: { [string]: number } = { pp = 0, pn = 0, np = 0, nn = 0 }
	for _, p in points do
		local key = (if p.X >= 0 then "p" else "n") .. (if p.Z >= 0 then "p" else "n")
		counts[key] += 1
	end
	local minKey, minN, maxN = "pp", math.huge, 0
	for key, n in counts do
		if n < minN then
			minKey, minN = key, n
		end
		maxN = math.max(maxN, n)
	end
	if maxN == 0 or minN > maxN * 0.4 then
		return nil, nil
	end
	local qx = if string.sub(minKey, 1, 1) == "p" then 1 else -1
	local qz = if string.sub(minKey, 2, 2) == "p" then 1 else -1
	return qx, qz
end

-- Yaw that puts the L's elbow (opposite its empty quadrant) at world corner (cx, cz).
function BuildingPlan.elbowYaw(
	emptyX: number,
	emptyZ: number,
	cornerX: number,
	cornerZ: number
): number
	local ex, ez = -emptyX, -emptyZ
	local best, bestDot = 0, -math.huge
	for _, yaw in BuildingPlan.Yaws do
		local wx, wz = BuildingPlan.rot(ex, ez, yaw)
		local d = wx * cornerX + wz * cornerZ
		if d > bestDot + 1e-9 then
			best, bestDot = yaw, d
		end
	end
	return best
end

export type LobbyInput = {
	Half: number, -- half size of the lobby lot (world studs)
	Inset: number,
	Gap: number,
	KeepOut: Rect, -- stations and spawn stay clear
	Corner: { SX: number, SZ: number, Yaw: number }?, -- Lobby Building 3 (L)
	East: Footprint?, -- Lobby Building 1
	South: Footprint?, -- Lobby Building 2
}
export type LobbyOut = {
	Corner: Placement?,
	East: Placement?,
	South: Placement?,
	Half: number, -- lot half size needed to hold all three
}

local function pushOut(box: OBB, nx: number, nz: number, keepOut: Rect, gap: number): OBB
	local b = box
	for _ = 1, 200 do
		if not BuildingPlan.hitsRect(b, keepOut, gap) then
			return b
		end
		b = BuildingPlan.box(b.X + nx * 2, b.Z + nz * 2, b.HX * 2, b.HZ * 2, b.Yaw)
	end
	return b
end

function BuildingPlan.lobby(i: LobbyInput): LobbyOut
	local out: LobbyOut = { Half = i.Half }
	local placed: { OBB } = {}
	local function clear(b: OBB): boolean
		for _, p in placed do
			if BuildingPlan.overlap(b, p, i.Gap) then
				return false
			end
		end
		return true
	end
	local corner = i.Corner
	if corner then
		local probe = BuildingPlan.box(0, 0, corner.SX, corner.SZ, corner.Yaw)
		local ex, ez = BuildingPlan.extents(probe)
		local b = BuildingPlan.box(
			-i.Half + ex + i.Inset,
			-i.Half + ez + i.Inset,
			corner.SX,
			corner.SZ,
			corner.Yaw
		)
		b = pushOut(b, -0.7071, -0.7071, i.KeepOut, i.Gap)
		table.insert(placed, b)
		out.Corner = { Id = "Lobby Building 3", X = b.X, Z = b.Z, Yaw = b.Yaw, Box = b }
	end
	local function edge(
		fp: Footprint,
		nx: number,
		nz: number,
		slideX: number,
		slideZ: number
	): Placement
		local yaw = BuildingPlan.yawToFace(fp.Front, -nx, -nz)
		local probe = BuildingPlan.box(0, 0, fp.SX, fp.SZ, yaw)
		local ex, ez = BuildingPlan.extents(probe)
		local bx = if nx ~= 0 then nx * (i.Half - ex - i.Inset) else 0
		local bz = if nz ~= 0 then nz * (i.Half - ez - i.Inset) else 0
		local b = BuildingPlan.box(bx, bz, fp.SX, fp.SZ, yaw)
		local step = 0
		while not clear(b) and step < 400 do
			step += 1
			b = BuildingPlan.box(bx + slideX * step * 2, bz + slideZ * step * 2, fp.SX, fp.SZ, yaw)
		end
		b = pushOut(b, nx, nz, i.KeepOut, i.Gap)
		table.insert(placed, b)
		return { Id = fp.Id, X = b.X, Z = b.Z, Yaw = yaw, Box = b }
	end
	if i.East then
		out.East = edge(i.East, 1, 0, 0, 1) -- slide south, away from the north-west L
	end
	if i.South then
		out.South = edge(i.South, 0, 1, -1, 0) -- slide west, away from the east block
	end
	local need = i.Half
	for _, b in placed do
		local ex, ez = BuildingPlan.extents(b)
		need = math.max(need, math.abs(b.X) + ex + i.Inset, math.abs(b.Z) + ez + i.Inset)
	end
	out.Half = need
	return out
end

-- ── Crates ──

-- Crates scale with interior floor area: area / areaPer, jittered by +/-25%, clamped.
-- No detected interior means no crates (there is nowhere safe to put one).
function BuildingPlan.crateCount(
	area: number,
	areaPer: number,
	minN: number,
	maxN: number,
	u: number
): number
	if area <= 0 or areaPer <= 0 then
		return 0
	end
	local base = area / areaPer
	local jitter = 0.75 + 0.5 * math.clamp(u, 0, 1)
	local n = math.floor(base * jitter + 0.5)
	return math.clamp(n, minN, maxN)
end

export type Cell = { X: number, Y: number, Z: number, Wall: boolean }

-- Greedy spaced pick: wall-adjacent cells first, then the rest, at least `spacing`
-- apart on the same floor (cells more than `floorGap` apart in Y are on other floors).
function BuildingPlan.pickSpots(
	cells: { Cell },
	count: number,
	spacing: number,
	floorGap: number,
	rand: () -> number
): { Cell }
	local walls: { Cell } = {}
	local rest: { Cell } = {}
	for _, c in cells do
		table.insert(if c.Wall then walls else rest, c)
	end
	local order = BuildingPlan.shuffle(walls, rand)
	for _, c in BuildingPlan.shuffle(rest, rand) do
		table.insert(order, c)
	end
	local out: { Cell } = {}
	for _, c in order do
		if #out >= count then
			break
		end
		local ok = true
		for _, p in out do
			if math.abs(p.Y - c.Y) < floorGap then
				local dx, dz = p.X - c.X, p.Z - c.Z
				if dx * dx + dz * dz < spacing * spacing then
					ok = false
					break
				end
			end
		end
		if ok then
			table.insert(out, c)
		end
	end
	return out
end

function BuildingPlan.weightedPick(
	weights: { [string]: number },
	order: { string },
	u: number
): string
	local total = 0
	for _, k in order do
		total += math.max(weights[k] or 0, 0)
	end
	if total <= 0 then
		return order[1]
	end
	local r = math.clamp(u, 0, 1) * total
	for _, k in order do
		r -= math.max(weights[k] or 0, 0)
		if r <= 0 then
			return k
		end
	end
	return order[#order]
end

return table.freeze(BuildingPlan)
