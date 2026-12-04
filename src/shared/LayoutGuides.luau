--!strict
-- Edit-mode placement guides (pure; unit-tested). `tools/gen-guides.luau` turns these into the
-- Rojo model files that appear as Workspace.Layout.Guides. The server destroys them at runtime.
-- Everything comes from Config / RaidLayout, so it matches what the map builders generate.
-- Coordinates are world studs. Raid guides take the raid origin (0 in the raid place, +Config.Raid.InPlaceOffset
-- on Z for the in-place Studio raid that runs inside the lobby place).
local Config = require(script.Parent.Config)
local RaidLayout = require(script.Parent.RaidLayout)

local LayoutGuides = {}

export type Guide = {
	Name: string,
	Kind: "Block" | "Disc",
	X: number,
	Y: number,
	Z: number,
	SX: number, -- Disc: SX is the thickness, SY and SZ the diameter
	SY: number,
	SZ: number,
	Color: { number }, -- 0-255
	Alpha: number, -- transparency, 0 solid .. 1 invisible
	Neon: boolean,
}
export type Rect = { X0: number, X1: number, Z0: number, Z1: number }

local WHITE = { 235, 235, 235 }
local YELLOW = { 255, 210, 60 }
local BLUE = { 70, 150, 255 }
local GREEN = { 70, 200, 110 }
local CYAN = { 60, 220, 220 }
local RED = { 240, 70, 60 }
local ASPHALT = { 60, 62, 66 }
local GROUND = { 110, 120, 105 }

local BAR = 0.8 -- outline thickness

local function fill(
	out: { Guide },
	name: string,
	r: Rect,
	top: number,
	thickness: number,
	color: { number },
	alpha: number
)
	table.insert(out, {
		Name = name,
		Kind = "Block",
		X = (r.X0 + r.X1) / 2,
		Y = top - thickness / 2,
		Z = (r.Z0 + r.Z1) / 2,
		SX = r.X1 - r.X0,
		SY = thickness,
		SZ = r.Z1 - r.Z0,
		Color = color,
		Alpha = alpha,
		Neon = false,
	})
end

local function outline(out: { Guide }, name: string, r: Rect, y: number, color: { number })
	local w, d = r.X1 - r.X0, r.Z1 - r.Z0
	local cx, cz = (r.X0 + r.X1) / 2, (r.Z0 + r.Z1) / 2
	local bars: { { Tag: string, X: number, Z: number, SX: number, SZ: number } } = {
		{ Tag = "N", X = cx, Z = r.Z0, SX = w + BAR, SZ = BAR },
		{ Tag = "S", X = cx, Z = r.Z1, SX = w + BAR, SZ = BAR },
		{ Tag = "W", X = r.X0, Z = cz, SX = BAR, SZ = d - BAR },
		{ Tag = "E", X = r.X1, Z = cz, SX = BAR, SZ = d - BAR },
	}
	for _, b in bars do
		table.insert(out, {
			Name = name .. " " .. b.Tag,
			Kind = "Block",
			X = b.X,
			Y = y,
			Z = b.Z,
			SX = b.SX,
			SY = 0.3,
			SZ = b.SZ,
			Color = color,
			Alpha = 0.35,
			Neon = true,
		})
	end
end

local function disc(
	out: { Guide },
	name: string,
	x: number,
	y: number,
	z: number,
	radius: number,
	color: { number }
)
	table.insert(out, {
		Name = name,
		Kind = "Disc",
		X = x,
		Y = y,
		Z = z,
		SX = 0.2,
		SY = radius * 2,
		SZ = radius * 2,
		Color = color,
		Alpha = 0.75,
		Neon = false,
	})
end

local function around(cx: number, cz: number, sx: number, sz: number, margin: number): Rect
	return {
		X0 = cx - sx / 2 - margin,
		X1 = cx + sx / 2 + margin,
		Z0 = cz - sz / 2 - margin,
		Z1 = cz + sz / 2 + margin,
	}
end

-- Lobby station footprints (authored studs). Mirrors MapBuilder.
type Station = { Name: string, X: number, Z: number, SX: number, SZ: number }
LayoutGuides.LobbyStations = {
	{ Name = "Player spawn", X = 0, Z = 6, SX = 8, SZ = 8 },
	{ Name = "Stash cage", X = -22, Z = -6, SX = 8, SZ = 6 },
	{ Name = "Vendor kiosk", X = 22, Z = -8, SX = 8, SZ = 6 },
	{ Name = "Gear bench", X = -22, Z = 16, SX = 8, SZ = 3.2 },
	{ Name = "Raid queue pad", X = 24, Z = 28, SX = 18, SZ = 18 },
	{ Name = "Vendor NPC", X = 22, Z = -5, SX = 2, SZ = 2 },
	{ Name = "Quartermaster NPC", X = 0, Z = -22, SX = 2, SZ = 2 },
} :: { Station }

