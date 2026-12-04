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

-- Same building, ignoring copies: "House A (Interior) 2" and "house_a (interior)" match.
function BuildingPlan.baseName(name: string): string
	local n = BuildingPlan.normName(name)
	local upto = string.match(n, "^(.-%(interior%))")
	if upto then
		return upto
	end
	return (string.gsub(n, "%s*#?%d+$", ""))
end

export type YawItem = { Yaw: number, W: number }

-- The yaw (radians, -45..45 degrees) the walls of a building run at, from its parts' own
-- yaws weighted by size. Only the angle modulo 90 degrees matters for axis-aligned probes.
function BuildingPlan.dominantYaw(items: { YawItem }): number
	local sn, cs = 0, 0
	for _, it in items do
		sn += it.W * math.sin(4 * it.Yaw)
		cs += it.W * math.cos(4 * it.Yaw)
	end
	if math.abs(sn) < 1e-9 and math.abs(cs) < 1e-9 then
		return 0
	end
	local yaw = math.atan2(sn, cs) / 4
	if math.abs(yaw) < math.rad(0.5) then
		return 0
	end
	return yaw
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

-- ── Front, doorways, footprint ──

local SIDE_ORDER: { Side } = { "-Z", "+Z", "+X", "-X" }

export type SideScore = { Doors: number, Openings: number, Detail: number, Length: number }
export type Notch = { QX: number, QZ: number, W: number, D: number, Frac: number }
export type Gap = { I0: number, I1: number, Wall: number }

function BuildingPlan.isDetailName(name: string): boolean
	local n = BuildingPlan.normName(name)
	for _, key in { "balcon", "porch", "canopy", "awning", "stair", "step", "entr", "window" } do
		if string.find(n, key, 1, true) then
			return true
		end
	end
	return false
end

-- A name that is the door leaf itself (not its frame, handle, mat, ...).
function BuildingPlan.isDoorLeafName(name: string): boolean
	if not BuildingPlan.isDoorName(name) then
		return false
	end
	local n = BuildingPlan.normName(name)
	for _, bad in
		{
			"frame",
			"handle",
			"knob",
			"mat",
			"step",
			"stair",
			"lock",
			"hinge",
			"jamb",
			"trim",
			"window",
			"glass",
			"arch",
			"sign",
			"bell",
			"doorway",
			"light",
			"lamp",
			"canopy",
			"porch",
		}
	do
		if string.find(n, bad, 1, true) then
			return false
		end
	end
	return true
end

-- Picks the facade that should face the street / courtyard. Named door parts beat
-- ray-detected doorways, which beat window/balcony/yard clutter, which beats length.
-- Ties keep `default` when it is among the best.
function BuildingPlan.frontSide(scores: { [string]: SideScore }, default: Side): (Side, string)
	local order: { Side } = { default }
	for _, sd in SIDE_ORDER do
		table.insert(order, sd)
	end
	local function total(s: SideScore): number
		return s.Doors * 10000 + s.Openings * 1000 + s.Detail * 3 + s.Length
	end
	local best: Side = default
	local bestT = -math.huge
	for _, side in order do
		local s = scores[side]
		if s and total(s) > bestT + 1e-6 then
			best, bestT = side :: Side, total(s)
		end
	end
	-- The best side that is strictly worse decides what to call the reason.
	local runner: SideScore = { Doors = 0, Openings = 0, Detail = 0, Length = 0 }
	local runnerT = -math.huge
	local anyWorse = false
	for _, side in order do
		local s = scores[side]
		if s and total(s) < bestT - 1e-6 and total(s) > runnerT then
			runner, runnerT = s, total(s)
			anyWorse = true
		end
	end
	local b = scores[best]
	local reason = "tie, kept default"
	if b and anyWorse then
		if b.Doors > runner.Doors then
			reason = "named door parts"
		elseif b.Openings > runner.Openings then
			reason = "doorway openings"
		elseif b.Detail > runner.Detail then
			reason = "most windows/balconies/yard details"
		elseif b.Length > runner.Length then
			reason = "longest facade"
		end
	end
	return best, reason
end

