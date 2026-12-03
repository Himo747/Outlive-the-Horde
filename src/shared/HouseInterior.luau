--!strict
-- Authored-stud house interiors and loot placement (pure; unit-tested).
-- The door opening is on the local +Z face. Numbers are unscaled; RaidMap
-- applies Config.World.Scale via Model:ScaleTo after the greybox is built.
local HouseInterior = {}

HouseInterior.WallT = 0.8
HouseInterior.Height = 8
HouseInterior.DoorW = 4
HouseInterior.DoorH = 5
-- Extra air so a container cannot sit in or poke through a wall.
HouseInterior.Margin = 0.35

export type Bounds = { X0: number, X1: number, Z0: number, Z1: number, Y0: number, Y1: number }
export type Box = {
	Name: string,
	Kind: string,
	SX: number,
	SY: number,
	SZ: number,
	LX: number,
	LY: number,
	LZ: number,
}
export type House = { Kind: string, SX: number, SZ: number }

function HouseInterior.interior(
	sx: number,
	sz: number,
	wallT: number?,
	height: number?,
	margin: number?
): Bounds
	local t = wallT or HouseInterior.WallT
	local h = height or HouseInterior.Height
	local pad = t + (margin or HouseInterior.Margin)
	return {
		X0 = -sx / 2 + pad,
		X1 = sx / 2 - pad,
		Z0 = -sz / 2 + pad,
		Z1 = sz / 2 - pad,
		Y0 = 0.4,
		Y1 = h - 0.3,
	}
end

function HouseInterior.contains(bounds: Bounds, box: Box): boolean
	return box.LX - box.SX / 2 >= bounds.X0 - 1e-6
		and box.LX + box.SX / 2 <= bounds.X1 + 1e-6
		and box.LZ - box.SZ / 2 >= bounds.Z0 - 1e-6
		and box.LZ + box.SZ / 2 <= bounds.Z1 + 1e-6
		and box.LY - box.SY / 2 >= bounds.Y0 - 1e-6
		and box.LY + box.SY / 2 <= bounds.Y1 + 1e-6
end

function HouseInterior.clamp(
	bounds: Bounds,
	lx: number,
	lz: number,
	sx: number,
	sz: number
): (number, number)
	local hx, hz = sx / 2, sz / 2
	local x0, x1 = bounds.X0 + hx, bounds.X1 - hx
	local z0, z1 = bounds.Z0 + hz, bounds.Z1 - hz
	if x0 > x1 then
		lx = (bounds.X0 + bounds.X1) / 2
	else
		lx = math.clamp(lx, x0, x1)
	end
	if z0 > z1 then
		lz = (bounds.Z0 + bounds.Z1) / 2
	else
		lz = math.clamp(lz, z0, z1)
	end
	return lx, lz
end

local function placed(
	bounds: Bounds,
	name: string,
	kind: string,
	sx: number,
	sy: number,
	sz: number,
	wantX: number,
	wantZ: number
): Box
	local lx, lz = HouseInterior.clamp(bounds, wantX, wantZ, sx, sz)
	return {
		Name = name,
		Kind = kind,
		SX = sx,
		SY = sy,
		SZ = sz,
		LX = lx,
		LY = bounds.Y0 + sy / 2,
		LZ = lz,
	}
end

function HouseInterior.containers(house: House): { Box }
	local bounds = HouseInterior.interior(house.SX, house.SZ)
	local list = {
		placed(bounds, "Crate", "Crate", 2.2, 1.4, 1.6, 0, -math.min(2, house.SZ / 6)),
		placed(
			bounds,
			"Cabinet",
			if house.Kind == "Shop" then "WeaponBox" else "Cabinet",
			3.2,
			3.2,
			1.0,
			-house.SX / 4,
			-house.SZ / 2
		),
	}
	if house.Kind == "Panel" or house.Kind == "Shop" then
		table.insert(
			list,
			placed(bounds, "Safe", "Safe", 1.4, 1.6, 1.4, house.SX / 4, -house.SZ / 2)
		)
	end
	return list
end

function HouseInterior.pointInside(bounds: Bounds, x: number, y: number, z: number): boolean
	return x >= bounds.X0
		and x <= bounds.X1
		and z >= bounds.Z0
		and z <= bounds.Z1
		and y >= bounds.Y0
		and y <= bounds.Y1
end

return HouseInterior