-- World studs. The lot is the default 270 x 270; it shrinks around the buildings at runtime
-- once all three lobby buildings exist.
function LayoutGuides.lobby(): { Guide }
	local out: { Guide } = {}
	local s = Config.World.Scale
	local top = s * 1 -- lot top: authored 1 stud
	local half = 90 * s
	local lot: Rect = { X0 = -half, X1 = half, Z0 = -half, Z1 = half }
	fill(out, "Lobby ground (default lot, top = ground level)", lot, top, 0.2, GROUND, 0.88)
	outline(out, "Lobby lot edge", lot, top + 0.1, WHITE)
	local b = Config.Buildings
	local st = b.LobbyStations
	local stations: Rect = { X0 = st.X0, X1 = st.X1, Z0 = st.Z0, Z1 = st.Z1 }
	local g = b.LobbyStationGap
	local keep: Rect = { X0 = st.X0 - g, X1 = st.X1 + g, Z0 = st.Z0 - g, Z1 = st.Z1 + g }
	outline(out, "Lobby stations area", stations, top + 0.1, BLUE)
	outline(out, "Auto-placed lobby buildings stay outside this line", keep, top + 0.1, YELLOW)
	for _, st2 in LayoutGuides.LobbyStations do
		local r = around(st2.X * s, st2.Z * s, st2.SX * s, st2.SZ * s, 0)
		fill(out, "Lobby: " .. st2.Name, r, top + 0.2, 0.2, BLUE, 0.5)
	end
	return out
end

-- origin: where the raid map sits in this place (raid place: 0, 0; in-place Studio raid: 0, 2800).
function LayoutGuides.raid(originX: number, originZ: number): { Guide }
	local out: { Guide } = {}
	local s = Config.World.Scale
	local size = RaidLayout.Size
	local function world(r: Rect): Rect
		return { X0 = originX + r.X0, X1 = originX + r.X1, Z0 = originZ + r.Z0, Z1 = originZ + r.Z1 }
	end
	local ground: Rect = {
		X0 = (size.X0 - 10) * s,
		X1 = (size.X1 + 10) * s,
		Z0 = (size.Z0 - 10) * s,
		Z1 = (size.Z1 + 10) * s,
	}
	local top = 0.5 * s -- grass top: authored 0.5
	fill(out, "Raid ground (top = ground level)", world(ground), top, 0.2, GROUND, 0.9)
	outline(
		out,
		"Raid map bounds (fence)",
		world({ X0 = size.X0 * s, X1 = size.X1 * s, Z0 = size.Z0 * s, Z1 = size.Z1 * s }),
		top + 0.15,
		WHITE
	)
	local roadNames = { "Raid road X", "Raid road Z" }
	for i, r in RaidLayout.roadRects(s) do
		fill(out, roadNames[i], world(r), top + 0.35, 0.2, ASPHALT, 0.45)
	end
	for _, ex in RaidLayout.Extracts do
		local pad = around(ex.X * s, ex.Z * s, ex.SX * s, ex.SZ * s, 0)
		fill(out, "Raid extract: " .. ex.Name, world(pad), top + 0.45, 0.2, GREEN, 0.4)
		outline(
			out,
			"Raid extract keep-clear: " .. ex.Name,
			world(around(ex.X * s, ex.Z * s, ex.SX * s, ex.SZ * s, Config.Buildings.ExtractMargin)),
			top + 0.2,
			GREEN
		)
	end
	for i, sp in RaidLayout.Spawns do
		disc(
			out,
			"Raid player spawn " .. i,
			originX + sp.X * s,
			top + 0.3,
			originZ + sp.Z * s,
			Config.Buildings.SpawnRadius,
			CYAN
		)
	end
	for i, zs in RaidLayout.ZombieSpawns do
		disc(
			out,
			"Raid zombie spawn " .. i,
			originX + zs.X * s,
			top + 0.35,
			originZ + zs.Z * s,
			Config.Buildings.ZombieSpawnRadius,
			RED
		)
	end
	return out
end

return LayoutGuides