-- Doorways from a horizontal ray profile swept along one facade. profile[i] is how far
-- the ray travelled before hitting something. A doorway is a short run that is deeper
-- than the wall on both sides (recess or open hole), ending back on the same plane.
function BuildingPlan.profileGaps(
	profile: { number },
	step: number,
	minW: number,
	maxW: number,
	depth: number
): { Gap }
	local out: { Gap } = {}
	local n = #profile
	local i = 2
	while i <= n do
		if profile[i] - profile[i - 1] >= depth then
			local level = profile[i - 1]
			local j = i
			while j <= n and profile[j] >= level + depth * 0.8 do
				j += 1
			end
			local took = false
			if j <= n and math.abs(profile[j] - level) <= 1 then
				local w = (j - i) * step
				if w >= minW and w <= maxW then
					table.insert(out, { I0 = i, I1 = j - 1, Wall = math.min(level, profile[j]) })
					took = true
				end
			end
			-- A run that is too wide (an L's notch) may hold a doorway of its own.
			i = if took then j else i + 1
		else
			i += 1
		end
	end
	return out
end

-- Footprint grid (occ[i][j], i along +X, j along +Z, cells of sx/nx by sz/nz). Finds the
-- biggest empty rectangle anchored at one bbox corner: the inside of an L.
function BuildingPlan.notch(
	occ: { { boolean } },
	nx: number,
	nz: number,
	sx: number,
	sz: number,
	minFrac: number
): Notch?
	if nx < 2 or nz < 2 then
		return nil
	end
	local cw, ch = sx / nx, sz / nz
	local best: Notch? = nil
	local bestCells = 0
	for _, qx in { -1, 1 } do
		for _, qz in { -1, 1 } do
			local minH = nz
			for k = 1, nx do
				local i = if qx < 0 then k else nx - k + 1
				local h = 0
				for m = 1, nz do
					local j = if qz < 0 then m else nz - m + 1
					if occ[i][j] then
						break
					end
					h += 1
				end
				minH = math.min(minH, h)
				if minH == 0 then
					break
				end
				if k * minH > bestCells then
					bestCells = k * minH
					best = {
						QX = qx,
						QZ = qz,
						W = k * cw,
						D = minH * ch,
						Frac = bestCells / (nx * nz),
					}
				end
			end
		end
	end
	if best and best.Frac >= minFrac and best.Frac <= 0.7 then
		return best
	end
	return nil
end

-- Door-shaped bounding box (world axes): returns height, width, thickness and which
-- horizontal axis is the thin one ("X" means the door faces +/-X).
function BuildingPlan.doorShape(
	sx: number,
	sy: number,
	sz: number
): (number, number, number, string)
	if sx < sz then
		return sy, sz, sx, "X"
	end
	return sy, sx, sz, "Z"
end

function BuildingPlan.doorSized(h: number, w: number, t: number): boolean
	return h >= 5 and h <= 12 and w >= 2 and w <= 9 and t <= 2 and t <= w * 0.6
end

-- Direction along the door leaf for an outward normal (up x n), as (x, z).
function BuildingPlan.alongOf(nx: number, nz: number): (number, number)
	return nz, -nx
end

-- Y (relative to the bbox centre) that should sit on the ground. A foundation that hangs
-- below the real floor is detected from doorway sills: when the door threshold is a little
-- above the lowest part, the threshold becomes ground level.
function BuildingPlan.baseLevel(bottom: number, sills: { number }, maxFoundation: number): number
	if #sills == 0 then
		return bottom
	end
	local s = table.clone(sills)
	table.sort(s)
	local med = s[math.ceil(#s / 2)]
	local d = med - bottom
	if d >= 0.25 and d <= maxFoundation then
		return med - 0.05
	end
	return bottom
end

-- Ground height for a footprint from ray hits: the median, or the highest point when
-- terrain is uneven (the caller fills terrain up to it). Also returns min and max.
function BuildingPlan.groundTarget(
	hits: { number },
	terrain: boolean
): (number, boolean, number, number)
	if #hits == 0 then
		return 0, false, 0, 0
	end
	local s = table.clone(hits)
	table.sort(s)
	local lo, hi = s[1], s[#s]
	if terrain and hi - lo > 0.75 then
		return hi, true, lo, hi
	end
	return s[math.ceil(#s / 2)], false, lo, hi
end

-- ── Lobby: three buildings framing the courtyard, the L in the north-west corner ──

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
	KeepOut: Rect, -- stations + spawn + a walking gap; buildings start at its edge
	Gap: number, -- min clear gap between two lobby buildings
	Blocked: { OBB }?, -- buildings already placed by hand: auto ones stay clear of them
	Corner: { SX: number, SZ: number, Notch: Notch?, Yaw: number? }?, -- Lobby Building 3 (L)
	East: Footprint?, -- Lobby Building 1
	South: Footprint?, -- Lobby Building 2
}
export type LobbyOut = {
	Corner: Placement?,
	East: Placement?,
	South: Placement?,
	Bounds: Rect, -- keep-out plus all three buildings (the lot is this plus a margin)
}

function BuildingPlan.lobby(i: LobbyInput): LobbyOut
	local k = i.KeepOut
	local out: LobbyOut = { Bounds = { X0 = k.X0, X1 = k.X1, Z0 = k.Z0, Z1 = k.Z1 } }
	local placed: { OBB } = {}
	local function clear(b: OBB): boolean
		for _, p in placed do
			if BuildingPlan.overlap(b, p, i.Gap) then
				return false
			end
		end
		return true
	end
	local function add(b: OBB)
		table.insert(placed, b)
		local ex, ez = BuildingPlan.extents(b)
		out.Bounds.X0 = math.min(out.Bounds.X0, b.X - ex)
		out.Bounds.X1 = math.max(out.Bounds.X1, b.X + ex)
		out.Bounds.Z0 = math.min(out.Bounds.Z0, b.Z - ez)
		out.Bounds.Z1 = math.max(out.Bounds.Z1, b.Z + ez)
	end
	local blocked = i.Blocked
	if blocked then
		for _, b in blocked do
			add(b)
		end
	end
	local corner = i.Corner
	if corner then
		local notch = corner.Notch
		local forced = corner.Yaw
		local yaw: number = if forced ~= nil
			then forced
			elseif notch then BuildingPlan.elbowYaw(notch.QX, notch.QZ, -1, -1)
			else 0
		-- The L's inside corner sits on the keep-out's north-west corner, so its two
		-- wings run along the north and west edges of the courtyard.
		local ex, ez = BuildingPlan.extents(BuildingPlan.box(0, 0, corner.SX, corner.SZ, yaw))
		local dx, dz = ex, ez
		if notch then
			dx, dz = BuildingPlan.rot(
				notch.QX * (corner.SX / 2 - notch.W),
				notch.QZ * (corner.SZ / 2 - notch.D),
				yaw
			)
		end
		local b = BuildingPlan.box(k.X0 - dx, k.Z0 - dz, corner.SX, corner.SZ, yaw)
		add(b)
		out.Corner = { Id = "Lobby Building 3", X = b.X, Z = b.Z, Yaw = yaw, Box = b }
	end
	-- East and south blocks: back to the courtyard keep-out, front toward its centre,
	-- centred on the side, slid along it only if the L is in the way.
	local function side(fp: Footprint, nx: number, nz: number): Placement
		local yaw = BuildingPlan.yawToFace(fp.Front, -nx, -nz)
		local ex, ez = BuildingPlan.extents(BuildingPlan.box(0, 0, fp.SX, fp.SZ, yaw))
		local bx: number, bz: number = 0, 0
		if nx ~= 0 then
			bx = if nx > 0 then k.X1 + ex else k.X0 - ex
			bz = (k.Z0 + k.Z1) / 2
		else
			bz = if nz > 0 then k.Z1 + ez else k.Z0 - ez
			bx = (k.X0 + k.X1) / 2
		end
		local b = BuildingPlan.box(bx, bz, fp.SX, fp.SZ, yaw)
		for n = 1, 200 do
			if clear(b) then
				break
			end
			local off = math.ceil(n / 2) * 2 * (if n % 2 == 1 then 1 else -1)
			b = BuildingPlan.box(
				bx + (if nx == 0 then off else 0),
				bz + (if nx ~= 0 then off else 0),
				fp.SX,
				fp.SZ,
				yaw
			)
		end
		add(b)
		return { Id = fp.Id, X = b.X, Z = b.Z, Yaw = yaw, Box = b }
	end
	if i.East then
		out.East = side(i.East, 1, 0)
	end
	if i.South then
		out.South = side(i.South, 0, 1)
	end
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
