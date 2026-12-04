--!strict
-- Raid greybox layout (pure; unit-tested). Coordinates are relative to the raid origin.
-- In Studio's in-place fallback the origin is shifted so the lobby courtyard stays put.
local RaidLayout = {}

export type Vec = { X: number, Z: number }
export type Rect = { X0: number, X1: number, Z0: number, Z1: number }
export type House = { Kind: string, X: number, Z: number, SX: number, SZ: number, Yaw: number }
export type Extract = { Name: string, X: number, Z: number, SX: number, SZ: number }

RaidLayout.Size = { X0 = -220, X1 = 220, Z0 = -220, Z1 = 220 }
RaidLayout.MinSpawnSpacing = 40

-- 20 edge spawns, well spaced, so 20 players don't land in the same yard.
RaidLayout.Spawns = {
	{ X = -180, Z = -180 },
	{ X = -80, Z = -190 },
	{ X = 40, Z = -185 },
	{ X = 160, Z = -170 },
	{ X = 195, Z = -80 },
	{ X = 190, Z = 20 },
	{ X = 175, Z = 120 },
	{ X = 80, Z = 190 },
	{ X = -20, Z = 195 },
	{ X = -130, Z = 185 },
	{ X = -190, Z = 90 },
	{ X = -200, Z = -10 },
	{ X = -185, Z = -100 },
	{ X = -40, Z = -120 },
	{ X = 90, Z = -100 },
	{ X = 120, Z = 40 },
	{ X = 20, Z = 110 },
	{ X = -90, Z = 80 },
	{ X = -120, Z = -40 },
	{ X = 50, Z = -20 },
} :: { Vec }

-- Always-open extracts (hold to leave). Two, on opposite sides of town.
RaidLayout.Extracts = {
	{ Name = "Rusted Tram Depot", X = -200, Z = 0, SX = 16, SZ = 12 },
	{ Name = "Kolkhoz Grain Silo", X = 200, Z = 20, SX = 16, SZ = 12 },
} :: { Extract }

-- House footprints (centres + sizes). Wooden dachas and small panel flats.
RaidLayout.Houses = {
	{ Kind = "Dacha", X = -60, Z = -60, SX = 24, SZ = 18, Yaw = 0 },
	{ Kind = "Dacha", X = 20, Z = -80, SX = 20, SZ = 16, Yaw = 0.3 },
	{ Kind = "Dacha", X = 80, Z = -40, SX = 22, SZ = 16, Yaw = -0.2 },
	{ Kind = "Panel", X = -40, Z = 40, SX = 36, SZ = 20, Yaw = 0 },
	{ Kind = "Panel", X = 60, Z = 70, SX = 32, SZ = 20, Yaw = 0.15 },
	{ Kind = "Dacha", X = -120, Z = 40, SX = 20, SZ = 16, Yaw = 0.4 },
	{ Kind = "Dacha", X = 140, Z = 100, SX = 18, SZ = 14, Yaw = -0.3 },
	{ Kind = "Panel", X = -100, Z = -140, SX = 28, SZ = 18, Yaw = 0 },
	{ Kind = "Shop", X = 0, Z = 0, SX = 16, SZ = 12, Yaw = 0 },
	{ Kind = "Dacha", X = 130, Z = -140, SX = 20, SZ = 16, Yaw = 0.5 },
} :: { House }

-- Zombie start points: yards and streets, kept off the extracts and out of house interiors.
RaidLayout.ZombieSpawns = {
	{ X = -160, Z = -60 },
	{ X = -150, Z = 80 },
	{ X = -50, Z = 160 },
	{ X = 50, Z = 160 },
	{ X = 160, Z = 50 },
	{ X = 170, Z = -90 },
	{ X = 40, Z = -160 },
	{ X = -70, Z = -170 },
	{ X = 0, Z = 50 },
	{ X = -30, Z = 0 },
	{ X = 90, Z = 0 },
	{ X = -160, Z = 0 },
} :: { Vec }

RaidLayout.MinZombieSpacing = 30

function RaidLayout.spacingOk(spawns: { Vec }, minDist: number): boolean
	for i = 1, #spawns do
		for j = i + 1, #spawns do
			local dx, dz = spawns[i].X - spawns[j].X, spawns[i].Z - spawns[j].Z
			if dx * dx + dz * dz < minDist * minDist then
				return false
			end
		end
	end
	return true
end

function RaidLayout.inside(x: number, z: number): boolean
	local s = RaidLayout.Size
	return x >= s.X0 and x <= s.X1 and z >= s.Z0 and z <= s.Z1
end

-- The two cross roads as world-stud rectangles relative to the raid origin. Mirrors the
-- RoadX / RoadZ parts in RaidMap (length = map size minus 20, width 16, both authored studs).
function RaidLayout.roadRects(scale: number): { Rect }
	local s = RaidLayout.Size
	local halfX = (s.X1 - s.X0 - 20) / 2 * scale
	local halfZ = (s.Z1 - s.Z0 - 20) / 2 * scale
	local w = 8 * scale
	return {
		{ X0 = -halfX, X1 = halfX, Z0 = -w, Z1 = w },
		{ X0 = -w, X1 = w, Z0 = -halfZ, Z1 = halfZ },
	}
end

return table.freeze(RaidLayout)
